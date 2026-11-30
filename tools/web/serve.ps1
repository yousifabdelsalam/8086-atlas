# 8086 Atlas browser version: a tiny local web server and launcher.
#
# Written for Windows PowerShell 2.0 (what Windows 7 SP1 ships with): no
# installation, no administrator rights, nothing outside this folder.
# It serves the "app" folder on http://127.0.0.1:<port>/ (this PC only: other
# computers cannot reach it), opens the browser, and stops when the
# supplied browser is closed (or when this window is closed).

param([int]$Port = 8686, [switch]$NoBrowser)

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Definition
$root = Join-Path $here 'app'
if (-not (Test-Path (Join-Path $root 'index.html'))) {
  Write-Host "The 'app' folder is missing next to this script. Unzip the whole 8086 Atlas folder again."
  Read-Host 'Press Enter to close'
  exit 1
}

$types = @{
  '.html' = 'text/html; charset=utf-8'; '.js' = 'application/javascript'; '.mjs' = 'application/javascript'
  '.json' = 'application/json'; '.wasm' = 'application/wasm'; '.ttf' = 'font/ttf'; '.otf' = 'font/otf'
  '.png' = 'image/png'; '.ico' = 'image/x-icon'; '.svg' = 'image/svg+xml'; '.css' = 'text/css'
  '.asm' = 'text/plain; charset=utf-8'; '.txt' = 'text/plain; charset=utf-8'
}

# Find a free port (8686, then the next ones).
$listener = $null
for ($p = $Port; $p -lt $Port + 20; $p++) {
  try {
    $candidate = New-Object System.Net.Sockets.TcpListener ([System.Net.IPAddress]::Loopback), $p
    $candidate.Start()
    $listener = $candidate
    $Port = $p
    break
  } catch { }
}
if ($listener -eq $null) {
  Write-Host 'No free port was found for 8086 Atlas.'
  Read-Host 'Press Enter to close'
  exit 1
}

$url = "http://127.0.0.1:$Port/"
$Host.UI.RawUI.WindowTitle = '8086 Atlas - keep this window open'
Write-Host ''
Write-Host "  8086 Atlas is running at $url"
Write-Host '  Keep this window open while you teach. Close it to stop 8086 Atlas.'
Write-Host ''

