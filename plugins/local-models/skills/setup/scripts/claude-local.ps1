# claude-local: run Claude Code on a model server of your own.
#   claude-local [claude arguments]              start Claude Code on your default model
#   claude-local --use NAME [claude arguments]   ... on another model
#   claude-local [--use NAME] --status           show the setup and test the connection
#   claude-local --list | --default NAME         show your models, or choose the default one
#   claude-local.ps1 --install [--add-path] [name=NAME] [model=MODEL] [context=TOKENS] [url=ADDRESS] [page=URL]
#                   [tunnel=CLIENT:PORT] [rport_user=NAME] [secret=NAME]  start the tunnel automatically, through apra-fleet
# Each model has a folder ~/.claude-local/models/NAME with its settings (config) and its key. Same files as claude-local.sh.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Join-Path $env:USERPROFILE '.claude-local'
$models = Join-Path $root 'models'
$bin = Join-Path $env:USERPROFILE '.local\bin'
$helper = Join-Path $env:USERPROFILE '.apra-fleet\workflows\claude-local-tunnel'
$defaultFile = Join-Path $root 'default'
$fields = 'url', 'page', 'model', 'context', 'tunnel', 'rport_user', 'secret', 'trusted' # trusted = the server that accepted the key
$namePattern = '[a-z0-9]([a-z0-9._-]{0,38}[a-z0-9])?'

function Get-Server($address) { if ($address -match '^https?://([^/:]+)') { $Matches[1] } else { '' } }
function Read-Text($path) { if (Test-Path -LiteralPath $path) { [IO.File]::ReadAllText($path).Trim() } else { '' } }
function Get-DefaultName { Read-Text $defaultFile }
function Get-Names { @(if (Test-Path $models) { Get-ChildItem $models -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'config') } | ForEach-Object Name }) }
function Get-NameFor($model) {
  $n = ($model -replace '^.*/', '').ToLowerInvariant()
  if ($n.Length -gt 40) { $n = $n.Substring(0, 40) }
  $n -creplace '[^a-z0-9._-]', '-' -creplace '^[^a-z0-9]+', '' -creplace '[^a-z0-9]+$', ''
}
function Read-Config($path) {
  $c = @{ url = ''; page = ''; model = ''; context = '200000'; tunnel = ''; rport_user = ''; secret = ''; trusted = '' }
  if (Test-Path -LiteralPath $path) {
    foreach ($line in [IO.File]::ReadAllLines($path)) { if ($line -match '^(\w+)=(.+)$' -and $fields -contains $Matches[1]) { $c[$Matches[1]] = $Matches[2].Trim() } }
  }
  $c
}
function Open-Model($n) {
  $script:name = $n
  $script:entry = Join-Path $models $n
  $script:cfgFile = Join-Path $entry 'config'
  $script:keyFile = Join-Path $entry 'key'
  $script:settingsFile = Join-Path $entry 'settings.json'
  $script:cfg = Read-Config $cfgFile
}
function Save-Config {
  New-Item -ItemType Directory -Force $entry | Out-Null
  [IO.File]::WriteAllText($cfgFile, (($fields | ForEach-Object { "$_=$($cfg[$_])" }) -join "`n") + "`n")
}
# Stops when there is no such model.
function Assert-Model($n) {
  if ($n -cmatch "^$namePattern$" -and (Test-Path (Join-Path $models "$n\config"))) { return }
  $all = Get-Names
  if ($all) { Write-Host "There is no model called '$n'. You have: $($all -join ' ')" } else { Write-Host 'No model is set up yet. In your regular Claude Code, run /local-models:setup' }
  exit 1
}

