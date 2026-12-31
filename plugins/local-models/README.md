# local-models

Gives you the `claude-local` command, which runs Claude Code on a model server of your own: Qwen, or any other model behind an Anthropic-compatible API. Your regular Claude does the setup; then you use the command in any terminal. Your normal `claude` command does not change.

"Local" means that the model runs on your own server, not that it runs on this computer.

Needs `claude` on PATH. macOS and Linux also need `curl`. Works in Windows cmd, PowerShell and Git Bash, and in bash and zsh.

## Get started

1. In Claude Code:

   ```
   /plugin marketplace add Apra-Labs/agent-marketplace
   /plugin install local-models@apra
   ```

2. Paste the setup line you got from the person who runs your server, for example:

   ```
   /local-models:setup name=big model=my-model context=400000 page=https://tunnels.example.com/my-server
   ```

3. Open a normal terminal in your project folder and run `claude-local`. It asks for what it needs, such as your key, and remembers it.

If the connection breaks, quit and run `claude-local --continue` in the same folder: your conversation goes on. (Plain `claude --resume` would use your normal Claude account.) After updating the plugin, run `/local-models:setup` again.

**Coming from `claude-qwen` (run-qwen)?** The first setup copies its settings and key. `claude-qwen` keeps working until you remove it.

## Several models

Run the setup line of each model once. The first one is the default.

| Command | What it does |
|---|---|
| `claude-local` | Starts Claude Code on the default model |
| `claude-local --use NAME` | Starts it on another model. `--use NAME` comes first, then any normal `claude` options. |
| `claude-local --list` | Shows your models |
| `claude-local --default NAME` | Changes the default |
| `claude-local --status` | Shows the setup and tests the connection. Works with `--use NAME` too. |

To remove a model, delete its folder in `~/.claude-local/models`.

## Start the tunnel automatically

With [apra-fleet](https://github.com/Apra-Labs/apra-fleet) on your computer, `claude-local` starts your RPort tunnel itself when it is closed. No AI is involved.

1. Your setup line needs `tunnel=`. Setup then asks for your RPort user name.
2. Create an RPort token with read+write access, and save it once in your own terminal:

   ```
   apra-fleet secret --set RPORT_API_TOKEN --allow
   ```

Use exactly this name, so that it is the same for everyone. If your token already has another name, add `secret=THAT_NAME` to the setup line.

The tunnel is open only to your own IP address, closes after 60 idle minutes and never stays open longer than 12 hours. An open tunnel of yours is used again. The token stays in apra-fleet. If anything is missing, `claude-local` says what, and asks for the address instead.

## Your keys

- Claude never sees them: you type them into `claude-local` in your own terminal, hidden. Don't paste them in chat.
- Each model has its own key, in `~/.claude-local/models/NAME/key`. It is copied to `settings.json` beside it when you start `claude-local`.
- `claude-local` remembers which server accepted a key, and asks before it sends the key to another one. Settings in a project folder can't change the server, the key or the cloud provider.
- It doesn't start without a key. It uses Claude Code's `--settings` option for this, so you can't pass your own.
- Only `https://` addresses are accepted, except on your own machine (`http://localhost`).

## For the person who runs the server

The server must speak the Anthropic Messages API, answer `GET /v1/models`, and accept the key as `Authorization: Bearer`. Behind a proxy, don't add basic authentication: it uses the same header.

Send your team one setup line per model, privately, with:

| Setting | Meaning |
|---|---|
| `model` | The model name the server expects. Required. |
| `name` | A short name for `--use`, in lower case. Without it, the name comes from the model. |
| `context` | The server's context length in tokens (default 200000). Claude Code compacts at 80% of it. |
| `url` | The server's address, if it is always the same. No path. |
| `page` | The web page where people start their tunnel. Optional. |
| `tunnel` | The RPort client id and port of the model server, as `CLIENT:PORT`, to start tunnels automatically. Optional; needs `page` on the RPort server. |

Send each key separately, never in the setup line.

## Tests

`npm test` at the repo root runs the tests against a fake server and a fake `claude`, in a temporary home folder. The PowerShell tests run on Windows only.
