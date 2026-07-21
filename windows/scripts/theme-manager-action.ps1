[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('Install', 'Apply', 'Restore')]
  [string]$Action,
  [string]$ThemeDirectory,
  [string]$ThemePackage,
  [ValidateSet('Native', 'Hero')][string]$LayoutMode = 'Native',
  [int]$Port = 9335,
  [switch]$UserApprovedRestart,
  [string]$LogPath
)

$ErrorActionPreference = 'Stop'
$SkillRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'common-windows.ps1')
. (Join-Path $PSScriptRoot 'theme-windows.ps1')
. (Join-Path $PSScriptRoot 'theme-package-windows.ps1')

function Stop-DreamSkinManagerTray {
  $stateRoot = Resolve-DreamSkinStateRoot -ScriptRoot $PSScriptRoot
  $engine = Get-DreamSkinRuntimeEnginePaths -StateRoot $stateRoot
  $trayScripts = @(
    [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'tray-dream-skin.ps1')),
    [System.IO.Path]::GetFullPath($engine.Tray)
  ) | Select-Object -Unique

  try {
    $processes = Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe' OR Name = 'pwsh.exe'" `
      -ErrorAction Stop
    foreach ($process in $processes) {
      if ($process.ProcessId -eq $PID -or -not $process.CommandLine) { continue }
      foreach ($trayScript in $trayScripts) {
        if (Test-DreamSkinCommandLineToken -CommandLine $process.CommandLine -Token $trayScript) {
          Stop-Process -Id $process.ProcessId -Force -ErrorAction Stop
          break
        }
      }
    }
  } catch {
    Write-Warning "无法自动关闭 Dream Skin 托盘：$($_.Exception.Message)"
  }

  $deadline = [DateTime]::UtcNow.AddSeconds(5)
  while ((Test-DreamSkinTrayActive) -and [DateTime]::UtcNow -lt $deadline) {
    Start-Sleep -Milliseconds 100
  }
  if (Test-DreamSkinTrayActive) {
    throw '请先在系统托盘中退出 Dream Skin，再重新操作。'
  }
}

function Stop-DreamSkinManagerCodex {
  $running = @()
  foreach ($codex in @(Get-DreamSkinRegisteredCodexInstalls)) {
    if ((Get-DreamSkinCodexProcesses -Codex $codex).Count -gt 0) {
      $running += $codex
    }
  }
  if ($running.Count -eq 0) { return }
  if (-not $UserApprovedRestart) {
    throw 'ChatGPT 正在运行，需要先在管理器中确认重启。'
  }
  foreach ($codex in $running) {
    Stop-DreamSkinCodex -Codex $codex -AllowForce
  }
}

function Invoke-DreamSkinManagerInstall {
  Stop-DreamSkinManagerCodex
  Stop-DreamSkinManagerTray
  & (Join-Path $PSScriptRoot 'install-dream-skin.ps1') -Port $Port
  if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
    throw "Dream Skin 安装程序退出，代码：$LASTEXITCODE"
  }
}

$transcriptStarted = $false
try {
  if ($LogPath) {
    $logDirectory = Split-Path -Parent ([System.IO.Path]::GetFullPath($LogPath))
    if (-not (Test-Path -LiteralPath $logDirectory -PathType Container)) {
      New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
    }
    Start-Transcript -LiteralPath $LogPath -Force | Out-Null
    $transcriptStarted = $true
  }

  Assert-DreamSkinPort -Port $Port
  $stateRoot = Resolve-DreamSkinStateRoot -ScriptRoot $PSScriptRoot
  $dataPaths = Get-DreamSkinDataPaths -StateRoot $stateRoot
  switch ($Action) {
    'Install' {
      Invoke-DreamSkinManagerInstall
      Write-Host 'RESULT:INSTALL_OK'
    }
    'Apply' {
      if (-not $ThemeDirectory -and -not $ThemePackage) {
        throw '没有指定要应用的主题。'
      }
      Invoke-DreamSkinManagerInstall
      $engine = Get-DreamSkinRuntimeEnginePaths -StateRoot $stateRoot
      $null = Initialize-DreamSkinThemeStore -SkillRoot $engine.Root -StateRoot $stateRoot

      if ($ThemePackage) {
        $imported = Import-DreamSkinThemePackage -PackagePath $ThemePackage -StateRoot $stateRoot -Force
        $ThemeDirectory = $imported.Directory
      }
      $active = Use-DreamSkinSavedTheme -ThemeDirectory $ThemeDirectory -StateRoot $stateRoot
      $null = Set-DreamSkinThemeLayoutMode -ThemeDirectory $active.Directory -LayoutMode $LayoutMode
      $null = Set-DreamSkinPaused -Paused $false -StateRoot $stateRoot
      & $engine.Start -Port $Port -RestartExisting
      if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
        throw "Dream Skin 启动程序退出，代码：$LASTEXITCODE"
      }
      Write-Host 'RESULT:APPLY_OK'
    }
    'Restore' {
      $backup = Join-Path $dataPaths.Backups 'config.before-dream-skin.toml'
      if (-not (Test-Path -LiteralPath $backup -PathType Leaf)) {
        Write-Host 'RESULT:ALREADY_RESTORED'
        break
      }
      $engine = Get-DreamSkinRuntimeEnginePaths -StateRoot $stateRoot
      $restoreScript = if (Test-Path -LiteralPath $engine.Restore -PathType Leaf) {
        $engine.Restore
      } else {
        Join-Path $PSScriptRoot 'restore-dream-skin.ps1'
      }
      & $restoreScript -Port $Port -RestoreBaseTheme -ForceRestart
      if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
        throw "Dream Skin 恢复程序退出，代码：$LASTEXITCODE"
      }
      Write-Host 'RESULT:RESTORE_OK'
    }
  }
} catch {
  Write-Error $_.Exception.Message
  exit 1
} finally {
  if ($transcriptStarted) {
    try { Stop-Transcript | Out-Null } catch {}
  }
}
