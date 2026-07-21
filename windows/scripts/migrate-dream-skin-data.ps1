[CmdletBinding()]
param(
  [string]$ProjectRoot,
  [string]$LegacyStateRoot,
  [switch]$SkipInstall
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common-windows.ps1')
. (Join-Path $PSScriptRoot 'theme-windows.ps1')

function Copy-DreamSkinMigrationTree {
  param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Destination
  )
  $sourceRoot = [System.IO.Path]::GetFullPath($Source).TrimEnd('\')
  Assert-DreamSkinNoReparseComponents -Path $sourceRoot
  New-Item -ItemType Directory -Path $Destination -Force | Out-Null
  foreach ($file in @(Get-ChildItem -LiteralPath $sourceRoot -Recurse -File -Force -ErrorAction Stop)) {
    Assert-DreamSkinNoReparseComponents -Path $file.FullName
    $relative = $file.FullName.Substring($sourceRoot.Length).TrimStart('\')
    $target = Join-Path $Destination $relative
    New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
    Copy-Item -LiteralPath $file.FullName -Destination $target -Force -ErrorAction Stop
    $copied = Get-Item -LiteralPath $target -ErrorAction Stop
    if ($copied.Length -ne $file.Length -or
      (Get-FileHash -Algorithm SHA256 -LiteralPath $file.FullName).Hash -cne
      (Get-FileHash -Algorithm SHA256 -LiteralPath $target).Hash) {
      throw "Migration verification failed: $($file.FullName)"
    }
  }
}

function Copy-DreamSkinMigrationFile {
  param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Destination
  )
  Assert-DreamSkinNoReparseComponents -Path $Source
  New-Item -ItemType Directory -Path (Split-Path -Parent $Destination) -Force | Out-Null
  Copy-Item -LiteralPath $Source -Destination $Destination -Force -ErrorAction Stop
  if ((Get-FileHash -Algorithm SHA256 -LiteralPath $Source).Hash -cne
    (Get-FileHash -Algorithm SHA256 -LiteralPath $Destination).Hash) {
    throw "Migration verification failed: $Source"
  }
}

if (-not $ProjectRoot) { $ProjectRoot = Find-DreamSkinProjectRoot -StartPath $PSScriptRoot }
if (-not $ProjectRoot) { throw 'Dream Skin project root could not be found.' }
$ProjectRoot = [System.IO.Path]::GetFullPath($ProjectRoot).TrimEnd('\')
$targetRoot = Resolve-DreamSkinStateRoot -StateRoot (Join-Path $ProjectRoot 'runtime-data') `
  -ProjectRoot $ProjectRoot
if (-not $LegacyStateRoot) { $LegacyStateRoot = $script:DreamSkinLegacyStateRoot }
$LegacyStateRoot = [System.IO.Path]::GetFullPath($LegacyStateRoot).TrimEnd('\')
if (-not (Test-Path -LiteralPath $LegacyStateRoot -PathType Container)) {
  throw "Legacy Dream Skin data does not exist: $LegacyStateRoot"
}
$emptyTargetExisted = $false
if (Test-Path -LiteralPath $targetRoot) {
  $targetEntries = @(Get-ChildItem -LiteralPath $targetRoot -Force -ErrorAction Stop)
  $unexpected = @($targetEntries | Where-Object {
    -not $_.PSIsContainer -or $_.Name -notin @('temp', 'logs') -or
    @(Get-ChildItem -LiteralPath $_.FullName -Force -Recurse -ErrorAction Stop).Count -gt 0
  })
  if ($unexpected.Count -gt 0) {
    throw "The target data directory already contains data; migration will not overwrite it: $targetRoot"
  }
  $emptyTargetExisted = $true
}
if (Test-DreamSkinTrayActive) { throw 'Exit the Dream Skin tray before migrating data.' }
foreach ($codex in @(Get-DreamSkinRegisteredCodexInstalls)) {
  if ((Get-DreamSkinCodexProcesses -Codex $codex).Count -gt 0) {
    throw 'Close Codex before migrating its Dream Skin profile.'
  }
}

$token = [guid]::NewGuid().ToString('N')
$stagingRoot = Join-Path $ProjectRoot ('.runtime-data-migration-' + $token)
$stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
$stagingPaths = Get-DreamSkinDataPaths -StateRoot $stagingRoot
$backupRoot = Join-Path $stagingPaths.MigrationBackups $stamp
$migrationComplete = $false
try {
  New-Item -ItemType Directory -Path $stagingRoot -Force | Out-Null
  Copy-DreamSkinMigrationTree -Source $LegacyStateRoot -Destination $backupRoot

  foreach ($name in @('active-theme', 'themes', 'images', 'profile')) {
    $source = Join-Path $LegacyStateRoot $name
    if (Test-Path -LiteralPath $source -PathType Container) {
      Copy-DreamSkinMigrationTree -Source $source -Destination (Join-Path $stagingRoot $name)
    }
  }
  foreach ($name in @('local-theme-library.txt', 'paused')) {
    $source = Join-Path $LegacyStateRoot $name
    if (Test-Path -LiteralPath $source -PathType Leaf) {
      Copy-DreamSkinMigrationFile -Source $source -Destination (Join-Path $stagingRoot $name)
    }
  }

  New-Item -ItemType Directory -Path $stagingPaths.Backups, $stagingPaths.Logs, $stagingPaths.Temp -Force |
    Out-Null
  foreach ($file in @(Get-ChildItem -LiteralPath $LegacyStateRoot -File -Force -ErrorAction Stop |
      Where-Object { $_.Name -like 'config*.toml*' })) {
    Copy-DreamSkinMigrationFile -Source $file.FullName `
      -Destination (Join-Path $stagingPaths.Backups $file.Name)
  }
  $legacyLogs = Join-Path $stagingPaths.Logs ('legacy-' + $stamp)
  foreach ($file in @(Get-ChildItem -LiteralPath $LegacyStateRoot -File -Force -ErrorAction Stop |
      Where-Object { $_.Extension -eq '.log' })) {
    Copy-DreamSkinMigrationFile -Source $file.FullName -Destination (Join-Path $legacyLogs $file.Name)
  }
  $managerLogs = Join-Path $LegacyStateRoot 'manager-logs'
  if (Test-Path -LiteralPath $managerLogs -PathType Container) {
    Copy-DreamSkinMigrationTree -Source $managerLogs -Destination (Join-Path $legacyLogs 'manager-logs')
  }

  $engine = Install-DreamSkinRuntimeEngine -SkillRoot (Join-Path $ProjectRoot 'windows') `
    -StateRoot $stagingRoot
  $null = Initialize-DreamSkinThemeStore -SkillRoot $engine.Root -StateRoot $stagingRoot
  $manifest = [ordered]@{
    schemaVersion = 1
    migratedAt = (Get-Date).ToUniversalTime().ToString('o')
    source = $LegacyStateRoot
    target = $targetRoot
    legacyStateActivated = $false
    legacyDeleted = $false
  }
  Write-DreamSkinUtf8FileAtomically -Path (Join-Path $backupRoot 'migration-manifest.json') `
    -Content (($manifest | ConvertTo-Json -Depth 4) + "`r`n")

  if ($emptyTargetExisted) { Remove-Item -LiteralPath $targetRoot -Recurse -Force -ErrorAction Stop }
  Move-Item -LiteralPath $stagingRoot -Destination $targetRoot -ErrorAction Stop
  $migrationComplete = $true
  $null = Write-DreamSkinSettings -ProjectRoot $ProjectRoot -StateRoot $targetRoot
} finally {
  if (-not $migrationComplete -and (Test-Path -LiteralPath $stagingRoot)) {
    $fullStaging = [System.IO.Path]::GetFullPath($stagingRoot)
    if ((Test-DreamSkinPathWithin -Path $fullStaging -Root $ProjectRoot) -and
      [System.IO.Path]::GetFileName($fullStaging) -match '^\.runtime-data-migration-[a-f0-9]{32}$') {
      Remove-Item -LiteralPath $fullStaging -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
}

if (-not $SkipInstall) {
  & (Join-Path $ProjectRoot 'windows\scripts\install-dream-skin.ps1')
  if ($LASTEXITCODE -ne 0) { throw 'Data migrated, but shortcut/runtime installation failed.' }
}

Write-Host "Dream Skin data migrated to $targetRoot. The legacy C-drive copy was preserved."
