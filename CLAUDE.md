# CLAUDE.md — OpenPrawn (OpenClaw Elixir Rewrite)

## Project Overview

OpenPrawn is an Elixir/OTP rewrite of [OpenClaw](https://github.com/openclaw/openclaw) — a personal AI assistant gateway. It leverages OTP supervision trees, process isolation, and message passing for a robust multi-provider LLM gateway with native chat adapters for all major channels.

**Implementation plan:** `ai_vault/2026-03-19-openclaw-elixir-implementation-plan.md`

## Phase Tracker

| Phase | Description | Status |
|-------|-------------|--------|
| **Phase 1** | Project Scaffold & Core OTP Skeleton | **← CURRENT** |
| Phase 2 | LLM Provider Layer (Multi-Provider) | Not started |
| Phase 3 | Skill System (OpenClaw Compatible) | Not started |
| Phase 4 | Session & Agent Runtime | Not started |
| Phase 5a | WebChat Adapter (LiveView) | Not started |
| Phase 5b | LINE + Telegram Adapters | Not started |
| Phase 5c | Slack + Discord Adapters | Not started |
| Phase 5d | WhatsApp + Remaining Adapters | Not started |
| Phase 6 | Device Nodes | Not started |
| Phase 7 | CLI | Not started |
| Phase 8 | Security & Pairing | Not started |

> **Update this table** as each phase completes. Move the `← CURRENT` marker to the active phase.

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
```

## Architecture

The app module is `OpenPrawn` (web: `OpenPrawnWeb`). The target supervision tree:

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
└── OpenPrawn.LLM.PoolSupervisor   (DynamicSupervisor — provider connections)
```

## Key Design Decisions

1. **Compatible consumer** of OpenClaw ecosystem — reads `SKILL.md` bundles, installs from ClawHub, same loading precedence and gating logic
2. **All native Elixir adapters** — no JS bridge processes; WhatsApp uses official Cloud API
3. **Multi-provider LLM** from day one via `Provider` behaviour
4. **HTTP client:** Always use `Req` (already included). Never HTTPoison/Tesla/httpc
5. **Phase-by-phase implementation** — each phase is a self-contained unit of work. Refer to the implementation plan for detailed specs per phase

## Key Dependencies

| Package | Purpose |
|---------|---------|
| `phoenix` | Web framework, channels, LiveView |
| `ecto_sqlite3` | SQLite persistence |
| `req` | HTTP client for all APIs |
| `jason` | JSON encoding/decoding |
| `yaml_elixir` | SKILL.md frontmatter parsing (add in Phase 3) |
| `mint_web_socket` / `fresh` | WebSocket clients for Slack/Discord (add in Phase 5c) |
| `file_system` | Watching skill/config dirs for changes (add in Phase 1) |

## Naming Convention

The implementation plan uses `OpenClaw` as the module prefix. This project uses **`OpenPrawn`** / **`OpenPrawnWeb`** instead. Always translate accordingly when following the plan.
