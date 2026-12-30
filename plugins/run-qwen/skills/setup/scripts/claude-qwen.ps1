# claude-qwen: run Claude Code on your team's own model server.
#   claude-qwen [claude arguments]                                 start Claude Code on the server
#   claude-qwen --status                                           show the setup and test the connection
#   claude-qwen.ps1 --install [--add-path] [page=URL] [model=NAME] [context=TOKENS]
#                   [tunnel=CLIENT:PORT] [rport_user=NAME] [secret=NAME]  start the tunnel automatically, through apra-fleet
# Settings: ~/.claude-qwen/config   Key: ~/.qwen-key   Same files as claude-qwen.sh.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$dir = Join-Path $env:USERPROFILE '.claude-qwen'
$bin = Join-Path $env:USERPROFILE '.local\bin'
$keyFile = Join-Path $env:USERPROFILE '.qwen-key'
$cfgFile = Join-Path $dir 'config'
$settingsFile = Join-Path $dir 'settings.json'
$helper = Join-Path $env:USERPROFILE '.apra-fleet\workflows\claude-qwen-tunnel'
$cfg = @{ url = ''; page = ''; model = ''; context = '200000'; tunnel = ''; rport_user = ''; secret = '' }
if (Test-Path $cfgFile) {
  foreach ($line in [IO.File]::ReadAllLines($cfgFile)) { if ($line -match '^(url|page|model|context|tunnel|rport_user|secret)=(.*)$') { $cfg[$Matches[1]] = $Matches[2].Trim() } }
}

function Save-Config {
  New-Item -ItemType Directory -Force $dir | Out-Null
  [IO.File]::WriteAllText($cfgFile, (('url', 'page', 'model', 'context', 'tunnel', 'rport_user', 'secret' | ForEach-Object { "$_=$($cfg[$_])" }) -join "`n") + "`n")
}

function Get-Server($address) { if ($address -match '^https?://([^/:]+)') { $Matches[1] } else { '' } }

function Get-Fleet {
  $own = Join-Path $env:USERPROFILE '.apra-fleet\bin\apra-fleet.exe'
  if (Test-Path $own) { return $own }
  (Get-Command apra-fleet -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
}

# Starts the tunnel through apra-fleet and sets the address. Only an address on the server of the tunnel page counts.
function Start-Tunnel {
  if (-not ($cfg.tunnel -and $cfg.rport_user -and $cfg.page)) { return $false }
  $fleet = Get-Fleet
  if (-not $fleet -or -not (Test-Path (Join-Path $helper 'main.mjs'))) { Write-Host "The tunnel can't start by itself: apra-fleet is not installed, or /run-qwen:setup has to run again."; return $false }
  Write-Host 'Starting your tunnel...'
  $ErrorActionPreference = 'Continue' # its messages come on stderr
  $new = ''
  & $fleet workflow claude-qwen-tunnel 2>&1 | ForEach-Object {
    if ("$_" -match '^TUNNEL (https://[A-Za-z0-9.-]+(:\d{2,5})?|http://127\.0\.0\.1:\d{2,5})$') { $new = $Matches[1] }
    elseif ($_ -is [Management.Automation.ErrorRecord]) { Write-Host $_.Exception.Message }
  }
  if (-not $new -or (Get-Server $new) -ne (Get-Server $cfg.page)) { return $false }
  $cfg.url = $new
  return $true
}

function Read-Key {
  # The hidden prompt would wait forever without a terminal.
  if ([Console]::IsInputRedirected) { Write-Host 'No usable API key is saved. Run claude-qwen in a normal terminal window and paste your API key there.'; exit 1 }
  while ($true) {
    $secure = Read-Host 'Paste your API key (it stays hidden) and press Enter' -AsSecureString
    if ($null -eq $secure) { exit 1 }
    $k = (New-Object Net.NetworkCredential('', $secure)).Password.Trim()
    if ($k -match '^\S{8,}$') { [IO.File]::WriteAllText($keyFile, $k); return $k }
    Write-Host "That doesn't look like a key. Try again."
  }
}

# 200 = ready, 0 = no answer, -1 = this Windows version can't test it, -2 = the tunnel itself wants a username and password
$tunnelLogin = "This tunnel has its own username and password, so your key can't reach the model server. Start a tunnel without them."
function Test-Server($key) {
  try {
    $headers = @{}
    if ($key) { $headers.Authorization = "Bearer $key" }
    return [int](Invoke-WebRequest "$($cfg.url)/v1/models" -Headers $headers -TimeoutSec 15 -UseBasicParsing).StatusCode
  } catch {
    # Some servers accept only TLS 1.3, which PowerShell can't use on Windows 10. Claude Code has its own TLS.
    if ("$($_.Exception.Status)" -eq 'SecureChannelFailure') { return -1 }
    $response = $_.Exception.Response
    if ($response -and [int]$response.StatusCode -eq 401 -and $response.Headers.ToString() -match '(?im)^www-authenticate: *basic') { return -2 }
    if ($response) { return [int]$response.StatusCode }
    return 0
  }
}

if ($args -contains '--install') {
  foreach ($a in $args) {
    if ($a -in '--install', '--add-path') { continue }
    if ($a -notmatch '^(page=https://\S+|model=[\w./:-]+|context=\d{4,8}|tunnel=[A-Za-z0-9_.-]+:\d{2,5}|rport_user=[A-Za-z0-9_.@+-]+|secret=[A-Za-z_][A-Za-z0-9_]*)$') { Write-Host "Not a valid setting: $a"; exit 1 }
    $name, $value = $a -split '=', 2
    $cfg[$name] = $value
  }
  Save-Config
  New-Item -ItemType Directory -Force $bin | Out-Null
  Copy-Item $PSCommandPath (Join-Path $dir 'claude-qwen.ps1') -Force
  [IO.File]::WriteAllText((Join-Path $bin 'claude-qwen.cmd'), "@powershell -NoProfile -ExecutionPolicy Bypass -File `"%USERPROFILE%\.claude-qwen\claude-qwen.ps1`" %*`r`n")
  $sh = Join-Path $PSScriptRoot 'claude-qwen.sh' # for Git Bash
  if (Test-Path $sh) { Copy-Item $sh (Join-Path $bin 'claude-qwen') -Force }
  Write-Host "Installed the claude-qwen command in $bin"
  if (($env:Path -split ';' | ForEach-Object { $_.TrimEnd('\') }) -notcontains $bin) {
    if ($args -contains '--add-path') {
      [Environment]::SetEnvironmentVariable('Path', ("$([Environment]::GetEnvironmentVariable('Path', 'User'))".TrimEnd(';') + ";$bin").TrimStart(';'), 'User')
      Write-Host 'Added that folder to your PATH. Open a new terminal to use it.'
    } else { Write-Host 'NOT ON PATH: run the install again with --add-path to add that folder to your user PATH.' }
  }
  if ($cfg.tunnel) {
    if (-not (Get-Fleet)) { Write-Host 'APRA-FLEET NOT FOUND: the tunnel has to be started by hand.' }
    elseif (-not ($cfg.rport_user -and $cfg.page)) { Write-Host 'TUNNEL NOT SET: to start it automatically, run the install again with rport_user=NAME and page=URL.' }
    else {
      New-Item -ItemType Directory -Force $helper | Out-Null
      Copy-Item (Join-Path $PSScriptRoot 'claude-qwen-tunnel.mjs') (Join-Path $helper 'main.mjs') -Force
      [IO.File]::WriteAllText((Join-Path $helper 'workflow.json'), '{"name":"claude-qwen-tunnel","entry":"main.mjs","description":"Starts the tunnel for claude-qwen"}' + "`n")
      Write-Host "The tunnel starts automatically, with the RPort token saved in apra-fleet as $(if ($cfg.secret) { $cfg.secret } else { 'RPORT_API_TOKEN' })"
    }
  }
  if (-not $cfg.model) { Write-Host 'MODEL NOT SET: run the install again with model=NAME.' }
  exit 0
}