# Use the browser supplied in the "browser" folder if there is one (it keeps
# its settings in data\ next to this script, so they survive a reset at restart on a
# USB stick); otherwise the PC's default browser.
$data = Join-Path $here 'data'
$browser = $null
$browserExe = $null
$firefox = Join-Path $here 'browser\firefox\firefox.exe'
$chrome = Join-Path $here 'browser\chrome\chrome.exe'
try {
  if ($NoBrowser) {
    Write-Host "  (no browser started: open $url yourself)"
  } elseif (Test-Path $firefox) {
    $store = Join-Path $data 'firefox-profile'
    if (-not (Test-Path $store)) {
      New-Item -ItemType Directory -Path $store | Out-Null
      # First start: no welcome pages, no update or telemetry attempts.
      $prefs = @(
        'user_pref("browser.shell.checkDefaultBrowser", false);',
        'user_pref("browser.aboutwelcome.enabled", false);',
        'user_pref("browser.startup.homepage_override.mstone", "ignore");',
        'user_pref("startup.homepage_welcome_url", "");',
        'user_pref("startup.homepage_welcome_url.additional", "");',
        'user_pref("datareporting.policy.dataSubmissionEnabled", false);',
        'user_pref("datareporting.healthreport.uploadEnabled", false);',
        'user_pref("toolkit.telemetry.reportingpolicy.firstRun", false);',
        'user_pref("app.update.auto", false);',
        'user_pref("app.normandy.enabled", false);',
        'user_pref("browser.tabs.warnOnClose", false);',
        'user_pref("browser.sessionstore.resume_from_crash", false);',
        'user_pref("full-screen-api.warning.timeout", 0);'
      )
      [System.IO.File]::WriteAllLines((Join-Path $store 'user.js'), $prefs)
    }
    $browser = [System.Diagnostics.Process]::Start($firefox, "-no-remote -profile `"$store`" -url $url")
    $browserExe = $firefox
  } elseif (Test-Path $chrome) {
    $store = Join-Path $data 'chrome-profile'
    $browser = [System.Diagnostics.Process]::Start($chrome, "--user-data-dir=`"$store`" --no-first-run --no-default-browser-check --app=$url")
    $browserExe = $chrome
  } else {
    [System.Diagnostics.Process]::Start($url) | Out-Null
  }
} catch {
  Write-Host "  Browser startup error: $($_.Exception.Message)"
  Write-Host "  The browser did not start by itself. Open this address in a browser: $url"
}

# Builds the whole reply (head + body) for one request line.
function Get-Reply([string]$requestLine) {
  $status = '200 OK'
  $type = 'text/plain'
  $body = New-Object byte[] 0
  $parts = $requestLine -split ' '
  if ($parts.Length -lt 2 -or ($parts[0] -ne 'GET' -and $parts[0] -ne 'HEAD')) {
    $status = '405 Method Not Allowed'
  } elseif ($parts[1].StartsWith('/__lens86/')) {
    # The page reports that it started (or why it could not): show it here
    # and keep it in data\start-log.txt for later.
    $note = [System.Uri]::UnescapeDataString($parts[1].Substring(10)).Replace('?', ': ')
    $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $note
    if ($note.StartsWith('ready')) { Write-Host "  OK - 8086 Atlas $note" } else { Write-Host "  PROBLEM - $note" }
    try {
      if (-not (Test-Path $data)) { New-Item -ItemType Directory -Path $data | Out-Null }
      Add-Content -Path (Join-Path $data 'start-log.txt') -Value $line
    } catch { }
  } else {
    $path = [System.Uri]::UnescapeDataString(($parts[1] -split '\?')[0])
    if ($path -eq '/') { $path = '/index.html' }
    $relative = $path.TrimStart('/').Replace('/', '\')
    $file = [System.IO.Path]::GetFullPath((Join-Path $root $relative))
    if ($file.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase) -and (Test-Path $file -PathType Leaf)) {
      $type = $types[[System.IO.Path]::GetExtension($file).ToLower()]
      if ($type -eq $null) { $type = 'application/octet-stream' }
      $body = [System.IO.File]::ReadAllBytes($file)
    } else {
      $status = '404 Not Found'
    }
  }
  $length = $body.Length
  if ($parts.Length -ge 1 -and $parts[0] -eq 'HEAD') { $body = New-Object byte[] 0 }
  $head = [System.Text.Encoding]::ASCII.GetBytes(
    "HTTP/1.1 $status`r`nContent-Type: $type`r`nContent-Length: $length`r`nCache-Control: no-cache`r`nConnection: close`r`n`r`n")
  $reply = New-Object byte[] ($head.Length + $body.Length)
  [System.Array]::Copy($head, 0, $reply, 0, $head.Length)
  if ($body.Length -gt 0) { [System.Array]::Copy($body, 0, $reply, $head.Length, $body.Length) }
  # The comma keeps PowerShell from unrolling the byte array.
  return ,$reply
}

# One loop looks after every open connection, and never waits on any of
# them:
#  * Browsers open connections early and use them later, so an idle
#    connection is kept until its request arrives.
#  * A reply is sent in pieces, only as fast as that browser takes it. An
#    old PC can need a minute to take in the app (it compiles it while it
#    downloads); nothing here times out on it.
#  * After the reply the connection is closed politely: "no more data"
#    first, the real close once the browser has received everything.
$buffer = New-Object byte[] 8192
$read = [System.Net.Sockets.SelectMode]::SelectRead
$none = [System.Net.Sockets.SocketFlags]::None
$clients = New-Object System.Collections.ArrayList
$started = [DateTime]::Now
$lastCheck = [DateTime]::Now
$missing = 0
while ($true) {
  # Stop when the supplied browser has been closed. Browsers hand over to
  # other processes when they start, so look for any running copy of the
  # supplied program (every 2 s, after a start-up grace period), not at
  # the one process that was started.
  if ($browserExe -ne $null -and ([DateTime]::Now - $lastCheck).TotalSeconds -ge 2) {
    $lastCheck = [DateTime]::Now
    if (([DateTime]::Now - $started).TotalSeconds -gt 30) {
      $name = [System.IO.Path]::GetFileNameWithoutExtension($browserExe)
      $alive = @(Get-Process -Name $name -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $browserExe }).Count
      if ($alive -eq 0) { $missing++ } else { $missing = 0 }
      if ($missing -ge 2) { break }
    }
  }
  $busy = $false
  while ($listener.Pending()) {
    $sock = $listener.AcceptSocket()
    $sock.Blocking = $false
    [void]$clients.Add(@{ sock = $sock; t = [DateTime]::Now; text = ''; state = 'request'; reply = $null; sent = 0 })
    $busy = $true
  }
  foreach ($e in @($clients)) {
    try {
      $sock = $e.sock
      $age = ([DateTime]::Now - $e.t).TotalSeconds
      if ($e.state -eq 'request') {
        if ($sock.Available -gt 0) {
          $n = $sock.Receive($buffer, 0, $buffer.Length, $none)
          $e.text += [System.Text.Encoding]::ASCII.GetString($buffer, 0, $n)
          $busy = $true
          if ($e.text.IndexOf("`r`n`r`n") -ge 0 -or $e.text.Length -gt 16384) {
            $e.reply = Get-Reply (($e.text -split "`r`n")[0])
            $e.state = 'reply'
          }
        } elseif ($sock.Poll(0, $read) -or $age -gt 300) {
          # Closed by the browser without a request, or unused for minutes.
          $sock.Close()
          $clients.Remove($e)
        }
      }
      if ($e.state -eq 'reply') {
        $left = $e.reply.Length - $e.sent
        if ($left -gt 0) {
          $code = [System.Net.Sockets.SocketError]::Success
          $n = $sock.Send($e.reply, $e.sent, [Math]::Min($left, 65536), $none, [ref]$code)
          if ($n -gt 0) {
            $e.sent += $n
            $busy = $true
          } elseif ($code -ne [System.Net.Sockets.SocketError]::WouldBlock -and $code -ne [System.Net.Sockets.SocketError]::Success) {
            throw "send failed: $code"
          }
        }
        if ($e.sent -ge $e.reply.Length) {
          $e.reply = $null
          $sock.Shutdown([System.Net.Sockets.SocketShutdown]::Send)
          $e.state = 'closing'
          $e.t = [DateTime]::Now
        }
      } elseif ($e.state -eq 'closing') {
        if ($sock.Available -gt 0) {
          [void]$sock.Receive($buffer, 0, $buffer.Length, $none)
        } elseif ($sock.Poll(0, $read) -or $age -gt 900) {
          $sock.Close()
          $clients.Remove($e)
        }
      }
    } catch {
      # A browser that drops a connection early is not an error.
      try { $e.sock.Close() } catch { }
      $clients.Remove($e)
    }
  }
  if (-not $busy) { Start-Sleep -Milliseconds 15 }
}
foreach ($e in @($clients)) { try { $e.sock.Close() } catch { } }
$listener.Stop()
