$ErrorActionPreference='Stop'
if (-not (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT')) { throw 'WinPE only.' }
function Confirm-Text($prompt,$expected) { if ((Read-Host $prompt) -cne $expected) { throw 'Cancelled.' } }
function Run-Dism([string[]]$a) { & dism.exe @a; if ($LASTEXITCODE -ne 0) { throw "DISM failed: $LASTEXITCODE" } }
function Store {
  $l=(Read-Host 'NTFS USB storage drive letter (not X)').Trim().TrimEnd(':').ToUpperInvariant()
  if ($l -notmatch '^[A-WYZ]$') { throw 'Invalid letter.' }
  $p=Get-Partition -DriveLetter $l
  $d=Get-Disk -Number $p.DiskNumber
  $v=Get-Volume -DriveLetter $l
  if ($d.BusType -ne 'USB' -or $v.FileSystem -ne 'NTFS' -or $d.IsOffline -or $d.IsReadOnly) { throw 'Writable NTFS USB storage required.' }
  $folder=Join-Path ($l+':\') 'AutoCloneImages'
  if (Test-Path -LiteralPath $folder) {
    $i=Get-Item -LiteralPath $folder
    if (-not $i.PSIsContainer -or ($i.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe image folder.' }
  }
  [pscustomobject]@{Folder=$folder;Number=$d.Number;Letter=$l;Free=$v.SizeRemaining;Id=$d.UniqueId;Serial=$d.SerialNumber}
}
function Pick-Disk($s,$purpose) {
  Get-Disk | Format-Table Number,FriendlyName,SerialNumber,BusType,PartitionStyle,Size -AutoSize | Out-Host
  $n=Read-Host "Choose $purpose disk number"
  if ($n -notmatch '^\d{1,4}$') { throw 'Invalid number.' }
  $d=Get-Disk -Number ([int]$n)
  if ($d.Number -eq $s.Number -or $d.BusType -notin @('NVMe','SATA','ATA','SAS','RAID','SCSI') -or $d.IsOffline -or $d.IsReadOnly) { throw 'Refusing USB, unknown, offline or read-only disk.' }
  if (-not $d.UniqueId -and -not $d.SerialNumber) { throw 'Cannot reliably identify disk.' }
  $d | Format-List Number,FriendlyName,SerialNumber,UniqueId,Size,LogicalSectorSize | Out-Host
  $d
}
function Check-Disk($d,$s) {
  $n=Get-Disk -Number $d.Number
  $p=Get-Partition -DriveLetter $s.Letter
  $u=Get-Disk -Number $p.DiskNumber
  if ($p.DiskNumber -ne $s.Number -or $u.BusType -ne 'USB' -or $u.UniqueId -ne $s.Id -or $u.SerialNumber -ne $s.Serial -or $n.Number -eq $p.DiskNumber -or $n.Size -ne $d.Size -or $n.UniqueId -ne $d.UniqueId -or $n.SerialNumber -ne $d.SerialNumber -or $n.BusType -ne $d.BusType -or $n.IsOffline -or $n.IsReadOnly) { throw 'Disk changed. Abort.' }
}
function Name-Image {
  $n=(Read-Host 'Image name (letters/digits/dash/underscore)').Trim()
  if ($n -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$') { throw 'Invalid name.' }; $n
}
function Capture {
  $s=Store; $d=Pick-Disk $s 'SOURCE'
  if ($d.PartitionStyle -ne 'GPT' -or $s.Free -lt 2GB) { throw 'GPT source and free image storage required.' }
  $n=Name-Image
  $f=Join-Path $s.Folder ($n+'.ffu'); $tmp=Join-Path $s.Folder ($n+'.partial.ffu'); $m="$f.json"
  foreach ($path in @($f,$tmp,$m,"$m.tmp")) { if (Test-Path -LiteralPath $path) { throw 'Name already exists.' } }
  Write-Host ('Free storage GiB: {0:N1}. Actual image size unknown.' -f ($s.Free/1GB))
  Write-Host 'All partitions and personal data included. No encrypted, dynamic or VSS-enabled disk. Use a generalized reference PC.'
  Confirm-Text 'Type GENERALIZED if Sysprep completed and restrictions checked' 'GENERALIZED'
  Confirm-Text "Type CAPTURE $($d.Number)" "CAPTURE $($d.Number)"
  Check-Disk $d $s
  New-Item -ItemType Directory -Path $s.Folder -Force | Out-Null
  Run-Dism @('/Capture-FFU',"/ImageFile:$tmp",("/CaptureDrive:\\.\PhysicalDrive"+$d.Number),"/Name:$n",'/Compress:default')
  $hash=(Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash
  @{schema=1;name=$n;sha256=$hash;bytes=(Get-Item -LiteralPath $tmp).Length;sourceSize=$d.Size;sector=$d.LogicalSectorSize;generalizedAttested=$true} | ConvertTo-Json | Set-Content -LiteralPath "$m.tmp" -Encoding UTF8
  Move-Item -LiteralPath $tmp -Destination $f
  Move-Item -LiteralPath "$m.tmp" -Destination $m
  Write-Host "Capture complete. SHA256 $hash" -ForegroundColor Green
}
function Deploy {
  $s=Store
  Get-ChildItem -LiteralPath $s.Folder -Filter '*.ffu' -File | Where-Object { $_.Name -notlike '*.partial.ffu' -and (Test-Path -LiteralPath ($_.FullName+'.json')) } | Format-Table Name,Length | Out-Host
  $n=Name-Image; $f=Join-Path $s.Folder ($n+'.ffu'); $m="$f.json"
  foreach ($path in @($f,$m)) { $i=Get-Item -LiteralPath $path; if ($i.PSIsContainer -or ($i.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe file.' } }
  $meta=Get-Content -LiteralPath $m -Raw | ConvertFrom-Json
  if ($meta.schema -ne 1 -or $meta.name -cne $n -or $meta.generalizedAttested -ne $true -or $meta.sha256 -notmatch '^[a-fA-F0-9]{64}$' -or [uint64]$meta.sourceSize -eq 0 -or [uint32]$meta.sector -notin @(512,4096) -or (Get-Item -LiteralPath $f).Length -ne [uint64]$meta.bytes) { throw 'Invalid manifest.' }
  Write-Host 'Verifying SHA256 before writing...'
  if ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ne $meta.sha256) { throw 'SHA256 mismatch.' }
  Run-Dism @('/Get-ImageInfo',"/ImageFile:$f")
  $d=Pick-Disk $s 'TARGET (ALL DATA WILL BE LOST)'
  if ($d.Size -lt [uint64]$meta.sourceSize -or $d.LogicalSectorSize -ne [uint32]$meta.sector) { throw 'Target must be same/larger size and same logical sector size.' }
  Write-Host "ALL DATA ON DISK $($d.Number) WILL BE OVERWRITTEN." -ForegroundColor Red
  Confirm-Text 'Type ERASE AND DEPLOY' 'ERASE AND DEPLOY'
  Confirm-Text "Type DISK $($d.Number)" "DISK $($d.Number)"
  Check-Disk $d $s
  Run-Dism @('/Apply-FFU',"/ImageFile:$f",("/ApplyDrive:\\.\PhysicalDrive"+$d.Number))
  Write-Host 'DISM success. Remove USB media before reboot; complete OOBE, rename and check printers/network.' -ForegroundColor Green
  if ((Read-Host 'Remove USB media, then type REBOOT') -ceq 'REBOOT') { wpeutil.exe reboot }
}
while ($true) {
  Write-Host 'AUTOCLONE WinPE: 1 Capture | 2 Deploy | 3 Inspect disks | 0 Exit'
  try {
    switch (Read-Host 'Choose') {
      '1' { Capture }
      '2' { Deploy }
      '3' { Get-Disk | Format-Table Number,FriendlyName,SerialNumber,BusType,PartitionStyle,Size }
      '0' { return }
    }
  } catch { Write-Warning $_.Exception.Message; Write-Host 'Stop and check logs. No automatic retry.' }
}