function Get-Fleet {
  $own = Join-Path $env:USERPROFILE '.apra-fleet\bin\apra-fleet.exe'
  if (Test-Path $own) { return $own }
  (Get-Command apra-fleet -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
}

# Starts the tunnel through apra-fleet and sets the address. Only an address on the server of the tunnel page counts.
function Start-Tunnel {
  if (-not ($cfg.tunnel -and $cfg.rport_user -and $cfg.page)) { return $false }
  $fleet = Get-Fleet
  if (-not $fleet -or -not (Test-Path (Join-Path $helper 'main.mjs'))) { Write-Host "The tunnel can't start by itself: apra-fleet is not installed, or /local-models:setup has to run again."; return $false }
  Write-Host 'Starting your tunnel...'
  $ErrorActionPreference = 'Continue' # its messages come on stderr
  $new = ''
  & $fleet workflow claude-local-tunnel $name 2>&1 | ForEach-Object {
    if ("$_" -match '^TUNNEL (https://[A-Za-z0-9.-]+(:\d{2,5})?|http://127\.0\.0\.1:\d{2,5})$') { $new = $Matches[1] }
    elseif ($_ -is [Management.Automation.ErrorRecord]) { Write-Host $_.Exception.Message }
  }
  if (-not $new -or (Get-Server $new) -ne (Get-Server $cfg.page)) { return $false }
  $cfg.url = $new
  return $true
}

function Read-Key {
  # The hidden prompt would wait forever without a terminal.
  if ([Console]::IsInputRedirected) { Write-Host "No usable API key is saved for '$name'. Run claude-local in a normal terminal window and paste your API key there."; exit 1 }
  while ($true) {
    $secure = Read-Host "Paste your API key for '$name' (it stays hidden) and press Enter" -AsSecureString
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

$rest = @($args)
if ($rest[0] -eq '--install') {
  $given = @{}
  foreach ($a in $rest) {
    if ($a -in '--install', '--add-path') { continue }
    if ($a -cnotmatch "^(name=$namePattern|url=(https://[A-Za-z0-9.-]+|http://(localhost|127\.0\.0\.1))(:\d{2,5})?|page=https://\S+|model=[A-Za-z0-9_./:-]+|context=\d{4,8}|tunnel=[A-Za-z0-9_.-]+:\d{2,5}|rport_user=[A-Za-z0-9_.@+-]+|secret=[A-Za-z_][A-Za-z0-9_]*)$") { Write-Host "Not a valid setting: $a"; exit 1 }
    $k, $value = $a -split '=', 2
    $given[$k] = $value
  }
  New-Item -ItemType Directory -Force $root, $bin | Out-Null
  $target = Join-Path $root 'claude-local.ps1'
  if ($PSCommandPath -ne $target) { Copy-Item $PSCommandPath $target -Force }
  [IO.File]::WriteAllText((Join-Path $bin 'claude-local.cmd'), "@powershell -NoProfile -ExecutionPolicy Bypass -File `"%USERPROFILE%\.claude-local\claude-local.ps1`" %*`r`n")
  $sh = Join-Path $PSScriptRoot 'claude-local.sh' # for Git Bash
  if (Test-Path $sh) { Copy-Item $sh (Join-Path $bin 'claude-local') -Force }
  Write-Host "Installed the claude-local command in $bin"
  if (($env:Path -split ';' | ForEach-Object { $_.TrimEnd('\') }) -notcontains $bin) {
    if ($rest -contains '--add-path') {
      [Environment]::SetEnvironmentVariable('Path', ("$([Environment]::GetEnvironmentVariable('Path', 'User'))".TrimEnd(';') + ";$bin").TrimStart(';'), 'User')
      Write-Host 'Added that folder to your PATH. Open a new terminal to use it.'
    } else { Write-Host 'NOT ON PATH: run the install again with --add-path to add that folder to your user PATH.' }
  }
  $want = $given.name
  # The first time, take over the settings and key of claude-qwen (plugin run-qwen), the older version of this command.
  $old = Read-Config (Join-Path $env:USERPROFILE '.claude-qwen\config')
  if (-not (Get-Names) -and $old.model -and (Get-NameFor $old.model)) {
    $n = if ($want -and (-not $given.model -or $given.model -ceq $old.model)) { $want } else { Get-NameFor $old.model }
    Open-Model $n
    $cfg = $old
    $cfg.trusted = Get-Server $(if ($cfg.url) { $cfg.url } else { $cfg.page })
    Save-Config
    $oldKey = Join-Path $env:USERPROFILE '.qwen-key'
    if (Test-Path $oldKey) { Copy-Item $oldKey $keyFile -Force }
    [IO.File]::WriteAllText($defaultFile, "$n`n")
    Write-Host "Copied your claude-qwen settings and key to the model '$n'. claude-qwen itself still works."
  }
  # Which model do these settings belong to? The name, else the same model, else a new one named after the model.
  if (-not $want -and $given.model) {
    $want = @(Get-DefaultName) + @(Get-Names) | Where-Object { $_ -and (Read-Config (Join-Path $models "$_\config")).model -ceq $given.model } | Select-Object -First 1
    if (-not $want) { $want = Get-NameFor $given.model }
  }
  if (-not $want) { $want = Get-DefaultName }
  if (-not $want) { Write-Host 'MODEL NOT SET: run the install again with model=MODEL.'; exit 1 }
  Open-Model $want
  $before = Get-Server $cfg.page
  foreach ($k in $given.Keys) { if ($k -ne 'name') { $cfg[$k] = $given[$k] } }
  if (-not $cfg.model) { Write-Host 'MODEL NOT SET: run the install again with model=MODEL.'; exit 1 }
  if (-not $given.url -and (Get-Server $cfg.page) -ne $before) { $cfg.url = '' } # an address on the old server is no use now
  Save-Config
  if ((Get-Names) -notcontains (Get-DefaultName)) { [IO.File]::WriteAllText($defaultFile, "$name`n") }
  Write-Host "Model '$name' is ready to use: claude-local$(if ((Get-DefaultName) -ne $name) { " --use $name" })"
  if ($cfg.tunnel) {
    if (-not (Get-Fleet)) { Write-Host 'APRA-FLEET NOT FOUND: the tunnel has to be started by hand.' }
    elseif (-not ($cfg.rport_user -and $cfg.page)) { Write-Host 'TUNNEL NOT SET: to start it automatically, run the install again with rport_user=NAME and page=URL.' }
    else {
      New-Item -ItemType Directory -Force $helper | Out-Null
      Copy-Item (Join-Path $PSScriptRoot 'claude-local-tunnel.mjs') (Join-Path $helper 'main.mjs') -Force
      [IO.File]::WriteAllText((Join-Path $helper 'workflow.json'), '{"name":"claude-local-tunnel","entry":"main.mjs","description":"Starts the tunnel for claude-local"}' + "`n")
      Write-Host "The tunnel starts automatically, with the RPort token saved in apra-fleet as $(if ($cfg.secret) { $cfg.secret } else { 'RPORT_API_TOKEN' })"
    }
  }
  exit 0
}

if ($rest[0] -eq '--list') {
  $all = Get-Names
  if (-not $all) { Assert-Model '' }
  foreach ($n in $all) { Write-Host "$(if ($n -eq (Get-DefaultName)) { '*' } else { ' ' }) $n  ($((Read-Config (Join-Path $models "$n\config")).model))" }
  Write-Host '* = default. Another one: claude-local --use NAME'
  exit 0
}
if ($rest[0] -eq '--default') {
  Assert-Model $rest[1]
  [IO.File]::WriteAllText($defaultFile, "$($rest[1])`n")
  Write-Host "claude-local now starts '$($rest[1])'."
  exit 0
}
if ($rest[0] -eq '--use') {
  Assert-Model $rest[1]
  Open-Model $rest[1]
  $rest = @($rest | Select-Object -Skip 2)
} else {
  $n = Get-DefaultName
  Assert-Model $n
  Open-Model $n
}

if ($rest.Count -eq 1 -and $rest[0] -eq '--status') {
  $key = Read-Text $keyFile
  Write-Host "name:    $name"
  Write-Host "server:  $(if ($cfg.url) { $cfg.url } else { 'not set' })"
  Write-Host "model:   $(if ($cfg.model) { $cfg.model } else { 'not set' }) (context $($cfg.context))"
  Write-Host "key:     $(if ($key) { 'saved' } else { 'not saved' })"
  Write-Host "tunnel:  $(if ($cfg.tunnel -and $cfg.rport_user -and (Test-Path (Join-Path $helper 'main.mjs'))) { "starts automatically (RPort token: $(if ($cfg.secret) { $cfg.secret } else { 'RPORT_API_TOKEN' }))" } elseif ($cfg.page) { 'started by hand' } else { 'none set up' })"
  if ($cfg.url -and $key) {
    if ($cfg.trusted -and (Get-Server $cfg.url) -ne $cfg.trusted) { Write-Host 'connection: not tested, because this server is new for your key. Run claude-local in a normal terminal.'; exit 1 }
    $s = Test-Server $key
    $text = switch ($s) { 200 { 'ready' } 401 { 'key not accepted' } -2 { $tunnelLogin } 0 { 'no answer (tunnel closed, or your IP address changed)' } -1 { "can't be tested on this Windows version; claude-local itself still works" } { $_ -in 502, 503 } { 'the model server is restarting' } default { "unexpected answer: HTTP $s" } }
    Write-Host "connection: $text"
    if ($s -in 200, -1) { exit 0 }
  }
  exit 1
}

if ($env:CLAUDECODE) { Write-Host 'claude-local does not work from inside another Claude session. Use a normal terminal window.'; exit 1 }
foreach ($a in $rest) {
  if ("$a" -eq '--') { break }
  if ("$a" -match '^--settings(=|$)') { Write-Host "claude-local passes its own --settings file to Claude Code, so it can't take another one."; exit 1 }
  if ("$a" -eq '--use') { Write-Host 'Put --use NAME first: claude-local --use NAME ...'; exit 1 }
}
$key = Read-Text $keyFile
if ($key -notmatch '^\S{8,}$') { $key = Read-Key } # never start without a key
if (-not $cfg.trusted) { $cfg.trusted = Get-Server $cfg.page }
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
    $cfg.url = $Matches[1]
  }
  $ask = $false
  $server = Get-Server $cfg.url
  if ($cfg.trusted -and $server -ne $cfg.trusted) {
    Write-Host "This is a different server ($server, not $($cfg.trusted)). Your key will be sent to it."
    $yes = Read-Host 'Continue? [y/N]'
    if ($null -eq $yes) { exit 1 }
    if ($yes -notmatch '^y') { $cfg.url = ''; $ask = $true; continue }
    $cfg.trusted = $server
  }
  $s = Test-Server $key
  if ($s -in 200, -1) { break }
  if ($s -eq 401) { Write-Host 'Your key was not accepted. Check it, or ask for a new one.'; $key = Read-Key; continue }
  if ($s -eq -2) { Write-Host $tunnelLogin; $ask = $true; continue }
  if ($s -in 502, 503) { Write-Host 'The tunnel works, but the model server is restarting. Try again in a few minutes.'; exit 1 }
  Write-Host "No usable answer from $($cfg.url). The tunnel may have closed, or your IP address may have changed."
  $ask = $true
}
$cfg.trusted = Get-Server $cfg.url
Save-Config

Get-ChildItem env: | Where-Object { $_.Name -like 'ANTHROPIC_*' -or $_.Name -eq 'CLAUDE_CODE_OAUTH_TOKEN' } | ForEach-Object { Remove-Item "env:$($_.Name)" }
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
$pin = [ordered]@{ ANTHROPIC_API_KEY = ''; ANTHROPIC_CUSTOM_HEADERS = ''; CLAUDE_CODE_OAUTH_TOKEN = ''; CLAUDE_CODE_ATTRIBUTION_HEADER = '0' }
'ANTHROPIC_AWS', 'ANTHROPIC_GOOGLE_CLOUD', 'BEDROCK', 'FOUNDRY', 'GATEWAY_AUTH', 'MANTLE', 'VERTEX' | ForEach-Object { $pin["CLAUDE_CODE_USE_$_"] = '' }
'ANTHROPIC_BASE_URL', 'ANTHROPIC_AUTH_TOKEN', 'ANTHROPIC_DEFAULT_OPUS_MODEL', 'ANTHROPIC_DEFAULT_SONNET_MODEL', 'ANTHROPIC_DEFAULT_HAIKU_MODEL', 'CLAUDE_CODE_AUTO_COMPACT_WINDOW' |
  ForEach-Object { $pin[$_] = [Environment]::GetEnvironmentVariable($_) }
[IO.File]::WriteAllText("$settingsFile.$PID", (([ordered]@{ apiKeyHelper = ''; env = $pin }) | ConvertTo-Json -Compress) + "`n")
Move-Item -Force "$settingsFile.$PID" $settingsFile
$ErrorActionPreference = 'Continue'
# Windows PowerShell drops double quotes inside arguments unless they are escaped.
$pass = @($rest | ForEach-Object { if ($PSVersionTable.PSVersion.Major -lt 7) { $_ -replace '(\\*)"', '$1$1\"' } else { $_ } })
claude --settings $settingsFile @pass
exit $LASTEXITCODE
