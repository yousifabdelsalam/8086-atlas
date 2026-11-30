<#
  Builds the browser version of 8086 Atlas (for PCs that cannot run 8086Atlas.exe,
  such as 32-bit Windows 7) and packs it with its offline launcher.

  Output: dist\8086-Atlas-<version>-web\  and the same as a .zip
    app\               the built web app (served locally, never from the net)
    Start-8086Atlas.cmd   double-click to start
    serve.ps1          the local server (PowerShell 2.0, no admin rights)
    README.txt, examples\, licenses\

  Usage:  powershell -ExecutionPolicy Bypass -File tools\package_web.ps1
#>
param(
  [string]$Version = '',
  [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'
if ($Version -eq '') {
  $pubspec = Join-Path (Split-Path -Parent $PSScriptRoot) 'apps\lens_desktop\pubspec.yaml'
  $Version = ((Select-String -Path $pubspec -Pattern '^version:\s*(\d+\.\d+)').Matches[0].Groups[1].Value)
}
$repo = Split-Path -Parent $PSScriptRoot
$app = Join-Path $repo 'apps\lens_desktop'
$name = "8086-Atlas-$Version-web"
$out = Join-Path $repo "dist\$name"

if (-not $SkipBuild) {
  Write-Host '==> Building the browser version'
  Push-Location $app
  try {
    # CanvasKit is bundled (no CDN) and there is no service worker, so the
    # page works with no network at all.
    & flutter build web --release --no-web-resources-cdn --pwa-strategy=none --no-wasm-dry-run
    if ($LASTEXITCODE -ne 0) { throw 'flutter build web failed' }
  } finally { Pop-Location }
}

Write-Host "==> Preparing $out"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory -Path $out | Out-Null
Copy-Item -Recurse (Join-Path $app 'build\web') (Join-Path $out 'app')
Copy-Item (Join-Path $repo 'tools\web\Start-8086Atlas.cmd') $out
Copy-Item (Join-Path $repo 'tools\web\serve.ps1') $out
Copy-Item (Join-Path $repo 'tools\web\README-web.txt') (Join-Path $out 'README.txt')
Copy-Item (Join-Path $repo 'LICENSE') (Join-Path $out 'LICENSE.txt')
Copy-Item -Recurse (Join-Path $repo 'examples') (Join-Path $out 'examples')
$fonts = Join-Path $repo 'packages\lens_ui\assets\fonts'
New-Item -ItemType Directory -Path (Join-Path $out 'licenses') | Out-Null
Get-ChildItem $fonts -Filter '*.txt' | ForEach-Object { Copy-Item $_.FullName (Join-Path $out 'licenses') }

$zip = "$out.zip"
Write-Host "==> Zipping $zip"
if (Test-Path $zip) { Remove-Item -Force $zip }
Compress-Archive -Path $out -DestinationPath $zip
$mb = [math]::Round((Get-Item $zip).Length / 1MB, 1)
Write-Host "==> Done: $out  and  $zip ($mb MB)"
