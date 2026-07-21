$script:DreamSkinMaxPackageBytes = 512MB
$script:DreamSkinMaxPackageEntries = 5000

if (-not (Get-Command Test-DreamSkinThemeProject -ErrorAction SilentlyContinue)) {
  . (Join-Path $PSScriptRoot 'theme-project-windows.ps1')
}

function Get-DreamSkinPackageRelativePath {
  param(
    [Parameter(Mandatory = $true)][string]$Root,
    [Parameter(Mandatory = $true)][string]$Path
  )
  $fullRoot = [System.IO.Path]::GetFullPath($Root).TrimEnd('\')
  $fullPath = [System.IO.Path]::GetFullPath($Path)
  if (-not $fullPath.StartsWith($fullRoot + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Package path is outside its source root: $fullPath"
  }
  $rootUri = [uri]($fullRoot + '\')
  $pathUri = [uri]$fullPath
  return [uri]::UnescapeDataString($rootUri.MakeRelativeUri($pathUri).ToString()).Replace('/', '\')
}

function New-DreamSkinPackageTempDirectory {
  param([string]$StateRoot = (Resolve-DreamSkinStateRoot -ScriptRoot $PSScriptRoot))
  $dataPaths = Get-DreamSkinDataPaths -StateRoot $StateRoot
  Ensure-DreamSkinManagedDirectory -Path $dataPaths.Root -Root $dataPaths.Root
  Ensure-DreamSkinManagedDirectory -Path $dataPaths.Temp -Root $dataPaths.Root
  $tempBase = [System.IO.Path]::GetFullPath($dataPaths.Temp).TrimEnd('\')
  $path = Join-Path $tempBase ('codex-dream-skin-package-' + [guid]::NewGuid().ToString('N'))
  Ensure-DreamSkinManagedDirectory -Path $path -Root $dataPaths.Root
  return $path
}

function Remove-DreamSkinPackageTempDirectory {
  param(
    [Parameter(Mandatory = $true)][string]$Path,
    [string]$StateRoot = (Resolve-DreamSkinStateRoot -ScriptRoot $PSScriptRoot)
  )
  $fullPath = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
  $tempBase = [System.IO.Path]::GetFullPath((Get-DreamSkinDataPaths -StateRoot $StateRoot).Temp).TrimEnd('\')
  if (-not $fullPath.StartsWith($tempBase + '\', [System.StringComparison]::OrdinalIgnoreCase) -or
    [System.IO.Path]::GetFileName($fullPath) -notmatch '^codex-dream-skin-package-[a-f0-9]{32}$') {
    throw "Refusing to remove an unexpected package directory: $fullPath"
  }
  Remove-Item -LiteralPath $fullPath -Recurse -Force -ErrorAction SilentlyContinue
}

function Copy-DreamSkinPackageTree {
  param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Destination
  )
  $sourceRoot = [System.IO.Path]::GetFullPath($Source).TrimEnd('\')
  Assert-DreamSkinNoReparseComponents -Path $sourceRoot
  New-Item -ItemType Directory -Path $Destination -Force | Out-Null
  $files = @(Get-ChildItem -LiteralPath $sourceRoot -Recurse -File -Force)
  $total = ($files | Measure-Object -Property Length -Sum).Sum
  if ($files.Count -gt $script:DreamSkinMaxPackageEntries -or $total -gt $script:DreamSkinMaxPackageBytes) {
    throw 'Theme project exceeds the package entry or size limit.'
  }
  foreach ($file in $files) {
    Assert-DreamSkinNoReparseComponents -Path $file.FullName
    $relative = Get-DreamSkinPackageRelativePath -Root $sourceRoot -Path $file.FullName
    if ($relative -match '^(?:\.\.|[\\/])' -or [System.IO.Path]::IsPathRooted($relative)) {
      throw "Theme project contains an unsafe path: $relative"
    }
    $target = Join-Path $Destination $relative
    $targetParent = Split-Path -Parent $target
    New-Item -ItemType Directory -Path $targetParent -Force | Out-Null
    Copy-Item -LiteralPath $file.FullName -Destination $target -Force
  }
}

function Export-DreamSkinThemePackage {
  param(
    [Parameter(Mandatory = $true)][string]$ThemeDirectory,
    [Parameter(Mandatory = $true)][ValidateSet('Deployment', 'Project')][string]$Mode,
    [Parameter(Mandatory = $true)][string]$Destination,
    [string]$StateRoot = (Resolve-DreamSkinStateRoot -ScriptRoot $PSScriptRoot)
  )
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $sourceRoot = [System.IO.Path]::GetFullPath($ThemeDirectory)
  $projectMetadata = Read-DreamSkinThemeProjectMetadata -ThemeDirectory $sourceRoot
  $loaded = $null
  if ($Mode -eq 'Project' -and $null -ne $projectMetadata) {
    $packageThemeId = "$($projectMetadata.themeId)"
    $packageThemeName = "$($projectMetadata.themeName)"
  } else {
    $loaded = Read-DreamSkinTheme -ThemeDirectory $sourceRoot
    $packageThemeId = "$($loaded.Theme.id)"
    $packageThemeName = "$($loaded.Theme.name)"
  }
  if ($Mode -eq 'Deployment') {
    $projectValidation = Test-DreamSkinThemeProject -ThemeDirectory $sourceRoot
    if ($projectValidation.Managed -and -not $projectValidation.ReadyForDeployment) {
      $details = @($projectValidation.Issues) -join '; '
      if (-not $details) { $details = 'home and task previews have not been approved' }
      throw "Theme project is not ready for deployment: $details"
    }
  }
  $destinationPath = [System.IO.Path]::GetFullPath($Destination)
  $destinationParent = Split-Path -Parent $destinationPath
  if (-not (Test-Path -LiteralPath $destinationParent -PathType Container)) {
    throw "Package destination folder does not exist: $destinationParent"
  }
  if (Test-Path -LiteralPath $destinationPath) {
    throw "Package already exists: $destinationPath"
  }

  $staging = New-DreamSkinPackageTempDirectory -StateRoot $StateRoot
  try {
    if ($Mode -eq 'Project') {
      Copy-DreamSkinPackageTree -Source $sourceRoot -Destination $staging
    } else {
      Copy-Item -LiteralPath $loaded.ThemePath -Destination (Join-Path $staging 'theme.json') -Force
      $relativeImage = Get-DreamSkinPackageRelativePath -Root $sourceRoot -Path $loaded.ImagePath
      $imageTarget = Join-Path $staging $relativeImage
      New-Item -ItemType Directory -Path (Split-Path -Parent $imageTarget) -Force | Out-Null
      Copy-Item -LiteralPath $loaded.ImagePath -Destination $imageTarget -Force
    }
    $manifest = [ordered]@{
      packageVersion = 1
      mode = $Mode.ToLowerInvariant()
      themeId = $packageThemeId
      themeName = $packageThemeName
    }
    Write-DreamSkinUtf8FileAtomically -Path (Join-Path $staging '.dreamskin-package.json') `
      -Content (($manifest | ConvertTo-Json -Depth 4) + "`r`n")
    [System.IO.Compression.ZipFile]::CreateFromDirectory(
      $staging,
      $destinationPath,
      [System.IO.Compression.CompressionLevel]::Optimal,
      $false
    )
  } finally {
    Remove-DreamSkinPackageTempDirectory -Path $staging -StateRoot $StateRoot
  }
  return $destinationPath
}

function New-DreamSkinThemePackageFromImage {
  param(
    [Parameter(Mandatory = $true)][string]$ImagePath,
    [Parameter(Mandatory = $true)][string]$Name,
    [Parameter(Mandatory = $true)][ValidateSet('Native', 'Hero')][string]$LayoutMode,
    [Parameter(Mandatory = $true)][string]$Destination,
    [ValidateSet('Auto', 'Light', 'Dark')][string]$Appearance = 'Auto',
    [string]$Id,
    [string]$StateRoot = (Resolve-DreamSkinStateRoot -ScriptRoot $PSScriptRoot)
  )
  $source = [System.IO.Path]::GetFullPath($ImagePath)
  Assert-DreamSkinImageFile -Path $source
  $resolvedName = $Name.Trim()
  if (-not $resolvedName -or $resolvedName.Length -gt 80 -or $resolvedName -match '[\u0000-\u001f]') {
    throw 'Theme name must be between 1 and 80 visible characters.'
  }
  if (-not $Id) {
    $Id = 'custom-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '-' +
      [guid]::NewGuid().ToString('N').Substring(0, 6)
  }
  $Id = $Id.ToLowerInvariant()
  if ($Id -notmatch '^[a-z0-9](?:[a-z0-9-]{0,62}[a-z0-9])?$') {
    throw 'Theme id must use lowercase letters, digits, and hyphens.'
  }
  $destinationPath = [System.IO.Path]::GetFullPath($Destination)
  $destinationParent = Split-Path -Parent $destinationPath
  if (-not (Test-Path -LiteralPath $destinationParent -PathType Container)) {
    New-Item -ItemType Directory -Path $destinationParent -Force | Out-Null
  }

  $staging = New-DreamSkinPackageTempDirectory -StateRoot $StateRoot
  try {
    $extension = [System.IO.Path]::GetExtension($source).ToLowerInvariant()
    $imageName = 'background' + $extension
    Copy-Item -LiteralPath $source -Destination (Join-Path $staging $imageName) -Force
    $layout = if ($LayoutMode -eq 'Hero') {
      [ordered]@{
        mode = 'hero'
        homeHero = 'full'
        taskHero = 'compact'
        homeAction = 'focus-composer'
      }
    } else {
      [ordered]@{ mode = 'native' }
    }
    $theme = [ordered]@{
      schemaVersion = 2
      id = $Id
      name = $resolvedName
      image = $imageName
      appearance = $Appearance.ToLowerInvariant()
      art = [ordered]@{
        focusX = $null
        focusY = $null
        safeArea = 'auto'
        taskMode = if ($LayoutMode -eq 'Hero') { 'banner' } else { 'ambient' }
      }
      layout = $layout
      palette = [ordered]@{}
    }
    Write-DreamSkinTheme -ThemeDirectory $staging -Theme ([pscustomobject]$theme)
    $package = Export-DreamSkinThemePackage -ThemeDirectory $staging -Mode Deployment `
      -Destination $destinationPath -StateRoot $StateRoot
    return [pscustomobject]@{ Id = $Id; Name = $resolvedName; Package = $package }
  } finally {
    Remove-DreamSkinPackageTempDirectory -Path $staging -StateRoot $StateRoot
  }
}

function Expand-DreamSkinThemePackageSafely {
  param(
    [Parameter(Mandatory = $true)][string]$PackagePath,
    [Parameter(Mandatory = $true)][string]$Destination
  )
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $archive = [System.IO.Compression.ZipFile]::OpenRead([System.IO.Path]::GetFullPath($PackagePath))
  try {
    if ($archive.Entries.Count -gt $script:DreamSkinMaxPackageEntries) {
      throw 'Theme package contains too many files.'
    }
    $total = 0L
    foreach ($entry in $archive.Entries) {
      $name = $entry.FullName.Replace('/', '\')
      if (-not $name -or $name.EndsWith('\')) { continue }
      if ([System.IO.Path]::IsPathRooted($name) -or $name -match '(^|\\)\.\.(\\|$)' -or $name.Contains(':')) {
        throw "Theme package contains an unsafe path: $name"
      }
      $total += $entry.Length
      if ($total -gt $script:DreamSkinMaxPackageBytes) { throw 'Theme package is too large.' }
      $target = [System.IO.Path]::GetFullPath((Join-Path $Destination $name))
      if (-not $target.StartsWith([System.IO.Path]::GetFullPath($Destination).TrimEnd('\') + '\',
        [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Theme package entry escapes the destination: $name"
      }
      New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
      $input = $entry.Open()
      $output = [System.IO.File]::Create($target)
      try { $input.CopyTo($output) } finally { $output.Dispose(); $input.Dispose() }
    }
  } finally {
    $archive.Dispose()
  }
}

function Import-DreamSkinThemePackage {
  param(
    [Parameter(Mandatory = $true)][string]$PackagePath,
    [string]$StateRoot = (Resolve-DreamSkinStateRoot -ScriptRoot $PSScriptRoot),
    [switch]$Force
  )
  $package = [System.IO.Path]::GetFullPath($PackagePath)
  if (-not (Test-Path -LiteralPath $package -PathType Leaf)) { throw "Theme package does not exist: $package" }
  $paths = Get-DreamSkinThemePaths -StateRoot $StateRoot
  Ensure-DreamSkinManagedDirectory -Path $paths.Root -Root $paths.Root
  Ensure-DreamSkinManagedDirectory -Path $paths.Saved -Root $paths.Root
  $staging = New-DreamSkinPackageTempDirectory -StateRoot $StateRoot
  try {
    Expand-DreamSkinThemePackageSafely -PackagePath $package -Destination $staging
    $manifestPath = Join-Path $staging '.dreamskin-package.json'
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
      throw 'Theme package manifest is missing.'
    }
    $manifest = (Read-DreamSkinUtf8File -Path $manifestPath) | ConvertFrom-Json -ErrorAction Stop
    if ($manifest.packageVersion -ne 1 -or $manifest.mode -notin @('deployment', 'project')) {
      throw 'Theme package manifest is unsupported.'
    }
    $loaded = $null
    $themePath = Join-Path $staging 'theme.json'
    if (Test-Path -LiteralPath $themePath -PathType Leaf) {
      $loaded = Read-DreamSkinTheme -ThemeDirectory $staging
      $id = "$($loaded.Theme.id)"
    } elseif ($manifest.mode -eq 'project') {
      $id = "$($manifest.themeId)"
    } else {
      throw 'Deployment package is missing theme.json.'
    }
    if ($id -notmatch '^[a-z0-9](?:[a-z0-9-]{0,62}[a-z0-9])?$') { throw "Theme id is invalid: $id" }
    if ("$($manifest.themeId)" -cne $id -or
      ($null -ne $loaded -and "$($manifest.themeName)" -cne "$($loaded.Theme.name)")) {
      throw 'Theme package manifest does not match theme.json.'
    }

    if ($manifest.mode -eq 'project') {
      $library = Get-DreamSkinLocalThemeLibrary -StateRoot $StateRoot
      if (-not $library) { throw 'A local theme library must be configured before importing a project package.' }
      $destination = Join-Path $library $id
      if ((Test-Path -LiteralPath $destination) -and -not $Force) { throw "Theme project already exists: $destination" }
      New-Item -ItemType Directory -Path $destination -Force | Out-Null
      Copy-DreamSkinPackageTree -Source $staging -Destination $destination
      Remove-Item -LiteralPath (Join-Path $destination '.dreamskin-package.json') -Force -ErrorAction SilentlyContinue
      if (Test-Path -LiteralPath (Join-Path $destination 'theme.json') -PathType Leaf) {
        $null = Sync-DreamSkinLocalThemeLibrary -LibraryRoot $library -StateRoot $StateRoot
      }
    } else {
      $destination = Join-Path $paths.Saved $id
      if ((Test-Path -LiteralPath $destination) -and -not $Force) { throw "Theme already exists: $destination" }
      Ensure-DreamSkinManagedDirectory -Path $destination -Root $paths.Root
      Copy-DreamSkinPackageTree -Source $staging -Destination $destination
      Remove-Item -LiteralPath (Join-Path $destination '.dreamskin-package.json') -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath (Join-Path $destination 'theme.json') -PathType Leaf) {
      return Read-DreamSkinTheme -ThemeDirectory $destination
    }
    return [pscustomobject]@{
      Directory = $destination
      ThemePath = $null
      ImagePath = $null
      Theme = $null
      Project = Read-DreamSkinThemeProjectMetadata -ThemeDirectory $destination
    }
  } finally {
    Remove-DreamSkinPackageTempDirectory -Path $staging -StateRoot $StateRoot
  }
}
