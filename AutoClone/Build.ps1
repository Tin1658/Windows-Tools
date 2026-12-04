# Run from elevated Deployment and Imaging Tools Environment (Windows ADK + WinPE add-on).
$ErrorActionPreference='Stop'
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Run as administrator.' }
$adk=Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Windows Kits\10\Assessment and Deployment Kit\Windows Preinstallation Environment'
$oc=Join-Path $adk 'amd64\WinPE_OCs'
if (-not (Test-Path $oc)) { throw 'Install Windows ADK and matching WinPE add-on.' }
Get-Command copype.cmd,MakeWinPEMedia.cmd -ErrorAction Stop | Out-Null
$work=Join-Path $env:TEMP ('AutoClonePE-'+[guid]::NewGuid().ToString('N'))
$out=Join-Path $PSScriptRoot 'AutoClone-WinPE.iso'
if (Test-Path $out) { throw 'ISO already exists; move it before rebuilding.' }
function Check-Exit { if ($LASTEXITCODE -ne 0) { throw "Native command failed: $LASTEXITCODE" } }
& copype.cmd amd64 $work; Check-Exit
$mount=Join-Path $work 'mount'
$wim=Join-Path $work 'media\sources\boot.wim'
& dism.exe /Mount-Image "/ImageFile:$wim" /Index:1 "/MountDir:$mount"; Check-Exit
$mounted=$true
try {
  foreach ($name in @('WinPE-WMI','WinPE-NetFX','WinPE-Scripting','WinPE-PowerShell','WinPE-StorageWMI','WinPE-SecureStartup')) {
    $cab=Join-Path $oc ($name+'.cab')
    & dism.exe "/Image:$mount" /Add-Package "/PackagePath:$cab"; Check-Exit
    $lang=Join-Path $oc ('en-us\'+$name+'_en-us.cab')
    if (Test-Path $lang) { & dism.exe "/Image:$mount" /Add-Package "/PackagePath:$lang"; Check-Exit }
  }
  Copy-Item (Join-Path $PSScriptRoot 'WinPE.ps1') (Join-Path $mount 'Windows\System32\AutoClone.ps1')
  @('wpeinit','powershell.exe -NoProfile -ExecutionPolicy Bypass -File X:\Windows\System32\AutoClone.ps1','cmd.exe') | Set-Content (Join-Path $mount 'Windows\System32\startnet.cmd') -Encoding ASCII
  foreach ($f in @('Start.cmd','Start.ps1')) { Copy-Item (Join-Path $PSScriptRoot $f) (Join-Path $work 'media') }
  & dism.exe /Unmount-Image "/MountDir:$mount" /Commit; Check-Exit
  $mounted=$false
  & MakeWinPEMedia.cmd /ISO $work $out; Check-Exit
  Write-Host "ISO created: $out" -ForegroundColor Green
} finally {
  if ($mounted) { & dism.exe /Unmount-Image "/MountDir:$mount" /Discard; Write-Warning 'Build failed; check DISM output.' }
  Write-Host "Working folder retained: $work"
}
