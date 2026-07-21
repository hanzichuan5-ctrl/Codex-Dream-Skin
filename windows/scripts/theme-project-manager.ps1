[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('ValidateLibrary', 'NewProject', 'AddCandidate', 'ApproveCandidate')]
  [string]$Action,
  [string]$LibraryRoot,
  [string]$ThemeDirectory,
  [string]$Id,
  [string]$Name,
  [string]$ReferenceImage,
  [string[]]$MaterialImages,
  [string]$CandidateImage,
  [string]$CandidateVersion,
  [string]$HomePreview,
  [string]$TaskPreview,
  [string]$Notes,
  [ValidateSet('Native', 'Hero')][string]$LayoutMode = 'Native',
  [ValidateSet('Auto', 'Light', 'Dark')][string]$Appearance = 'Auto'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common-windows.ps1')
. (Join-Path $PSScriptRoot 'theme-windows.ps1')
. (Join-Path $PSScriptRoot 'theme-project-windows.ps1')

try {
  switch ($Action) {
    'ValidateLibrary' {
      if (-not $LibraryRoot) { throw 'LibraryRoot is required.' }
      $results = @(Test-DreamSkinThemeLibrary -LibraryRoot $LibraryRoot)
      $results | Select-Object Id, Status, Managed, Valid, ReadyForDeployment,
        @{ Name = 'Issues'; Expression = { @($_.Issues) -join '; ' } } | Format-Table -AutoSize
      if (@($results | Where-Object { -not $_.Valid }).Count -gt 0) { exit 1 }
    }
    'NewProject' {
      foreach ($required in @('LibraryRoot', 'Id', 'Name', 'ReferenceImage')) {
        if (-not (Get-Variable -Name $required -ValueOnly)) { throw "$required is required." }
      }
      if (-not $MaterialImages -or @($MaterialImages).Count -eq 0) { throw 'MaterialImages is required.' }
      $created = New-DreamSkinThemeProject -LibraryRoot $LibraryRoot -Id $Id -Name $Name `
        -ReferenceImage $ReferenceImage -MaterialImages $MaterialImages `
        -LayoutMode $LayoutMode -Appearance $Appearance
      Write-Host "Theme project created: $($created.Root)"
    }
    'AddCandidate' {
      if (-not $ThemeDirectory -or -not $CandidateImage) {
        throw 'ThemeDirectory and CandidateImage are required.'
      }
      $candidate = Add-DreamSkinThemeProjectCandidate -ThemeDirectory $ThemeDirectory `
        -ImagePath $CandidateImage -Notes $Notes
      Write-Host "Theme candidate added: $($candidate.version) ($($candidate.path))"
    }
    'ApproveCandidate' {
      foreach ($required in @('ThemeDirectory', 'CandidateVersion', 'HomePreview', 'TaskPreview')) {
        if (-not (Get-Variable -Name $required -ValueOnly)) { throw "$required is required." }
      }
      $approved = Approve-DreamSkinThemeProjectCandidate -ThemeDirectory $ThemeDirectory `
        -Version $CandidateVersion -HomePreview $HomePreview -TaskPreview $TaskPreview
      Write-Host "Theme candidate approved: $CandidateVersion"
      if (-not $approved.ReadyForDeployment) { exit 1 }
    }
  }
} catch {
  Write-Error $_.Exception.Message
  exit 1
}
