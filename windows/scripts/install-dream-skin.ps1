[CmdletBinding()]
param(
  [int]$Port = 9335,
  [switch]$NoShortcuts
)

$ErrorActionPreference = 'Stop'
$PortExplicit = $PSBoundParameters.ContainsKey('Port')
$SkillRoot = Split-Path -Parent $PSScriptRoot
$LocalThemeLibrary = Join-Path (Split-Path -Parent $SkillRoot) 'local-themes'
. (Join-Path $PSScriptRoot 'common-windows.ps1')
. (Join-Path $PSScriptRoot 'theme-windows.ps1')

$operationLock = Enter-DreamSkinOperationLock
try {
  Assert-DreamSkinPort -Port $Port
  $null = Get-DreamSkinNodeRuntime
  $registeredInstalls = @(Get-DreamSkinRegisteredCodexInstalls)
  if ($registeredInstalls.Count -eq 0) {
    throw 'The official OpenAI.Codex Store package is not installed or its identity cannot be validated.'
  }
  foreach ($registeredCodex in $registeredInstalls) {
    if ((Get-DreamSkinCodexProcesses -Codex $registeredCodex).Count -gt 0) {
      throw 'Close Codex before installing Dream Skin so config.toml cannot change during the transaction.'
    }
  }

  $ProjectRoot = Find-DreamSkinProjectRoot -StartPath $PSScriptRoot
  $StateRoot = Resolve-DreamSkinStateRoot -ProjectRoot $ProjectRoot -ScriptRoot $PSScriptRoot
  $null = Write-DreamSkinSettings -ProjectRoot $ProjectRoot -StateRoot $StateRoot
  $dataPaths = Get-DreamSkinDataPaths -StateRoot $StateRoot
  $themePaths = Get-DreamSkinThemePaths -StateRoot $StateRoot
  $hadActiveTheme = Test-Path -LiteralPath (Join-Path $themePaths.Active 'theme.json') -PathType Leaf
  Ensure-DreamSkinManagedDirectory -Path $themePaths.Root -Root $themePaths.Root
  $StatePath = Join-Path $StateRoot 'state.json'
  $existingState = Read-DreamSkinState -Path $StatePath
  $savedPathCandidate = Get-DreamSkinCodexStatePathCandidate -State $existingState
  $savedCodex = Resolve-DreamSkinCodexInstallFromState -State $existingState -RegisteredInstalls $registeredInstalls
  if ($null -ne $savedPathCandidate -and $null -eq $savedCodex -and
    (Get-DreamSkinCodexProcesses -Codex $savedPathCandidate).Count -gt 0) {
    throw 'The saved Codex path is still running but no longer matches a registered Store package. Close it manually before installing.'
  }
  if (Test-DreamSkinTrayActive) {
    throw 'Exit the Codex Dream Skin tray before reinstalling so every shortcut can move to the new runtime safely.'
  }
  $engine = Install-DreamSkinRuntimeEngine -SkillRoot $SkillRoot -StateRoot $StateRoot
  $null = Initialize-DreamSkinThemeStore -SkillRoot $engine.Root -StateRoot $StateRoot
  if (Test-Path -LiteralPath $LocalThemeLibrary -PathType Container) {
    $null = Set-DreamSkinLocalThemeLibrary -LibraryRoot $LocalThemeLibrary -StateRoot $StateRoot
    $syncedLocalThemes = @(Sync-DreamSkinLocalThemeLibrary -LibraryRoot $LocalThemeLibrary -StateRoot $StateRoot)
    if (-not $hadActiveTheme -and $syncedLocalThemes.Count -eq 1) {
      $null = Use-DreamSkinSavedTheme -ThemeDirectory $syncedLocalThemes[0].Directory -StateRoot $StateRoot
    }
  }
  $ConfigPath = Join-Path $HOME '.codex\config.toml'
  Ensure-DreamSkinManagedDirectory -Path $dataPaths.Backups -Root $StateRoot
  $BackupPath = Join-Path $dataPaths.Backups 'config.before-dream-skin.toml'
  Install-DreamSkinBaseTheme -ConfigPath $ConfigPath -BackupPath $BackupPath

  if (-not $NoShortcuts) {
    $shell = New-Object -ComObject WScript.Shell
    $desktop = [Environment]::GetFolderPath('Desktop')
    $startMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
    $powershell = (Get-Command powershell.exe -ErrorAction Stop).Source
    $shortcutIcon = "$($registeredInstalls[0].Executable),0"
    $startScript = $engine.Start
    $restoreScript = $engine.Restore
    $trayScript = $engine.Tray
    $managerScript = $engine.Manager
    $legacyEngine = Get-DreamSkinRuntimeEnginePaths -StateRoot $script:DreamSkinLegacyStateRoot
    $portArgument = if ($PortExplicit) { " -Port $Port" } else { '' }

    function Test-DreamSkinOwnedShortcut {
      param([Parameter(Mandatory = $true)][string]$Path)
      if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
      $candidate = $shell.CreateShortcut($Path)
      if (-not (Test-DreamSkinPathEqual -Left $candidate.TargetPath -Right $powershell)) { return $false }
      foreach ($managedScript in @(
        $startScript, $restoreScript, $trayScript, $managerScript,
        $legacyEngine.Start, $legacyEngine.Restore, $legacyEngine.Tray, $legacyEngine.Manager
      )) {
        if (Test-DreamSkinCommandLineToken -CommandLine $candidate.Arguments -Token $managedScript) {
          return $true
        }
      }
      return $false
    }

    function Remove-DreamSkinOwnedShortcut {
      param([Parameter(Mandatory = $true)][string]$Path)
      if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
      if (-not (Test-DreamSkinOwnedShortcut -Path $Path)) {
        throw "Refusing to replace a shortcut not owned by Dream Skin: $Path"
      }
      Remove-Item -LiteralPath $Path -Force
    }

    foreach ($folder in @($desktop, $startMenu)) {
      $shortcutPath = Join-Path $folder 'ChatGPT.lnk'
      if ((Test-Path -LiteralPath $shortcutPath -PathType Leaf) -and
        -not (Test-DreamSkinOwnedShortcut -Path $shortcutPath)) {
        throw "A non-Dream-Skin ChatGPT shortcut already exists: $shortcutPath"
      }
      $shortcut = $shell.CreateShortcut($shortcutPath)
      $shortcut.TargetPath = $powershell
      $shortcut.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File `"$startScript`"$portArgument -PromptRestart"
      $shortcut.WorkingDirectory = $engine.Root
      $shortcut.IconLocation = $shortcutIcon
      $shortcut.Description = 'Launch the official ChatGPT app with Dream Skin'
      $shortcut.Save()
    }

    $restore = $shell.CreateShortcut((Join-Path $startMenu 'ChatGPT Dream Skin - Restore.lnk'))
    $restore.TargetPath = $powershell
    $restore.Arguments = "-NoProfile -ExecutionPolicy RemoteSigned -File `"$restoreScript`"$portArgument -RestoreBaseTheme -PromptRestart"
    $restore.WorkingDirectory = $engine.Root
    $restore.IconLocation = $shortcutIcon
    $restore.Description = 'Restore the official ChatGPT appearance and close the CDP session'
    $restore.Save()

    $tray = $shell.CreateShortcut((Join-Path $startMenu 'ChatGPT Dream Skin - Tray.lnk'))
    $tray.TargetPath = $powershell
    $tray.Arguments = "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File `"$trayScript`"$portArgument"
    $tray.WorkingDirectory = $engine.Root
    $tray.IconLocation = $shortcutIcon
    $tray.Description = 'Open ChatGPT Dream Skin status and theme controls in the system tray'
    $tray.Save()

    foreach ($folder in @($desktop, $startMenu)) {
      $managerPath = Join-Path $folder 'Dream Skin Theme Manager.lnk'
      if ((Test-Path -LiteralPath $managerPath -PathType Leaf) -and
        -not (Test-DreamSkinOwnedShortcut -Path $managerPath)) {
        throw "A non-Dream-Skin theme manager shortcut already exists: $managerPath"
      }
      $manager = $shell.CreateShortcut($managerPath)
      $manager.TargetPath = $powershell
      $manager.Arguments = "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File `"$managerScript`""
      $manager.WorkingDirectory = $engine.Root
      $manager.IconLocation = $shortcutIcon
      $manager.Description = 'Install, switch, and restore Dream Skin themes without a terminal'
      $manager.Save()
    }

    foreach ($legacyShortcut in @(
      (Join-Path $desktop 'Codex Dream Skin.lnk'),
      (Join-Path $desktop 'Codex Dream Skin - Restore.lnk'),
      (Join-Path $desktop 'Codex Dream Skin - Tray.lnk'),
      (Join-Path $desktop 'Codex Dream Skin - Manager.lnk'),
      (Join-Path $startMenu 'Codex Dream Skin.lnk'),
      (Join-Path $startMenu 'Codex Dream Skin - Restore.lnk'),
      (Join-Path $startMenu 'Codex Dream Skin - Tray.lnk'),
      (Join-Path $startMenu 'Codex Dream Skin - Manager.lnk')
    )) {
      Remove-DreamSkinOwnedShortcut -Path $legacyShortcut
    }
    Start-Process -FilePath $powershell -ArgumentList `
      "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File `"$trayScript`"$portArgument" `
      -WindowStyle Hidden | Out-Null
  }

  if ($NoShortcuts) {
    Write-Host "Codex Dream Skin base theme installed at $($engine.Root). Run $($engine.Start) to launch it."
  } else {
    Write-Host 'Codex Dream Skin installed. Use the ChatGPT shortcut; it asks before restarting an open ChatGPT window.'
  }
} finally {
  Exit-DreamSkinOperationLock -Mutex $operationLock
}
