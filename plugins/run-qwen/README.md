# run-qwen

Runs Claude Code on your team's own Qwen (or other self-hosted) model server. Your regular Claude does the setup and installs a command called `claude-qwen`; after that you use the `claude-qwen` command in any terminal. Your normal `claude` command does not change.

Needs `claude` on PATH. macOS and Linux also need `curl`. Works in Windows cmd, PowerShell and Git Bash, and in bash and zsh.

## Get started

1. In Claude Code:

   ```
   /plugin marketplace add Apra-Labs/agent-marketplace
   /plugin install run-qwen@apra
   ```

2. Paste the setup line you got from the person who runs your server, for example:

   ```
   /run-qwen:setup page=https://tunnels.example.com/my-server model=my-model context=400000
   ```

3. Start your tunnel, open a normal terminal in your project folder and run `claude-qwen`. It asks for your key and the tunnel address once, and remembers them.

If the tunnel closes, quit and run `claude-qwen --continue` in the same folder: it asks for the new address or port, and your conversation goes on. (Plain `claude --resume` would use your normal Claude account.) `claude-qwen --status` shows the setup and tests the connection. After updating the plugin, run `/run-qwen:setup` again.

## Start the tunnel automatically

With [apra-fleet](https://github.com/Apra-Labs/apra-fleet) on your computer, `claude-qwen` starts your RPort tunnel itself when it is closed. No AI is involved.

1. Your setup line needs `tunnel=`. Setup then asks for your RPort user name.
2. Create an RPort token with read+write access, and save it once in your own terminal:

   ```
   apra-fleet secret --set RPORT_API_TOKEN --allow
   ```

Use exactly this name, so that it is the same for everyone. If your token already has another name, add `secret=THAT_NAME` to the setup line.

The tunnel is open only to your own IP address, closes after 60 idle minutes and never stays open longer than 12 hours. An open tunnel of yours is used again. The token stays in apra-fleet. If anything is missing, `claude-qwen` says what, and asks for the address as before.

## Your key

- Claude never sees it: you type it into `claude-qwen` in your own terminal, and it is hidden. Don't paste it in chat.
- It is stored in `~/.qwen-key`, outside the plugin, and copied to `~/.claude-qwen/settings.json` when you start `claude-qwen`.
- It is sent only to the server you set up. `claude-qwen` asks before it uses a different one, and settings in a project folder can't change the server, the key or the cloud provider.
- `claude-qwen` doesn't start without a key. It uses Claude Code's `--settings` option for this, so you can't pass your own.
- Only `https://` addresses are accepted, except on your own machine (`http://localhost`), for example at the end of an SSH tunnel.

## For the person who runs the server

The server must speak the Anthropic Messages API, answer `GET /v1/models`, and accept the key as `Authorization: Bearer`. Behind a proxy, don't add basic authentication: it uses the same header.

Send your team one setup line, privately, with:

| Setting | Meaning |
|---|---|
| `model` | The model name the server expects. Required. |
| `page` | The web page where people start their tunnel. Optional. |
| `tunnel` | The RPort client id and port of the model server, as `CLIENT:PORT`, to start tunnels automatically. Optional; needs `page` on the RPort server. |
| `context` | The server's context length in tokens (default 200000). Claude Code compacts at 80% of it. |

Send each key separately, never in the setup line.

## Tests

`npm test` at the repo root runs `tests/run-qwen.test.mjs` against a fake server and a fake `claude`, in a temporary home folder. The PowerShell tests run on Windows only.
