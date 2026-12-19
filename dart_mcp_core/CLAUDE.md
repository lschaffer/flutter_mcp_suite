# CLAUDE.md — `dart_mcp_core`

Quick reference for Claude Code working in or integrating `dart_mcp_core` (`^1.5.30`).

- Full agent guide: [AGENTS.md](AGENTS.md)
- Detailed Agent Skill: [skills/dart-mcp-core/SKILL.md](skills/dart-mcp-core/SKILL.md)

## Quick Integration

```dart
import 'package:dart_mcp_core/dart_mcp_core.dart';

const config = LlmConfig(
  provider: LlmProvider.openai,
  model: 'gpt-5.2',
  apiKey: 'YOUR_API_KEY',
);
final resp = await LLMService.generate(
  config: config,
  messages: [ChatMessage.user('Hello!')],
  tools: const [],
);
```

## Critical Pitfalls

- **WASM-ready**: Never add `dart:io` or `universal_io` to `lib/src/llm/llm_service.dart`, `lib/src/claude_code/claude_code_protocol.dart`, or `lib/src/claude_code/claude_code_service_stub.dart`.
- **Embedded delegates**: Do not import `llamadart`. Wire via `LLMService.embeddedHandler` / `embeddedStreamHandler`.
- **Claude Code CLI (`LlmProvider.claudeCode`)**:
  - Windows: `_preferNativeWindowsBinary` resolves `node_modules\@anthropic-ai\claude-code\bin\claude.exe` over `claude.cmd`.
  - Stateless `runCompletionStream` uses `--safe-mode --tools "" --strict-mcp-config --no-session-persistence --permission-prompts none --disable-slash-commands --system-prompt-file <tmp>` with `Directory.systemTemp` cwd so workspace `AGENTS.md`/`CLAUDE.md` never leak into `LLMService`.
- **Hypura streaming**: `[Hypura]` lines in `delta.reasoning_content` emit on `LLMStreamChunk.statusMessage` without setting `hadReasoning = true`.
- **Anthropic SDK**: Avoid `block.map(...)`; use type checks (`is anthropic.TextBlock`).

## Verify

```powershell
dart analyze
dart test
```
