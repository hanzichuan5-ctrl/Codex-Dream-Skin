[CmdletBinding()]
param(
  [int]$Port = 9335,
  [switch]$NoShortcuts,
  [ValidateRange(60, 3600)][int]$TimeoutSeconds = 900
)

$ErrorActionPreference = 'Stop'
$PortExplicit = $PSBoundParameters.ContainsKey('Port')
. (Join-Path $PSScriptRoot 'common-windows.ps1')

$deadline = (Get-Date).AddSeconds($TimeoutSeconds)
Write-Host 'Dream Skin is waiting for every Codex window to close.'

do {
  $installs = @(Get-DreamSkinRegisteredCodexInstalls)
  if ($installs.Count -eq 0) {
    throw 'The official OpenAI.Codex Store package is not installed or its identity cannot be validated.'
  }
  $running = @(
    foreach ($install in $installs) {
      Get-DreamSkinCodexProcesses -Codex $install
    }
  )
  if ($running.Count -eq 0) { break }
  Start-Sleep -Seconds 1
} while ((Get-Date) -lt $deadline)

if ($running.Count -gt 0) {
  throw "Codex did not close within $TimeoutSeconds seconds. Installation was not started."
}

$installer = Join-Path $PSScriptRoot 'install-dream-skin.ps1'
$installerParameters = @{}
if ($PortExplicit) { $installerParameters.Port = $Port }
if ($NoShortcuts) { $installerParameters.NoShortcuts = $true }
& $installer @installerParameters

$engine = Get-DreamSkinRuntimeEnginePaths
if (-not (Test-Path -LiteralPath $engine.Start -PathType Leaf)) {
  throw 'Dream Skin installed but its managed launcher is missing.'
}
$startParameters = @{}
if ($PortExplicit) { $startParameters.Port = $Port }
& $engine.Start @startParameters
Write-Host 'Dream Skin has installed and reopened Codex.'