if ($args.Count -eq 1 -and $args[0] -eq '--status') {
  $key = if (Test-Path $keyFile) { [IO.File]::ReadAllText($keyFile).Trim() } else { '' }
  Write-Host "server:  $(if ($cfg.url) { $cfg.url } else { 'not set' })"
  Write-Host "model:   $(if ($cfg.model) { $cfg.model } else { 'not set' }) (context $($cfg.context))"
  Write-Host "key:     $(if ($key) { 'saved' } else { 'not saved' })"
  Write-Host "tunnel:  $(if ($cfg.tunnel -and $cfg.rport_user -and (Test-Path (Join-Path $helper 'main.mjs'))) { "starts automatically (RPort token: $(if ($cfg.secret) { $cfg.secret } else { 'RPORT_API_TOKEN' }))" } else { 'started by hand' })"
  if ($cfg.url -and $key) {
    $s = Test-Server $key
    $text = switch ($s) { 200 { 'ready' } 401 { 'key not accepted' } -2 { $tunnelLogin } 0 { 'no answer (tunnel closed, or your IP address changed)' } -1 { "can't be tested on this Windows version; claude-qwen itself still works" } { $_ -in 502, 503 } { 'the model server is restarting' } default { "unexpected answer: HTTP $s" } }
    Write-Host "connection: $text"
    if ($s -in 200, -1) { exit 0 }
  }
  exit 1
}

