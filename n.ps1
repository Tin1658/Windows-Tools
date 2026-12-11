# Windows-Tools n.ps1 - Safe post-clone setup (Windows PowerShell 5.1)
# Does not generalize an already deployed Windows installation.
& {
    $ErrorActionPreference = 'Stop'
    try {
        $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            throw 'Run Windows PowerShell as Administrator.'
        }
        $pc = Get-CimInstance -ClassName Win32_ComputerSystem
        if ($pc.PartOfDomain) { throw 'Domain-joined PC detected. Contact your IT administrator before renaming.' }
        $registration = & "$env:SystemRoot\System32\dsregcmd.exe" /status 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) { throw 'Could not verify device registration. No changes made.' }
        if ($registration -match '(?im)^\s*(AzureAdJoined|EnterpriseJoined|WorkplaceJoined)\s*:\s*YES\s*$') {
            throw 'Organization-registered PC detected. Contact your IT administrator before renaming.'
        }
        $oldName = $env:COMPUTERNAME
        $bios = Get-CimInstance -ClassName Win32_BIOS
        $rawModel = ([string]$pc.Model).Trim()
        $rawManufacturer = ([string]$pc.Manufacturer).Trim()
        $rawSerial = ([string]$bios.SerialNumber).Trim()
        $manufacturer = ($rawManufacturer -replace '[^A-Za-z0-9]', '').ToUpperInvariant()
        $serial = ($rawSerial -replace '[^A-Za-z0-9]', '').ToUpperInvariant()
        # Use the system manufacturer, never the model or motherboard name.
        $brand = switch -Regex ($manufacturer) {
            '^ASUS' { 'ASUS'; break }
            '^ACER' { 'ACER'; break }
            '^DELL' { 'DELL'; break }
            '^(HP|HEWLETTPACKARD)' { 'HP'; break }
            '^LENOVO' { 'LENOVO'; break }
            '^(MSI|MICROSTAR)' { 'MSI'; break }
            '^GIGABYTE' { 'GIGABYTE'; break }
            '^MICROSOFT' { 'MS'; break }
            '^SAMSUNG' { 'SAMSUNG'; break }
            '^TOSHIBA' { 'TOSHIBA'; break }
            '^DYNABOOK' { 'DYNABOOK'; break }
            '^FUJITSU' { 'FUJITSU'; break }
            '^HUAWEI' { 'HUAWEI'; break }
            '^HONOR' { 'HONOR'; break }
            '^LG' { 'LG'; break }
            '^APPLE' { 'APPLE'; break }
            '^CHUWI' { 'CHUWI'; break }
            '^GATEWAY' { 'GATEWAY'; break }
            '^PANASONIC' { 'PANASONIC'; break }
            default { throw "Unknown system manufacturer: $rawManufacturer. No changes made." }
        }
        if ([string]::IsNullOrWhiteSpace($serial) -or $serial -match '^(TOBEFILLEDBYOEM|DEFAULTSTRING|SYSTEMSERIALNUMBER|SERIALNUMBER|NOTAPPLICABLE|NOTSPECIFIED|UNKNOWN|NONE|NA|OEM|0+|F+|1234567890?)\z') {
            throw 'BIOS serial number is missing or generic. No changes made.'
        }
        # Keep the complete brand and as much of the serial as NetBIOS permits.
        $serialBudget = 14 - $brand.Length
        $serialPart = $serial
        if ($serial.Length -gt $serialBudget) {
            $serialPart = $serial.Substring($serial.Length - $serialBudget)
            Write-Warning 'Serial shortened to its last characters. Check for duplicate names in your inventory.'
        }
        $newName = "$brand-$serialPart"
        if ($newName.Length -gt 15 -or $newName -notmatch '^[A-Z0-9]+-[A-Z0-9]+\z') {
            throw 'Invalid computer name. No changes made.'
        }
        Write-Host "Manufacturer: $rawManufacturer"
        Write-Host "Brand:        $brand"
        Write-Host "Model:        $rawModel"
        Write-Host "BIOS serial:  $rawSerial"
        Write-Host "Current computer name: $oldName"
        Write-Host "New computer name:     $newName"
        if ($oldName -ieq $newName) {
            Write-Host 'Computer already has the requested name. No rename or restart needed.' -ForegroundColor Green
            return
        }
        Rename-Computer -NewName $newName -Force -ErrorAction Stop
        Write-Host 'Rename accepted. Restart is required.' -ForegroundColor Green
        Write-Host ''; Write-Host 'Network configuration (unchanged):'
        try {
            Get-NetIPInterface -AddressFamily IPv4 -ErrorAction Stop |
                Where-Object { $_.ConnectionState -eq 'Connected' -and $_.InterfaceAlias -notlike '*Loopback*' } |
                Select-Object InterfaceAlias,Dhcp,ConnectionState | Format-Table -AutoSize
        } catch { Write-Warning 'Unable to inspect network settings.' }
        Write-Host 'DHCP-enabled adapters obtain addresses from the network. Static IPs are not modified.'
        try {
            $licenses = Get-CimInstance -ClassName SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL"
            if (@($licenses | Where-Object { $_.LicenseStatus -eq 1 }).Count -gt 0) {
                Write-Host 'Windows activation: Licensed'
            } else { Write-Warning 'Windows activation needs checking in Settings.' }
        } catch { Write-Warning 'Unable to inspect activation.' }
        Write-Host 'Hardware IDs, machine SID, user data, apps and licenses are not manually modified.'
        Write-Host 'For fully generalized deployment, prepare the reference image with Microsoft Sysprep BEFORE capture.'
        $answer = Read-Host 'Restart now? (Y/N)'
        if ($answer -match '^(y|yes)$') { Restart-Computer -ErrorAction Stop }
        else { Write-Host 'Restart manually to apply the new name.' }
    } catch {
        Write-Host ("ERROR: " + $_.Exception.Message) -ForegroundColor Red
    }
}
