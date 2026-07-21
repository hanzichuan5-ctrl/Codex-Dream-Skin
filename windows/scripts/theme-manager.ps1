[CmdletBinding()]
param(
  [string]$BundleRoot,
  [switch]$SelfTest
)

$ErrorActionPreference = 'Stop'
$SkillRoot = Split-Path -Parent $PSScriptRoot
$StateRoot = $null
$Engine = $null
. (Join-Path $PSScriptRoot 'common-windows.ps1')
. (Join-Path $PSScriptRoot 'theme-windows.ps1')
. (Join-Path $PSScriptRoot 'theme-package-windows.ps1')
$StateRoot = Resolve-DreamSkinStateRoot -ScriptRoot $PSScriptRoot
$DataPaths = Get-DreamSkinDataPaths -StateRoot $StateRoot
$null = Remove-DreamSkinStaleTempDirectories -StateRoot $StateRoot
$null = Invoke-DreamSkinLogMaintenance -StateRoot $StateRoot
$Engine = Get-DreamSkinRuntimeEnginePaths -StateRoot $StateRoot

if (-not $BundleRoot) {
  $BundleRoot = Split-Path -Parent $SkillRoot
}
$BundleRoot = [System.IO.Path]::GetFullPath($BundleRoot)

Add-Type -AssemblyName System.IO.Compression.FileSystem

function Get-DreamSkinPackageThemeInfo {
  param([Parameter(Mandatory = $true)][string]$Path)
  $package = [System.IO.Path]::GetFullPath($Path)
  $archive = [System.IO.Compression.ZipFile]::OpenRead($package)
  try {
    $entry = $archive.Entries | Where-Object { $_.FullName -ceq 'theme.json' } | Select-Object -First 1
    if ($null -eq $entry -or $entry.Length -gt 1048576) { throw '主题包缺少有效的 theme.json。' }
    $reader = [System.IO.StreamReader]::new($entry.Open(), [System.Text.UTF8Encoding]::new($false, $true))
    try { $theme = $reader.ReadToEnd() | ConvertFrom-Json -ErrorAction Stop } finally { $reader.Dispose() }
    if ("$($theme.id)" -notmatch '^[a-z0-9](?:[a-z0-9-]{0,62}[a-z0-9])?$') {
      throw '主题包 ID 无效。'
    }
    return [pscustomobject]@{
      Id = "$($theme.id)"
      Name = if ($theme.name) { "$($theme.name)" } else { "$($theme.id)" }
      Path = $package
    }
  } finally {
    $archive.Dispose()
  }
}

function Get-DreamSkinBundledPackages {
  $roots = @(
    (Join-Path $BundleRoot 'themes'),
    (Join-Path $BundleRoot 'bundled-themes')
  ) | Select-Object -Unique
  $packages = @()
  foreach ($root in $roots) {
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
    foreach ($file in Get-ChildItem -LiteralPath $root -Filter '*.dreamskin.zip' -File -ErrorAction SilentlyContinue) {
      try { $packages += Get-DreamSkinPackageThemeInfo -Path $file.FullName } catch {}
    }
  }
  return @($packages | Sort-Object Name)
}

function Get-DreamSkinManagerStatus {
  $backup = Join-Path $DataPaths.Backups 'config.before-dream-skin.toml'
  $activeTheme = $null
  $activePath = (Get-DreamSkinThemePaths -StateRoot $StateRoot).Active
  if (Test-Path -LiteralPath (Join-Path $activePath 'theme.json') -PathType Leaf) {
    try { $activeTheme = (Read-DreamSkinTheme -ThemeDirectory $activePath -SkipImageMetadata).Theme } catch {}
  }
  $installed = (Test-Path -LiteralPath $Engine.Start -PathType Leaf) -and
    (Test-Path -LiteralPath $Engine.Manager -PathType Leaf)
  $enabled = $installed -and (Test-Path -LiteralPath $backup -PathType Leaf) -and
    -not (Test-DreamSkinPaused -StateRoot $StateRoot)
  return [pscustomobject]@{
    Installed = $installed
    Enabled = $enabled
    ActiveId = if ($activeTheme) { "$($activeTheme.id)" } else { '' }
    ActiveName = if ($activeTheme -and $activeTheme.name) { "$($activeTheme.name)" } else { '' }
  }
}

