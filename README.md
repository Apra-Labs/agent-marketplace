# Apra Labs agent marketplace

Claude Code plugins from [Apra Labs](https://apralabs.com): skills, agents, hooks and MCP servers we use in our own engineering work.

## Install

```
/plugin marketplace add Apra-Labs/agent-marketplace
/plugin install <plugin>@apra
```

Update with `/plugin marketplace update apra`.

Some plugins need [apra-fleet](https://github.com/Apra-Labs/apra-fleet) (see **Needs** below). It is not installed from here: install it with its own installer ([instructions](https://github.com/Apra-Labs/apra-fleet/blob/main/docs/install.md)), which also brings fleet's own skills (`/fleet`, `/pm`, ...). Those plugins check the apra-fleet version when they run and tell you if it is missing or too old.

## Plugins

| Plugin | What it does | Needs |
|---|---|---|
| [bitbucket](plugins/bitbucket) | Bitbucket Cloud done right: REST and git authentication (API tokens with scopes, access tokens), repos and code, pull requests and reviews, pipelines and logs, deployments. The token never reaches the agent. | apra-fleet 0.4.4+ (MCP, with a local member), Node.js 18+, a Bitbucket API token with scopes or an access token |
| [fleet-kb](plugins/fleet-kb) | Makes interactive sessions use the apra-fleet knowledge bank well: at session start it states the session's KB scope (or warns that kb_* will fail in this folder) and adds short rules (recall once at task start, capture rarely and well, never promote); `/fleet-kb:kb` covers capture and the kb_* errors. No network calls, never touches tokens. Interim, until apra-fleet ships it built in. | apra-fleet 0.4.6+, Node.js 18+ |
| [github](plugins/github) | Supplements gh with what agents get wrong: explicit identity per repo (fleet secret, fleet GitHub App, gh login, App key), Discussions and a Discussions FAQ, PR review threads and valid inline comments, sub-issues and issue types, Actions failure triage. | Node.js 18+; apra-fleet optional |
| [password-gen](plugins/password-gen) | Strong random passwords the agent never sees: to your clipboard (auto-cleared), to your terminal clipboard over SSH (OSC 52), or piped by you into a secret store. | Node.js 18+ |
| [rport](plugins/rport) | Safe RPort (rportd/openrport) work: stored tunnels, revive, expiry bookkeeping, repointing apra-fleet members when a port changes; running reviewed library scripts on one client; explaining script run history. The API token never reaches the agent. | apra-fleet 0.4.4+ (MCP, with a local member), Node.js 18+ |
| [local-models](plugins/local-models) | Runs Claude Code on a model server of your own, through an encrypted tunnel if needed. Set up one or more models with `/local-models:setup`; then run `claude-local` in any terminal. Claude never sees the key. | `claude` on PATH; `curl` on macOS/Linux; a server with an Anthropic-compatible API |
| [run-qwen](plugins/run-qwen) | Older version of local-models, for one model. Runs Claude Code on your team's own Qwen (or other self-hosted) model server through an encrypted tunnel. Your regular Claude sets it up with `/run-qwen:setup`; then run `claude-qwen` in any terminal. Claude never sees the key. | `claude` on PATH; `curl` on macOS/Linux; a server with an Anthropic-compatible API |
| [stop-agents](plugins/stop-agents) | Stops Claude Code background agents with one command: `/stop-agents:stop` inside Claude (lists, asks, stops) or `stop-agents` from any terminal (cmd, PowerShell, bash, zsh). Never stops its own session; skips interactive sessions. | `claude` on PATH; bash version needs jq, python3 or python |

## Other agents

Skills follow the open [Agent Skills](https://agentskills.io) format, so the `SKILL.md` folders under `plugins/*/skills/` also work in Gemini CLI, OpenCode and other compatible agents. Copy the skill folder into that agent's skills directory. Plugin dependencies are not automatic outside Claude Code.

## Contributing

Each plugin's source lives in its folder here (tests in `plugins/<name>/tests/`; run `npm test` from the root). A plugin gets its own source repo only for a concrete reason (see CLAUDE.md rule 1); none does today. See [CLAUDE.md](CLAUDE.md) for the rules.
