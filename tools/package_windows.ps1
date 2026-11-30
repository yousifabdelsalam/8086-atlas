<#
.SYNOPSIS
  Builds the portable, fully offline Windows package of 8086 Atlas.

.DESCRIPTION
  Produces dist\8086-Atlas-<version>-portable\ (run 8086Atlas.exe directly, no
  install) and a .zip of it. The Visual C++ runtime DLLs are placed next to
  the exe (app-local deployment), so the package runs on a clean Windows 10/11
  x64 PC with no internet and nothing installed — including PCs locked by
  reset-on-restart software.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\package_windows.ps1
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
$release = Join-Path $app 'build\windows\x64\runner\Release'
$dist = Join-Path $repo 'dist'
$name = "8086-Atlas-$Version-portable"
$out = Join-Path $dist $name
$zip = Join-Path $dist "$name.zip"

function Step($text) { Write-Host "==> $text" -ForegroundColor Cyan }

if (-not $SkipBuild) {
  Step 'Building the Windows release'
  Push-Location $app
  try {
    flutter build windows --release
    if ($LASTEXITCODE -ne 0) { throw "flutter build failed ($LASTEXITCODE)" }
  } finally { Pop-Location }
}
if (-not (Test-Path (Join-Path $release '8086Atlas.exe'))) { throw "8086Atlas.exe not found in $release" }

Step "Preparing $out"
function Remove-Retry($path) {
  # Antivirus or the indexer may hold freshly written files for a moment.
  for ($i = 1; $i -le 5 -and (Test-Path $path); $i++) {
    try {
      Get-ChildItem $path -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.IsReadOnly = $false }
      Remove-Item -Recurse -Force $path -ErrorAction Stop
    } catch {
      if ($i -eq 5) { throw "Could not remove $path (is 8086 Atlas running from it?): $_" }
      Start-Sleep -Seconds 2
    }
  }
}
Remove-Retry $out
New-Item -ItemType Directory -Force $out | Out-Null

# The build folder may contain a 'data' folder from local test runs (portable
# settings/logs): never ship it.
Get-ChildItem $release | Where-Object { $_.Name -ne 'data' -and ($_.Extension -ne '.exe' -or $_.Name -eq '8086Atlas.exe') } |
  ForEach-Object { Copy-Item $_.FullName -Destination $out -Recurse }
# Flutter's own asset folder is also called 'data'; copy it explicitly.
Copy-Item (Join-Path $release 'data') -Destination $out -Recurse
Get-ChildItem (Join-Path $out 'data') -Directory |
  Where-Object { $_.Name -eq 'logs' } | Remove-Item -Recurse -Force
Get-ChildItem (Join-Path $out 'data') -File |
  Where-Object { $_.Name -in @('settings.json', 'settings.json.tmp') } | Remove-Item -Force

Step 'Adding the Visual C++ runtime (app-local)'
$crt = @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')
$redist = Get-ChildItem 'C:\Program Files\Microsoft Visual Studio', 'C:\Program Files (x86)\Microsoft Visual Studio' -Directory -ErrorAction SilentlyContinue |
  ForEach-Object { Get-ChildItem $_.FullName -Recurse -Directory -Filter 'Microsoft.VC14*.CRT' -ErrorAction SilentlyContinue } |
  Where-Object { $_.FullName -match '\\x64\\' -and $_.FullName -notmatch 'onecore|debug' } |
  Sort-Object FullName -Descending | Select-Object -First 1
foreach ($dll in $crt) {
  $source = if ($redist) { Join-Path $redist.FullName $dll } else { Join-Path $env:WINDIR "System32\$dll" }
  if (-not (Test-Path $source)) { throw "Missing VC++ runtime file $dll ($source)" }
  Copy-Item $source -Destination $out
}
Write-Host "    from $(if ($redist) { $redist.FullName } else { 'System32' })"

Step 'Adding examples, licences and README'
Copy-Item (Join-Path $repo 'examples') -Destination (Join-Path $out 'examples') -Recurse
$licences = New-Item -ItemType Directory -Force (Join-Path $out 'licenses')
Copy-Item (Join-Path $repo 'packages\lens_ui\assets\fonts\OFL-*.txt') -Destination $licences
Copy-Item (Join-Path $repo 'tools\README-portable.txt') -Destination (Join-Path $out 'README.txt')
Copy-Item (Join-Path $repo 'LICENSE') -Destination (Join-Path $out 'LICENSE.txt')

Step "Zipping $zip"
Remove-Retry $zip
Compress-Archive -Path $out -DestinationPath $zip -CompressionLevel Optimal

$size = '{0:N1} MB' -f ((Get-Item $zip).Length / 1MB)
Step "Done: $out  and  $zip ($size)"
