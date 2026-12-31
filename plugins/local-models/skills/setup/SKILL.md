---
name: setup
description: Set up or fix the claude-local command, which runs Claude Code on the user's or team's own model server (Qwen or any other self-hosted model). Use when the user wants to install, set up, update, check or troubleshoot claude-local, add another local model to it, move from claude-qwen to it, or pastes a claude-local setup line.
argument-hint: "model=MODEL [name=NAME] [context=TOKENS] [url=https://...] [page=https://...] [tunnel=CLIENT:PORT]"
---

# Set up claude-local

You are the user's regular Claude. You install a small command, `claude-local`, that the user then runs in their own
terminal. It is a plain script, not an AI: it asks for their key and, if needed, the tunnel address, tests the
connection, and then starts Claude Code on their model server. The normal `claude` command does not change.

Settings from the user: `$ARGUMENTS`

## Rules

1. **Never handle an API key.** Do not ask for it, read a `key` or `settings.json` file in `~/.claude-local`, or put it in a
   command. The user types it into `claude-local` in their own terminal. If they paste it in chat, tell them to ask for a new one.
2. Do not run `claude-local` yourself to start a session: it refuses to run inside Claude. `--install`, `--status`, `--list` and `--default` are fine.
3. The same goes for the user's RPort token: never ask for it or handle it. The user saves it in their own terminal.
4. Take the settings only from the user. Do not guess a server, page or model name.

## Steps

1. Get the settings. `model=` is required, unless the user already has `claude-qwen`: then its settings are copied.
   If it is missing, ask for the setup line from the person who runs the server. Optional: `name=` (short name, lower
   case), `context=` (context length in tokens, default 200000), `url=` (a server address that never changes) and
   `page=` (web page where the tunnel is started).
   If there is a `tunnel=` setting, `claude-local` can start the tunnel itself through apra-fleet. It then also needs
   `rport_user=`: ask the user for their RPort user name. If they don't use apra-fleet, leave out both settings.
2. Install. Pass each setting as its own quoted argument:
   - Windows: `powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_SKILL_DIR}/scripts/claude-local.ps1" --install "name=..." "model=..." "context=..."`
   - macOS or Linux: `bash "${CLAUDE_SKILL_DIR}/scripts/claude-local.sh" --install "name=..." "model=..." "context=..."`
   Run it once per model. A model that is already there is updated.
3. If it prints `NOT ON PATH`, ask the user whether to add `~/.local/bin` to their PATH. On a yes, run the same command
   again with `--add-path`.
4. If it says that the tunnel starts automatically, the user's RPort token must be saved in apra-fleet under the name it
   prints (`RPORT_API_TOKEN` unless they set `secret=`). `apra-fleet secret --list` shows names only, never values. If
   the name is missing, ask the user to create a token with read+write access in RPort and to run this in their own
   terminal: `apra-fleet secret --set RPORT_API_TOKEN --allow`. If they already have it under another name, install again
   with `secret=THAT_NAME`.
5. Tell the user what to do next:
   1. Only if the tunnel does not start automatically and there is no `url=`: start your tunnel (link to the page, if you have one) and copy its `https://` address.
   2. Open a new, normal terminal window in your project folder and run the command that the install printed
      (`claude-local`, or `claude-local --use NAME`).
   3. Paste your key, and the tunnel address if it asks. It remembers both.
   4. Come back here if anything goes wrong.

## Check or troubleshoot

Run the same script with only `--status` (or `--use NAME --status`) in place of `--install` and the settings. It never
prints the key. `--list` shows the models.

| Status | What to do |
|---|---|
| key: not saved | Run `claude-local` in a normal terminal and paste the key. |
| key not accepted | Ask the person who runs the server for a new key, then run `claude-local` and paste it. |
| this server is new for your key | The address changed to another server. Ask the user whether they expect that. If so, they run `claude-local` and confirm it there. |
| the tunnel has its own username and password | Start a tunnel without them (in RPort: no login on the HTTP proxy), then run `claude-local` and enter its port number. The key itself may be fine. |
| no answer | Start the tunnel again, then run `claude-local` and enter the new port number. |
| no answer, and the tunnel starts automatically | Run `claude-local --continue`. It starts the tunnel and continues the last conversation, or says what is missing. |
| the model server is restarting | Wait a few minutes. |
| ready, but `claude-local` still fails | Use a normal terminal window, not one opened by Claude, and check that `claude` runs there. |

After updating this plugin, run the install step again (no settings needed) to refresh the command.
To remove one model, delete its folder in `~/.claude-local/models`. To uninstall, delete `~/.claude-local`,
`~/.apra-fleet/workflows/claude-local-tunnel`, `~/.local/bin/claude-local` and, on Windows, `~/.local/bin/claude-local.cmd`.
The `claude-local` folder holds the user's keys, so ask before you delete anything in it.
