# AdiLabs probe 2: can a private Python environment be made, can packages be installed, does a local web page work.
# Everything goes into %LOCALAPPDATA%\AdiLabsProbe (delete that folder afterwards if you like). No admin needed.
$ErrorActionPreference = 'Continue'
$lines = New-Object System.Collections.Generic.List[string]
function Say([string]$text) { Write-Host $text; $lines.Add($text) }
function Row([string]$name, [string]$value) { Say ("{0,-30} {1}" -f $name, $value) }

$folder = Join-Path $env:LOCALAPPDATA 'AdiLabsProbe'
New-Item -ItemType Directory -Force $folder | Out-Null
$venv = Join-Path $folder 'venv'
$python = Join-Path $venv 'Scripts\python.exe'

Say '================ AdiLabs probe 2: Python and packages ================'
$base = $null
foreach ($version in @('-3.13', '-3.12', '-3.11', '-3.14')) {
    & py $version -c "import sys" 2>$null
    if ($LASTEXITCODE -eq 0) { $base = @('py', $version); break }
}
if ($null -eq $base) {
    & python -c "import sys; assert sys.version_info >= (3, 11)" 2>$null
    if ($LASTEXITCODE -eq 0) { $base = @('python') }
}
if ($null -eq $base) { Row 'Python 3.11+' 'MISSING - stop here and send this picture'; exit 1 }
$baseArgs = @(); if ($base.Count -gt 1) { $baseArgs = $base[1..($base.Count - 1)] }
Row 'Python used' ((& $base[0] @baseArgs --version 2>&1) -join ' ')

if (-not (Test-Path $python)) { & $base[0] @baseArgs -m venv $venv 2>&1 | Out-Null }
Row 'Create venv in AppData' ([string](Test-Path $python))
if (-not (Test-Path $python)) { exit 1 }

$config = (& $python -m pip config list 2>&1) -join '; '
if ($config) { Row 'pip config (mirror?)' ($config.Substring(0, [math]::Min(60, $config.Length))) } else { Row 'pip config (mirror?)' 'none' }

# Plain pip first; if TLS inspection breaks it, try pip's Windows-certificate-store mode.
$tlsFlag = @()
& $python -m pip install --disable-pip-version-check -q --upgrade pip 2>&1 | Out-Null
if ($LASTEXITCODE -eq 0) { Row 'pip upgrade (plain)' 'OK' } else {
    Row 'pip upgrade (plain)' 'FAIL'
    & $python -m pip install --disable-pip-version-check -q --use-feature=truststore --upgrade pip 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) { Row 'pip upgrade (truststore)' 'OK'; $tlsFlag = @('--use-feature=truststore') } else { Row 'pip upgrade (truststore)' 'FAIL' }
}

$groups = [ordered]@{
    'truststore'              = @('truststore')
    'google-genai (Gemini)'   = @('google-genai', 'google-auth')
    'web server'              = @('fastapi', 'uvicorn', 'websockets')
    'core libs'               = @('httpx', 'pydantic', 'pyyaml', 'rich', 'prompt_toolkit', 'psutil', 'pathspec')
    'tiktoken (needs wheel)'  = @('tiktoken')
    'mcp client'              = @('mcp')
    'playwright (no browser)' = @('playwright')
    'postgres driver'         = @('psycopg[binary]')
}
foreach ($name in $groups.Keys) {
    $started = Get-Date
    $output = & $python -m pip install --disable-pip-version-check -q --only-binary=:all: @tlsFlag @($groups[$name]) 2>&1
    $seconds = [math]::Round(((Get-Date) - $started).TotalSeconds)
    if ($LASTEXITCODE -eq 0) { Row $name "OK  ${seconds}s" } else {
        $last = ($output | Where-Object { "$_" -match 'ERROR' } | Select-Object -First 1)
        Row $name ("FAIL " + "$last".Substring(0, [math]::Min(70, "$last".Length)))
    }
}

Say '---------------- local web page (the web UI runs like this) ----------------'
$page = Join-Path $folder 'site'
New-Item -ItemType Directory -Force $page | Out-Null
'<html><body><h1>AdiLabs probe page</h1></body></html>' | Out-File -Encoding ascii (Join-Path $page 'index.html')
$server = Start-Process -FilePath $python -ArgumentList @('-m', 'http.server', '8799', '--bind', '127.0.0.1', '--directory', $page) -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 2
try { $r = Invoke-WebRequest -UseBasicParsing -TimeoutSec 10 'http://127.0.0.1:8799/'; Row 'PowerShell -> 127.0.0.1' ("HTTP " + $r.StatusCode) } catch { Row 'PowerShell -> 127.0.0.1' ('FAIL ' + $_.Exception.Message.Split("`n")[0]) }
$check = @'
import urllib.request, httpx
try:
    print("urllib  ->", urllib.request.urlopen("http://127.0.0.1:8799/", timeout=10).status)
except Exception as e:
    print("urllib  -> FAIL", str(e)[:70])
try:
    print("httpx   ->", httpx.get("http://127.0.0.1:8799/", timeout=10).status_code)
except Exception as e:
    print("httpx   -> FAIL", str(e)[:70])
try:
    from playwright.sync_api import sync_playwright
    with sync_playwright() as p:
        b = p.chromium.launch(channel="msedge", headless=True)
        pg = b.new_page(); pg.goto("http://127.0.0.1:8799/")
        print("headless Edge ->", pg.inner_text("h1")); b.close()
except Exception as e:
    print("headless Edge -> FAIL", str(e).splitlines()[0][:70])
'@
$check | Out-File -Encoding ascii (Join-Path $folder 'local_check.py')
& $python (Join-Path $folder 'local_check.py') 2>&1 | ForEach-Object { Say ("    $_") }
Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue

Say '---------------- node / npm (Angular, React, MCP servers) ----------------'
if (Get-Command npm.cmd -ErrorAction SilentlyContinue) {
    Row 'npm registry setting' ((& npm.cmd config get registry 2>&1) -join ' ')
    $v = (& npm.cmd view react version 2>&1 | Select-Object -Last 1)
    Row 'npm view react' "$v"
    $m = (& npm.cmd view '@modelcontextprotocol/server-filesystem' version 2>&1 | Select-Object -Last 1)
    Row 'npm view MCP server' "$m"
} else { Row 'npm' 'MISSING' }

Say '---------------- can a program in AppData run? (AppLocker) ----------------'
$copy = Join-Path $folder 'probe_copy.exe'
Copy-Item (Get-Command where.exe).Source $copy -Force
& $copy /? 2>&1 | Out-Null
if ($LASTEXITCODE -eq 0) { Row 'exe copied to AppData runs' 'OK' } else { Row 'exe copied to AppData runs' "exit $LASTEXITCODE" }

$lines | Out-File -Encoding utf8 (Join-Path $folder 'probe2_python.txt')
Say "Saved: $folder\probe2_python.txt"
