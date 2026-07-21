[CmdletBinding()]
param([int]$Port = 9335)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName Microsoft.VisualBasic
. (Join-Path $PSScriptRoot 'common-windows.ps1')
. (Join-Path $PSScriptRoot 'theme-windows.ps1')
. (Join-Path $PSScriptRoot 'theme-package-windows.ps1')

Assert-DreamSkinPort -Port $Port
$SkillRoot = Split-Path -Parent $PSScriptRoot
$StateRoot = Resolve-DreamSkinStateRoot -ScriptRoot $PSScriptRoot
$null = Remove-DreamSkinStaleTempDirectories -StateRoot $StateRoot
$null = Invoke-DreamSkinLogMaintenance -StateRoot $StateRoot
$paths = Initialize-DreamSkinThemeStore -SkillRoot $SkillRoot -StateRoot $StateRoot
$null = Sync-DreamSkinLocalThemeLibrary -StateRoot $StateRoot
$powershell = (Get-Command powershell.exe -ErrorAction Stop).Source
$startScript = Join-Path $PSScriptRoot 'start-dream-skin.ps1'
$restoreScript = Join-Path $PSScriptRoot 'restore-dream-skin.ps1'

$sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$mutex = [System.Threading.Mutex]::new($false, "Local\CodexDreamSkin.$sid.Tray")
$acquired = $false
try {
  try { $acquired = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $acquired = $true }
  if (-not $acquired) { exit 0 }

  $notify = [System.Windows.Forms.NotifyIcon]::new()
  $notify.Icon = [System.Drawing.SystemIcons]::Application
  $notify.Text = 'Codex Dream Skin'
  $notify.Visible = $true
  $menu = [System.Windows.Forms.ContextMenuStrip]::new()
  $notify.ContextMenuStrip = $menu

  function Show-DreamSkinTrayError {
    param([string]$Message)
    [void][System.Windows.Forms.MessageBox]::Show(
      $Message,
      'Codex Dream Skin',
      [System.Windows.Forms.MessageBoxButtons]::OK,
      [System.Windows.Forms.MessageBoxIcon]::Error
    )
  }

  function Start-DreamSkinPowerShell {
    param([Parameter(Mandatory = $true)][string]$Script, [string[]]$Arguments = @())
    $scriptToken = ConvertTo-DreamSkinProcessArgument -Value $Script
    $argumentLine = '-NoProfile -ExecutionPolicy RemoteSigned -File ' + $scriptToken
    if ($Arguments.Count -gt 0) { $argumentLine += ' ' + ($Arguments -join ' ') }
    Start-Process -FilePath $powershell -ArgumentList $argumentLine | Out-Null
  }

  function Test-DreamSkinTraySessionActive {
    param([AllowNull()][object]$State)
    if ($null -eq $State -or -not $State.port -or -not $State.browserId -or
      -not $State.injectorPid -or -not $State.injectorStartedAt) {
      return $false
    }
    $codex = Get-DreamSkinCodexInstallFromState -State $State
    if ($null -eq $codex) { return $false }
    $identity = Get-DreamSkinVerifiedCdpIdentity -Port ([int]$State.port) -Codex $codex
    if ($null -eq $identity -or $identity.BrowserId -cne "$($State.browserId)") { return $false }
    return (Get-DreamSkinProcessStartedAt -ProcessId ([int]$State.injectorPid)) -ceq
      "$($State.injectorStartedAt)"
  }

  function Invoke-DreamSkinTrayApply {
    $codex = Get-DreamSkinCodexInstall
    $debugReady = $null -ne (Get-DreamSkinVerifiedCdpIdentity -Port $Port -Codex $codex)
    $codexOpen = (Get-DreamSkinCodexProcesses -Codex $codex).Count -gt 0
    $arguments = @('-Port', "$Port")
    if ($codexOpen -and -not $debugReady) {
      $confirm = [System.Windows.Forms.MessageBox]::Show(
        'ChatGPT 需要重新启动一次才能应用皮肤。请先保存未发送的内容，然后选择“是”。',
        'ChatGPT Dream Skin',
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Warning
      )
      if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) { return }
      $arguments += '-RestartExisting'
    }
    Set-DreamSkinPaused -Paused $false -StateRoot $StateRoot | Out-Null
    Start-DreamSkinPowerShell -Script $startScript -Arguments $arguments
    $notify.ShowBalloonTip(1800, 'ChatGPT Dream Skin', '正在应用皮肤…', [System.Windows.Forms.ToolTipIcon]::Info)
  }

  function Add-DreamSkinTrayItem {
    param(
      [Parameter(Mandatory = $true)][System.Windows.Forms.ToolStripItemCollection]$Items,
      [Parameter(Mandatory = $true)][string]$Text,
      [AllowNull()][scriptblock]$Action,
      [bool]$Enabled = $true
    )
    $item = [System.Windows.Forms.ToolStripMenuItem]::new($Text)
    $item.Enabled = $Enabled
    if ($null -ne $Action) {
      $item.add_Click({
        try { & $Action } catch { Show-DreamSkinTrayError -Message $_.Exception.Message }
      }.GetNewClosure())
    }
    [void]$Items.Add($item)
    return $item
  }

  function Rebuild-DreamSkinTrayMenu {
    $menu.Items.Clear()
    try { $null = Sync-DreamSkinLocalThemeLibrary -StateRoot $StateRoot } catch {}
    $paused = Test-DreamSkinPaused -StateRoot $StateRoot
    $state = $null
    try { $state = Read-DreamSkinState -Path $paths.State } catch {}
    $sessionActive = $false
    try { $sessionActive = Test-DreamSkinTraySessionActive -State $state } catch {}
    $active = $null
    try { $active = Read-DreamSkinTheme -ThemeDirectory $paths.Active -SkipImageMetadata } catch {}
    $status = if ($paused) { '状态：已暂停' } elseif ($sessionActive) { '状态：运行中' } else { '状态：未运行' }
    if ($null -ne $active -and $null -ne $active.Theme -and $active.Theme.name) {
      $status += " · $($active.Theme.name)"
    }
    $null = Add-DreamSkinTrayItem -Items $menu.Items -Text $status -Action $null -Enabled $false
    [void]$menu.Items.Add([System.Windows.Forms.ToolStripSeparator]::new())

    $null = Add-DreamSkinTrayItem -Items $menu.Items -Text '应用或重新应用' -Action {
      Invoke-DreamSkinTrayApply
    }
    $pauseText = if ($paused) { '继续显示皮肤' } else { '暂停皮肤' }
    $nextPaused = -not $paused
    $pauseAction = {
      Set-DreamSkinPaused -Paused $nextPaused -StateRoot $StateRoot | Out-Null
    }.GetNewClosure()
    $null = Add-DreamSkinTrayItem -Items $menu.Items -Text $pauseText -Action $pauseAction
    $null = Add-DreamSkinTrayItem -Items $menu.Items -Text '更换背景图' -Action {
      $dialog = [System.Windows.Forms.OpenFileDialog]::new()
      $dialog.Title = '选择 Codex Dream Skin 背景图'
      $dialog.Filter = 'Image files|*.png;*.jpg;*.jpeg;*.webp|All files|*.*'
      $dialog.Multiselect = $false
      try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
          $null = Set-DreamSkinActiveTheme -ImagePath $dialog.FileName -Theme $null -StateRoot $StateRoot
          Set-DreamSkinPaused -Paused $false -StateRoot $StateRoot | Out-Null
          $notify.ShowBalloonTip(1800, 'Codex Dream Skin', '背景图已更新。', [System.Windows.Forms.ToolTipIcon]::Info)
        }
      } finally {
        $dialog.Dispose()
      }
    }
    $null = Add-DreamSkinTrayItem -Items $menu.Items -Text '保存当前主题' -Action {
      $name = [Microsoft.VisualBasic.Interaction]::InputBox('输入主题名称：', '保存 Codex Dream Skin 主题', '')
      if ($name.Trim()) {
        $saved = Save-DreamSkinCurrentTheme -Name $name -StateRoot $StateRoot
        $notify.ShowBalloonTip(1800, 'Codex Dream Skin', "已保存：$($saved.Theme.name)", [System.Windows.Forms.ToolTipIcon]::Info)
      }
    }

    $savedMenu = [System.Windows.Forms.ToolStripMenuItem]::new('本地主题')
    $savedThemes = @(Get-DreamSkinSavedThemes -StateRoot $StateRoot -SkipImageMetadata)
    if ($savedThemes.Count -eq 0) {
      $empty = [System.Windows.Forms.ToolStripMenuItem]::new('暂无已保存主题')
      $empty.Enabled = $false
      [void]$savedMenu.DropDownItems.Add($empty)
    } else {
      foreach ($saved in $savedThemes) {
        $savedPath = $saved.Path
        $savedName = $saved.Name
        $savedAction = {
          $null = Use-DreamSkinSavedTheme -ThemeDirectory $savedPath -StateRoot $StateRoot
          Set-DreamSkinPaused -Paused $false -StateRoot $StateRoot | Out-Null
          $notify.ShowBalloonTip(1800, 'Codex Dream Skin', "已应用：$savedName", [System.Windows.Forms.ToolTipIcon]::Info)
        }.GetNewClosure()
        $null = Add-DreamSkinTrayItem -Items $savedMenu.DropDownItems -Text $savedName -Action $savedAction
      }
    }
    [void]$menu.Items.Add($savedMenu)

    $null = Add-DreamSkinTrayItem -Items $menu.Items -Text '刷新本地主题库' -Action {
      $synced = @(Sync-DreamSkinLocalThemeLibrary -StateRoot $StateRoot)
      $notify.ShowBalloonTip(1800, 'Codex Dream Skin', "已刷新 $($synced.Count) 套本地主题。", [System.Windows.Forms.ToolTipIcon]::Info)
    }

    $libraryRoot = Get-DreamSkinLocalThemeLibrary -StateRoot $StateRoot
    if ($libraryRoot) {
      $openLibrary = $libraryRoot
      $null = Add-DreamSkinTrayItem -Items $menu.Items -Text '打开本地主题库' -Action {
        Start-Process -FilePath explorer.exe -ArgumentList @($openLibrary) | Out-Null
      }.GetNewClosure()
    }

    $null = Add-DreamSkinTrayItem -Items $menu.Items -Text '导入主题包' -Action {
      $dialog = [System.Windows.Forms.OpenFileDialog]::new()
      $dialog.Title = '导入 Codex Dream Skin 主题包'
      $dialog.Filter = 'Dream Skin theme package|*.dreamskin.zip|ZIP archive|*.zip'
      $dialog.Multiselect = $false
      try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
          $confirm = [System.Windows.Forms.MessageBox]::Show(
            '导入会覆盖同名的本地主题。是否继续？',
            '导入 Codex Dream Skin 主题包',
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
          )
          if ($confirm -eq [System.Windows.Forms.DialogResult]::Yes) {
            $imported = Import-DreamSkinThemePackage -PackagePath $dialog.FileName -StateRoot $StateRoot -Force
            $notify.ShowBalloonTip(1800, 'Codex Dream Skin', "已导入：$($imported.Theme.name)", [System.Windows.Forms.ToolTipIcon]::Info)
          }
        }
      } finally {
        $dialog.Dispose()
      }
    }

    $exportMenu = [System.Windows.Forms.ToolStripMenuItem]::new('导出当前主题')
    if ($null -eq $active) {
      $exportMenu.Enabled = $false
    } else {
      $activeDirectory = $active.Directory
      $activeId = "$($active.Theme.id)"
      $activeName = if ($active.Theme.name) { "$($active.Theme.name)" } else { $activeId }
      $deploymentAction = {
        $dialog = [System.Windows.Forms.SaveFileDialog]::new()
        $dialog.Title = '导出 Dream Skin 部署包'
        $dialog.Filter = 'Dream Skin theme package|*.dreamskin.zip'
        $dialog.FileName = "$activeId.dreamskin.zip"
        try {
          if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $path = Export-DreamSkinThemePackage -ThemeDirectory $activeDirectory -Mode Deployment -Destination $dialog.FileName
            $notify.ShowBalloonTip(1800, 'Codex Dream Skin', "部署包已导出：$path", [System.Windows.Forms.ToolTipIcon]::Info)
          }
        } finally { $dialog.Dispose() }
      }.GetNewClosure()
      $null = Add-DreamSkinTrayItem -Items $exportMenu.DropDownItems -Text '部署包（仅运行素材）' -Action $deploymentAction

      $projectDirectory = if ($libraryRoot) { Join-Path $libraryRoot $activeId } else { $null }
      $projectAvailable = $projectDirectory -and (Test-Path -LiteralPath (Join-Path $projectDirectory 'theme.json') -PathType Leaf)
      $projectAction = {
        $dialog = [System.Windows.Forms.SaveFileDialog]::new()
        $dialog.Title = '导出 Dream Skin 完整工程包'
        $dialog.Filter = 'Dream Skin theme package|*.dreamskin.zip'
        $dialog.FileName = "$activeId-project.dreamskin.zip"
        try {
          if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $path = Export-DreamSkinThemePackage -ThemeDirectory $projectDirectory -Mode Project -Destination $dialog.FileName
            $notify.ShowBalloonTip(1800, 'Codex Dream Skin', "完整工程包已导出：$path", [System.Windows.Forms.ToolTipIcon]::Info)
          }
        } finally { $dialog.Dispose() }
      }.GetNewClosure()
      $null = Add-DreamSkinTrayItem -Items $exportMenu.DropDownItems -Text '完整工程包（含原始素材）' `
        -Action $projectAction -Enabled $projectAvailable
    }
    [void]$menu.Items.Add($exportMenu)

    $null = Add-DreamSkinTrayItem -Items $menu.Items -Text '打开图片文件夹' -Action {
      Start-Process -FilePath explorer.exe -ArgumentList @($paths.Images) | Out-Null
    }
    [void]$menu.Items.Add([System.Windows.Forms.ToolStripSeparator]::new())
    $null = Add-DreamSkinTrayItem -Items $menu.Items -Text '完全恢复 Codex' -Action {
      Start-DreamSkinPowerShell -Script $restoreScript -Arguments @(
        '-Port', "$Port", '-RestoreBaseTheme', '-PromptRestart'
      )
      $notify.Visible = $false
      [System.Windows.Forms.Application]::Exit()
    }
    $null = Add-DreamSkinTrayItem -Items $menu.Items -Text '退出托盘' -Action {
      $notify.Visible = $false
      [System.Windows.Forms.Application]::Exit()
    }
  }

  $menu.add_Opening({ Rebuild-DreamSkinTrayMenu })
  $notify.add_DoubleClick({
    try {
      Invoke-DreamSkinTrayApply
    } catch {
      Show-DreamSkinTrayError -Message $_.Exception.Message
    }
  })
  [System.Windows.Forms.Application]::Run()
} finally {
  if ($null -ne $notify) { $notify.Dispose() }
  if ($acquired) { try { $mutex.ReleaseMutex() } catch {} }
  $mutex.Dispose()
}
