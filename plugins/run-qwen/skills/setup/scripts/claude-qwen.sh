#!/usr/bin/env bash
# claude-qwen: run Claude Code on your team's own model server.
#   claude-qwen [claude arguments]                                 start Claude Code on the server
#   claude-qwen --status                                           show the setup and test the connection
#   claude-qwen.sh --install [--add-path] [page=URL] [model=NAME] [context=TOKENS]
#                  [tunnel=CLIENT:PORT] [rport_user=NAME] [secret=NAME]   start the tunnel automatically, through apra-fleet
# Settings: ~/.claude-qwen/config   Key: ~/.qwen-key   Same files as claude-qwen.ps1.
dir="$HOME/.claude-qwen"; bin="$HOME/.local/bin"; key_file="$HOME/.qwen-key"; cfg="$dir/config"; settings="$dir/settings.json"
say() { printf '%s\n' "$*" >&2; }
get() { sed -n "s/^$1=//p" "$cfg" 2>/dev/null | tr -d '\r' | tail -1; }
url=$(get url); page=$(get page); model=$(get model); context=$(get context); context=${context:-200000}
tunnel=$(get tunnel); rport_user=$(get rport_user); secret=$(get secret); helper="$HOME/.apra-fleet/workflows/claude-qwen-tunnel"
save() { mkdir -p "$dir" && printf 'url=%s\npage=%s\nmodel=%s\ncontext=%s\ntunnel=%s\nrport_user=%s\nsecret=%s\n' "$url" "$page" "$model" "$context" "$tunnel" "$rport_user" "$secret" > "$cfg"; }
server_of() { printf %s "$1" | sed -nE 's#^https?://([^/:]+).*#\1#p'; }
matches() { printf %s "$1" | grep -Eq "$2"; }

fleet() { if [ -x "$HOME/.apra-fleet/bin/apra-fleet" ]; then echo "$HOME/.apra-fleet/bin/apra-fleet"; else command -v apra-fleet; fi; }

# Starts the tunnel through apra-fleet and sets url. Only an address on the server of the tunnel page counts.
start_tunnel() {
  [ -n "$tunnel" ] && [ -n "$rport_user" ] && [ -n "$page" ] || return 1
  if ! fleet > /dev/null || [ ! -f "$helper/main.mjs" ]; then say "The tunnel can't start by itself: apra-fleet is not installed, or /run-qwen:setup has to run again."; return 1; fi
  say "Starting your tunnel..."
  new=$("$(fleet)" workflow claude-qwen-tunnel < /dev/null | tr -d '\r' | sed -nE 's#^TUNNEL (https?://[A-Za-z0-9.-]+(:[0-9]{2,5})?)$#\1#p' | tail -1)
  [ -n "$new" ] && [ "$(server_of "$new")" = "$(server_of "$page")" ] || return 1
  case "$new" in https://*|http://127.0.0.1:*) url=$new;; *) return 1;; esac
}

ask_key() {
  while :; do
    printf 'Paste your API key (it stays hidden) and press Enter: ' >&2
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
  shift; add_path=
  for a in "$@"; do
    if [ "$a" = --add-path ]; then add_path=1; continue; fi
    matches "$a" '^(page=https://[^[:space:]]+|model=[A-Za-z0-9_./:-]+|context=[0-9]{4,8}|tunnel=[A-Za-z0-9_.-]+:[0-9]{2,5}|rport_user=[A-Za-z0-9_.@+-]+|secret=[A-Za-z_][A-Za-z0-9_]*)$' || { say "Not a valid setting: $a"; exit 1; }
    case "$a" in page=*) page=${a#*=};; model=*) model=${a#*=};; context=*) context=${a#*=};;
      tunnel=*) tunnel=${a#*=};; rport_user=*) rport_user=${a#*=};; secret=*) secret=${a#*=};; esac
  done
  save && mkdir -p "$bin" && cp "$0" "$bin/claude-qwen" && chmod 755 "$bin/claude-qwen" || exit 1
  echo "Installed the claude-qwen command in $bin"
  case ":$PATH:" in *":$bin:"*) ;; *)
    if [ -n "$add_path" ]; then
      case "$SHELL" in *zsh) rc="$HOME/.zshrc";; *) rc="$HOME/.bashrc";; esac
      printf '\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$rc"
      echo "Added that folder to your PATH in $rc. Open a new terminal to use it."
    else echo "NOT ON PATH: run the install again with --add-path to add that folder to your shell profile."; fi;;
  esac
  if [ -n "$tunnel" ]; then
    if ! fleet > /dev/null; then echo "APRA-FLEET NOT FOUND: the tunnel has to be started by hand."
    elif [ -z "$rport_user" ] || [ -z "$page" ]; then echo "TUNNEL NOT SET: to start it automatically, run the install again with rport_user=NAME and page=URL."
    else
      mkdir -p "$helper" && cp "$(dirname "$0")/claude-qwen-tunnel.mjs" "$helper/main.mjs" &&
        printf '{"name":"claude-qwen-tunnel","entry":"main.mjs","description":"Starts the tunnel for claude-qwen"}\n' > "$helper/workflow.json" || exit 1
      echo "The tunnel starts automatically, with the RPort token saved in apra-fleet as ${secret:-RPORT_API_TOKEN}"
    fi
  fi
  [ -n "$model" ] || echo "MODEL NOT SET: run the install again with model=NAME."
  exit 0
