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
        $manufacturer = ([string]$pc.Manufacturer).Trim()
        $rawSerial = ([string]$bios.SerialNumber).Trim()
        $brand = switch -Regex ($manufacturer) {
            'ASUSTeK|^ASUS' { 'ASUS'; break }
            '^Dell' { 'DELL'; break }
            '^HP\b|Hewlett.Packard' { 'HP'; break }
            '^Lenovo' { 'LENOVO'; break }
            '^Acer' { 'ACER'; break }
            'Micro.Star|^MSI' { 'MSI'; break }
            '^Microsoft' { 'MS'; break }
            '^Gigabyte' { 'GIGABYTE'; break }
            '^Samsung' { 'SAMSUNG'; break }
            '^Fujitsu' { 'FUJITSU'; break }
            '^Toshiba' { 'TOSHIBA'; break }
            '^Dynabook' { 'DYNABOOK'; break }
            default { ($manufacturer -replace '[^A-Za-z0-9]', '').ToUpperInvariant() }
        }
        $serial = ($rawSerial -replace '[^A-Za-z0-9]', '').ToUpperInvariant()
        if ([string]::IsNullOrWhiteSpace($brand) -or $brand -match '^(SYSTEMMANUFACTURER|DEFAULTSTRING|TOBEFILLEDBYOEM|OEM|UNKNOWN|NONE)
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
) {
            throw 'BIOS manufacturer is missing or generic. No changes made.'
        }
        if ([string]::IsNullOrWhiteSpace($serial) -or $serial -match '^(TOBEFILLEDBYOEM|DEFAULTSTRING|SYSTEMSERIALNUMBER|SERIALNUMBER|NOTAPPLICABLE|NOTSPECIFIED|UNKNOWN|NONE|NA|OEM|0+|F+|1234567890?)
        Write-Host "Current computer name: $oldName"
        Write-Host "New computer name:     $newName"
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
) {
            throw 'BIOS serial number is missing or generic. No changes made.'
        }
        if ($brand.Length -gt 8) { $brand = $brand.Substring(0,8) }
        if ($brand -notmatch '[A-Z]') { throw 'Invalid manufacturer name. No changes made.' }
        $maxSerialLength = 15 - $brand.Length - 1
        $serialPart = $serial
        if ($serial.Length -gt $maxSerialLength) {
            $serialPart = $serial.Substring($serial.Length - $maxSerialLength)
            Write-Warning "Serial shortened to its last $maxSerialLength characters for Windows 15-character name limit. Check for duplicate names in your inventory."
        }
        $newName = "$brand-$serialPart"
        Write-Host "Manufacturer: $manufacturer"
        Write-Host "BIOS serial:  $rawSerial"
        Write-Host "Current computer name: $oldName"
        Write-Host "New computer name:     $newName"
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