if ($SelfTest) {
  $status = Get-DreamSkinManagerStatus
  [pscustomobject]@{
    ok = $true
    skillRoot = $SkillRoot
    bundleRoot = $BundleRoot
    projectRoot = Find-DreamSkinProjectRoot -StartPath $PSScriptRoot
    dataRoot = $StateRoot
    logsRoot = $DataPaths.Logs
    tempRoot = $DataPaths.Temp
    installed = $status.Installed
    bundledThemeCount = @(Get-DreamSkinBundledPackages).Count
  } | ConvertTo-Json -Compress
  exit 0
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)

$script:ThemeItems = @()
$script:ActiveProcess = $null
$script:ActiveAction = ''
$script:ActiveLog = ''

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Dream Skin 主题管理器'
$form.StartPosition = 'CenterScreen'
$form.Size = New-Object System.Drawing.Size(820, 670)
$form.MinimumSize = New-Object System.Drawing.Size(760, 620)
$form.BackColor = [System.Drawing.Color]::FromArgb(246, 249, 255)
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)

$header = New-Object System.Windows.Forms.Panel
$header.Dock = 'Top'
$header.Height = 112
$header.BackColor = [System.Drawing.Color]::FromArgb(10, 47, 112)
$form.Controls.Add($header)

$title = New-Object System.Windows.Forms.Label
$title.AutoSize = $true
$title.Location = New-Object System.Drawing.Point(28, 20)
$title.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 20, [System.Drawing.FontStyle]::Bold)
$title.ForeColor = [System.Drawing.Color]::White
$title.Text = 'Dream Skin 主题管理器'
$header.Controls.Add($title)

$subtitle = New-Object System.Windows.Forms.Label
$subtitle.AutoSize = $true
$subtitle.Location = New-Object System.Drawing.Point(31, 66)
$subtitle.ForeColor = [System.Drawing.Color]::FromArgb(210, 226, 255)
$subtitle.Text = '选择皮肤即可安装和应用，也可以随时恢复 ChatGPT 原始外观。'
$header.Controls.Add($subtitle)

$statusPanel = New-Object System.Windows.Forms.Panel
$statusPanel.Location = New-Object System.Drawing.Point(24, 130)
$statusPanel.Size = New-Object System.Drawing.Size(754, 62)
$statusPanel.Anchor = 'Top,Left,Right'
$statusPanel.BackColor = [System.Drawing.Color]::White
$statusPanel.BorderStyle = 'FixedSingle'
$form.Controls.Add($statusPanel)

$statusDot = New-Object System.Windows.Forms.Label
$statusDot.Location = New-Object System.Drawing.Point(16, 17)
$statusDot.Size = New-Object System.Drawing.Size(24, 24)
$statusDot.Font = New-Object System.Drawing.Font('Segoe UI Symbol', 13)
$statusDot.TextAlign = 'MiddleCenter'
$statusPanel.Controls.Add($statusDot)

$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.Location = New-Object System.Drawing.Point(48, 11)
$statusLabel.Size = New-Object System.Drawing.Size(680, 40)
$statusLabel.Anchor = 'Top,Left,Right'
$statusLabel.TextAlign = 'MiddleLeft'
$statusPanel.Controls.Add($statusLabel)

$listLabel = New-Object System.Windows.Forms.Label
$listLabel.AutoSize = $true
$listLabel.Location = New-Object System.Drawing.Point(25, 211)
$listLabel.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10, [System.Drawing.FontStyle]::Bold)
$listLabel.Text = '可用皮肤'
$form.Controls.Add($listLabel)

$themeList = New-Object System.Windows.Forms.ListView
$themeList.Location = New-Object System.Drawing.Point(24, 238)
$themeList.Size = New-Object System.Drawing.Size(754, 225)
$themeList.Anchor = 'Top,Bottom,Left,Right'
$themeList.View = 'Details'
$themeList.FullRowSelect = $true
$themeList.HideSelection = $false
$themeList.MultiSelect = $false
$themeList.GridLines = $false
$null = $themeList.Columns.Add('皮肤名称', 330)
$null = $themeList.Columns.Add('来源', 150)
$null = $themeList.Columns.Add('主题 ID', 230)
$form.Controls.Add($themeList)

