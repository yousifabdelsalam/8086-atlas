<#
  Builds the "any PC" kit from the two packages already in dist\:
    dist\8086-Atlas-<v>-portable  ->  kit\windows64   (64-bit Windows 10 / 11)
    dist\8086-Atlas-<v>-web       ->  kit\web         (every other PC)
  plus a Start-8086Atlas.cmd that picks the right one, and, when given, a
  portable Firefox ESR 115 folder for web\browser\firefox.

  Usage:  powershell -ExecutionPolicy Bypass -File tools\package_kit.ps1 [-Firefox <folder with firefox.exe>]
#>
param(
  [string]$Version = '',
  [string]$Firefox = ''
)

$ErrorActionPreference = 'Stop'
if ($Version -eq '') {
  $pubspec = Join-Path (Split-Path -Parent $PSScriptRoot) 'apps\lens_desktop\pubspec.yaml'
  $Version = ((Select-String -Path $pubspec -Pattern '^version:\s*(\d+\.\d+)').Matches[0].Groups[1].Value)
}
$repo = Split-Path -Parent $PSScriptRoot
$out = Join-Path $repo "dist\8086-Atlas-$Version-kit"
$win = Join-Path $repo "dist\8086-Atlas-$Version-portable"
$web = Join-Path $repo "dist\8086-Atlas-$Version-web"
foreach ($p in $win, $web) { if (-not (Test-Path $p)) { throw "Build it first: $p" } }
foreach ($file in '8086Atlas.exe', 'data\app.so', 'data\icudtl.dat', 'data\flutter_assets\AssetManifest.bin') {
  if (-not (Test-Path (Join-Path $win $file) -PathType Leaf)) { throw "Windows package is missing $file in $win" }
}
if (-not (Test-Path (Join-Path $web 'app\index.html') -PathType Leaf)) { throw "Web app is missing in $web" }
if ($Firefox -ne '' -and -not (Test-Path (Join-Path $Firefox 'firefox.exe') -PathType Leaf)) {
  throw "No firefox.exe in $Firefox"
}

Write-Host "==> Preparing $out"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory -Path $out | Out-Null
# Flutter puts its runtime assets in the same data folder as settings and logs.
& robocopy $win (Join-Path $out 'windows64') /E /XD (Join-Path $win 'data\logs') /XF (Join-Path $win 'data\settings.json') (Join-Path $win 'data\settings.json.tmp') /R:2 /W:1 /NFL /NDL /NJH /NJS | Out-Null
if ($LASTEXITCODE -ge 8) { throw "Copying the Windows package failed ($LASTEXITCODE)" }
& robocopy $web (Join-Path $out 'web') /E /XD (Join-Path $web 'data') /R:2 /W:1 /NFL /NDL /NJH /NJS | Out-Null
if ($LASTEXITCODE -ge 8) { throw "Copying the web package failed ($LASTEXITCODE)" }
Copy-Item (Join-Path $repo 'tools\kit\Start-8086Atlas.cmd') $out
Copy-Item (Join-Path $repo 'tools\kit\README-kit.txt') (Join-Path $out 'README.txt')
Copy-Item (Join-Path $repo 'LICENSE') (Join-Path $out 'LICENSE.txt')
if ($Firefox -ne '') {
  Write-Host '==> Adding the portable Firefox'
  & robocopy $Firefox (Join-Path $out 'web\browser\firefox') /E /R:2 /W:1 /NFL /NDL /NJH /NJS | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "Copying Firefox failed ($LASTEXITCODE)" }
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
