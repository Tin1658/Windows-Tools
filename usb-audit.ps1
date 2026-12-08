# USB inventory - Windows PowerShell 5.1 / PowerShell 7
# Read-only scan. No file contents, no serial numbers, no host name.
param([string]$ReportRepo = 'Tin1658/USB-Audit-Reports', [switch]$LocalOnly)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'Continue'
$run = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8)
$out = Join-Path ([IO.Path]::GetTempPath()) ('usb-audit-' + $run)
New-Item -ItemType Directory -Path $out | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
$notes = New-Object 'System.Collections.Generic.List[string]'
$parts = New-Object 'System.Collections.Generic.List[object]'
$roots = @{}
$volumes = New-Object 'System.Collections.Generic.List[object]'
$files = New-Object 'System.Collections.Generic.List[object]'
$hints = New-Object 'System.Collections.Generic.List[object]'
$errorsSeen = 0
$total = 0
$chunk = 0
$hintCount = 0
function Save-Json([string]$name, $obj) {
    $json = ConvertTo-Json -InputObject $obj -Depth 7
    [IO.File]::WriteAllText((Join-Path $out $name), $json, $utf8)
}
function Flush-Inventory {
    if ($files.Count -eq 0) { return }
    $script:chunk++
    Save-Json ('files-{0:D5}.json' -f $script:chunk) ($files.ToArray())
    $files.Clear()
}
function Add-Note([string]$message) {
    $script:errorsSeen++
    if ($notes.Count -lt 100) { $notes.Add($message) }
}
try {
    $disks = @(Get-Disk -ErrorAction Stop | Where-Object { $_.BusType -eq 'USB' })
    foreach ($disk in $disks) {
        try {
            foreach ($p in @(Get-Partition -DiskNumber $disk.Number -ErrorAction Stop)) {
                $letter = if ($p.DriveLetter -and [int][char]$p.DriveLetter -ne 0) { [string]$p.DriveLetter } else { $null }
                $parts.Add([pscustomobject]@{
                    DiskNumber=$disk.Number; DiskBytes=$disk.Size; PartitionNumber=$p.PartitionNumber
                    PartitionBytes=$p.Size; PartitionStyle=[string]$disk.PartitionStyle
                    Type=[string]$p.Type; GptType=[string]$p.GptType; DriveLetter=$letter
                    HasDriveLetter=[bool]$letter
                })
                if ($letter) { $roots[$letter.ToUpperInvariant()] = 'USB' }
            }
        } catch { Add-Note ('Cannot enumerate USB disk ' + $disk.Number + ': ' + $_.Exception.Message) }
    }
} catch { Add-Note ('Get-Disk unavailable: ' + $_.Exception.Message) }
try {
    foreach ($d in @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=2' -ErrorAction Stop)) {
        if ($d.DeviceID -match '^[A-Za-z]:$') {
            $letter = $d.DeviceID.Substring(0,1).ToUpperInvariant()
            if (-not $roots.ContainsKey($letter)) { $roots[$letter] = 'Removable' }
        }
    }
} catch { Add-Note ('Removable enumeration failed: ' + $_.Exception.Message) }
$pattern = '(?i)ventoy|clonezilla|partclone|rescuezilla|hiren|strelec|winpe|winre|macrium|reflect|acronis|aomei|diskgenius|ghost|dism|wimlib|rufus|easy2boot|grub|syslinux|isolinux|bootmgr|bootx64|bootia32|bootaa64|(^|[\\/])efi([\\/]|$)|(^|[\\/])sources[\\/]'
foreach ($letter in @($roots.Keys | Sort-Object)) {
    $root = $letter + ':\'
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { Add-Note ('Not accessible: ' + $root); continue }
    $before = $total
    $v = $null
    try { $v = Get-Volume -DriveLetter $letter -ErrorAction Stop } catch { Add-Note ('Volume metadata unavailable: ' + $root) }
    $stack = New-Object 'System.Collections.Generic.Stack[string]'
    $stack.Push($root)
    Write-Host ('Scanning ' + $root)
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        try { $items = @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction Stop) }
        catch { Add-Note ('Cannot read ' + $dir + ': ' + $_.Exception.Message); continue }
        foreach ($item in $items) {
            $rel = $item.FullName.Substring($root.Length)
            $isLink = [bool]($item.Attributes -band [IO.FileAttributes]::ReparsePoint)
            $isDir = [bool]$item.PSIsContainer
            $ext = if ($isDir) { '' } else { $item.Extension.ToLowerInvariant() }
            $kind = if ($isDir) { 'Directory' } else { 'File' }
            $size = if ($isDir) { $null } else { $item.Length }
            $entry = [pscustomobject]@{ Drive=$letter; Path=$rel; Kind=$kind; Bytes=$size; Extension=$ext; ReparsePoint=$isLink }
            $files.Add($entry)
            $total++
            if (($rel -match $pattern) -or ($ext -in @('.iso','.wim','.esd','.swm','.ffu','.img','.gho','.ghs','.tib','.tibx','.mrimg','.adi','.vhd','.vhdx','.efi'))) {
                $hintCount++
                if ($hints.Count -lt 500) { $hints.Add($entry) }
            }
            if ($isDir -and -not $isLink) { $stack.Push($item.FullName) }
            if ($files.Count -ge 10000) { Flush-Inventory }
            if (($total % 1000) -eq 0) { Write-Progress -Activity 'USB inventory' -Status ("$total entries scanned") }
        }
    }
    $volumes.Add([pscustomobject]@{ Drive=$letter; Detection=$roots[$letter]; Label=$v.FileSystemLabel; FileSystem=$v.FileSystem; Bytes=$v.Size; FreeBytes=$v.SizeRemaining; Entries=($total-$before) })
}
Flush-Inventory
Write-Progress -Activity 'USB inventory' -Completed
Save-Json 'summary.json' ([ordered]@{
    SchemaVersion=1; Run=$run; Entries=$total; InventoryParts=$chunk
    Volumes=$volumes.ToArray(); USBPartitions=$parts.ToArray()
    BootAndImageHints=$hints.ToArray(); HintCount=$hintCount
    ScanErrors=$errorsSeen; ErrorExamples=$notes.ToArray()
    Limitations=@('Mounted USB/removable drive letters only','Partitions without letters listed when detectable, not mounted or scanned','Reparse points listed but not followed','No file contents or execution; nested ISO/WIM contents not scanned','Hints are names/extensions, not verified programs')
})
Write-Host ("Scan complete: $total entries; $hintCount boot/image hints; $errorsSeen scan warnings.")
$hints | Select-Object -First 30 Drive,Path | Format-Table -AutoSize
Write-Host ("Local report: $out")
if ($LocalOnly) { return }
if ($ReportRepo -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') { throw 'Invalid GitHub repository name.' }
Write-Host "This uploads file/folder NAMES and disk/partition metadata, not file contents, to $ReportRepo."
if ((Read-Host 'Confirm you have permission and want to upload these names (type YES)') -cne 'YES') { Write-Host 'Upload cancelled. Local report retained.'; return }
$secure = Read-Host 'Fine-grained GitHub token (private report repo only, Contents read/write)' -AsSecureString
$ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
try { $token = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
$headers = @{ Authorization = "Bearer $token"; Accept='application/vnd.github+json'; 'X-GitHub-Api-Version'='2022-11-28'; 'User-Agent'='USB-Audit' }
$token = $null
try {
    $base = 'https://api.github.com/repos/' + $ReportRepo
    $repo = Invoke-RestMethod -Uri $base -Headers $headers -Method Get
    if (-not $repo.private -or $repo.visibility -ne 'private') { throw 'Refusing to upload: repository is not PRIVATE.' }
    $uploadFiles = @(Get-ChildItem -LiteralPath $out -File | Sort-Object Name)
    # Upload inventory first; summary last so its presence indicates all parts uploaded.
    $uploadFiles = @($uploadFiles | Where-Object Name -ne 'summary.json') + @($uploadFiles | Where-Object Name -eq 'summary.json')
    $i=0
    foreach ($f in $uploadFiles) {
        if ($f.Length -gt 40MB) { throw ('Report part too large: ' + $f.Name) }
        $i++
        $remote = 'reports/' + $run + '/' + $f.Name
        $body = @{message=('USB inventory ' + $run + ' ' + $f.Name);content=[Convert]::ToBase64String([IO.File]::ReadAllBytes($f.FullName));branch=$repo.default_branch} | ConvertTo-Json -Compress
        Write-Progress -Activity 'Uploading private report' -Status $f.Name -PercentComplete ([int](100*$i/$uploadFiles.Count))
        Invoke-RestMethod -Uri ($base + '/contents/' + $remote) -Method Put -Headers $headers -ContentType 'application/json' -Body $body | Out-Null
    }
    Write-Progress -Activity 'Uploading private report' -Completed
    Write-Host ('Uploaded: https://github.com/' + $ReportRepo + '/tree/' + $repo.default_branch + '/reports/' + $run)
    Remove-Item -LiteralPath $out -Recurse -Force
    Write-Host 'Temporary report removed after successful upload.'
} catch {
    Write-Warning ('Upload failed or incomplete. Local report retained at ' + $out + '. ' + $_.Exception.Message)
    exit 1
} finally { $headers.Clear(); $secure.Dispose() }
