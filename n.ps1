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
        $newName = 'PC-' + [guid]::NewGuid().ToString('N').Substring(0,12).ToUpperInvariant()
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
