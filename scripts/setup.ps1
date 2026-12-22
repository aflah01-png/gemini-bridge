# gemini-bridge quick setup for Windows.
# Run it by double-clicking setup.bat in the repo folder.
#
# What it does, all on YOUR accounts:
#   1. Checks Node.js (needed for Cloudflare's deploy tool, wrangler)
#   2. Asks for your Gemini API key (hidden while you type)
#   3. Signs you in to Cloudflare in your browser
#   4. Deploys the Worker
#   5. Creates a random access token, stores both secrets on Cloudflare,
#      tests the connector and copies its URL to your clipboard
#
# Nothing is saved to disk. Your key and token are sent only to Cloudflare.

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Set-Location (Split-Path -Parent $PSScriptRoot)

function Step($n, $text) {
    Write-Host ""
    Write-Host "[$n/5] $text" -ForegroundColor Cyan
}

function Fail($text) {
    Write-Host ""
    Write-Host "Setup stopped: $text" -ForegroundColor Red
    exit 1
}

Write-Host "gemini-bridge setup" -ForegroundColor Green
Write-Host "This deploys the Worker to YOUR Cloudflare account and stores your Gemini key there as a secret."
Write-Host "Note: running this again later creates a NEW access token, so you would need to update the connector URL in Claude."
$go = Read-Host "Continue? (y/n)"
if ($go -notmatch '^[yY]') { exit 0 }

# 1. Node.js
Step 1 "Checking Node.js"
if (-not (Get-Command npx -ErrorAction SilentlyContinue)) {
    Write-Host "Node.js is not installed. It is needed to run Cloudflare's deploy tool."
    $inst = Read-Host "Install Node.js LTS now with winget? (y/n)"
    if ($inst -match '^[yY]') {
        winget install --id OpenJS.NodeJS.LTS -e --accept-source-agreements --accept-package-agreements
        Write-Host ""
        Write-Host "Node.js installed. Close this window and double-click setup.bat again." -ForegroundColor Yellow
    } else {
        Write-Host "Install Node.js LTS from https://nodejs.org, then double-click setup.bat again."
    }
    exit 1
}
Write-Host "Found Node.js $(node --version)"

# 2. Gemini key
Step 2 "Gemini API key"
Write-Host "Get one at https://aistudio.google.com (click Get API key)."
Write-Host "Nothing will show on screen when you paste it. That is normal."
$secure = Read-Host "Paste your Gemini API key and press Enter" -AsSecureString
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
$key = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr).Trim()
[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
if ([string]::IsNullOrWhiteSpace($key)) { Fail "no key was entered." }

# 3. Cloudflare sign-in
Step 3 "Signing in to Cloudflare (a browser window will open, approve it there)"
npx --yes wrangler login
if ($LASTEXITCODE -ne 0) { Fail "Cloudflare sign-in did not complete." }

# 4. Deploy
Step 4 "Deploying the Worker"
Write-Host "If Cloudflare asks you to pick a workers.dev subdomain, choose any name."
npx --yes wrangler deploy
if ($LASTEXITCODE -ne 0) { Fail "deploy failed. Read the message above." }

# 5. Secrets, test, URL
Step 5 "Storing secrets and testing"
$bytes = New-Object byte[] 20
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$rng.GetBytes($bytes)
$rng.Dispose()
$token = -join ($bytes | ForEach-Object { $_.ToString('x2') })

$key | npx --yes wrangler secret put GEMINI_API_KEY
if ($LASTEXITCODE -ne 0) { Fail "could not store GEMINI_API_KEY." }
$key = $null
$token | npx --yes wrangler secret put ACCESS_TOKEN
if ($LASTEXITCODE -ne 0) { Fail "could not store ACCESS_TOKEN." }

Write-Host ""
Write-Host "Scroll up to the deploy step and find your Worker address."
Write-Host "It looks like: https://gemini-bridge.YOUR-NAME.workers.dev"
do {
    $base = (Read-Host "Paste that address").Trim().TrimEnd('/')
    $valid = $base -match '^https://[A-Za-z0-9.-]+\.workers\.dev$'
    if (-not $valid) { Write-Host "That doesn't look right. It should start with https:// and end with .workers.dev" -ForegroundColor Yellow }
} until ($valid)
$url = "$base/mcp/$token"

Write-Host "Testing the connector (this can take a few seconds)..."
$body = '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_gemini_models","arguments":{}}}'
$ok = $false
$msg = ""
for ($i = 0; $i -lt 6 -and -not $ok; $i++) {
    try {
        $r = Invoke-RestMethod -Method Post -Uri $url -Body $body -ContentType 'application/json'
        if ($r.result -and -not $r.result.isError) { $ok = $true }
        elseif ($r.result) { $msg = $r.result.content[0].text }
        else { $msg = ($r | ConvertTo-Json -Compress) }
    } catch {
        $msg = $_.Exception.Message
    }
    if (-not $ok) { Start-Sleep -Seconds 5 }
}

try { Set-Clipboard -Value $url; $copied = $true } catch { $copied = $false }

Write-Host ""
if ($ok) {
    Write-Host "Success: the connector works and your Gemini key is valid." -ForegroundColor Green
} else {
    Write-Host "The Worker is deployed, but the test did not pass yet." -ForegroundColor Yellow
    Write-Host "Last message: $msg"
    Write-Host "If it says 404, check the address you pasted. Otherwise see Troubleshooting in SETUP.md."
}

Write-Host ""
Write-Host "Your connector URL (treat it like a password):" -ForegroundColor Cyan
Write-Host $url
if ($copied) { Write-Host "(Copied to your clipboard.)" }
Write-Host ""
Write-Host "Last step: in Claude, go to Settings > Connectors > Add custom connector."
Write-Host "Name it Gemini, paste the URL, leave the OAuth fields empty and click Add."
Write-Host "Save the URL in a password manager. This window will not show it again."
Write-Host ""
Write-Host "Image generation needs billing turned on in Google AI Studio. Text and YouTube work on the free tier."
