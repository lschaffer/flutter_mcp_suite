# CLAUDE.md — `flutter_ui_mcp_core`

Quick reference for Claude Code working in or integrating `flutter_ui_mcp_core` (`^1.5.36`).

- Full agent guide: [AGENTS.md](AGENTS.md)
- Detailed Agent Skill: [skills/flutter-ui-mcp-core/SKILL.md](skills/flutter-ui-mcp-core/SKILL.md)

## Critical Pitfalls

- **Never clash `material_ui` with `package:flutter/material.dart`**: Import only `package:flutter_ui_mcp_core/flutter_ui_mcp_core.dart` (or alias `material.dart` `as fm`).
- **Vanilla state only**: Use `ChangeNotifier`, `ValueNotifier`, `StatefulWidget`, `AnimatedBuilder`.
- **No `llamadart` import here**: Use `EmbeddedLlmRegistry` only.
- **WASM-safe**: Keep `lib/` free of `universal_io` and unconditional `dart:io`.
- **`ClaudeCodeConfigPanel` widget tests**: Always inject a fake `ClaudeCodeService` overriding `probeCli(...)` and `events`, because `initState` auto-probes the local CLI and will hang in FakeAsync if a real `Process` spawns.
- **External controllers**: `PlaygroundController` subscribes to `LLMService.addClaudeCodeEventListener` and exposes `updateStreamingStatus(String?)` so `McpA2uiChatController` mirrors live Claude usage and Hypura prefill progress into `AgentInspector`.

## Verify

```powershell
flutter analyze --no-pub
flutter test --no-pub
```
