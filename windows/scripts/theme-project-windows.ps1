function Get-DreamSkinThemeProjectPaths {
  param([Parameter(Mandatory = $true)][string]$ThemeDirectory)
  $root = [System.IO.Path]::GetFullPath($ThemeDirectory)
  return [pscustomobject]@{
    Root = $root
    Metadata = Join-Path $root '.dreamskin-project.json'
    Notes = Join-Path $root 'PROJECT.md'
    Sources = Join-Path $root 'sources'
    Reference = Join-Path $root 'sources\reference'
    Materials = Join-Path $root 'sources\materials'
    Editable = Join-Path $root 'sources\editable'
    Candidates = Join-Path $root 'candidates'
    Backgrounds = Join-Path $root 'backgrounds'
    Previews = Join-Path $root 'previews'
    Decorations = Join-Path $root 'decorations'
  }
}

function Get-DreamSkinProjectRelativePath {
  param(
    [Parameter(Mandatory = $true)][string]$Root,
    [Parameter(Mandatory = $true)][string]$Path
  )
  $fullRoot = [System.IO.Path]::GetFullPath($Root).TrimEnd('\')
  $fullPath = [System.IO.Path]::GetFullPath($Path)
  if (-not $fullPath.StartsWith($fullRoot + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Theme project path is outside its root: $fullPath"
  }
  $rootUri = [uri]($fullRoot + '\')
  $pathUri = [uri]$fullPath
  return [uri]::UnescapeDataString($rootUri.MakeRelativeUri($pathUri).ToString()).Replace('/', '\')
}

function Get-DreamSkinProjectFileRecord {
  param(
    [Parameter(Mandatory = $true)][string]$Root,
    [Parameter(Mandatory = $true)][string]$Path,
    [Parameter(Mandatory = $true)][string]$Role
  )
  $fullPath = [System.IO.Path]::GetFullPath($Path)
  return [ordered]@{
    path = Get-DreamSkinProjectRelativePath -Root $Root -Path $fullPath
    role = $Role
    sha256 = (Get-FileHash -LiteralPath $fullPath -Algorithm SHA256).Hash
    bytes = (Get-Item -LiteralPath $fullPath -Force).Length
  }
}

function Read-DreamSkinThemeProjectMetadata {
  param([Parameter(Mandatory = $true)][string]$ThemeDirectory)
  $paths = Get-DreamSkinThemeProjectPaths -ThemeDirectory $ThemeDirectory
  if (-not (Test-Path -LiteralPath $paths.Metadata -PathType Leaf)) { return $null }
  Assert-DreamSkinNoReparseComponents -Path $paths.Metadata
  try {
    $metadata = (Read-DreamSkinUtf8File -Path $paths.Metadata) | ConvertFrom-Json -ErrorAction Stop
  } catch {
    throw "Theme project metadata is invalid JSON: $($paths.Metadata)"
  }
  if ($null -eq $metadata -or $metadata -is [string] -or $metadata -is [array] -or
    $metadata.projectVersion -ne 1 -or
    "$($metadata.themeId)" -notmatch '^[a-z0-9](?:[a-z0-9-]{0,62}[a-z0-9])?$' -or
    "$($metadata.status)" -notin @('draft', 'review', 'approved', 'legacy')) {
    throw "Theme project metadata is unsupported: $($paths.Metadata)"
  }
  return $metadata
}

function Write-DreamSkinThemeProjectMetadata {
  param(
    [Parameter(Mandatory = $true)][string]$ThemeDirectory,
    [Parameter(Mandatory = $true)][object]$Metadata
  )
  $paths = Get-DreamSkinThemeProjectPaths -ThemeDirectory $ThemeDirectory
  Assert-DreamSkinNoReparseComponents -Path $paths.Root
  $json = $Metadata | ConvertTo-Json -Depth 12
  Write-DreamSkinUtf8FileAtomically -Path $paths.Metadata -Content ($json + "`r`n")
}

function Update-DreamSkinThemeProjectNotes {
  param(
    [Parameter(Mandatory = $true)][string]$ThemeDirectory,
    [Parameter(Mandatory = $true)][string]$Status,
    [Parameter(Mandatory = $true)][string]$Entry
  )
  $paths = Get-DreamSkinThemeProjectPaths -ThemeDirectory $ThemeDirectory
  if (-not (Test-Path -LiteralPath $paths.Notes -PathType Leaf)) { return }
  $content = Read-DreamSkinUtf8File -Path $paths.Notes
  $content = [regex]::Replace($content, '(?m)^- 当前状态：.*$', "- 当前状态：$Status")
  if ($content -notmatch '(?m)^## 自动记录\s*$') {
    $content = $content.TrimEnd() + "`r`n`r`n## 自动记录`r`n"
  }
  $line = '- {0}：{1}' -f [DateTime]::UtcNow.ToString('yyyy-MM-dd HH:mm:ssZ'), $Entry
  Write-DreamSkinUtf8FileAtomically -Path $paths.Notes -Content ($content.TrimEnd() + "`r`n$line`r`n")
}

function New-DreamSkinThemeProject {
  param(
    [Parameter(Mandatory = $true)][string]$LibraryRoot,
    [Parameter(Mandatory = $true)][string]$Id,
    [Parameter(Mandatory = $true)][string]$Name,
    [Parameter(Mandatory = $true)][string]$ReferenceImage,
    [Parameter(Mandatory = $true)][string[]]$MaterialImages,
    [ValidateSet('Native', 'Hero')][string]$LayoutMode = 'Native',
    [ValidateSet('Auto', 'Light', 'Dark')][string]$Appearance = 'Auto'
  )
  $library = [System.IO.Path]::GetFullPath($LibraryRoot)
  if (-not (Test-Path -LiteralPath $library -PathType Container)) {
    New-Item -ItemType Directory -Path $library -Force | Out-Null
  }
  Assert-DreamSkinNoReparseComponents -Path $library
  $resolvedId = $Id.Trim().ToLowerInvariant()
  $resolvedName = $Name.Trim()
  if ($resolvedId -notmatch '^[a-z0-9](?:[a-z0-9-]{0,62}[a-z0-9])?$') {
    throw 'Theme id must use lowercase letters, digits, and hyphens.'
  }
  if (-not $resolvedName -or $resolvedName.Length -gt 80 -or $resolvedName -match '[\u0000-\u001f]') {
    throw 'Theme name must be between 1 and 80 visible characters.'
  }
  if (-not $MaterialImages -or @($MaterialImages).Count -eq 0) {
    throw 'At least one source material image is required.'
  }
  $reference = [System.IO.Path]::GetFullPath($ReferenceImage)
  Assert-DreamSkinImageFile -Path $reference
  $materials = @()
  foreach ($material in @($MaterialImages)) {
    $fullMaterial = [System.IO.Path]::GetFullPath($material)
    Assert-DreamSkinImageFile -Path $fullMaterial
    $materials += $fullMaterial
  }

  $destination = Join-Path $library $resolvedId
  if (Test-Path -LiteralPath $destination) { throw "Theme project already exists: $destination" }
  $token = [guid]::NewGuid().ToString('N')
  $staging = Join-Path $library ('.dream-project-staging-' + $token)
  $paths = Get-DreamSkinThemeProjectPaths -ThemeDirectory $staging
  try {
    foreach ($directory in @($paths.Reference, $paths.Materials, $paths.Editable, $paths.Candidates,
      $paths.Backgrounds, $paths.Previews, $paths.Decorations)) {
      New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }
    $referenceTarget = Join-Path $paths.Reference ('target-effect' + [System.IO.Path]::GetExtension($reference).ToLowerInvariant())
    Copy-Item -LiteralPath $reference -Destination $referenceTarget
    $assetRecords = @((Get-DreamSkinProjectFileRecord -Root $paths.Root -Path $referenceTarget -Role 'reference'))
    $index = 0
    foreach ($material in $materials) {
      $index++
      $targetName = 'material-{0:d2}{1}' -f $index, [System.IO.Path]::GetExtension($material).ToLowerInvariant()
      $target = Join-Path $paths.Materials $targetName
      Copy-Item -LiteralPath $material -Destination $target
      $assetRecords += Get-DreamSkinProjectFileRecord -Root $paths.Root -Path $target -Role 'material'
    }
    $metadata = [ordered]@{
      projectVersion = 1
      themeId = $resolvedId
      themeName = $resolvedName
      status = 'draft'
      layoutMode = $LayoutMode.ToLowerInvariant()
      appearance = $Appearance.ToLowerInvariant()
      createdAtUtc = [DateTime]::UtcNow.ToString('o')
      updatedAtUtc = [DateTime]::UtcNow.ToString('o')
      sourceAssets = $assetRecords
      candidates = @()
      approved = $null
    }
    Write-DreamSkinThemeProjectMetadata -ThemeDirectory $paths.Root -Metadata ([pscustomobject]$metadata)
    $notes = @(
      "# $resolvedName",
      '',
      "- 主题 ID：$resolvedId",
      '- 当前状态：草稿',
      "- 目标效果图：$($assetRecords[0].path)",
      "- 布局意向：$LayoutMode",
      "- 明暗模式：$Appearance",
      '',
      '## 工作规则',
      '',
      '1. sources 中的原始文件不得覆盖。',
      '2. 新生成图片通过主题工程工具加入 candidates/vXXX。',
      '3. 首页和任务页预览均确认后，才能晋级为正式背景。',
      '4. theme.json 由晋级步骤生成或更新，不要指向候选稿。',
      '',
      '## 自动记录'
    ) -join "`r`n"
    Write-DreamSkinUtf8FileAtomically -Path $paths.Notes -Content ($notes + "`r`n")
    Move-Item -LiteralPath $paths.Root -Destination $destination
  } catch {
    if (Test-Path -LiteralPath $staging) {
      Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    }
    throw
  }
  return Get-DreamSkinThemeProjectPaths -ThemeDirectory $destination
}

function Add-DreamSkinThemeProjectCandidate {
  param(
    [Parameter(Mandatory = $true)][string]$ThemeDirectory,
    [Parameter(Mandatory = $true)][string]$ImagePath,
    [string]$Notes
  )
  $paths = Get-DreamSkinThemeProjectPaths -ThemeDirectory $ThemeDirectory
  $metadata = Read-DreamSkinThemeProjectMetadata -ThemeDirectory $paths.Root
  if ($null -eq $metadata) { throw 'Theme project metadata is missing.' }
  $source = [System.IO.Path]::GetFullPath($ImagePath)
  Assert-DreamSkinImageFile -Path $source
  $next = 1
  foreach ($candidate in @($metadata.candidates)) {
    if ("$($candidate.version)" -match '^v([0-9]{3})$') {
      $number = [int]$Matches[1]
      if ($number -ge $next) { $next = $number + 1 }
    }
  }
  if ($next -gt 999) { throw 'Theme project already contains 999 candidates.' }
  $version = 'v{0:d3}' -f $next
  $target = Join-Path $paths.Candidates ($version + [System.IO.Path]::GetExtension($source).ToLowerInvariant())
  Copy-Item -LiteralPath $source -Destination $target
  try {
    $record = Get-DreamSkinProjectFileRecord -Root $paths.Root -Path $target -Role 'candidate'
    $candidateRecord = [ordered]@{
      version = $version
      path = $record.path
      sha256 = $record.sha256
      bytes = $record.bytes
      createdAtUtc = [DateTime]::UtcNow.ToString('o')
      notes = if ($Notes) { $Notes.Trim() } else { '' }
    }
    $metadata.candidates = @($metadata.candidates) + [pscustomobject]$candidateRecord
    $metadata.status = 'review'
    $metadata.updatedAtUtc = [DateTime]::UtcNow.ToString('o')
    Write-DreamSkinThemeProjectMetadata -ThemeDirectory $paths.Root -Metadata $metadata
  } catch {
    Remove-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
    throw
  }
  try {
    Update-DreamSkinThemeProjectNotes -ThemeDirectory $paths.Root -Status '候选审核中' `
      -Entry ("已加入候选 {0}：{1}" -f $version, $record.path)
  } catch { Write-Warning "Could not update PROJECT.md: $($_.Exception.Message)" }
  return [pscustomobject]$candidateRecord
}

function Test-DreamSkinThemeProject {
  param([Parameter(Mandatory = $true)][string]$ThemeDirectory)
  $paths = Get-DreamSkinThemeProjectPaths -ThemeDirectory $ThemeDirectory
  $issues = @()
  try { $metadata = Read-DreamSkinThemeProjectMetadata -ThemeDirectory $paths.Root } catch {
    return [pscustomobject]@{ Managed = $true; Valid = $false; ReadyForDeployment = $false; Issues = @($_.Exception.Message); Metadata = $null }
  }
  if ($null -eq $metadata) {
    try { $null = Read-DreamSkinTheme -ThemeDirectory $paths.Root } catch { $issues += $_.Exception.Message }
    return [pscustomobject]@{
      Managed = $false
      Valid = $issues.Count -eq 0
      ReadyForDeployment = $issues.Count -eq 0
      Issues = $issues
      Metadata = $null
    }
  }
  if ([System.IO.Path]::GetFileName($paths.Root) -cne "$($metadata.themeId)") {
    $issues += 'Theme project folder name must match metadata.themeId.'
  }
  foreach ($asset in @($metadata.sourceAssets)) {
    $assetPath = [System.IO.Path]::GetFullPath((Join-Path $paths.Root "$($asset.path)"))
    if (-not (Test-DreamSkinThemePathWithin -Path $assetPath -Root $paths.Root) -or
      -not (Test-Path -LiteralPath $assetPath -PathType Leaf)) {
      $issues += "Source asset is missing or outside the project: $($asset.path)"
      continue
    }
    $hash = (Get-FileHash -LiteralPath $assetPath -Algorithm SHA256).Hash
    if ($hash -cne "$($asset.sha256)") { $issues += "Source asset was modified: $($asset.path)" }
  }
  foreach ($candidate in @($metadata.candidates)) {
    $candidatePath = [System.IO.Path]::GetFullPath((Join-Path $paths.Root "$($candidate.path)"))
    if (-not (Test-DreamSkinThemePathWithin -Path $candidatePath -Root $paths.Candidates) -or
      -not (Test-Path -LiteralPath $candidatePath -PathType Leaf)) {
      $issues += "Candidate is missing or outside candidates: $($candidate.path)"
      continue
    }
    if ((Get-FileHash -LiteralPath $candidatePath -Algorithm SHA256).Hash -cne "$($candidate.sha256)") {
      $issues += "Candidate was modified instead of being added as a new version: $($candidate.path)"
    }
  }
  $ready = $false
  if ($metadata.status -eq 'legacy') {
    try { $null = Read-DreamSkinTheme -ThemeDirectory $paths.Root } catch { $issues += $_.Exception.Message }
  } elseif ($metadata.status -eq 'approved') {
    try {
      $loaded = Read-DreamSkinTheme -ThemeDirectory $paths.Root
      if ("$($loaded.Theme.id)" -cne "$($metadata.themeId)") { $issues += 'theme.json id does not match project metadata.' }
      $imageRelative = Get-DreamSkinProjectRelativePath -Root $paths.Root -Path $loaded.ImagePath
      if (-not $imageRelative.StartsWith('backgrounds\', [System.StringComparison]::OrdinalIgnoreCase)) {
        $issues += 'Approved theme image must be inside backgrounds.'
      }
      $approved = $metadata.approved
      foreach ($propertyName in @('version', 'candidatePath', 'backgroundPath', 'homePreviewPath', 'taskPreviewPath',
        'candidateSha256', 'backgroundSha256', 'homePreviewSha256', 'taskPreviewSha256', 'themeSha256')) {
        if ($null -eq $approved -or -not $approved.PSObject.Properties[$propertyName] -or -not "$($approved.$propertyName)") {
          $issues += "Approved metadata is missing: $propertyName"
        }
      }
      if ($null -ne $approved) {
        foreach ($pair in @(
          @($approved.candidatePath, $approved.candidateSha256),
          @($approved.backgroundPath, $approved.backgroundSha256),
          @($approved.homePreviewPath, $approved.homePreviewSha256),
          @($approved.taskPreviewPath, $approved.taskPreviewSha256)
        )) {
          if (-not $pair[0]) { continue }
          $file = [System.IO.Path]::GetFullPath((Join-Path $paths.Root "$($pair[0])"))
          if (-not (Test-DreamSkinThemePathWithin -Path $file -Root $paths.Root) -or
            -not (Test-Path -LiteralPath $file -PathType Leaf)) {
            $issues += "Approved file is missing or outside the project: $($pair[0])"
          } elseif ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -cne "$($pair[1])") {
            $issues += "Approved file changed after approval: $($pair[0])"
          }
        }
        if ("$($approved.backgroundPath)" -and $imageRelative -cne "$($approved.backgroundPath)") {
          $issues += 'theme.json does not point to the approved background.'
        }
        if ((Get-FileHash -LiteralPath $loaded.ThemePath -Algorithm SHA256).Hash -cne "$($approved.themeSha256)") {
          $issues += 'theme.json changed after approval.'
        }
      }
    } catch { $issues += $_.Exception.Message }
    $ready = $issues.Count -eq 0
  }
  return [pscustomobject]@{
    Managed = $true
    Valid = $issues.Count -eq 0
    ReadyForDeployment = $ready
    Issues = $issues
    Metadata = $metadata
  }
}

function Approve-DreamSkinThemeProjectCandidate {
  param(
    [Parameter(Mandatory = $true)][string]$ThemeDirectory,
    [Parameter(Mandatory = $true)][string]$Version,
    [Parameter(Mandatory = $true)][string]$HomePreview,
    [Parameter(Mandatory = $true)][string]$TaskPreview
  )
  $paths = Get-DreamSkinThemeProjectPaths -ThemeDirectory $ThemeDirectory
  $metadata = Read-DreamSkinThemeProjectMetadata -ThemeDirectory $paths.Root
  if ($null -eq $metadata) { throw 'Theme project metadata is missing.' }
  $preApprovalValidation = Test-DreamSkinThemeProject -ThemeDirectory $paths.Root
  if (-not $preApprovalValidation.Valid) { throw (@($preApprovalValidation.Issues) -join '; ') }
  if ($Version -notmatch '^v[0-9]{3}$') { throw 'Candidate version must use the v001 format.' }
  $candidate = @($metadata.candidates | Where-Object { "$($_.version)" -ceq $Version }) | Select-Object -Last 1
  if ($null -eq $candidate) { throw "Theme candidate does not exist: $Version" }
  $candidatePath = [System.IO.Path]::GetFullPath((Join-Path $paths.Root "$($candidate.path)"))
  Assert-DreamSkinImageFile -Path $candidatePath
  if ((Get-FileHash -LiteralPath $candidatePath -Algorithm SHA256).Hash -cne "$($candidate.sha256)") {
    throw 'Theme candidate changed after it was registered. Add it as a new version instead.'
  }
  $homePreviewSource = [System.IO.Path]::GetFullPath($HomePreview)
  $taskPreviewSource = [System.IO.Path]::GetFullPath($TaskPreview)
  Assert-DreamSkinImageFile -Path $homePreviewSource
  Assert-DreamSkinImageFile -Path $taskPreviewSource
  $extension = [System.IO.Path]::GetExtension($candidatePath).ToLowerInvariant()
  $backgroundTarget = Join-Path $paths.Backgrounds ('approved-' + $Version + $extension)
  if (Test-Path -LiteralPath $backgroundTarget) { throw "Approved background already exists: $backgroundTarget" }
  $homeTarget = Join-Path $paths.Previews ($Version + '-home' + [System.IO.Path]::GetExtension($homePreviewSource).ToLowerInvariant())
  $taskTarget = Join-Path $paths.Previews ($Version + '-task' + [System.IO.Path]::GetExtension($taskPreviewSource).ToLowerInvariant())
  foreach ($target in @($homeTarget, $taskTarget)) {
    if (Test-Path -LiteralPath $target) { throw "Theme preview already exists: $target" }
  }
  $themePath = Join-Path $paths.Root 'theme.json'
  $oldThemeContent = if (Test-Path -LiteralPath $themePath -PathType Leaf) {
    Read-DreamSkinUtf8File -Path $themePath
  } else { $null }
  $oldMetadataContent = Read-DreamSkinUtf8File -Path $paths.Metadata
  Copy-Item -LiteralPath $candidatePath -Destination $backgroundTarget
  Copy-Item -LiteralPath $homePreviewSource -Destination $homeTarget
  Copy-Item -LiteralPath $taskPreviewSource -Destination $taskTarget
  try {
    $layout = if ($metadata.layoutMode -eq 'hero') {
      [ordered]@{ mode = 'hero'; homeHero = 'full'; taskHero = 'compact'; homeAction = 'focus-composer' }
    } else { [ordered]@{ mode = 'native' } }
    if (Test-Path -LiteralPath $themePath -PathType Leaf) {
      $theme = (Read-DreamSkinUtf8File -Path $themePath) | ConvertFrom-Json -ErrorAction Stop
    } else {
      $theme = [pscustomobject][ordered]@{
        schemaVersion = 2
        id = "$($metadata.themeId)"
        name = "$($metadata.themeName)"
        image = ''
        appearance = "$($metadata.appearance)"
        art = [pscustomobject][ordered]@{ focusX = $null; focusY = $null; safeArea = 'auto'; taskMode = if ($metadata.layoutMode -eq 'hero') { 'banner' } else { 'ambient' } }
        layout = [pscustomobject]$layout
        palette = [pscustomobject]@{}
      }
    }
    $theme.image = Get-DreamSkinProjectRelativePath -Root $paths.Root -Path $backgroundTarget
    $theme | Add-Member -NotePropertyName schemaVersion -NotePropertyValue 2 -Force
    $theme | Add-Member -NotePropertyName layout -NotePropertyValue ([pscustomobject]$layout) -Force
    Write-DreamSkinTheme -ThemeDirectory $paths.Root -Theme $theme
    $metadata.status = 'approved'
    $metadata.updatedAtUtc = [DateTime]::UtcNow.ToString('o')
    $metadata.approved = [pscustomobject][ordered]@{
      version = $Version
      candidatePath = "$($candidate.path)"
      backgroundPath = Get-DreamSkinProjectRelativePath -Root $paths.Root -Path $backgroundTarget
      homePreviewPath = Get-DreamSkinProjectRelativePath -Root $paths.Root -Path $homeTarget
      taskPreviewPath = Get-DreamSkinProjectRelativePath -Root $paths.Root -Path $taskTarget
      candidateSha256 = (Get-FileHash -LiteralPath $candidatePath -Algorithm SHA256).Hash
      backgroundSha256 = (Get-FileHash -LiteralPath $backgroundTarget -Algorithm SHA256).Hash
      homePreviewSha256 = (Get-FileHash -LiteralPath $homeTarget -Algorithm SHA256).Hash
      taskPreviewSha256 = (Get-FileHash -LiteralPath $taskTarget -Algorithm SHA256).Hash
      themeSha256 = (Get-FileHash -LiteralPath (Join-Path $paths.Root 'theme.json') -Algorithm SHA256).Hash
      approvedAtUtc = [DateTime]::UtcNow.ToString('o')
    }
    Write-DreamSkinThemeProjectMetadata -ThemeDirectory $paths.Root -Metadata $metadata
    Update-DreamSkinThemeProjectNotes -ThemeDirectory $paths.Root -Status '已通过首页和任务页验收' `
      -Entry ("候选 {0} 已晋级，运行背景：{1}" -f $Version, $metadata.approved.backgroundPath)
    $result = Test-DreamSkinThemeProject -ThemeDirectory $paths.Root
    if (-not $result.ReadyForDeployment) { throw ($result.Issues -join '; ') }
  } catch {
    if ($null -ne $oldThemeContent) {
      Write-DreamSkinUtf8FileAtomically -Path $themePath -Content $oldThemeContent
    } else {
      Remove-Item -LiteralPath $themePath -Force -ErrorAction SilentlyContinue
    }
    Write-DreamSkinUtf8FileAtomically -Path $paths.Metadata -Content $oldMetadataContent
    foreach ($target in @($backgroundTarget, $homeTarget, $taskTarget)) {
      Remove-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
    }
    throw
  }
  return $result
}

function Test-DreamSkinThemeLibrary {
  param([Parameter(Mandatory = $true)][string]$LibraryRoot)
  $library = [System.IO.Path]::GetFullPath($LibraryRoot)
  if (-not (Test-Path -LiteralPath $library -PathType Container)) { throw "Theme library does not exist: $library" }
  $results = @()
  foreach ($directory in Get-ChildItem -LiteralPath $library -Directory -ErrorAction Stop) {
    $metadataPath = Join-Path $directory.FullName '.dreamskin-project.json'
    $themePath = Join-Path $directory.FullName 'theme.json'
    if (-not (Test-Path -LiteralPath $metadataPath -PathType Leaf) -and
      -not (Test-Path -LiteralPath $themePath -PathType Leaf)) { continue }
    $validation = Test-DreamSkinThemeProject -ThemeDirectory $directory.FullName
    $results += [pscustomobject]@{
      Id = $directory.Name
      Managed = $validation.Managed
      Status = if ($validation.Metadata) { "$($validation.Metadata.status)" } else { 'legacy' }
      Valid = $validation.Valid
      ReadyForDeployment = $validation.ReadyForDeployment
      Issues = @($validation.Issues)
    }
  }
  return @($results | Sort-Object Id)
}
