# AdiLabs probe 3: Google sign-in for programs (Application Default Credentials), then the Gemini test.
# Run probe 2 first: it creates the Python environment with google-genai.
$python = Join-Path $env:LOCALAPPDATA 'AdiLabsProbe\venv\Scripts\python.exe'
if (-not (Test-Path $python)) { Write-Host 'Run 2-Python.cmd first (it makes the Python environment).'; exit 1 }
$gcloud = Get-Command gcloud.cmd -ErrorAction SilentlyContinue
if ($null -eq $gcloud) { Write-Host 'gcloud is MISSING: send this picture.'; exit 1 }

# `gcloud auth login` signs in the gcloud tool; programs need the separate application-default sign-in.
& gcloud.cmd auth application-default print-access-token 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host 'Signing in for programs: a browser window opens, choose the office account.'
    & gcloud.cmd auth application-default login
}
& gcloud.cmd auth application-default print-access-token 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Host 'Application-default sign-in FAILED: send this picture.'; exit 1 }

$project = $env:GOOGLE_CLOUD_PROJECT
if (-not $project) { $project = (& gcloud.cmd config get-value project 2>$null | Select-Object -Last 1) }
if ($project) { $project = "$project".Trim() }
$location = 'global'
if ($args.Count -gt 0) { $location = $args[0] }
& $python (Join-Path $PSScriptRoot 'gemini_probe.py') "$project" $location