fi

if [ $# -eq 1 ] && [ "$1" = --status ]; then
  key=$(tr -d '[:space:]' 2>/dev/null < "$key_file")
  echo "server:  ${url:-not set}"
  echo "model:   ${model:-not set} (context $context)"
  if [ -n "$key" ]; then echo "key:     saved"; else echo "key:     not saved"; fi
  if [ -n "$tunnel" ] && [ -n "$rport_user" ] && [ -f "$helper/main.mjs" ]; then echo "tunnel:  starts automatically (RPort token: ${secret:-RPORT_API_TOKEN})"; else echo "tunnel:  started by hand"; fi
  [ -n "$url" ] && [ -n "$key" ] || exit 1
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

if [ -n "$CLAUDECODE" ]; then say "claude-qwen does not work from inside another Claude session. Use a normal terminal window."; exit 1; fi
if [ -z "$model" ]; then say "The model name is not set. In your regular Claude Code, run /run-qwen:setup"; exit 1; fi
for a in "$@"; do case "$a" in --) break;; --settings|--settings=*) say "claude-qwen passes its own --settings file to Claude Code, so it can't take another one."; exit 1;; esac; done
key=$(tr -d '[:space:]' 2>/dev/null < "$key_file")
[ ${#key} -ge 8 ] || ask_key # never start without a key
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
    new=$(printf %s "$in" | sed -E 's#^(https?://[^/]+).*#\1#'); new_server=$(server_of "$new")
    if [ -n "$server" ] && [ "$new_server" != "$server" ]; then
      printf 'This is a different server (%s, not %s). Your key will be sent to it. Continue? [y/N] ' "$new_server" "$server" >&2
      IFS= read -r yes; case "$yes" in y*|Y*) ;; *) continue;; esac
    fi
    url=$new
  fi
  ask=
  case "$(check)" in
    200) break;;
    401) say "Your key was not accepted. Check it, or ask for a new one."; ask_key;;
    tunnel-login) say "$tunnel_login"; ask=1;;
    502|503) say "The tunnel works, but the model server is restarting. Try again in a few minutes."; exit 1;;
    *) say "No usable answer from $url. The tunnel may have closed, or your IP address may have changed."; ask=1;;
  esac
done
save

for v in $(env | sed -nE 's/^(ANTHROPIC_[A-Z0-9_]+)=.*/\1/p'); do unset "$v"; done
big=; [ "$context" -gt 200000 ] && big='[1m]'
export ANTHROPIC_BASE_URL="$url" ANTHROPIC_AUTH_TOKEN="$key"
export ANTHROPIC_DEFAULT_OPUS_MODEL="$model$big" ANTHROPIC_DEFAULT_SONNET_MODEL="$model$big" ANTHROPIC_DEFAULT_HAIKU_MODEL="$model"
export CLAUDE_CODE_AUTO_COMPACT_WINDOW=$((context * 8 / 10)) CLAUDE_CODE_EFFORT_LEVEL=high CLAUDE_CODE_ATTRIBUTION_HEADER=0
export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 API_TIMEOUT_MS=3000000

# A settings file given on the command line wins over the settings of the project folder and of the user, so those can't
# switch to another server, key or cloud provider. Environment variables alone would not prevent that.
json() { printf '"%s"' "$(printf %s "$1" | sed 's/\\/\\\\/g; s/"/\\"/g')"; }
write_settings() {
  printf '{"apiKeyHelper":"","env":{'
  for v in API_KEY CUSTOM_HEADERS; do printf '"ANTHROPIC_%s":"",' "$v"; done
  for v in ANTHROPIC_AWS ANTHROPIC_GOOGLE_CLOUD BEDROCK FOUNDRY GATEWAY_AUTH MANTLE VERTEX; do printf '"CLAUDE_CODE_USE_%s":"",' "$v"; done
  for v in ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_HAIKU_MODEL CLAUDE_CODE_AUTO_COMPACT_WINDOW; do
    printf '"%s":%s,' "$v" "$(json "${!v}")"
  done
  printf '"CLAUDE_CODE_ATTRIBUTION_HEADER":"0"}}\n'
}
(umask 077; write_settings > "$settings.$$") && mv -f "$settings.$$" "$settings" || { say "Could not write $settings"; exit 1; }
exec claude --settings "$settings" "$@"
