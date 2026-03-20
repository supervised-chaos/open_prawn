# CLAUDE.md — OpenPrawn

## Project Overview

OpenPrawn is an Elixir/OTP personal AI assistant gateway. It leverages OTP supervision trees, process isolation, and message passing for a robust multi-provider LLM gateway with native chat adapters for all major channels.

**Implementation plan:** `ai_vault/2026-03-19-openclaw-elixir-implementation-plan.md`

## Phase Tracker

| Phase | Description | Status |
|-------|-------------|--------|
| Phase 1 | Project Scaffold & Core OTP Skeleton | Done |
| Phase 2 | LLM Provider Layer (Multi-Provider) | Done |
| Phase 3 | Skill System | Done |
| Phase 4 | Session & Agent Runtime | Done |
| Phase 5a | WebChat Adapter (LiveView) | Done |
| Phase 5b | LINE + Telegram Adapters | Done |
| Phase 5c | Slack + Discord Adapters | Done |
| Phase 5d | WhatsApp + Remaining Adapters | Done |
| Phase 6 | Device Nodes | Done |
| Phase 7 | CLI | Done |
| Phase 8 | Security & Pairing | Done |

## Common Commands

```bash
mix setup              # Install deps, create/migrate DB
mix phx.server         # Start dev server at localhost:4000
mix test               # Run all tests
mix test path/to/test.exs           # Run single test file
mix test path/to/test.exs:42       # Run test at specific line
mix test --failed      # Re-run previously failed tests
mix precommit          # Pre-commit checks (compile, format, deps, tests)
mix format             # Format code
mix ecto.reset         # Reset database
mix open_prawn status  # Gateway status
mix open_prawn skill list  # List loaded skills
```

## Architecture

The app module is `OpenPrawn` (web: `OpenPrawnWeb`). The supervision tree:

```
OpenPrawn.Application
├── OpenPrawn.Registry              (Registry — process naming)
├── OpenPrawn.Repo                  (Ecto/SQLite)
├── OpenPrawnWeb.Endpoint           (Phoenix — WebSocket, LiveView, REST)
├── OpenPrawn.SessionSupervisor     (DynamicSupervisor)
├── OpenPrawn.AdapterSupervisor     (Supervisor, one_for_one)
├── OpenPrawn.NodeSupervisor        (DynamicSupervisor — device nodes)
├── OpenPrawn.ToolRouter            (GenServer — dispatches tool calls)
├── OpenPrawn.SkillRegistry         (GenServer — loaded skills index)
├── OpenPrawn.LLM.PoolSupervisor   (DynamicSupervisor — provider connections)
├── OpenPrawn.Security.Pairing      (GenServer — DM sender pairing)
└── Task.Supervisor                 (OpenPrawn.TaskSupervisor)
```

## Config

Config file: `~/.open_prawn/open_prawn.json`
Skills dir: `~/.open_prawn/skills/`
Paired senders: `~/.open_prawn/paired.json`

## Key Design Decisions

1. **Compatible consumer** of ClawHub ecosystem — reads `SKILL.md` bundles, installs from ClawHub, same loading precedence and gating logic
2. **All native Elixir adapters** — no JS bridge processes; WhatsApp uses official Cloud API
3. **Multi-provider LLM** from day one via `Provider` behaviour
4. **HTTP client:** Always use `Req` (already included). Never HTTPoison/Tesla/httpc
5. **SKILL.md metadata** uses `open_prawn` namespace (e.g. `open_prawn.requires`, `open_prawn.userInvocable`)

## Key Dependencies

| Package | Purpose |
|---------|---------|
| `phoenix` | Web framework, channels, LiveView |
| `ecto_sqlite3` | SQLite persistence |
| `req` | HTTP client for all APIs |
| `jason` | JSON encoding/decoding |
| `yaml_elixir` | SKILL.md frontmatter parsing |
