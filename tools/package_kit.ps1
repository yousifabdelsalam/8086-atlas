<#
  Builds the "any PC" kit from the two packages already in dist\:
    dist\Lens86-<v>-portable  ->  kit\windows64   (64-bit Windows 10 / 11)
    dist\Lens86-<v>-web       ->  kit\web         (every other PC)
  plus a Start-Lens86.cmd that picks the right one, and, when given, a
  portable Firefox ESR 115 folder for web\browser\firefox.

  Usage:  powershell -ExecutionPolicy Bypass -File tools\package_kit.ps1 [-Firefox <folder with firefox.exe>]
#>
param(
  [string]$Version = '1.4',
  [string]$Firefox = ''
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$out = Join-Path $repo "dist\Lens86-$Version-kit"
$win = Join-Path $repo "dist\Lens86-$Version-portable"
$web = Join-Path $repo "dist\Lens86-$Version-web"
foreach ($p in $win, $web) { if (-not (Test-Path $p)) { throw "Build it first: $p" } }

Write-Host "==> Preparing $out"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory -Path $out | Out-Null
# The Windows program without anyone's settings or logs.
& robocopy $win (Join-Path $out 'windows64') /E /XD (Join-Path $win 'data') /NFL /NDL /NJH /NJS | Out-Null
& robocopy $web (Join-Path $out 'web') /E /XD (Join-Path $web 'data') /NFL /NDL /NJH /NJS | Out-Null
Copy-Item (Join-Path $repo 'tools\kit\Start-Lens86.cmd') $out
Copy-Item (Join-Path $repo 'tools\kit\README-kit.txt') (Join-Path $out 'README.txt')
if ($Firefox -ne '') {
  if (-not (Test-Path (Join-Path $Firefox 'firefox.exe'))) { throw "No firefox.exe in $Firefox" }
  Write-Host '==> Adding the portable Firefox'
  & robocopy $Firefox (Join-Path $out 'web\browser\firefox') /E /NFL /NDL /NJH /NJS | Out-Null
  # Offline use: no updates, no telemetry, no first-run pages.
  $dist = Join-Path $out 'web\browser\firefox\distribution'
  New-Item -ItemType Directory -Force -Path $dist | Out-Null
  Set-Content -Path (Join-Path $dist 'policies.json') -Encoding ASCII -Value '{"policies":{"DisableAppUpdate":true,"DisableTelemetry":true,"DisableFirefoxStudies":true,"DontCheckDefaultBrowser":true,"OverrideFirstRunPage":"","OverridePostUpdatePage":"","DisablePocket":true}}'
}

$zip = "$out.zip"
Write-Host "==> Zipping $zip"
if (Test-Path $zip) { Remove-Item -Force $zip }
Compress-Archive -Path $out -DestinationPath $zip
$mb = [math]::Round((Get-Item $zip).Length / 1MB, 1)
Write-Host "==> Done: $out  and  $zip ($mb MB)"
