# CLAUDE.md

Claude Code guide for the **`flutter_mcp_suite`** monorepo (`dart_mcp_core`, `flutter_ui_mcp_core`, `flutter_ui_mcp`, `flutter_ui_mcp_embedded`, `flutter_a2ui_mcp`).

Read [AGENTS.md](AGENTS.md) for the full engineering contract and package table.

## Package Guides & Auto-Discovered Skills

Each package ships its own `AGENTS.md`, `CLAUDE.md`, and `skills/<name>/SKILL.md` (published to `pub.dev`). Repo skills are mirrored in `.claude/skills/` for native Claude Code discovery:

- Umbrella router: `.claude/skills/flutter-mcp-suite/SKILL.md`
- `dart_mcp_core` (`^1.5.30`): [dart_mcp_core/CLAUDE.md](dart_mcp_core/CLAUDE.md) · `.claude/skills/dart-mcp-core/SKILL.md`
- `flutter_ui_mcp_core` (`^1.5.36`): [flutter_ui_mcp_core/CLAUDE.md](flutter_ui_mcp_core/CLAUDE.md) · `.claude/skills/flutter-ui-mcp-core/SKILL.md`
- `flutter_ui_mcp` (`^1.5.36`): [flutter_ui_mcp/CLAUDE.md](flutter_ui_mcp/CLAUDE.md) · `.claude/skills/flutter-ui-mcp/SKILL.md`
- `flutter_ui_mcp_embedded` (`^1.5.39`): [flutter_ui_mcp_embedded/CLAUDE.md](flutter_ui_mcp_embedded/CLAUDE.md) · `.claude/skills/flutter-ui-mcp-embedded/SKILL.md`
- `flutter_a2ui_mcp` (`^1.2.20`): [flutter_a2ui_mcp/CLAUDE.md](flutter_a2ui_mcp/CLAUDE.md) · `.claude/skills/flutter-a2ui-mcp/SKILL.md`

## Critical Rules

1. **Vanilla Flutter state only**: `ChangeNotifier`, `ValueNotifier`, `StatefulWidget`, `AnimatedBuilder`. No Riverpod/Bloc/MobX.
2. **Never clash `material_ui` and `flutter/material.dart`**: `flutter_ui_mcp_core`, `flutter_ui_mcp`, and `flutter_a2ui_mcp` re-export `package:material_ui/material_ui.dart` (`hide GlobalMaterialLocalizations`). Omit `package:flutter/material.dart` (or alias `as fm` if strictly required).
3. **100% WASM-ready**: No `universal_io`; isolate `dart:io` behind `if (dart.library.io)` conditional exports.
4. **Low-GPU spinners**: Prefer `SteppedThinkingSpinner` / `SteppedTypingIndicator` over `CircularProgressIndicator` during streaming or long waits.
5. **No native binary leaks into core**: Never import `llamadart` outside `flutter_ui_mcp_embedded`.
6. **Always pass `-s` / run `dart` & `flutter` sequentially on Windows**: Never run parallel Flutter analyze/test commands.
7. **Publish order**: `dart_mcp_core` → `flutter_ui_mcp_core` → (`flutter_ui_mcp`, `flutter_ui_mcp_embedded`, `flutter_a2ui_mcp`).

## Quick Verification Commands

```powershell
# Pure Dart core
Set-Location dart_mcp_core; dart analyze; dart test

# Shared UI core
Set-Location flutter_ui_mcp_core; flutter analyze --no-pub; flutter test --no-pub

# Classic UI widget
Set-Location flutter_ui_mcp; flutter analyze --no-pub

# Embedded GGUF engine
Set-Location flutter_ui_mcp_embedded; flutter analyze --no-pub

# Generative A2UI widget
Set-Location flutter_a2ui_mcp; flutter analyze --no-pub; flutter test --no-pub
```

## Recent Architecture Highlights

- **Local Claude Code CLI provider (`LlmProvider.claudeCode`)**: Desktop-only NDJSON subprocess engine in `dart_mcp_core/lib/src/claude_code/` with `ClaudeCodeConfigPanel` (auto-probes resolved model versions + `.claude/settings.local.json` rules) and `AgentInspector` Pro/Max 5h & 7d usage limits.
- **Stateless Claude Code completions**: `ClaudeCodeService.runCompletionStream` runs with `--safe-mode --tools "" --system-prompt-file <tmp>` and `Directory.systemTemp` cwd so workspace `AGENTS.md` / `CLAUDE.md` never leak into `LLMService` / `flutter_a2ui_mcp`.
- **Live Hypura prefill progress**: `[Hypura]` `delta.reasoning_content` lines flow via `LLMStreamChunk.statusMessage` → `PlaygroundController.streamingStatus` / `McpA2uiChatController.streamingStatus` → `ChatBubble`, `AgentInspector`, and the A2UI generating bar.
- **A2UI 1.0 Express surface safety**: `McpA2uiChatController` auto-remaps colliding `surface("main")` IDs across turns, sanitizes v1.0 `createSurface.components`, strips `<tool_call>` blocks, and logs `[A2UI Process Error]`.
