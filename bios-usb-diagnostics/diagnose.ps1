# BIOS / USB / SSD diagnostics - read-only, Windows PowerShell 5.1+
# No disk writes, BIOS changes, serial numbers, or credentials in the report.
$ErrorActionPreference = 'Stop'
$report = [ordered]@{ schema = 1; created_utc = [DateTime]::UtcNow.ToString('o') }
function Read-Section([scriptblock]$Action) {
    try { @(& $Action) }
    catch { @([ordered]@{ unavailable = $true; error_type = $_.Exception.GetType().Name }) }
}
$report['system'] = Read-Section {
    Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer, Model
}
$report['bios'] = Read-Section {
    Get-CimInstance Win32_BIOS | Select-Object Manufacturer, SMBIOSBIOSVersion
}
$report['boot'] = Read-Section {
    $mode = [Environment]::GetEnvironmentVariable('firmware_type')
    if (-not $mode) {
        try {
            $v = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name PEFirmwareType).PEFirmwareType
            $mode = switch ($v) { 1 { 'Legacy' } 2 { 'UEFI' } default { 'Unknown' } }
        } catch { $mode = 'Unknown' }
    }
    $secure = 'Unknown or requires administrator'
    try { $secure = Confirm-SecureBootUEFI } catch {}
    [ordered]@{ firmware = $mode; secure_boot = $secure }
}
$report['disks'] = Read-Section {
    Get-Disk | Sort-Object Number | Select-Object Number, FriendlyName, BusType, Size, PartitionStyle, OperationalStatus, HealthStatus, IsBoot, IsSystem, IsOffline, IsReadOnly
}
$report['physical_disks'] = Read-Section {
    Get-PhysicalDisk | Select-Object FriendlyName, BusType, MediaType, Size, HealthStatus, OperationalStatus
}
$report['partitions'] = Read-Section {
    Get-Partition | Sort-Object DiskNumber, PartitionNumber | Select-Object DiskNumber, PartitionNumber, Type, GptType, Size, IsBoot, IsSystem
}
$report['usb_storage'] = Read-Section {
    Get-CimInstance Win32_DiskDrive | Where-Object { $_.InterfaceType -eq 'USB' -or $_.PNPDeviceID -like 'USBSTOR*' } | Select-Object Model, InterfaceType, Size, Status
}
$report['usb_controllers'] = Read-Section {
    Get-CimInstance Win32_USBController | Select-Object Name, Status
}
$report['disk_devices'] = Read-Section {
    Get-PnpDevice -Class DiskDrive -PresentOnly | Select-Object FriendlyName, Status, Problem
}
$report['windows'] = Read-Section {
    Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, BuildNumber
}
$dir = Join-Path $env:LOCALAPPDATA 'BIOS-USB-Diagnostics'
if (-not $env:LOCALAPPDATA) { throw 'This script requires a running Windows user session.' }
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$path = Join-Path $dir ('report-' + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss-fff') + '.json')
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $path -Encoding UTF8
Write-Host ''
Write-Host "Report saved: $path"
Get-Content -LiteralPath $path
Write-Host ''
Write-Host 'No disk or BIOS settings were changed.'
Write-Host 'Review the report before sharing. Do not post to a public repository.'
if ((Read-Host 'Upload as an issue to your private GitHub repository? Type YES or press Enter to skip') -cne 'YES') { exit 0 }
if (-not (Get-Command gh -CommandType Application -ErrorAction SilentlyContinue)) {
    Write-Host 'GitHub CLI (gh) is not installed. Share the local report in ChatGPT or use a private repository manually.'
    exit 0
}
$repo = Read-Host 'Enter private repository owner/name'
if ($repo -notmatch '^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_.-]+$') { throw 'Invalid repository name.' }
$visibility = & gh repo view $repo --json visibility --jq '.visibility'
if ($LASTEXITCODE -ne 0 -or "$visibility".Trim() -cne 'PRIVATE') { throw 'Upload blocked: repository is not confirmed PRIVATE or access failed.' }
if ((Read-Host "Confirm upload to $repo as a private issue: type UPLOAD") -cne 'UPLOAD') { exit 0 }
$title = 'BIOS USB diagnostics ' + [DateTime]::UtcNow.ToString('yyyy-MM-dd HH:mm:ss') + ' UTC'
& gh issue create --repo $repo --title $title --body-file $path
if ($LASTEXITCODE -ne 0) { throw 'GitHub upload failed; local report is preserved.' }
Write-Host 'Upload completed. Share the private issue URL with ChatGPT.'
