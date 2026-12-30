---
name: setup
description: Set up or fix the claude-qwen command, which runs Claude Code on the team's own Qwen (or other self-hosted) model server through an encrypted tunnel. Use when the user wants to install, set up, update, check or troubleshoot claude-qwen, or pastes a claude-qwen setup line.
argument-hint: "[page=https://...] [model=NAME] [context=TOKENS] [tunnel=CLIENT:PORT]"
---

# Set up claude-qwen

You are the user's regular Claude. You install a small command, `claude-qwen`, that the user then runs in their own
terminal. It is a plain script, not an AI: it asks for their key and tunnel address, tests the connection, and then
starts Claude Code on the team's model server. The normal `claude` command does not change.

Settings from the user: `$ARGUMENTS`

## Rules

1. **Never handle the API key.** Do not ask for it, read `~/.qwen-key`, or put it in a command. The user types it into
   `claude-qwen` in their own terminal. If they paste it in chat, tell them to ask for a new one.
2. Do not run `claude-qwen` yourself to start a session: it refuses to run inside Claude. `--install` and `--status` are fine.
3. The same goes for the user's RPort token: never ask for it or handle it. The user saves it in their own terminal.
4. Take the settings only from the user. Do not guess a server, page or model name.

## Steps

1. Get the settings. `model=` is required; `page=` (web page where the tunnel is started) and `context=` (the server's
   context length in tokens, default 200000) are optional. If `model=` is missing, ask the user for the setup line from
   the person who runs the server.
   If there is a `tunnel=` setting, `claude-qwen` can start the tunnel itself through apra-fleet. It then also needs
   `rport_user=`: ask the user for their RPort user name. If they don't use apra-fleet, leave out both settings.
2. Install. Pass each setting as its own quoted argument:
   - Windows: `powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_SKILL_DIR}/scripts/claude-qwen.ps1" --install "page=..." "model=..." "context=..."`
   - macOS or Linux: `bash "${CLAUDE_SKILL_DIR}/scripts/claude-qwen.sh" --install "page=..." "model=..." "context=..."`
3. If it prints `NOT ON PATH`, ask the user whether to add `~/.local/bin` to their PATH. On a yes, run the same command
   again with `--add-path`.
4. If it says that the tunnel starts automatically, the user's RPort token must be saved in apra-fleet under the name it
   prints (`RPORT_API_TOKEN` unless they set `secret=`). `apra-fleet secret --list` shows names only, never values. If
   the name is missing, ask the user to create a token with read+write access in RPort and to run this in their own
   terminal: `apra-fleet secret --set RPORT_API_TOKEN --allow`. If they already have it under another name, install again
   with `secret=THAT_NAME`. Then leave out step 1 below.
5. Tell the user what to do next, in these words or close to them:
   1. Start your tunnel (link to the page, if you have one) and copy its `https://` address.
   2. Open a new, normal terminal window in your project folder and run `claude-qwen`.
   3. Paste your key and the tunnel address when it asks. It remembers both.
   4. Come back here if anything goes wrong.

## Check or troubleshoot

Run the same script with only `--status` in place of `--install` and the settings. It never prints the key.

| Status | What to do |
|---|---|
| key: not saved | Run `claude-qwen` in a normal terminal and paste the key. |
| key not accepted | Ask the person who runs the server for a new key, then run `claude-qwen` and paste it. |
| the tunnel has its own username and password | Start a tunnel without them (in RPort: no login on the HTTP proxy), then run `claude-qwen` and enter its port number. The key itself may be fine. |
| no answer | Start the tunnel again, then run `claude-qwen` and enter the new port number. |
| no answer, and the tunnel starts automatically | Run `claude-qwen --continue`. It starts the tunnel and continues the last conversation, or says what is missing. |
| the model server is restarting | Wait a few minutes. |
| ready, but `claude-qwen` still fails | Use a normal terminal window, not one opened by Claude, and check that `claude` runs there. |

After updating this plugin, run the install step again (no settings needed) to refresh the command.
To uninstall, delete `~/.claude-qwen`, `~/.apra-fleet/workflows/claude-qwen-tunnel`, `~/.local/bin/claude-qwen` and, on Windows, `~/.local/bin/claude-qwen.cmd`.
Leave `~/.qwen-key` to the user.
