# AdiLabs probe 1: what the machine has and which sites it can reach. Changes nothing, needs no admin.
$ErrorActionPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$lines = New-Object System.Collections.Generic.List[string]
function Say([string]$text) { Write-Host $text; $lines.Add($text) }
function Row([string]$name, [string]$value) { Say ("{0,-26} {1}" -f $name, $value) }

function Get-Version([string]$command, [string]$arguments) {
    $found = Get-Command $command -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $found) { return 'MISSING' }
    $output = & $found.Source $arguments.Split(' ') 2>&1 | Select-Object -First 1
    return ("$output").Trim()
}

function Test-Url([string]$url) {
    $started = Get-Date
    try {
        $request = [System.Net.HttpWebRequest]::Create($url)
        $request.Method = 'GET'
        $request.Timeout = 12000
        $request.AllowAutoRedirect = $false
        $request.UserAgent = 'adilabs-probe'
        try { $response = $request.GetResponse() } catch [System.Net.WebException] {
            $response = $_.Exception.Response
            if ($null -eq $response) { return ('FAIL ' + $_.Exception.Status) }
        }
        $code = [int]$response.StatusCode
        $reader = New-Object System.IO.StreamReader($response.GetResponseStream())
        $body = $reader.ReadToEnd(); $response.Close()
        $issuer = ''
        if ($request.ServicePoint.Certificate) {
            $issuer = $request.ServicePoint.Certificate.Issuer
            if ($issuer -match 'CN=([^,]+)') { $issuer = $Matches[1] }
        }
        $seconds = [math]::Round(((Get-Date) - $started).TotalSeconds, 1)
        $note = ''
        if ($body -match '(?i)zscaler|blocked|access denied|not allowed') { $note = ' <-- BLOCK PAGE?' }
        return ("HTTP $code  ${seconds}s  cert: $issuer$note")
    } catch { return ('FAIL ' + $_.Exception.Message.Split("`n")[0]) }
}

Say '================ AdiLabs probe 1: machine ================'
$os = Get-CimInstance Win32_OperatingSystem
Row 'Windows' ("$($os.Caption) build $($os.BuildNumber)")
Row 'PowerShell' $PSVersionTable.PSVersion.ToString()
$isAdminGroup = (whoami /groups) -match 'S-1-5-32-544'
Row 'In Administrators group' ([bool]$isAdminGroup)
Row 'Execution policy (user)' (Get-ExecutionPolicy -Scope CurrentUser)
Row 'Execution policy (machine)' (Get-ExecutionPolicy -Scope LocalMachine)
$longPaths = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem').LongPathsEnabled
Row 'Long paths enabled' ("$longPaths")
$drive = Get-PSDrive -Name ($env:USERPROFILE.Substring(0, 1))
Row 'Free disk (GB)' ([math]::Round($drive.Free / 1GB, 1))
Row 'CPU cores / RAM (GB)' ("$($env:NUMBER_OF_PROCESSORS) / $([math]::Round($os.TotalVisibleMemorySize / 1MB, 1))")

Say '---------------- programs ----------------'
$env:NG_CLI_ANALYTICS = 'false'   # otherwise `ng version` may stop and ask a question
$pyList = Get-Version 'py' '-0p'
if ($pyList -eq 'MISSING') { Row 'py launcher' 'MISSING' } else {
    Row 'py launcher' 'found; Pythons:'
    & py -0p 2>&1 | ForEach-Object { Say ("    " + "$_".Trim()) }
}
Row 'python' (Get-Version 'python' '--version')
Row 'node' (Get-Version 'node' '--version')
Row 'npm' (Get-Version 'npm.cmd' '--version')
Row 'Angular CLI (ng)' (Get-Version 'ng.cmd' 'version --skip-git')
Row 'git' (Get-Version 'git' '--version')
Row 'gcloud' (Get-Version 'gcloud.cmd' '--version')
Row 'psql' (Get-Version 'psql' '--version')
Row 'docker' (Get-Version 'docker' '--version')
Row 'VS Code' (Get-Version 'code.cmd' '--version')
$edge = Test-Path "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
$chrome = (Test-Path "$env:ProgramFiles\Google\Chrome\Application\chrome.exe") -or (Test-Path "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")
Row 'Edge / Chrome' ("$edge / $chrome")

Say '---------------- proxy ----------------'
$winhttp = (netsh winhttp show proxy) -join ' '
if ($winhttp -match 'Direct access') { Row 'WinHTTP proxy' 'direct' } else { Row 'WinHTTP proxy' 'SET (see netsh winhttp show proxy)' }
$ie = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
Row 'User proxy / PAC' ("enabled=$($ie.ProxyEnable)  pac=" + [bool]$ie.AutoConfigURL)
Row 'HTTPS_PROXY env' ([bool]($env:HTTPS_PROXY -or $env:https_proxy))
Row 'PIP_INDEX_URL env' ([bool]$env:PIP_INDEX_URL)
Row 'Zscaler client running' ([bool](Get-Process -Name 'ZSATunnel', 'ZSATray' -ErrorAction SilentlyContinue))

Say '---------------- sites (any HTTP code = reachable) ----------------'
$sites = [ordered]@{
    'pypi.org'                 = 'https://pypi.org/simple/pip/'
    'files.pythonhosted.org'   = 'https://files.pythonhosted.org/'
    'registry.npmjs.org'       = 'https://registry.npmjs.org/react'
    'github.com'               = 'https://github.com/'
    'githubusercontent (raw)'  = 'https://raw.githubusercontent.com/'
    'Vertex AI global'         = 'https://aiplatform.googleapis.com/'
    'Vertex AI us-central1'    = 'https://us-central1-aiplatform.googleapis.com/'
    'Gemini API (AI Studio)'   = 'https://generativelanguage.googleapis.com/'
    'Google sign-in'           = 'https://oauth2.googleapis.com/'
    'gcloud download site'     = 'https://dl.google.com/'
    'DuckDuckGo (web search)'  = 'https://html.duckduckgo.com/html/'
    'Wikipedia (web fetch)'    = 'https://en.wikipedia.org/wiki/Python_(programming_language)'
    'Playwright browsers CDN'  = 'https://playwright.azureedge.net/'
}
foreach ($name in $sites.Keys) { Row $name (Test-Url $sites[$name]) }

$folder = Join-Path $env:LOCALAPPDATA 'AdiLabsProbe'
New-Item -ItemType Directory -Force $folder | Out-Null
$lines | Out-File -Encoding utf8 (Join-Path $folder 'probe1_machine.txt')
Say "Saved: $folder\probe1_machine.txt"
