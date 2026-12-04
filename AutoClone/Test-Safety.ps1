# Execute actual production function bodies with mock device operations. No physical disk writes.
$ErrorActionPreference='Stop'
$tokens=$null; $errors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'WinPE.ps1'),[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw 'Parse error' }
foreach ($def in $ast.FindAll({param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst]},$false)) {
  . ([scriptblock]::Create($def.Extent.Text))
}
$script:count=0
function Test-Case($name,[scriptblock]$body) {
  & $body
  $script:count++
  Write-Host "PASS: $name"
}
function Assert-Throws([scriptblock]$body,$pattern) {
  $caught=$false
  try { & $body } catch { if ($_.Exception.Message -notlike "*$pattern*") { throw }; $caught=$true }
  if (-not $caught) { throw "Expected rejection: $pattern" }
}
$script:answer=''; $script:disk=$null
function Read-Host { param($Prompt) $script:answer }
function Get-Disk { param($Number) $script:disk }
$store=[pscustomobject]@{Number=9;Letter='E';Id='usb-id';Serial='usb-sn'}
$good=[pscustomobject]@{Number=2;Size=100GB;UniqueId='id-2';SerialNumber='sn-2';BusType='NVMe';IsOffline=$false;IsReadOnly=$false;LogicalSectorSize=512}
$script:answer='WRONG'
Test-Case 'Wrong confirmation rejected' { Assert-Throws { Confirm-Text 'prompt' 'YES' } 'Cancelled' }
$script:answer='YES'
Test-Case 'Exact confirmation accepted' { Confirm-Text 'prompt' 'YES' }
$script:answer='../../bad'
Test-Case 'Traversal name rejected' { Assert-Throws { Name-Image } 'Invalid name' }
$script:answer='Win11_master-01'
Test-Case 'Safe name accepted' { if ((Name-Image) -cne 'Win11_master-01') { throw 'Wrong name' } }
$script:answer='abc'
Test-Case 'Non-numeric disk rejected' { Assert-Throws { Pick-Disk $store 'TARGET' } 'Invalid number' }
$script:answer='9'; $script:disk=$good.PSObject.Copy(); $script:disk.Number=9
Test-Case 'Image store disk rejected' { Assert-Throws { Pick-Disk $store 'TARGET' } 'Refusing USB' }
$script:answer='2'; $script:disk=$good.PSObject.Copy(); $script:disk.BusType='USB'
Test-Case 'Other USB disk rejected' { Assert-Throws { Pick-Disk $store 'TARGET' } 'Refusing USB' }
$script:disk=$good.PSObject.Copy(); $script:disk.IsOffline=$true
Test-Case 'Offline disk rejected' { Assert-Throws { Pick-Disk $store 'TARGET' } 'Refusing USB' }
$script:disk=$good.PSObject.Copy(); $script:disk.IsReadOnly=$true
Test-Case 'Read-only disk rejected' { Assert-Throws { Pick-Disk $store 'TARGET' } 'Refusing USB' }
$script:disk=$good.PSObject.Copy(); $script:disk.UniqueId=''; $script:disk.SerialNumber=''
Test-Case 'Unidentifiable disk rejected' { Assert-Throws { Pick-Disk $store 'TARGET' } 'Cannot reliably identify' }
$script:disk=$good
Test-Case 'Valid internal disk accepted' { if ((Pick-Disk $store 'TARGET').Number -ne 2) { throw 'Wrong disk' } }
# Run Deploy with real files and SHA256, mock only external effects.
$root=Join-Path $env:RUNNER_TEMP ('autoclone-tests-'+[guid]::NewGuid())
New-Item -ItemType Directory $root | Out-Null
$script:fixture=[pscustomobject]@{Folder=$root;Number=9}
$script:target=$good
$script:calls=New-Object System.Collections.Generic.List[string]
function Store { $script:fixture }
function Pick-Disk($s,$purpose) { $script:target }
function Check-Disk($d,$s) {}
function Name-Image { 'master' }
function Run-Dism([string[]]$a) { $script:calls.Add($a[0]) }
function Confirm-Text($prompt,$expected) { if ($script:cancel) { throw 'Cancelled.' } }
$script:answer='NO'; $script:cancel=$false
try {
  $f=Join-Path $root 'master.ffu'
  [IO.File]::WriteAllBytes($f,[byte[]](1,2,3,4,5))
  $m=@{schema=1;name='master';sha256=(Get-FileHash $f -Algorithm SHA256).Hash;bytes=5;sourceSize=100GB;sector=512;generalizedAttested=$true}
  $m | ConvertTo-Json | Set-Content "$f.json"
  Test-Case 'Valid fixture reaches mocked apply exactly once' { Deploy; if (($script:calls -join ',') -ne '/Get-ImageInfo,/Apply-FFU') { throw 'Unexpected calls' } }
  $script:calls.Clear()
  [IO.File]::WriteAllBytes($f,[byte[]](5,4,3,2,1))
  Test-Case 'Tampered image rejected before any DISM call' { Assert-Throws { Deploy } 'SHA256 mismatch'; if ($script:calls.Count) { throw 'DISM was called' } }
  [IO.File]::WriteAllBytes($f,[byte[]](1,2,3,4,5))
  $script:target=$good.PSObject.Copy(); $script:target.Size=50GB
  Test-Case 'Too-small target rejected before apply' { Assert-Throws { Deploy } 'Target must'; if ($script:calls.Contains('/Apply-FFU')) { throw 'Apply called' } }
  $script:calls.Clear(); $script:target=$good.PSObject.Copy(); $script:target.LogicalSectorSize=4096
  Test-Case 'Sector mismatch rejected before apply' { Assert-Throws { Deploy } 'Target must'; if ($script:calls.Contains('/Apply-FFU')) { throw 'Apply called' } }
  $script:calls.Clear(); $script:target=$good; $script:cancel=$true
  Test-Case 'Operator cancellation prevents apply' { Assert-Throws { Deploy } 'Cancelled'; if ($script:calls.Contains('/Apply-FFU')) { throw 'Apply called' } }
} finally { Remove-Item -LiteralPath $root -Recurse -Force }
Write-Host "TOTAL PASS: $script:count; mocked device I/O; no FFU boot test"
