[CmdletBinding()]
param(
  [string]$ProjectRoot,
  [ValidateRange(60, 3600)][int]$TimeoutSeconds = 900
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common-windows.ps1')

if (-not $ProjectRoot) { $ProjectRoot = Find-DreamSkinProjectRoot -StartPath $PSScriptRoot }
if (-not $ProjectRoot) { throw 'Dream Skin project root could not be found.' }
$ProjectRoot = [System.IO.Path]::GetFullPath($ProjectRoot).TrimEnd('\')
$bootstrapLog = Join-Path $ProjectRoot '.dream-skin-migration.log'
$transcriptStarted = $false
try {
  Start-Transcript -LiteralPath $bootstrapLog -Force | Out-Null
  $transcriptStarted = $true
  Write-Host 'Dream Skin is waiting for Codex to close before migrating its profile.'

  $trayName = 'tray-dream-skin.ps1'
  foreach ($process in @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe' OR Name = 'pwsh.exe'" `
      -ErrorAction Stop)) {
    if ($process.ProcessId -eq $PID -or -not $process.CommandLine) { continue }
    if ($process.CommandLine.IndexOf($trayName, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
      Stop-Process -Id $process.ProcessId -Force -ErrorAction Stop
    }
  }

  $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
  do {
    $running = @(
      foreach ($install in @(Get-DreamSkinRegisteredCodexInstalls)) {
        Get-DreamSkinCodexProcesses -Codex $install
      }
    )
    if ($running.Count -eq 0) { break }
    Start-Sleep -Seconds 1
  } while ((Get-Date) -lt $deadline)
  if ($running.Count -gt 0) { throw "Codex did not close within $TimeoutSeconds seconds." }

  $legacyStatePath = Join-Path $script:DreamSkinLegacyStateRoot 'state.json'
  if (Test-Path -LiteralPath $legacyStatePath -PathType Leaf) {
    $legacyState = Read-DreamSkinState -Path $legacyStatePath
    if ($legacyState) { $null = Stop-DreamSkinRecordedInjector -State $legacyState }
  }

  & (Join-Path $PSScriptRoot 'migrate-dream-skin-data.ps1') -ProjectRoot $ProjectRoot
  $engine = Get-DreamSkinRuntimeEnginePaths -StateRoot (Join-Path $ProjectRoot 'runtime-data')
  if (-not (Test-Path -LiteralPath $engine.Start -PathType Leaf)) {
    throw 'Migration completed but the D-drive launcher is missing.'
  }
  & $engine.Start
} finally {
  if ($transcriptStarted) { try { Stop-Transcript | Out-Null } catch {} }
  $logs = Join-Path $ProjectRoot 'runtime-data\logs'
  if ((Test-Path -LiteralPath $bootstrapLog -PathType Leaf) -and
    (Test-Path -LiteralPath (Join-Path $ProjectRoot 'runtime-data') -PathType Container)) {
    New-Item -ItemType Directory -Path $logs -Force | Out-Null
    $targetLog = Join-Path $logs ("migration-{0}.log" -f (Get-Date).ToString('yyyyMMdd-HHmmss'))
    Move-Item -LiteralPath $bootstrapLog -Destination $targetLog -Force -ErrorAction SilentlyContinue
  }
}
