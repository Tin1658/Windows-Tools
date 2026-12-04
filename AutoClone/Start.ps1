$ErrorActionPreference='Stop'
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Start-Process powershell.exe -Verb RunAs -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "'+$PSCommandPath+'"'); exit
}
while ($true) {
  Write-Host 'AUTOCLONE: 1 Prepare master | 2 Restart to USB menu | 3 Rename PC | 4 Inspect | 0 Exit'
  try {
    switch (Read-Host 'Choose') {
      '1' {
        if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain) { throw 'Domain-joined PC not supported.' }
        if (-not (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue)) { throw 'Cannot verify encryption.' }
        $p=Get-Partition -DriveLetter ($env:SystemDrive.TrimEnd(':'))
        foreach ($part in @(Get-Partition -DiskNumber $p.DiskNumber | Where-Object DriveLetter)) {
          $v=Get-BitLockerVolume -MountPoint ($part.DriveLetter+':')
          if ($v.VolumeStatus -ne 'FullyDecrypted') { throw 'Fully decrypt disk before capture.' }
        }
        Write-Host 'Back up first. Dedicated master only. Sysprep changes this installation and shuts down. Boot WinPE next, NOT Windows.'
        if ((Read-Host 'Type PREPARE') -ceq 'PREPARE') { Start-Process "$env:SystemRoot\System32\Sysprep\Sysprep.exe" -ArgumentList '/generalize /oobe /shutdown' -Wait; return }
      }
      '2' {
        Write-Host 'Connect prepared WinPE USB; save work. Choose Use a device > USB, or firmware boot menu.'
        if ((Read-Host 'Type RESTART') -ceq 'RESTART') { shutdown.exe /r /o /t 0; return }
      }
      '3' {
        $name=(Read-Host 'Unique computer name e.g. PC-002').Trim()
        if ($name -notmatch '^[A-Za-z0-9](?:[A-Za-z0-9-]{0,13}[A-Za-z0-9])?$' -or $name -match '^\d+$') { throw 'Invalid name.' }
        if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain) { throw 'Ask domain administrator.' }
        if ((Read-Host "Confirm unique name: type $name") -ceq $name) {
          Rename-Computer -NewName $name
          if ((Read-Host 'Type REBOOT to restart') -ceq 'REBOOT') { Restart-Computer; return }
        }
      }
      '4' { Write-Host $env:COMPUTERNAME; Get-Disk | Format-Table Number,FriendlyName,SerialNumber,BusType,Size; Get-NetIPConfiguration; if (Get-Command Get-Printer -ErrorAction SilentlyContinue) { Get-Printer | Format-Table Name,PortName,DriverName } }
      '0' { return }
    }
  } catch { Write-Warning $_.Exception.Message }
}
