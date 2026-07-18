$script:DreamSkinMaxPackageBytes = 512MB
$script:DreamSkinMaxPackageEntries = 5000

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
  $tempBase = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd('\')
  $path = Join-Path $tempBase ('codex-dream-skin-package-' + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $path -Force | Out-Null
  return $path
}

function Remove-DreamSkinPackageTempDirectory {
  param([Parameter(Mandatory = $true)][string]$Path)
  $fullPath = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
  $tempBase = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd('\')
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
    [Parameter(Mandatory = $true)][string]$Destination
  )
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $sourceRoot = [System.IO.Path]::GetFullPath($ThemeDirectory)
  $loaded = Read-DreamSkinTheme -ThemeDirectory $sourceRoot
  $destinationPath = [System.IO.Path]::GetFullPath($Destination)
  $destinationParent = Split-Path -Parent $destinationPath
  if (-not (Test-Path -LiteralPath $destinationParent -PathType Container)) {
    throw "Package destination folder does not exist: $destinationParent"
  }
  if (Test-Path -LiteralPath $destinationPath) {
    throw "Package already exists: $destinationPath"
  }

  $staging = New-DreamSkinPackageTempDirectory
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
      themeId = "$($loaded.Theme.id)"
      themeName = "$($loaded.Theme.name)"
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
    Remove-DreamSkinPackageTempDirectory -Path $staging
  }
  return $destinationPath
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
    [string]$StateRoot = (Join-Path $env:LOCALAPPDATA 'CodexDreamSkin'),
    [switch]$Force
  )
  $package = [System.IO.Path]::GetFullPath($PackagePath)
  if (-not (Test-Path -LiteralPath $package -PathType Leaf)) { throw "Theme package does not exist: $package" }
  $paths = Get-DreamSkinThemePaths -StateRoot $StateRoot
  Ensure-DreamSkinManagedDirectory -Path $paths.Root -Root $paths.Root
  Ensure-DreamSkinManagedDirectory -Path $paths.Saved -Root $paths.Root
  $staging = New-DreamSkinPackageTempDirectory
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
    $loaded = Read-DreamSkinTheme -ThemeDirectory $staging
    $id = "$($loaded.Theme.id)"
    if ($id -notmatch '^[a-z0-9](?:[a-z0-9-]{0,62}[a-z0-9])?$') { throw "Theme id is invalid: $id" }

    if ($manifest.mode -eq 'project') {
      $library = Get-DreamSkinLocalThemeLibrary -StateRoot $StateRoot
      if (-not $library) { throw 'A local theme library must be configured before importing a project package.' }
      $destination = Join-Path $library $id
      if ((Test-Path -LiteralPath $destination) -and -not $Force) { throw "Theme project already exists: $destination" }
      New-Item -ItemType Directory -Path $destination -Force | Out-Null
      Copy-DreamSkinPackageTree -Source $staging -Destination $destination
      Remove-Item -LiteralPath (Join-Path $destination '.dreamskin-package.json') -Force -ErrorAction SilentlyContinue
      $null = Sync-DreamSkinLocalThemeLibrary -LibraryRoot $library -StateRoot $StateRoot
    } else {
      $destination = Join-Path $paths.Saved $id
      if ((Test-Path -LiteralPath $destination) -and -not $Force) { throw "Theme already exists: $destination" }
      Ensure-DreamSkinManagedDirectory -Path $destination -Root $paths.Root
      Copy-DreamSkinPackageTree -Source $staging -Destination $destination
      Remove-Item -LiteralPath (Join-Path $destination '.dreamskin-package.json') -Force -ErrorAction SilentlyContinue
    }
    return Read-DreamSkinTheme -ThemeDirectory $destination
  } finally {
    Remove-DreamSkinPackageTempDirectory -Path $staging
  }
}
