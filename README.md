# OpenPrawn

A personal AI assistant gateway built with Elixir/OTP. Multi-provider LLM support, native chat adapters for all major channels, and a SKILL.md-based skill system.

## Quick Start

```bash
# Install deps, create DB, build assets
mix setup

# Start the server
mix phx.server
```

Visit [localhost:4000/chat](http://localhost:4000/chat) to open the WebChat UI.

## Configuration

Generate the default config file:

```bash
mix prawn init
```

This creates `~/.open_prawn/open_prawn.json` and `~/.open_prawn/skills/`. Open the config file and fill in your API keys:

```bash
# macOS
open ~/.open_prawn/open_prawn.json

# or with any editor
$EDITOR ~/.open_prawn/open_prawn.json
```

The config includes sections for LLM providers, chat adapters, and skills. At minimum, set one provider API key:

```json
{
  "llm": {
    "defaultProvider": "anthropic"
  },
  "providers": {
    "anthropic": { "apiKey": "sk-ant-..." },
    "openai": { "apiKey": "sk-..." },
    "ollama": { "baseUrl": "http://localhost:11434" },
    "openrouter": { "apiKey": "sk-or-..." }
  }
}
```

You can also set API keys via environment variables instead:

```bash
export ANTHROPIC_API_KEY=sk-ant-...
# or
export OPENAI_API_KEY=sk-...
```

Environment variables take precedence over the config file.

## CLI

```bash
mix prawn start              # Start the gateway
mix prawn status             # Show active sessions, nodes, skills
mix prawn config             # Print current config
mix prawn msg webchat "hi"   # Send a message via CLI

mix prawn skill list         # List loaded skills
mix prawn skill install <slug>
mix prawn skill search <query>
mix prawn skill update --all
```

## Chat Adapters

### Built-in (no external deps)

| Adapter | Access |
|---------|--------|
| WebChat | [localhost:4000/chat](http://localhost:4000/chat) (LiveView) |

### Webhook-based

Configure the adapter credentials, then point the platform's webhook URL to your server.

| Adapter | Env Vars | Webhook Path |
|---------|----------|--------------|
| LINE | `LINE_CHANNEL_ACCESS_TOKEN`, `LINE_CHANNEL_SECRET` | `POST /webhook/line` |
| Telegram | `TELEGRAM_BOT_TOKEN` | `POST /webhook/telegram` |
| Slack | `SLACK_BOT_TOKEN`, `SLACK_APP_TOKEN` | `POST /webhook/slack` |
| Discord | `DISCORD_BOT_TOKEN` | `POST /webhook/discord` |
| WhatsApp | `WHATSAPP_ACCESS_TOKEN`, `WHATSAPP_PHONE_NUMBER_ID` | `POST /webhook/whatsapp` |

### Auto-connecting

These adapters connect on boot when credentials are configured.

| Adapter | Env Vars | Notes |
|---------|----------|-------|
| Signal | `SIGNAL_ACCOUNT` | Requires `signal-cli` installed |
| iMessage | — | macOS only, needs Messages.app access |
| Matrix | `MATRIX_HOMESERVER`, `MATRIX_ACCESS_TOKEN`, `MATRIX_USER_ID` | Syncs via Client-Server API |
| IRC | Config in `open_prawn.json` | `server`, `port`, `nick`, `channels` |

## Skills

Drop a `SKILL.md` file (YAML frontmatter + markdown body) into any of these directories:

1. `./skills/` — workspace-level (highest priority)
2. `~/.open_prawn/skills/` — managed/global
3. `priv/skills/` — bundled with the app

Or install from ClawHub: `mix prawn skill install <slug>`

Skills are loaded on boot and their instructions are injected into the system prompt automatically.

## Device Nodes

Remote devices (macOS, iOS, Android) connect via WebSocket:

```
ws://localhost:4000/node/websocket?token=<device_token>
```

Join the `node:<node_id>` channel with `device_type` and `capabilities` in the payload. The gateway can then dispatch `node.invoke` tool calls to connected devices.

## Development

```bash
mix test                          # Run tests
mix test --failed                 # Re-run failed tests
mix format                        # Format code
mix precommit                     # Compile + format + test
```