$applyButton = New-Object System.Windows.Forms.Button
$applyButton.Location = New-Object System.Drawing.Point(24, 480)
$applyButton.Size = New-Object System.Drawing.Size(190, 42)
$applyButton.Anchor = 'Bottom,Left'
$applyButton.BackColor = [System.Drawing.Color]::FromArgb(20, 105, 230)
$applyButton.ForeColor = [System.Drawing.Color]::White
$applyButton.FlatStyle = 'Flat'
$applyButton.FlatAppearance.BorderSize = 0
$applyButton.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10, [System.Drawing.FontStyle]::Bold)
$applyButton.Text = '应用所选皮肤'
$form.Controls.Add($applyButton)

$restoreButton = New-Object System.Windows.Forms.Button
$restoreButton.Location = New-Object System.Drawing.Point(226, 480)
$restoreButton.Size = New-Object System.Drawing.Size(218, 42)
$restoreButton.Anchor = 'Bottom,Left'
$restoreButton.Text = '恢复 ChatGPT 原始外观'
$form.Controls.Add($restoreButton)

$installButton = New-Object System.Windows.Forms.Button
$installButton.Location = New-Object System.Drawing.Point(456, 480)
$installButton.Size = New-Object System.Drawing.Size(154, 42)
$installButton.Anchor = 'Bottom,Right'
$installButton.Text = '安装 / 修复'
$form.Controls.Add($installButton)

$importButton = New-Object System.Windows.Forms.Button
$importButton.Location = New-Object System.Drawing.Point(622, 480)
$importButton.Size = New-Object System.Drawing.Size(156, 42)
$importButton.Anchor = 'Bottom,Right'
$importButton.Text = '导入皮肤包…'
$form.Controls.Add($importButton)

$folderButton = New-Object System.Windows.Forms.Button
$folderButton.Location = New-Object System.Drawing.Point(24, 536)
$folderButton.Size = New-Object System.Drawing.Size(160, 32)
$folderButton.Anchor = 'Bottom,Left'
$folderButton.Text = '打开皮肤文件夹'
$form.Controls.Add($folderButton)

$refreshButton = New-Object System.Windows.Forms.Button
$refreshButton.Location = New-Object System.Drawing.Point(194, 536)
$refreshButton.Size = New-Object System.Drawing.Size(82, 32)
$refreshButton.Anchor = 'Bottom,Left'
$refreshButton.Text = '刷新'
$form.Controls.Add($refreshButton)

$layoutLabel = New-Object System.Windows.Forms.Label
$layoutLabel.Location = New-Object System.Drawing.Point(290, 541)
$layoutLabel.Size = New-Object System.Drawing.Size(62, 22)
$layoutLabel.Anchor = 'Bottom,Left'
$layoutLabel.Text = '布局：'
$form.Controls.Add($layoutLabel)

$layoutMode = New-Object System.Windows.Forms.ComboBox
$layoutMode.Location = New-Object System.Drawing.Point(350, 537)
$layoutMode.Size = New-Object System.Drawing.Size(158, 30)
$layoutMode.Anchor = 'Bottom,Left'
$layoutMode.DropDownStyle = 'DropDownList'
$null = $layoutMode.Items.Add('纯换肤（官方布局）')
$null = $layoutMode.Items.Add('高级布局（主题横幅）')
$layoutMode.SelectedIndex = 0
$form.Controls.Add($layoutMode)

$createButton = New-Object System.Windows.Forms.Button
$createButton.Location = New-Object System.Drawing.Point(520, 536)
$createButton.Size = New-Object System.Drawing.Size(258, 32)
$createButton.Anchor = 'Bottom,Right'
$createButton.Text = '新建主题工程…'
$form.Controls.Add($createButton)

$progress = New-Object System.Windows.Forms.ProgressBar
$progress.Location = New-Object System.Drawing.Point(24, 584)
$progress.Size = New-Object System.Drawing.Size(754, 18)
$progress.Anchor = 'Bottom,Left,Right'
$progress.Style = 'Marquee'
$progress.Visible = $false
$form.Controls.Add($progress)

function Show-DreamSkinMessage {
  param([string]$Text, [string]$Caption = 'Dream Skin', [string]$Kind = 'Information')
  $icon = [System.Windows.Forms.MessageBoxIcon]::$Kind
  [void][System.Windows.Forms.MessageBox]::Show($form, $Text, $Caption,
    [System.Windows.Forms.MessageBoxButtons]::OK, $icon)
}

