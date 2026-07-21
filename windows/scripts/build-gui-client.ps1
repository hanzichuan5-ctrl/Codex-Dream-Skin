[CmdletBinding()]
param(
  [string]$ThemePackage,
  [Parameter(Mandatory = $true)][string]$OutputPath
)

$ErrorActionPreference = 'Stop'
$WindowsRoot = Split-Path -Parent $PSScriptRoot
$RepositoryRoot = Split-Path -Parent $WindowsRoot
$runtimeTemp = Join-Path $RepositoryRoot 'runtime-data\temp'
$output = [System.IO.Path]::GetFullPath($OutputPath)
if ([System.IO.Path]::GetExtension($output) -cne '.zip') {
  throw 'GUI 客户端输出文件必须使用 .zip 扩展名。'
}
if ($ThemePackage) {
  $ThemePackage = [System.IO.Path]::GetFullPath($ThemePackage)
  if (-not (Test-Path -LiteralPath $ThemePackage -PathType Leaf)) {
    throw "主题包不存在：$ThemePackage"
  }
}

$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $compiler -PathType Leaf)) {
  $compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
}
if (-not (Test-Path -LiteralPath $compiler -PathType Leaf)) {
  throw '找不到 Windows 自带的 C# 编译器 csc.exe。'
}

$token = [guid]::NewGuid().ToString('N')
$staging = Join-Path $runtimeTemp "codex-dream-skin-gui-$token"
$stagingWindows = Join-Path $staging 'windows'
try {
  New-Item -ItemType Directory -Path $stagingWindows -Force | Out-Null
  Copy-Item -LiteralPath (Join-Path $WindowsRoot 'assets') -Destination $stagingWindows -Recurse -Force
  Copy-Item -LiteralPath (Join-Path $WindowsRoot 'scripts') -Destination $stagingWindows -Recurse -Force

  $exe = Join-Path $staging 'Dream Skin 主题管理器.exe'
  & $compiler /nologo /target:winexe /optimize+ `
    /reference:System.Windows.Forms.dll /reference:System.Drawing.dll `
    "/out:$exe" (Join-Path $WindowsRoot 'launcher\DreamSkinManager.cs')
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $exe -PathType Leaf)) {
    throw 'Dream Skin GUI 启动器编译失败。'
  }

  if ($ThemePackage) {
    $themes = Join-Path $staging 'themes'
    New-Item -ItemType Directory -Path $themes -Force | Out-Null
    Copy-Item -LiteralPath $ThemePackage -Destination (Join-Path $themes 'theme.dreamskin.zip') -Force
  }

  $instructions = @'
Dream Skin 图形化安装包

1. 请先安装 Microsoft Store 官方 ChatGPT（OpenAI.Codex）和 Node.js 22 或更高版本。
2. 双击“Dream Skin 主题管理器.exe”。
3. 选择皮肤，点击“应用所选皮肤”。
4. 想换回原版时，点击“恢复 ChatGPT 原始外观”。
5. 创建新主题时使用“新建主题工程”，原始素材、候选稿和预览统一保存在 local-themes；草稿不会直接安装或导出。

无需管理员权限，不要单独移动 EXE；请保留解压后的完整文件夹。
'@
  [System.IO.File]::WriteAllText((Join-Path $staging '使用说明.txt'), $instructions,
    [System.Text.UTF8Encoding]::new($true))

  $outputDirectory = Split-Path -Parent $output
  if (-not (Test-Path -LiteralPath $outputDirectory -PathType Container)) {
    New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
  }
  if (Test-Path -LiteralPath $output) { Remove-Item -LiteralPath $output -Force }
  $archiveCreated = $false
  for ($attempt = 1; $attempt -le 5; $attempt++) {
    try {
      Compress-Archive -Path (Join-Path $staging '*') -DestinationPath $output -CompressionLevel Optimal -ErrorAction Stop
      $archiveCreated = $true
      break
    } catch {
      if (Test-Path -LiteralPath $output) {
        Remove-Item -LiteralPath $output -Force -ErrorAction SilentlyContinue
      }
      if ($attempt -eq 5) { throw }
      Start-Sleep -Milliseconds 750
    }
  }
  if (-not $archiveCreated) { throw 'Dream Skin GUI 客户端压缩失败。' }
  Write-Host "Dream Skin GUI 客户端已生成：$output"
} finally {
  $fullTemp = [System.IO.Path]::GetFullPath($runtimeTemp).TrimEnd('\') + '\'
  $fullStaging = [System.IO.Path]::GetFullPath($staging)
  if ((Test-Path -LiteralPath $fullStaging) -and $fullStaging.StartsWith($fullTemp,
    [System.StringComparison]::OrdinalIgnoreCase)) {
    Remove-Item -LiteralPath $fullStaging -Recurse -Force -ErrorAction SilentlyContinue
  }
}