if ($env:CLAUDECODE) { Write-Host 'claude-qwen does not work from inside another Claude session. Use a normal terminal window.'; exit 1 }
if (-not $cfg.model) { Write-Host 'The model name is not set. In your regular Claude Code, run /run-qwen:setup'; exit 1 }
foreach ($a in $args) {
  if ("$a" -eq '--') { break }
  if ("$a" -match '^--settings(=|$)') { Write-Host "claude-qwen passes its own --settings file to Claude Code, so it can't take another one."; exit 1 }
}
$key = if (Test-Path $keyFile) { [IO.File]::ReadAllText($keyFile).Trim() } else { '' }
if ($key -notmatch '^\S{8,}$') { $key = Read-Key } # never start without a key
$ask = -not $cfg.url
$auto = $true # one automatic start per run
while ($true) {
  if ($ask -and $auto) { $auto = $false; if (Start-Tunnel) { $ask = $false } }
  if ($ask) {
    $server = Get-Server $(if ($cfg.url) { $cfg.url } else { $cfg.page })
    Write-Host "`nStart your tunnel to the model server$(if ($cfg.page) { ":`n  $($cfg.page)" } else { '.' })"
    $in = Read-Host "Paste its https:// address$(if ($server) { ', or just the port number' })"
    if ($null -eq $in) { exit 1 }
    $in = $in.Trim()
    if ($server -and $in -match '^\d{2,5}$') { $in = "$(if ($cfg.url -like 'http://*') { 'http' } else { 'https' })://${server}:$in" }
    if ($in -notmatch '^(https://[A-Za-z0-9.-]+(:\d{2,5})?|http://(localhost|127\.0\.0\.1)(:\d{2,5})?)(/.*)?$') {
      if ($in -like 'http://*') { Write-Host 'That address is not encrypted. Use one that starts with https://' } else { Write-Host 'That is not a tunnel address.' }
      continue
    }
    $new = $Matches[1]
    if ($server -and (Get-Server $new) -ne $server) {
      Write-Host "This is a different server ($(Get-Server $new), not $server). Your key will be sent to it."
      if ("$(Read-Host 'Continue? [y/N]')" -notmatch '^y') { continue }
    }
    $cfg.url = $new
  }
  $ask = $false
  $s = Test-Server $key
  if ($s -in 200, -1) { break }
  if ($s -eq 401) { Write-Host 'Your key was not accepted. Check it, or ask for a new one.'; $key = Read-Key; continue }
  if ($s -eq -2) { Write-Host $tunnelLogin; $ask = $true; continue }
  if ($s -in 502, 503) { Write-Host 'The tunnel works, but the model server is restarting. Try again in a few minutes.'; exit 1 }
  Write-Host "No usable answer from $($cfg.url). The tunnel may have closed, or your IP address may have changed."
  $ask = $true
}
Save-Config

Get-ChildItem env: | Where-Object Name -like 'ANTHROPIC_*' | ForEach-Object { Remove-Item "env:$($_.Name)" }
$big = if ([int]$cfg.context -gt 200000) { '[1m]' } else { '' }
$env:ANTHROPIC_BASE_URL = $cfg.url
$env:ANTHROPIC_AUTH_TOKEN = $key
$env:ANTHROPIC_DEFAULT_OPUS_MODEL = "$($cfg.model)$big"
$env:ANTHROPIC_DEFAULT_SONNET_MODEL = "$($cfg.model)$big"
$env:ANTHROPIC_DEFAULT_HAIKU_MODEL = $cfg.model
$env:CLAUDE_CODE_AUTO_COMPACT_WINDOW = "$([math]::Floor([int]$cfg.context * 0.8))"
$env:CLAUDE_CODE_EFFORT_LEVEL = 'high'
$env:CLAUDE_CODE_ATTRIBUTION_HEADER = '0'
$env:CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = '1'
$env:API_TIMEOUT_MS = '3000000'

# A settings file given on the command line wins over the settings of the project folder and of the user, so those can't
# switch to another server, key or cloud provider. Environment variables alone would not prevent that.
$pin = [ordered]@{ ANTHROPIC_API_KEY = ''; ANTHROPIC_CUSTOM_HEADERS = ''; CLAUDE_CODE_ATTRIBUTION_HEADER = '0' }
'ANTHROPIC_AWS', 'ANTHROPIC_GOOGLE_CLOUD', 'BEDROCK', 'FOUNDRY', 'GATEWAY_AUTH', 'MANTLE', 'VERTEX' | ForEach-Object { $pin["CLAUDE_CODE_USE_$_"] = '' }
'ANTHROPIC_BASE_URL', 'ANTHROPIC_AUTH_TOKEN', 'ANTHROPIC_DEFAULT_OPUS_MODEL', 'ANTHROPIC_DEFAULT_SONNET_MODEL', 'ANTHROPIC_DEFAULT_HAIKU_MODEL', 'CLAUDE_CODE_AUTO_COMPACT_WINDOW' |
  ForEach-Object { $pin[$_] = [Environment]::GetEnvironmentVariable($_) }
[IO.File]::WriteAllText("$settingsFile.$PID", (([ordered]@{ apiKeyHelper = ''; env = $pin }) | ConvertTo-Json -Compress) + "`n")
Move-Item -Force "$settingsFile.$PID" $settingsFile
$ErrorActionPreference = 'Continue'
# Windows PowerShell drops double quotes inside arguments unless they are escaped.
$pass = @($args | ForEach-Object { if ($PSVersionTable.PSVersion.Major -lt 7) { $_ -replace '(\\*)"', '$1$1\"' } else { $_ } })
claude --settings $settingsFile @pass
exit $LASTEXITCODE