function Get-DreamSkinSelectedLayoutMode {
  param([System.Windows.Forms.ComboBox]$ComboBox = $layoutMode)
  if ($ComboBox.SelectedIndex -eq 1) { return 'Hero' }
  return 'Native'
}

function Resolve-DreamSkinThemeProjectLibrary {
  $configured = Get-DreamSkinLocalThemeLibrary -StateRoot $StateRoot
  if ($configured) { return $configured }
  $bundledLibrary = Join-Path $BundleRoot 'local-themes'
  if (Test-Path -LiteralPath $bundledLibrary -PathType Container) {
    return Set-DreamSkinLocalThemeLibrary -LibraryRoot $bundledLibrary -StateRoot $StateRoot
  }
  $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
  $dialog.Description = '请选择唯一的 local-themes 主题工程总库。以后所有原始素材、候选稿和预览都保存在这里。'
  $dialog.ShowNewFolderButton = $true
  if ($dialog.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { return $null }
  return Set-DreamSkinLocalThemeLibrary -LibraryRoot $dialog.SelectedPath -StateRoot $StateRoot
}

function Show-DreamSkinProjectBuilder {
  $libraryRoot = Resolve-DreamSkinThemeProjectLibrary
  if (-not $libraryRoot) { return }

  $builder = New-Object System.Windows.Forms.Form
  $builder.Text = '新建 Dream Skin 主题工程'
  $builder.StartPosition = 'CenterParent'
  $builder.Size = New-Object System.Drawing.Size(700, 470)
  $builder.MinimumSize = $builder.Size
  $builder.MaximumSize = $builder.Size
  $builder.Font = $form.Font
  $builder.BackColor = [System.Drawing.Color]::White

  $imageLabel = New-Object System.Windows.Forms.Label
  $imageLabel.Location = New-Object System.Drawing.Point(24, 28)
  $imageLabel.Size = New-Object System.Drawing.Size(92, 24)
  $imageLabel.Text = '目标效果图：'
  $builder.Controls.Add($imageLabel)

  $imageBox = New-Object System.Windows.Forms.TextBox
  $imageBox.Location = New-Object System.Drawing.Point(116, 25)
  $imageBox.Size = New-Object System.Drawing.Size(440, 28)
  $imageBox.ReadOnly = $true
  $builder.Controls.Add($imageBox)

  $browseImage = New-Object System.Windows.Forms.Button
  $browseImage.Location = New-Object System.Drawing.Point(566, 23)
  $browseImage.Size = New-Object System.Drawing.Size(92, 32)
  $browseImage.Text = '选择…'
  $builder.Controls.Add($browseImage)

  $nameLabel = New-Object System.Windows.Forms.Label
  $materialsLabel = New-Object System.Windows.Forms.Label
  $materialsLabel.Location = New-Object System.Drawing.Point(24, 78)
  $materialsLabel.Size = New-Object System.Drawing.Size(92, 24)
  $materialsLabel.Text = '素材图片：'
  $builder.Controls.Add($materialsLabel)

  $materialsBox = New-Object System.Windows.Forms.TextBox
  $materialsBox.Location = New-Object System.Drawing.Point(116, 75)
  $materialsBox.Size = New-Object System.Drawing.Size(440, 28)
  $materialsBox.ReadOnly = $true
  $materialsBox.Tag = @()
  $builder.Controls.Add($materialsBox)

  $browseMaterials = New-Object System.Windows.Forms.Button
  $browseMaterials.Location = New-Object System.Drawing.Point(566, 73)
  $browseMaterials.Size = New-Object System.Drawing.Size(92, 32)
  $browseMaterials.Text = '选择…'
  $builder.Controls.Add($browseMaterials)

  $nameLabel.Location = New-Object System.Drawing.Point(24, 128)
  $nameLabel.Size = New-Object System.Drawing.Size(92, 24)
  $nameLabel.Text = '皮肤名称：'
  $builder.Controls.Add($nameLabel)

  $nameBox = New-Object System.Windows.Forms.TextBox
  $nameBox.Location = New-Object System.Drawing.Point(116, 125)
  $nameBox.Size = New-Object System.Drawing.Size(542, 28)
  $builder.Controls.Add($nameBox)

  $modeLabel = New-Object System.Windows.Forms.Label
  $modeLabel.Location = New-Object System.Drawing.Point(24, 178)
  $modeLabel.Size = New-Object System.Drawing.Size(92, 24)
  $modeLabel.Text = '布局模式：'
  $builder.Controls.Add($modeLabel)

  $modeBox = New-Object System.Windows.Forms.ComboBox
  $modeBox.Location = New-Object System.Drawing.Point(116, 175)
  $modeBox.Size = New-Object System.Drawing.Size(260, 30)
  $modeBox.DropDownStyle = 'DropDownList'
  $null = $modeBox.Items.Add('纯换肤（保持官方布局）')
  $null = $modeBox.Items.Add('高级布局（主题横幅）')
  $modeBox.SelectedIndex = $layoutMode.SelectedIndex
  $builder.Controls.Add($modeBox)

  $appearanceLabel = New-Object System.Windows.Forms.Label
  $appearanceLabel.Location = New-Object System.Drawing.Point(396, 178)
  $appearanceLabel.Size = New-Object System.Drawing.Size(70, 24)
  $appearanceLabel.Text = '明暗：'
  $builder.Controls.Add($appearanceLabel)

  $appearanceBox = New-Object System.Windows.Forms.ComboBox
  $appearanceBox.Location = New-Object System.Drawing.Point(462, 175)
  $appearanceBox.Size = New-Object System.Drawing.Size(156, 30)
  $appearanceBox.DropDownStyle = 'DropDownList'
  $null = $appearanceBox.Items.Add('自动')
  $null = $appearanceBox.Items.Add('浅色')
  $null = $appearanceBox.Items.Add('深色')
  $appearanceBox.SelectedIndex = 0
  $builder.Controls.Add($appearanceBox)

  $tip = New-Object System.Windows.Forms.Label
  $tip.Location = New-Object System.Drawing.Point(24, 228)
  $tip.Size = New-Object System.Drawing.Size(634, 92)
  $tip.ForeColor = [System.Drawing.Color]::FromArgb(80, 90, 110)
  $tip.Text = "工程总库：$libraryRoot`r`n效果图只作为设计目标，素材图会原样归档并记录哈希。这里仅创建草稿，不会直接安装或导出；候选稿通过首页和任务页预览后才能晋级。"
  $builder.Controls.Add($tip)

  $buildButton = New-Object System.Windows.Forms.Button
  $buildButton.Location = New-Object System.Drawing.Point(414, 350)
  $buildButton.Size = New-Object System.Drawing.Size(154, 38)
  $buildButton.BackColor = [System.Drawing.Color]::FromArgb(20, 105, 230)
  $buildButton.ForeColor = [System.Drawing.Color]::White
  $buildButton.FlatStyle = 'Flat'
  $buildButton.FlatAppearance.BorderSize = 0
  $buildButton.Text = '创建草稿工程'
  $builder.Controls.Add($buildButton)

  $cancelButton = New-Object System.Windows.Forms.Button
  $cancelButton.Location = New-Object System.Drawing.Point(580, 350)
  $cancelButton.Size = New-Object System.Drawing.Size(78, 38)
  $cancelButton.Text = '取消'
  $cancelButton.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
  $builder.Controls.Add($cancelButton)
  $builder.CancelButton = $cancelButton

  $browseImage.Add_Click({
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Title = '选择目标效果图'
    $dialog.InitialDirectory = $libraryRoot
    $dialog.Filter = '支持的图片 (*.png;*.jpg;*.jpeg;*.webp)|*.png;*.jpg;*.jpeg;*.webp'
    $dialog.Multiselect = $false
    if ($dialog.ShowDialog($builder) -eq [System.Windows.Forms.DialogResult]::OK) {
      $imageBox.Text = $dialog.FileName
      if (-not $nameBox.Text.Trim()) {
        $nameBox.Text = [System.IO.Path]::GetFileNameWithoutExtension($dialog.FileName)
      }
    }
  })

  $browseMaterials.Add_Click({
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Title = '选择人物、背景和装饰素材（可多选）'
    $dialog.InitialDirectory = $libraryRoot
    $dialog.Filter = '支持的图片 (*.png;*.jpg;*.jpeg;*.webp)|*.png;*.jpg;*.jpeg;*.webp'
    $dialog.Multiselect = $true
    if ($dialog.ShowDialog($builder) -eq [System.Windows.Forms.DialogResult]::OK) {
      $materialsBox.Tag = @($dialog.FileNames)
      $materialsBox.Text = '已选择 {0} 个素材文件' -f @($dialog.FileNames).Count
    }
  })

  $buildButton.Add_Click({
    try {
      if (-not $imageBox.Text) { throw '请先选择目标效果图。' }
      if (-not $materialsBox.Tag -or @($materialsBox.Tag).Count -eq 0) { throw '请至少选择一个素材文件。' }
      $themeName = $nameBox.Text.Trim()
      if (-not $themeName) { throw '请输入皮肤名称。' }
      $id = 'custom-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '-' +
        [guid]::NewGuid().ToString('N').Substring(0, 6)
      $selectedMode = Get-DreamSkinSelectedLayoutMode -ComboBox $modeBox
      $appearance = @('Auto', 'Light', 'Dark')[$appearanceBox.SelectedIndex]
      $created = New-DreamSkinThemeProject -LibraryRoot $libraryRoot -ReferenceImage $imageBox.Text `
        -MaterialImages @($materialsBox.Tag) -Name $themeName -Id $id `
        -LayoutMode $selectedMode -Appearance $appearance
      $builder.DialogResult = [System.Windows.Forms.DialogResult]::OK
      $builder.Tag = $created
      $builder.Close()
    } catch {
      [void][System.Windows.Forms.MessageBox]::Show($builder, $_.Exception.Message, '创建失败',
        [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
    }
  })

  $result = $builder.ShowDialog($form)
  if ($result -eq [System.Windows.Forms.DialogResult]::OK -and $builder.Tag) {
    Show-DreamSkinMessage -Text ("草稿主题工程已经创建：`r`n`r`n{0}`r`n`r`n下一步请把生成图片加入 candidates，并制作首页和任务页预览。" -f
      $builder.Tag.Root)
  }
  $builder.Dispose()
}

function Set-DreamSkinManagerBusy {
  param([bool]$Busy, [string]$Text)
  foreach ($button in @($applyButton, $restoreButton, $installButton, $importButton, $folderButton,
      $refreshButton, $createButton)) {
    $button.Enabled = -not $Busy
  }
  $layoutMode.Enabled = -not $Busy
  $themeList.Enabled = -not $Busy
  $progress.Visible = $Busy
  if ($Text) { $statusLabel.Text = $Text }
}

function Update-DreamSkinManagerView {
  try {
    $status = Get-DreamSkinManagerStatus
    $themeList.BeginUpdate()
    $themeList.Items.Clear()
    $script:ThemeItems = @()

    $bundled = @(Get-DreamSkinBundledPackages)
    $bundledIds = @{}
    foreach ($package in $bundled) {
      $bundledIds[$package.Id] = $true
      $script:ThemeItems += [pscustomobject]@{
        Id = $package.Id; Name = $package.Name; Source = '随安装包提供'
        Directory = ''; Package = $package.Path
      }
    }
    foreach ($theme in @(Get-DreamSkinSavedThemes -StateRoot $StateRoot -SkipImageMetadata)) {
      if ($bundledIds.ContainsKey($theme.Id)) { continue }
      $script:ThemeItems += [pscustomobject]@{
        Id = $theme.Id; Name = $theme.Name; Source = '已导入'
        Directory = $theme.Path; Package = ''
      }
    }

    foreach ($theme in $script:ThemeItems) {
      $displayName = if ($theme.Id -ceq $status.ActiveId) { "$($theme.Name)  ·  当前" } else { $theme.Name }
      $row = New-Object System.Windows.Forms.ListViewItem($displayName)
      $null = $row.SubItems.Add($theme.Source)
      $null = $row.SubItems.Add($theme.Id)
      $row.Tag = $theme
      $null = $themeList.Items.Add($row)
    }
    if ($themeList.Items.Count -gt 0 -and $themeList.SelectedItems.Count -eq 0) {
      $themeList.Items[0].Selected = $true
    }
    $themeList.EndUpdate()

    if ($status.Enabled) {
      $statusDot.Text = '●'
      $statusDot.ForeColor = [System.Drawing.Color]::FromArgb(30, 170, 95)
      $name = if ($status.ActiveName) { $status.ActiveName } else { $status.ActiveId }
      $statusLabel.Text = "皮肤已启用：$name"
    } elseif ($status.Installed) {
      $statusDot.Text = '●'
      $statusDot.ForeColor = [System.Drawing.Color]::FromArgb(118, 128, 145)
      $statusLabel.Text = '当前为 ChatGPT 原始外观；可以选择皮肤后重新应用。'
    } else {
      $statusDot.Text = '●'
      $statusDot.ForeColor = [System.Drawing.Color]::FromArgb(235, 157, 36)
      $statusLabel.Text = '尚未安装 Dream Skin。选择皮肤并点击“应用”即可自动安装。'
    }
  } catch {
    $statusDot.Text = '!'
    $statusDot.ForeColor = [System.Drawing.Color]::FromArgb(205, 55, 65)
    $statusLabel.Text = "状态读取失败：$($_.Exception.Message)"
  }
}

function Start-DreamSkinManagerAction {
  param(
    [Parameter(Mandatory = $true)][ValidateSet('Install', 'Apply', 'Restore')][string]$Action,
    [string]$ThemeDirectory,
    [string]$ThemePackage,
    [ValidateSet('Native', 'Hero')][string]$SelectedLayoutMode = 'Native'
  )
  $actionScript = Join-Path $PSScriptRoot 'theme-manager-action.ps1'
  $logDirectory = $DataPaths.Logs
  Invoke-DreamSkinLogMaintenance -StateRoot $StateRoot
  if (-not (Test-Path -LiteralPath $logDirectory -PathType Container)) {
    New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
  }
  $script:ActiveLog = Join-Path $logDirectory ("{0}-{1}.log" -f $Action.ToLowerInvariant(),
    (Get-Date).ToString('yyyyMMdd-HHmmss-fff'))
  $arguments = @('-NoProfile', '-ExecutionPolicy', 'RemoteSigned', '-File', $actionScript,
    '-Action', $Action, '-Port', '9335', '-UserApprovedRestart', '-LogPath', $script:ActiveLog)
  if ($ThemeDirectory) { $arguments += @('-ThemeDirectory', $ThemeDirectory) }
  if ($ThemePackage) { $arguments += @('-ThemePackage', $ThemePackage) }
  if ($Action -eq 'Apply') { $arguments += @('-LayoutMode', $SelectedLayoutMode) }

  $info = New-Object System.Diagnostics.ProcessStartInfo
  $info.FileName = (Get-Command powershell.exe -ErrorAction Stop).Source
  $info.Arguments = ConvertTo-DreamSkinArgumentLine -Arguments $arguments
  $info.UseShellExecute = $false
  $info.CreateNoWindow = $true
  $info.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
  $script:ActiveProcess = [System.Diagnostics.Process]::Start($info)
  $script:ActiveAction = $Action
  $busyText = switch ($Action) {
    'Apply' { '正在安装并应用所选皮肤，请稍候…' }
    'Restore' { '正在恢复 ChatGPT 原始外观，请稍候…' }
    default { '正在安装或修复 Dream Skin，请稍候…' }
  }
  Set-DreamSkinManagerBusy -Busy $true -Text $busyText
  $timer.Start()
}

function Confirm-DreamSkinManagerRestart {
  param([string]$Message)
  $result = [System.Windows.Forms.MessageBox]::Show($form, $Message, '请确认',
    [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning,
    [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
  return $result -eq [System.Windows.Forms.DialogResult]::Yes
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 500
$timer.Add_Tick({
  if ($null -eq $script:ActiveProcess -or -not $script:ActiveProcess.HasExited) { return }
  $timer.Stop()
  $exitCode = $script:ActiveProcess.ExitCode
  $completedAction = $script:ActiveAction
  $script:ActiveProcess.Dispose()
  $script:ActiveProcess = $null
  Set-DreamSkinManagerBusy -Busy $false
  Update-DreamSkinManagerView
  if ($exitCode -eq 0) {
    $message = switch ($completedAction) {
      'Apply' { '皮肤已经应用，ChatGPT 会自动重新打开。' }
      'Restore' { '已经恢复 ChatGPT 原始外观。以后仍可在这里重新应用皮肤。' }
      default { 'Dream Skin 已安装或修复完成。' }
    }
    Show-DreamSkinMessage -Text $message
  } else {
    $details = ''
    if (Test-Path -LiteralPath $script:ActiveLog -PathType Leaf) {
      $details = ((Get-Content -LiteralPath $script:ActiveLog -Tail 18 -ErrorAction SilentlyContinue) -join "`r`n").Trim()
    }
    if ($details.Length -gt 1400) { $details = $details.Substring($details.Length - 1400) }
    Show-DreamSkinMessage -Caption '操作没有完成' -Kind 'Error' -Text (
      "请确认已安装官方 ChatGPT 和 Node.js 22 或更高版本，然后重试。`r`n`r`n$details")
  }
})

$refreshButton.Add_Click({ Update-DreamSkinManagerView })
$createButton.Add_Click({
  try { Show-DreamSkinProjectBuilder } catch {
    Show-DreamSkinMessage -Caption '无法创建主题工程' -Kind 'Error' -Text $_.Exception.Message
  }
})
$folderButton.Add_Click({
  try {
    $paths = Get-DreamSkinThemePaths -StateRoot $StateRoot
    Ensure-DreamSkinManagedDirectory -Path $paths.Saved -Root $paths.Root
    Start-Process -FilePath explorer.exe -ArgumentList (ConvertTo-DreamSkinProcessArgument -Value $paths.Saved) | Out-Null
  } catch { Show-DreamSkinMessage -Caption '无法打开文件夹' -Kind 'Error' -Text $_.Exception.Message }
})

$importButton.Add_Click({
  $dialog = New-Object System.Windows.Forms.OpenFileDialog
  $dialog.Title = '选择 Dream Skin 皮肤包'
  $dialog.Filter = 'Dream Skin 皮肤包 (*.dreamskin.zip)|*.dreamskin.zip|ZIP 文件 (*.zip)|*.zip'
  $dialog.Multiselect = $false
  if ($dialog.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { return }
  try {
    $null = Initialize-DreamSkinThemeStore -SkillRoot $SkillRoot -StateRoot $StateRoot
    $imported = Import-DreamSkinThemePackage -PackagePath $dialog.FileName -StateRoot $StateRoot -Force
    Update-DreamSkinManagerView
    Show-DreamSkinMessage -Text "已导入皮肤：$($imported.Theme.name)"
  } catch {
    Show-DreamSkinMessage -Caption '导入失败' -Kind 'Error' -Text $_.Exception.Message
  }
})

$installButton.Add_Click({
  if (-not (Confirm-DreamSkinManagerRestart -Message (
    '安装或修复时需要关闭正在运行的 ChatGPT。未发送的输入可能丢失，是否继续？'))) { return }
  try { Start-DreamSkinManagerAction -Action Install } catch {
    Show-DreamSkinMessage -Caption '无法开始安装' -Kind 'Error' -Text $_.Exception.Message
  }
})

$applyButton.Add_Click({
  if ($themeList.SelectedItems.Count -eq 0) {
    Show-DreamSkinMessage -Text '请先在列表中选择一个皮肤。' -Kind 'Warning'
    return
  }
  $theme = $themeList.SelectedItems[0].Tag
  if (-not (Confirm-DreamSkinManagerRestart -Message (
    ('即将应用“{0}”。ChatGPT 会关闭并重新打开，未发送的输入可能丢失，是否继续？' -f $theme.Name)))) { return }
  try {
    Start-DreamSkinManagerAction -Action Apply -ThemeDirectory $theme.Directory -ThemePackage $theme.Package `
      -SelectedLayoutMode (Get-DreamSkinSelectedLayoutMode)
  } catch { Show-DreamSkinMessage -Caption '无法开始应用' -Kind 'Error' -Text $_.Exception.Message }
})
$themeList.Add_DoubleClick({ $applyButton.PerformClick() })

$restoreButton.Add_Click({
  if (-not (Confirm-DreamSkinManagerRestart -Message (
    '将恢复 ChatGPT 原始外观并关闭 Dream Skin 调试会话。ChatGPT 可能会重启，是否继续？'))) { return }
  try { Start-DreamSkinManagerAction -Action Restore } catch {
    Show-DreamSkinMessage -Caption '无法开始恢复' -Kind 'Error' -Text $_.Exception.Message
  }
})

try {
  Update-DreamSkinManagerView
  [void][System.Windows.Forms.Application]::Run($form)
} catch {
  [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Dream Skin 主题管理器',
    [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
}
