# Portable BIOS / USB / SSD Diagnostics v2.0 (Windows PowerShell 5.1+)
# Run only on systems you own or are authorized to inspect.
# Read-only inventory. No script/report files, installation, persistence, or log deletion.
& {
    $ErrorActionPreference = 'Stop'
    if ($env:OS -ne 'Windows_NT') { throw 'Windows is required.' }
    Write-Host 'Portable BIOS / USB / SSD Diagnostics v2.0'
    Write-Host 'Collects limited hardware/boot metadata; no disk contents or serial numbers.'
    if ((Read-Host 'Authorized to inspect this PC? Type YES to proceed') -cne 'YES') { return }
    function Read-Section([scriptblock]$Action) {
        try { & $Action }
        catch { [ordered]@{ unavailable = $true; error_type = $_.Exception.GetType().Name } }
    }
    $report = [ordered]@{
        schema = 2
        created_utc = [DateTime]::UtcNow.ToString('o')
        system = @(Read-Section { Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer, Model })
        bios = @(Read-Section { Get-CimInstance Win32_BIOS | Select-Object Manufacturer, SMBIOSBIOSVersion })
        boot = @(Read-Section {
            $firmware = 'Unknown'
            try { $firmware = [string](Get-ComputerInfo -Property BiosFirmwareType -ErrorAction Stop).BiosFirmwareType } catch {}
            if (-not $firmware) { $firmware = 'Unknown' }
            $secure = 'Unknown or requires administrator'
            try { $secure = Confirm-SecureBootUEFI -ErrorAction Stop } catch {}
            [ordered]@{ firmware = $firmware; secure_boot = $secure }
        })
        disks = @(Read-Section {
            Get-Disk | Sort-Object Number | Select-Object Number, FriendlyName, BusType, Size, PartitionStyle, OperationalStatus, HealthStatus, IsBoot, IsSystem, IsOffline, IsReadOnly
        })
        physical_disks = @(Read-Section { Get-PhysicalDisk | Select-Object FriendlyName, BusType, MediaType, Size, HealthStatus, OperationalStatus })
        partitions = @(Read-Section {
            Get-Partition | Sort-Object DiskNumber, PartitionNumber | Select-Object DiskNumber, PartitionNumber, Type, GptType, Size, IsBoot, IsSystem
        })
        usb_storage = @(Read-Section {
            Get-CimInstance Win32_DiskDrive | Where-Object { $_.InterfaceType -eq 'USB' -or $_.PNPDeviceID -like 'USBSTOR*' } | Select-Object Model, InterfaceType, Size, Status
        })
        usb_controllers = @(Read-Section { Get-CimInstance Win32_USBController | Select-Object Name, Status })
        disk_devices = @(Read-Section { Get-PnpDevice -Class DiskDrive -PresentOnly | Select-Object FriendlyName, Status, Problem })
        windows = @(Read-Section { Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, BuildNumber })
    }
    $json = $report | ConvertTo-Json -Depth 8
    Write-Host ''
    Write-Host 'Review the complete report below before sharing:'
    Write-Host $json
    Write-Host ''
    Write-Host 'No diagnostic files were written. No BIOS or disk settings were changed.'
    Write-Host 'Normal Windows security, PowerShell and network logs are not modified.'
    if ((Read-Host 'Send the report to an authorized PRIVATE GitHub repo? Type UPLOAD or Enter to skip') -cne 'UPLOAD') { return }
    $repo = Read-Host 'Private repository owner/name'
    if ($repo -notmatch '^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_.-]+$') { Write-Warning 'Invalid repository name. Nothing uploaded.'; return }
    if ($repo.Split('/')[1] -in @('.', '..')) { Write-Warning 'Invalid repository name.'; return }
    $gh = Get-Command gh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $gh) {
        Write-Warning 'GitHub CLI is not installed. No software will be installed and no credentials will be requested.'
        Write-Host 'You can copy the displayed report to an authorized private issue from your own trusted computer.'
        return
    }
    try {
        $visibility = & $gh.Source repo view $repo --hostname github.com --json visibility --jq '.visibility' 2>$null
        # Older CLI versions may not support --hostname on repo view; use explicit github.com URL.
        if ($LASTEXITCODE -ne 0) {
            $visibility = & $gh.Source repo view "https://github.com/$repo" --json visibility --jq '.visibility' 2>$null
        }
        if ($LASTEXITCODE -ne 0 -or "$visibility".Trim() -cne 'PRIVATE') {
            Write-Warning 'Upload blocked: private repository visibility could not be confirmed. No report sent.'
            return
        }
        Write-Host "Destination: https://github.com/$repo (PRIVATE)"
        if ((Read-Host 'Confirm that you may share the displayed report there. Type YES') -cne 'YES') { return }
        $title = 'BIOS USB diagnostics v2 ' + [DateTime]::UtcNow.ToString('yyyy-MM-dd HH:mm:ss') + ' UTC'
        # Send report via standard input, not a file or a command-line argument.
        $oldEncoding = $OutputEncoding
        try {
            $OutputEncoding = New-Object System.Text.UTF8Encoding($false)
            $url = $json | & $gh.Source issue create --repo "https://github.com/$repo" --title $title --body-file -
            $uploadExit = $LASTEXITCODE
        } finally { $OutputEncoding = $oldEncoding }
        if ($uploadExit -ne 0) { Write-Warning 'Upload not confirmed; check the private repository before retrying.'; return }
        Write-Host "Upload completed: $url"
        Write-Host 'Send the private issue link to ChatGPT for analysis.'
    } catch {
        Write-Warning 'Upload not confirmed. Check the private repository or copy the displayed report. No diagnostic files were created.'
    }
}
