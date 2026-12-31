#!/usr/bin/env bash
# claude-local: run Claude Code on a model server of your own.
#   claude-local [claude arguments]              start Claude Code on your default model
#   claude-local --use NAME [claude arguments]   ... on another model
#   claude-local [--use NAME] --status           show the setup and test the connection
#   claude-local --list | --default NAME         show your models, or choose the default one
#   claude-local.sh --install [--add-path] [name=NAME] [model=MODEL] [context=TOKENS] [url=ADDRESS] [page=URL]
#                  [tunnel=CLIENT:PORT] [rport_user=NAME] [secret=NAME]   start the tunnel automatically, through apra-fleet
# Each model has a folder ~/.claude-local/models/NAME with its settings (config) and its key. Same files as claude-local.ps1.
root="$HOME/.claude-local"; models="$root/models"; bin="$HOME/.local/bin"; helper="$HOME/.apra-fleet/workflows/claude-local-tunnel"
say() { printf '%s\n' "$*" >&2; }
server_of() { printf %s "$1" | sed -nE 's#^https?://([^/:]+).*#\1#p'; }
matches() { printf %s "$1" | grep -Eq "$2"; }
NAME='[a-z0-9]([a-z0-9._-]{0,38}[a-z0-9])?'
get() { sed -n "s/^$2=//p" "$1" 2>/dev/null | tr -d '\r' | tail -1; }
name_for() { printf %s "$1" | sed 's#.*/##' | tr 'A-Z' 'a-z' | cut -c1-40 | sed -E 's/[^a-z0-9._-]/-/g; s/^[^a-z0-9]+//; s/[^a-z0-9]+$//'; }
default_name() { tr -d '[:space:]' 2>/dev/null < "$root/default"; }
names() { for d in "$models"/*/; do [ -f "$d/config" ] && basename "$d"; done; }
load() {
  name=$1; entry="$models/$name"; cfg="$entry/config"; key_file="$entry/key"; settings="$entry/settings.json"
  url=$(get "$cfg" url); page=$(get "$cfg" page); model=$(get "$cfg" model); context=$(get "$cfg" context); context=${context:-200000}
  tunnel=$(get "$cfg" tunnel); rport_user=$(get "$cfg" rport_user); secret=$(get "$cfg" secret)
  trusted=$(get "$cfg" trusted) # the server that accepted the key
}
save() { mkdir -p "$entry" && printf 'url=%s\npage=%s\nmodel=%s\ncontext=%s\ntunnel=%s\nrport_user=%s\nsecret=%s\ntrusted=%s\n' "$url" "$page" "$model" "$context" "$tunnel" "$rport_user" "$secret" "$trusted" > "$cfg"; }
known() { # stops when there is no such model
  matches "$1" "^$NAME\$" && [ -f "$models/$1/config" ] && return
  if [ -n "$(names)" ]; then say "There is no model called '$1'. You have: $(names | tr '\n' ' ')"; else say "No model is set up yet. In your regular Claude Code, run /local-models:setup"; fi
  exit 1
}
fleet() { if [ -x "$HOME/.apra-fleet/bin/apra-fleet" ]; then echo "$HOME/.apra-fleet/bin/apra-fleet"; else command -v apra-fleet; fi; }

# Starts the tunnel through apra-fleet and sets url. Only an address on the server of the tunnel page counts.
start_tunnel() {
  [ -n "$tunnel" ] && [ -n "$rport_user" ] && [ -n "$page" ] || return 1
  if ! fleet > /dev/null || [ ! -f "$helper/main.mjs" ]; then say "The tunnel can't start by itself: apra-fleet is not installed, or /local-models:setup has to run again."; return 1; fi
  say "Starting your tunnel..."
  new=$("$(fleet)" workflow claude-local-tunnel "$name" < /dev/null | tr -d '\r' | sed -nE 's#^TUNNEL (https?://[A-Za-z0-9.-]+(:[0-9]{2,5})?)$#\1#p' | tail -1)
  [ -n "$new" ] && [ "$(server_of "$new")" = "$(server_of "$page")" ] || return 1
  case "$new" in https://*|http://127.0.0.1:*) url=$new;; *) return 1;; esac
}

ask_key() {
  while :; do
    printf "Paste your API key for '%s' (it stays hidden) and press Enter: " "$name" >&2
    IFS= read -rs key || [ -n "$key" ] || exit 1
    say; key=$(printf %s "$key" | tr -d '[:space:]')
    if [ ${#key} -ge 8 ]; then (umask 077; printf %s "$key" > "$key_file"); chmod 600 "$key_file"; return; fi
    say "That doesn't look like a key. Try again."
  done
}

# Prints the HTTP status (000 = no answer, tunnel-login = the tunnel itself wants a username and password). The key goes in through stdin, so it never shows in the process list.
check() { printf 'header = "Authorization: Bearer %s"\n' "$key" | curl -s -m 15 -K - -D - -o /dev/null -w '%{http_code}' "$url/v1/models" |
  awk 'tolower($0) ~ /^www-authenticate: *basic/ { basic = 1 } { last = $0 } END { print (last == "401" && basic) ? "tunnel-login" : last }'; }
tunnel_login="This tunnel has its own username and password, so your key can't reach the model server. Start a tunnel without them."

if [ "$1" = --install ]; then
  shift; add_path=; want=; want_model=
  for a in "$@"; do
    if [ "$a" = --add-path ]; then add_path=1; continue; fi
    matches "$a" "^(name=$NAME|url=(https://[A-Za-z0-9.-]+|http://(localhost|127\.0\.0\.1))(:[0-9]{2,5})?|page=https://[^[:space:]]+|model=[A-Za-z0-9_./:-]+|context=[0-9]{4,8}|tunnel=[A-Za-z0-9_.-]+:[0-9]{2,5}|rport_user=[A-Za-z0-9_.@+-]+|secret=[A-Za-z_][A-Za-z0-9_]*)\$" || { say "Not a valid setting: $a"; exit 1; }
    case "$a" in name=*) want=${a#*=};; model=*) want_model=${a#*=};; esac
  done
  mkdir -p "$root" "$bin" && chmod 700 "$root" && cp "$0" "$bin/claude-local" && chmod 755 "$bin/claude-local" || exit 1
  echo "Installed the claude-local command in $bin"
  case ":$PATH:" in *":$bin:"*) ;; *)
    if [ -n "$add_path" ]; then
      case "$SHELL" in *zsh) rc="$HOME/.zshrc";; *) rc="$HOME/.bashrc";; esac
      printf '\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$rc"
      echo "Added that folder to your PATH in $rc. Open a new terminal to use it."
    else echo "NOT ON PATH: run the install again with --add-path to add that folder to your shell profile."; fi;;
  esac
  # The first time, take over the settings and key of claude-qwen (plugin run-qwen), the older version of this command.
  old="$HOME/.claude-qwen/config"; old_model=$(get "$old" model)
  if [ -z "$(names)" ] && [ -n "$old_model" ] && [ -n "$(name_for "$old_model")" ]; then
    n=$(name_for "$old_model"); if [ -n "$want" ] && { [ -z "$want_model" ] || [ "$want_model" = "$old_model" ]; }; then n=$want; fi
    mkdir -p "$models/$n" && cp "$old" "$models/$n/config" && load "$n" && trusted=$(server_of "${url:-$page}") && save || exit 1
    if [ -f "$HOME/.qwen-key" ]; then (umask 077; cat "$HOME/.qwen-key" > "$key_file"); fi
    printf '%s\n' "$n" > "$root/default"
    echo "Copied your claude-qwen settings and key to the model '$n'. claude-qwen itself still works."
  fi
  # Which model do these settings belong to? The name, else the same model, else a new one named after the model.
  if [ -z "$want" ] && [ -n "$want_model" ]; then
    for n in $(default_name) $(names); do if [ "$(get "$models/$n/config" model)" = "$want_model" ]; then want=$n; break; fi; done
    [ -n "$want" ] || want=$(name_for "$want_model")
  fi
  [ -n "$want" ] || want=$(default_name)
  if [ -z "$want" ]; then echo "MODEL NOT SET: run the install again with model=MODEL."; exit 1; fi
  load "$want"; before=$(server_of "$page"); given_url=
  for a in "$@"; do
    case "$a" in url=*) url=${a#*=}; given_url=1;; page=*) page=${a#*=};; model=*) model=${a#*=};; context=*) context=${a#*=};;
      tunnel=*) tunnel=${a#*=};; rport_user=*) rport_user=${a#*=};; secret=*) secret=${a#*=};; esac
  done
  if [ -z "$model" ]; then echo "MODEL NOT SET: run the install again with model=MODEL."; exit 1; fi
  [ -n "$given_url" ] || [ "$(server_of "$page")" = "$before" ] || url= # an address on the old server is no use now
  save || exit 1
  [ -n "$(default_name)" ] && [ -f "$models/$(default_name)/config" ] || printf '%s\n' "$name" > "$root/default"
  if [ "$(default_name)" = "$name" ]; then echo "Model '$name' is ready to use: claude-local"; else echo "Model '$name' is ready to use: claude-local --use $name"; fi
  if [ -n "$tunnel" ]; then
    if ! fleet > /dev/null; then echo "APRA-FLEET NOT FOUND: the tunnel has to be started by hand."
    elif [ -z "$rport_user" ] || [ -z "$page" ]; then echo "TUNNEL NOT SET: to start it automatically, run the install again with rport_user=NAME and page=URL."
    else
      mkdir -p "$helper" && cp "$(dirname "$0")/claude-local-tunnel.mjs" "$helper/main.mjs" &&
        printf '{"name":"claude-local-tunnel","entry":"main.mjs","description":"Starts the tunnel for claude-local"}\n' > "$helper/workflow.json" || exit 1
      echo "The tunnel starts automatically, with the RPort token saved in apra-fleet as ${secret:-RPORT_API_TOKEN}"
    fi
  fi
  exit 0
fi

if [ "$1" = --list ]; then
  [ -n "$(names)" ] || known ''
  for n in $(names); do printf '%s %s  (%s)\n' "$([ "$n" = "$(default_name)" ] && echo '*' || echo ' ')" "$n" "$(get "$models/$n/config" model)"; done
  echo "* = default. Another one: claude-local --use NAME"; exit 0
fi
if [ "$1" = --default ]; then known "$2"; printf '%s\n' "$2" > "$root/default"; echo "claude-local now starts '$2'."; exit 0; fi
if [ "$1" = --use ]; then known "$2"; load "$2"; shift 2; else n=$(default_name); known "$n"; load "$n"; fi

if [ $# -eq 1 ] && [ "$1" = --status ]; then
  key=$(tr -d '[:space:]' 2>/dev/null < "$key_file")
  echo "name:    $name"
  echo "server:  ${url:-not set}"
  echo "model:   ${model:-not set} (context $context)"
  if [ -n "$key" ]; then echo "key:     saved"; else echo "key:     not saved"; fi
  if [ -n "$tunnel" ] && [ -n "$rport_user" ] && [ -f "$helper/main.mjs" ]; then echo "tunnel:  starts automatically (RPort token: ${secret:-RPORT_API_TOKEN})"; elif [ -n "$page" ]; then echo "tunnel:  started by hand"; else echo "tunnel:  none set up"; fi
  [ -n "$url" ] && [ -n "$key" ] || exit 1
  if [ -n "$trusted" ] && [ "$(server_of "$url")" != "$trusted" ]; then echo "connection: not tested, because this server is new for your key. Run claude-local in a normal terminal."; exit 1; fi
  s=$(check)
  case "$s" in
    200) echo "connection: ready"; exit 0;;
    401) echo "connection: key not accepted";;
    tunnel-login) echo "connection: $tunnel_login";;
    000) echo "connection: no answer (tunnel closed, or your IP address changed)";;
    502|503) echo "connection: the model server is restarting";;
    *) echo "connection: unexpected answer: HTTP $s";;
  esac
  exit 1
fi

if [ -n "$CLAUDECODE" ]; then say "claude-local does not work from inside another Claude session. Use a normal terminal window."; exit 1; fi
for a in "$@"; do case "$a" in --) break;; --settings|--settings=*) say "claude-local passes its own --settings file to Claude Code, so it can't take another one."; exit 1;; --use) say "Put --use NAME first: claude-local --use NAME ..."; exit 1;; esac; done
key=$(tr -d '[:space:]' 2>/dev/null < "$key_file")
[ ${#key} -ge 8 ] || ask_key # never start without a key
[ -n "$trusted" ] || trusted=$(server_of "$page")
ask=; [ -n "$url" ] || ask=1
auto=1 # one automatic start per run
while :; do
  if [ -n "$ask" ] && [ -n "$auto" ]; then auto=; if start_tunnel; then ask=; fi; fi
  if [ -n "$ask" ]; then
    server=$(server_of "${url:-$page}")
    say; if [ -n "$page" ]; then say "Start your tunnel to the model server:"; say "  $page"; else say "Start your tunnel to the model server."; fi
    printf 'Paste its https:// address%s: ' "${server:+, or just the port number}" >&2
    IFS= read -r in || [ -n "$in" ] || exit 1
    in=$(printf %s "$in" | tr -d '[:space:]')
    if [ -n "$server" ] && matches "$in" '^[0-9]{2,5}$'; then
      case "$url" in http://*) in="http://$server:$in";; *) in="https://$server:$in";; esac
    fi
    if ! matches "$in" '^(https://[A-Za-z0-9.-]+(:[0-9]{2,5})?|http://(localhost|127\.0\.0\.1)(:[0-9]{2,5})?)(/.*)?$'; then
      case "$in" in http://*) say "That address is not encrypted. Use one that starts with https://";; *) say "That is not a tunnel address.";; esac
      continue
    fi
    url=$(printf %s "$in" | sed -E 's#^(https?://[^/]+).*#\1#')
  fi
  ask=
  if [ -n "$trusted" ] && [ "$(server_of "$url")" != "$trusted" ]; then
    printf 'This is a different server (%s, not %s). Your key will be sent to it. Continue? [y/N] ' "$(server_of "$url")" "$trusted" >&2
    IFS= read -r yes; case "$yes" in y*|Y*) trusted=$(server_of "$url");; *) url=; ask=1; [ -n "$yes" ] || exit 1; continue;; esac
  fi
  case "$(check)" in
    200) break;;
    401) say "Your key was not accepted. Check it, or ask for a new one."; ask_key;;
    tunnel-login) say "$tunnel_login"; ask=1;;
    502|503) say "The tunnel works, but the model server is restarting. Try again in a few minutes."; exit 1;;
    *) say "No usable answer from $url. The tunnel may have closed, or your IP address may have changed."; ask=1;;
  esac
done
trusted=$(server_of "$url"); save

for v in $(env | sed -nE 's/^(ANTHROPIC_[A-Z0-9_]+|CLAUDE_CODE_OAUTH_TOKEN)=.*/\1/p'); do unset "$v"; done
big=; [ "$context" -gt 200000 ] && big='[1m]'
export ANTHROPIC_BASE_URL="$url" ANTHROPIC_AUTH_TOKEN="$key"
export ANTHROPIC_DEFAULT_OPUS_MODEL="$model$big" ANTHROPIC_DEFAULT_SONNET_MODEL="$model$big" ANTHROPIC_DEFAULT_HAIKU_MODEL="$model"
export CLAUDE_CODE_AUTO_COMPACT_WINDOW=$((context * 8 / 10)) CLAUDE_CODE_EFFORT_LEVEL=high CLAUDE_CODE_ATTRIBUTION_HEADER=0
export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 API_TIMEOUT_MS=3000000

# A settings file given on the command line wins over the settings of the project folder and of the user, so those can't
# switch to another server, key or cloud provider. Environment variables alone would not prevent that.
json() { printf '"%s"' "$(printf %s "$1" | sed 's/\\/\\\\/g; s/"/\\"/g')"; }
write_settings() {
  printf '{"apiKeyHelper":"","env":{"CLAUDE_CODE_OAUTH_TOKEN":"",'
  for v in API_KEY CUSTOM_HEADERS; do printf '"ANTHROPIC_%s":"",' "$v"; done
  for v in ANTHROPIC_AWS ANTHROPIC_GOOGLE_CLOUD BEDROCK FOUNDRY GATEWAY_AUTH MANTLE VERTEX; do printf '"CLAUDE_CODE_USE_%s":"",' "$v"; done
  for v in ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_HAIKU_MODEL CLAUDE_CODE_AUTO_COMPACT_WINDOW; do
    printf '"%s":%s,' "$v" "$(json "${!v}")"
  done
  printf '"CLAUDE_CODE_ATTRIBUTION_HEADER":"0"}}\n'
}
(umask 077; write_settings > "$settings.$$") && mv -f "$settings.$$" "$settings" || { say "Could not write $settings"; exit 1; }
exec claude --settings "$settings" "$@"
