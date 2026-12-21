#Requires -RunAsAdministrator
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$b2bRoot = Split-Path -Parent $PSScriptRoot
$b2bResultFile = Join-Path $b2bRoot '.local-tools\android\windows-acceleration.json'
try {
  $b2bFeature = Enable-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform -All -NoRestart
  [pscustomobject]@{
    Feature = 'HypervisorPlatform'
    State = (Get-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform).State.ToString()
    RestartNeeded = [bool]$b2bFeature.RestartNeeded
    UpdatedAt = (Get-Date).ToString('o')
  } | ConvertTo-Json | Set-Content -LiteralPath $b2bResultFile -Encoding UTF8
  Write-Host 'Aceleracion preparada. No se ha reiniciado Windows.'
} catch {
  [pscustomobject]@{ Feature = 'HypervisorPlatform'; Error = $_.Exception.Message } |
    ConvertTo-Json | Set-Content -LiteralPath $b2bResultFile -Encoding UTF8
  throw
}
