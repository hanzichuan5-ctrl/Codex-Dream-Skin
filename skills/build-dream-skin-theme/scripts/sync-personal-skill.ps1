[CmdletBinding()]
param([string]$DestinationRoot)

$ErrorActionPreference = 'Stop'
$skillName = 'build-dream-skin-theme'
$source = Split-Path -Parent $PSScriptRoot
if (-not $DestinationRoot) {
  $DestinationRoot = Join-Path ([Environment]::GetFolderPath('UserProfile')) '.codex\skills'
}
$destinationRootPath = [System.IO.Path]::GetFullPath($DestinationRoot)
$destination = Join-Path $destinationRootPath $skillName
$sourcePath = [System.IO.Path]::GetFullPath($source)
$destinationPath = [System.IO.Path]::GetFullPath($destination)

if ($sourcePath.Equals($destinationPath, [System.StringComparison]::OrdinalIgnoreCase)) {
  Write-Host "Skill already exists at: $destinationPath"
  exit 0
}

New-Item -ItemType Directory -Path $destinationRootPath -Force | Out-Null
New-Item -ItemType Directory -Path $destinationPath -Force | Out-Null
foreach ($name in @('SKILL.md', 'agents', 'references', 'scripts')) {
  $item = Join-Path $sourcePath $name
  if (Test-Path -LiteralPath $item) {
    Copy-Item -LiteralPath $item -Destination $destinationPath -Recurse -Force
  }
}
Write-Host "Skill synced to: $destinationPath"
