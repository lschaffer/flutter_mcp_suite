# AGENTS.md — `dart_mcp_core`

Pure-Dart, zero-Flutter, 100% WASM-ready core library for AI agent execution, direct LLM SDK adapters, MCP transports, OAuth/OIDC, evaluations, and desktop local Claude Code CLI integration.

- **Package**: `dart_mcp_core: ^1.5.30`
- **Import**: `import 'package:dart_mcp_core/dart_mcp_core.dart';`
- **Skill**: [skills/dart-mcp-core/SKILL.md](skills/dart-mcp-core/SKILL.md)
- **Claude Guide**: [CLAUDE.md](CLAUDE.md)

## Key APIs

- **LLM**: `LlmProvider` (`openai`, `openaiCompatible`, `mistral`, `claude`, `claudeCode`, `gemini`, `ollama`, `embedded`, `none`), `LlmConfig`, `LLMService` (`generate`, `generateStream`, `fetchModels`, `extractTextualToolCalls`), `LLMResponse` (`finishReason`, `hadReasoning`), `LLMStreamChunk` (`statusMessage` incl. Hypura `[Hypura]` prefill progress).
- **Hooks**: `embeddedHandler`, `embeddedStreamHandler`, `claudeCodeHandler`, `claudeCodeStreamHandler`, `addClaudeCodeEventListener`, `removeClaudeCodeEventListener`, `httpClientFactory`, `oauthService`.
- **Agents & Memory**: `McpAgentEngine`, `AgentPlan`, `AgentHook`, `DelegateTaskTool`, `ContextCompressor`, `WorkflowMemoryStore`, `ToolLoopGuard`.
- **MCP & Permissions**: `MultiMCPManager` (HTTP/SSE + desktop stdio), `McpLocalTool`, `ToolPermissionPolicy`, `PermissionMode` (`ask`, `acceptEdits`, `fullAuto`, `custom`), `ToolRiskLevel` (`read`, `write`, `delete`, `execute`, `network`).
- **Auth**: `AuthMethod`, `OAuthProviderConfig`, `OAuthService`, `FileTokenStore` / `InMemoryTokenStore`, conditional `AuthorizationCodeFlow`.
- **Claude Code CLI (desktop-only)**: `ClaudeCodeService` (stateful NDJSON + stateless `runCompletionStream`), `ClaudeModelOption.formattedLabel`, `ClaudeRateLimitInfo`, `ClaudePermissionRules`, `translateClaudeStreamObject`.
- **Eval**: `EvalTask`, `EvalGrader`, `EvalRunner`, `TrajectoryRecorder`.

## Constraints

- **No Flutter imports**, **no `universal_io`**, **no `llamadart`**.
- Isolate `dart:io` behind `if (dart.library.io)` conditional exports.
- Anthropic blocks: use `if (block is anthropic.TextBlock)` instead of `.map(...)`.
- Gemini system prompt: use `gemini.Content.system(...)`.
- Ollama tool calls: guard nullable fields safely.

## Verify

```powershell
dart analyze
dart test
```
