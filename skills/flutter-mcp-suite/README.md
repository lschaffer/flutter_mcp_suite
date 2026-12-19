# Flutter MCP Suite Skill

Umbrella coding-agent skill (router + rules) for all 5 published `flutter_mcp_suite` packages:

- **`dart_mcp_core`** (`^1.5.30`) — pure-Dart headless core
- **`flutter_ui_mcp_core`** (`^1.5.36`) — shared UI widgets, controllers & services
- **`flutter_ui_mcp`** (`^1.5.36`) — drop-in AI agent & MCP chat widget
- **`flutter_ui_mcp_embedded`** (`^1.5.39`) — opt-in on-device GGUF engine (`llamadart`)
- **`flutter_a2ui_mcp`** (`^1.2.20`) — dynamic generative UI (A2UI 1.0, successor to deprecated `flutter_genui_mcp`)

## Compatibility

Works with **Claude Code** (`.claude/skills/`), **Cursor**, **GitHub Copilot**, **Codex CLI**, **Antigravity**, **Gemini CLI**, **TealKit Coder**, and any agent supporting the open `SKILL.md` specification.

## Usage

- In this monorepo, Claude Code automatically discovers mirrored skills in `.claude/skills/`.
- Downstream consumers installing any package from `pub.dev` also receive `<pkg>/AGENTS.md`, `<pkg>/CLAUDE.md`, and `<pkg>/skills/<name>/SKILL.md`.
