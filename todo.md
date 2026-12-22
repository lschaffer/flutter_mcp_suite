# TODO — `mcp_playground` (`dart_mcp_core` & `flutter_ui_mcp_core`)

## 1. `dart_mcp_core` — Fix Infinite Context Compression Thrashing Loop (`ContextCompressor`)

**File:** `dart_mcp_core/lib/src/context/context_compressor.dart` (lines 243–275 & 357–376)

### Root Cause
After the first compression pass, `compressedList` is:
- `messages[0]` = `[Prior Conversation Summary]` (`ChatRole.system`)
- `messages[1]` = current `ChatRole.user` prompt (`lastUserIdx == 1`)
- `messages[2..N]` = large in-flight tool calls/results (e.g., 68k tokens)

On the next tool call, `shouldCompress()` sees `tokens >= tokenThreshold` and calls `compress()`. Because `lastUserIdx == 1 > 0`, it enters `if (lastUserIdx > 0)` and sets:
- `oldMessages = messages.sublist(0, 1)` — **only the 1 existing summary message**
- `recentMessages = messages.sublist(1)` — **the entire 68k-token current turn untouched**

It then asks the LLM to re-summarize the 1 existing summary (`1 turns archived into Episodic Memory`), wraps it in a new header (+20–30 tokens larger, e.g. `68278 → 68301`), stays above threshold, and fires on **every single tool call forever** (burning millions of tokens).

### Required Fixes
- [x] **Fix split condition**: When `lastUserIdx > 0`, check whether `messages.sublist(0, lastUserIdx)` contains only `ChatRole.system` summary message(s) (e.g., `lastUserIdx == 1 && messages[0].role == ChatRole.system`). If so, **do not** split at `lastUserIdx` — instead fall through to the in-flight single-turn tool-compression branch:
  - Preserve `messages[lastUserIdx]` (the active user prompt) and the last `preserveRecentCount` messages (`splitIndex = totalMessages - preserveRecentCount`, backing up past trailing `tool` / `toolCall` boundaries).
  - Compress the prior summary (`messages[0..lastUserIdx-1]`) **together with** the older tool calls/results of the current turn (`messages[lastUserIdx+1..splitIndex]`).
- [x] **No-op / anti-inflation guard**:
  - Skip compression (return `compressedTurnCount: 0` without calling the LLM) if `oldMessages` contains only prior `ChatRole.system` summary messages or fewer than 2 non-system messages.
  - After generating the summary, if `compressedTokens >= originalTokens`, abort replacing `messages` and return `compressedTurnCount: 0` so compression never inflates context or loops.
- [x] **Unit test**: Add a test in `dart_mcp_core/test/` simulating a single user turn with 20+ large tool calls/results after an initial summary at `messages[0]`, asserting that:
  1. `compress()` compresses actual tool turns (`compressedTurnCount > 1`),
  2. `compressedTokens < originalTokens`, and
  3. calling `compress()` again does not re-summarize `messages[0]` alone.

---

## 2. `flutter_ui_mcp_core` — Fix Mobile Export to PDF, Default Folder & Dialog Overflow

**File:** `flutter_ui_mcp_core/lib/src/services/document_export_service.dart`

### Root Causes
1. **Corrupt `.pdf` on Android / iOS / macOS / Linux** (lines 453–495): `generatePdfBytes()` only attempts to spawn Windows `msedge.exe` / `chrome.exe --headless --print-to-pdf=...` and falls back to `utf8.encode(html)` — writing raw HTML text into a `.pdf` file on non-Windows platforms.
2. **Invalid `"/"` default folder on Mobile** (lines 102–117): `_resolveDefaultDirectory()` checks Windows `USERPROFILE` and otherwise returns `Directory.current.path` (`"/"` on Android & iOS, which is read-only).
3. **Mobile overflow in `ExportDocumentDialog`** (lines 861–922): The Destination Folder `TextField` and `Browse...` button sit side-by-side in a `Row`, overflowing/cramping on mobile screens, and the 3 format pills truncate to `PDF (...`, `Word ...`, `Mark...`.
4. **Cannot open exported file on Mobile** (lines 119–129): `_openExportedFile()` only calls desktop `Process.run` (`cmd.exe` / `open` / `xdg-open`).

### Required Fixes
- [x] **Cross-platform pure-Dart PDF generation**: Replace the `msedge.exe` shell-out + HTML fallback in `generatePdfBytes()` with the pure-Dart `pdf` package (`package:pdf/widgets.dart`) rendering headings, paragraphs, bullet/numbered lists, inline bold/code, and fenced code blocks cleanly on Android, iOS, macOS, Linux, and Windows.
- [x] **Writable default directory per platform** (`path_provider`):
  - **Android**: writable Documents folder (e.g. `/storage/emulated/0/Documents` if writable, else `getExternalStorageDirectory()` / `getApplicationDocumentsDirectory()`, or `FilePicker.saveFile(bytes: ...)` for Scoped Storage).
  - **iOS**: `getApplicationDocumentsDirectory()`.
  - **macOS / Linux**: `$HOME/Documents` (fallback `getApplicationDocumentsDirectory()`).
  - **Windows**: `%USERPROFILE%\Documents`.
- [x] **Responsive mobile dialog layout**: Stack the **Browse...** button **below** the Destination Folder `TextField` (e.g. `Column`), and use compact format pill labels (`PDF`, `Word`, `MD`) on narrow screens.
- [x] **Mobile file open / share**: Use `open_file` or `share_plus` in `_openExportedFile()` on Android/iOS instead of `Process.run`.

---

## 3. Release & Version Bump
- [x] Run `dart test` / `dart analyze` across `dart_mcp_core` and `flutter_ui_mcp_core`.
- [x] Bump versions (e.g. `1.5.14` / `1.5.16`) and publish/update changelogs so `mobile_ai_agent` (`cli`, `cli.vscode`, Flutter app) can pick them up.

---

## 4. `flutter_ui_mcp_core` — Fix Flutter Web / WASM (`dart2wasm`) `Unsupported operation: _Namespace` Startup & Export Crashes

### 4a. Startup Crash in `ToolPermissionSettings` (CRITICAL — blocks Web / WASM app load)

**Files:**
- `flutter_ui_mcp_core/lib/playground_controller.dart` (line 577: `ToolPermissionSettings _permissions = ToolPermissionSettings.load();`)
- `flutter_ui_mcp_core/lib/src/services/tool_permission_service.dart` (lines 102–163)

#### Root Cause
`PlaygroundController` unconditionally calls `ToolPermissionSettings.load()` in its field initializer. On Flutter Web / WASM (`dart2wasm`), `universal_io` stubs `Platform.environment` to `{}` (so `USERPROFILE` and `HOME` are `null`), **but does not stub `Directory` or `File`** — they still forward straight to `dart:io`.
- `defaultStoragePath` falls through to `Directory.current.path`, which invokes `dart:io`'s `_Namespace._namespace` and throws `UnsupportedError: Unsupported operation: _Namespace`.
- `File(path).existsSync()` (line 114) and `save()` (lines 152–153) also execute outside `try/catch` without a `kIsWeb` guard.
- Throwing inside `PlaygroundController`'s constructor aborts `initState()` in host apps (e.g. `ThiesA2uiScreen`), leaving `late final PlaygroundController` uninitialized and sticking the Web/WASM app on a grey loading screen.

#### Required Fixes
- [x] **`defaultStoragePath` (lines 103–108)**: Guard with `if (kIsWeb) return '';` before reading `Platform.environment` or `Directory.current.path`.
- [x] **`load([String? customPath])` (lines 111–148)**: Early-return `ToolPermissionSettings()` when `kIsWeb`, and move `defaultStoragePath`, empty-path check, `File(path)`, and `file.existsSync()` inside the `try { ... } catch (_) { return ToolPermissionSettings(); }` block.
- [x] **`save([String? customPath])` (lines 151–163)**: Early-return when `kIsWeb`, and wrap `defaultStoragePath`, empty-path check, and `File(path)` inside `try { ... } catch (_) {}`.

---

### 4b. Web / WASM Export Crash in `DocumentExportService`

**File:** `flutter_ui_mcp_core/lib/src/services/document_export_service.dart` (lines 83–112, 914–986, 1060)

#### Root Cause
In `ExportDocumentDialog`, `_isMobile` is `!kIsWeb && (Platform.isAndroid || Platform.isIOS)`, so on Web (`kIsWeb == true`):
- Line 1060 shows the desktop **Destination Folder** field even though `_resolveDefaultDirectory()` returns `''` on Web.
- Line 919 evaluates `if (!isMobile && (dir.isEmpty || !Directory(dir).existsSync()))`, which either blocks export or throws `Unsupported operation: _Namespace` if `dir` is non-empty, instead of triggering a browser download via `FilePicker.saveFile(bytes: bytes)`.
- Lines 101–109 show an `Open` snackbar button that calls `_openExportedFile()` (which uses native `Process.run`).

#### Required Fixes
- [x] **Treat Web like mobile for saving**: Replace `_isMobile` in `ExportDocumentDialog` with `bool get _useSaveDialog => kIsWeb || Platform.isAndroid || Platform.isIOS;` (lines 914, 917, 919, 955, 1060) so Web hides the Destination Folder picker and exports PDF / DOCX / Markdown via `FilePicker.saveFile(bytes: bytes)` browser download.
- [x] **Skip native `Open` snackbar action on Web** (line 101): Change `action: isContentUri ? null : ...` to `action: (kIsWeb || isContentUri) ? null : ...`.

---

## 5. Verification & Release (Web / WASM Fix)
- [x] Run `dart analyze` and `flutter test` in `flutter_ui_mcp_core`.
- [x] Verify Web/WASM build (`flutter build web --wasm`) boots cleanly with zero `Unsupported operation: _Namespace` errors in the browser console.
- [x] Bump `flutter_ui_mcp_core` version & changelog once verified.

---

## 6. `flutter_ui_mcp_core` — Fix Mobile Export `"Share"` SnackBar Action (`DocumentExportService`)

**File:** `flutter_ui_mcp_core/lib/src/services/document_export_service.dart` (lines 72–112, 178–196, 957–979)

### Root Cause
1. After `FilePicker.saveFile(bytes: bytes)` saves a PDF/DOCX/MD file to device storage or Google Drive on Android/iOS, tapping the bottom SnackBar **`Share`** button invokes `_openExportedFile(savedPath)` → `SharePlus.instance.share(ShareParams(files: [XFile(filePath)], ...))`.
2. On Android, `share_plus`'s `FileProvider` only has permission to share files inside the app's cache/private storage (or `XFile.fromData(...)`, which `share_plus` writes into its own `cache/share_plus/` directory). Passing an external storage path throws `IllegalArgumentException` / `FileNotFoundException`, which is **silently swallowed by `catch (_) {}`** (line 195), so tapping **Share** does nothing.
3. When saving to Google Drive (`content://` URI), line 101 hides the **Share** action completely because `ExportDocumentDialog` only returns the URI string instead of keeping the exported `bytes`.

### Required Fixes
- [x] Return exported metadata + in-memory bytes from `ExportDocumentDialog` (e.g. `({String savedPath, String fileName, Uint8List bytes, String mimeType})`), or save a temporary shareable copy in `getTemporaryDirectory()`.
- [x] On Android / iOS, invoke `SharePlus.instance.share(ShareParams(files: [XFile.fromData(bytes, name: fileName, mimeType: mimeType)], text: fileName, sharePositionOrigin: ...))` so **Share** works reliably after saving to either device storage or Google Drive (`content://`).
- [x] Log or surface errors from `_openExportedFile()` instead of silently swallowing them in `catch (_) {}`.
- [x] Run `dart analyze` / `flutter test` and bump `flutter_ui_mcp_core` version.

---

## 7. `dart_mcp_core` — Resilient HTTP/Stream Inactivity Retry & Truncated Stream Guard (`agents_engine.dart` / `llm_service.dart`)

**Files:**
- `dart_mcp_core/lib/src/agents/agents_engine.dart` (lines 1320–1365)
- `dart_mcp_core/lib/src/llm/llm_service.dart`

### Root Cause
1. **Hung / Half-Open Cloud API Sockets**: When an OpenAI-compatible gateway (e.g. `https://inference.hetzner.com/v1` with `zai-org/GLM-5.3`) silently stalls or drops a keep-alive TCP socket after a tool call (e.g. `fs_find`), `McpAgentEngine` waits up to the full `agent.llmConfig.timeout` (e.g. `1200s` / 20 minutes) with zero bytes received, then aborts without retrying. Manually cancelling and retrying immediately succeeds on a fresh connection.
2. **Mid-Stream EOF Treated as Final Response**: When an SSE stream drops mid-generation after emitting a 1–3 word fragment (e.g. `"One"` or `"missing import in"`), `agents_engine.dart` catches the stream error/EOF and falls back to `LLMResponse(text: textBuffer.toString())` with `toolCalls: []`, silently terminating the agent loop as if the model intentionally finished.
3. **Silent Reasoning / Tool-Call Buffering**: Reasoning models (e.g. GLM-5.3) emit `reasoning_content` or large `tool_calls` JSON deltas before `delta.content`, during which no progress/heartbeat event is emitted to the UI.

### Required Fixes
- [x] **Automatic Retry on HTTP / Stream Inactivity Timeout**: Add a configurable retry (e.g. 1–2 retries with short exponential backoff, fresh HTTP connection) when an LLM call times out with zero bytes received or fails with a transient socket/502/503/504 error, emitting an `AgentLogEvent('LLM request stalled/failed — retrying (attempt 2/3)...')`.
- [x] **Detect Abrupt / Incomplete SSE Streams**: Track whether the SSE stream terminated cleanly (`finish_reason` received or `[DONE]` sentinel) vs. dropped mid-stream with a socket error/timeout. On mid-stream drop before `finish_reason`, retry the turn (or surface a retryable error) instead of silently accepting a truncated 1–3 word fragment as the final assistant answer.
- [x] **Emit Heartbeat / Reasoning Progress Events**: While receiving `reasoning_content` or `tool_calls` delta chunks during SSE streaming, emit throttled `AgentLogEvent` heartbeats (e.g. every 5–10s: `'Model reasoning...'` / `'Preparing tool call...'`) so UIs distinguish active generation from a hung provider socket.
- [x] **Unit Tests & Release**: Add unit tests simulating a stalled socket retry and a mid-stream SSE drop before `[DONE]`, run `dart test` / `dart analyze`, and bump `dart_mcp_core` version.


---

## 8. `dart_mcp_core` — Strip `X-Request-ID` Header to Prevent Web CORS Preflight Blocks (`llm_service.dart`)

**File:** `dart_mcp_core/lib/src/llm/llm_service.dart` (lines 2130–2175, `_OpenAiCompatiblePatchClient.send`)

### Root Cause
1. `openai_dart` (`^13.0.0`) automatically attaches an `X-Request-ID` header on every outgoing request (in `request_builder.dart` / `logging_interceptor.dart`).
2. On Flutter Web (e.g. `https://anyserver.com/anyagenticapp/`), strict OpenAI-compatible gateways such as `https://inference.hetzner.com/v1/chat/completions` allow the origin via CORS, **but** do not list `x-request-id` in `Access-Control-Allow-Headers`:
   > `Access to fetch at 'https://inference.hetzner.com/v1/chat/completions' from origin 'https://anyserver.com' has been blocked by CORS policy: Request header field x-request-id is not allowed by Access-Control-Allow-Headers in preflight response.`
3. `_OpenAiCompatiblePatchClient.send()` wraps every OpenAI, OpenAI-Compatible, and Mistral `OpenAIClient` and currently strips `content-length`, but leaves `x-request-id` intact.

### Required Fixes
- [x] **Strip `x-request-id` in `_OpenAiCompatiblePatchClient.send()`**: Remove `x-request-id` (case-insensitively) from `requestToSend.headers` for **all** outgoing requests right before `await _inner.send(requestToSend)` (and inside `cleanHeaders` when rewriting `chat/completions`):
  ```dart
  requestToSend.headers.removeWhere(
    (key, _) => key.toLowerCase() == 'x-request-id',
  );
  ```
- [x] **(Optional) Pluggable Web HTTP Client / Proxy Hook**: Expose an optional `static http.Client Function()? httpClientFactory;` on `LLMService` so Web apps can plug in a same-origin `/llm-proxy` transport for providers that do not send `Access-Control-Allow-Origin` at all (e.g. Anthropic, DeepInfra, or custom enterprise gateways).
- [x] **Unit Tests & Release**: Add a unit test verifying `_OpenAiCompatiblePatchClient` strips `X-Request-ID` / `x-request-id` before forwarding to `_inner`, run `dart test` / `dart analyze`, and bump `dart_mcp_core` version.

---

## 9. `flutter_ui_mcp_core` — Render GFM Markdown Tables in Word (`.docx`) & PDF Exports (`document_export_service.dart`)

**File:** `flutter_ui_mcp_core/lib/src/services/document_export_service.dart` (lines 403–487 `_buildDocxDocumentXml`, lines 610–873 `generatePdfBytes`)

### Root Cause
1. Neither `_buildDocxDocumentXml` nor `generatePdfBytes` parses GitHub-Flavored Markdown (GFM) pipe tables (`| Header 1 | Header 2 |` followed by `|---|---|` and data rows). Every table line falls through into the plain paragraph branch, producing raw `| ... |` text in both Word and PDF exports.
2. Wide tables (e.g. 8–10+ columns) need landscape page orientation in both Word (`<w:pgSz w:w="16838" w:h="11906" w:orient="landscape"/>`) and PDF (`PdfPageFormat.a4.landscape`) to stay readable.
3. Status emojis (`🟢`, `🔴`, `🟡`, `✅`, `❌`, `⚠️`) render as broken monochrome symbols in Word and get stripped in PDF's Latin-1 Type1 Helvetica font.

### Required Fixes
- [x] **Shared GFM Markdown Table Block Parser**: Detect consecutive pipe-delimited table blocks (header row + separator row `|---|:---:|---:|` with optional column alignment + data rows), supporting escaped pipes and missing leading/trailing pipes, while normalizing/replacing common status emojis (`🟢` → `[Online]` / `●`, `🔴` → `[Offline]`, etc. for PDF/DOCX legibility).
- [x] **Word (`.docx`) Native `<w:tbl>` Rendering**:
  - Emit valid OpenXML `<w:tbl>` with `<w:tblPr>` (full width `pct 5000`, subtle `#CBD5E1` single borders, cell padding `<w:tblCellMar>`), `<w:tblHeader/>` on the header row with `#EA580C` / `#F1F5F9` shading and bold text, zebra striping (`#F8FAFC`) on alternating data rows, column alignment (`left`/`center`/`right`), and inline bold/italic/code runs inside `<w:tc>`.
  - Automatically switch `<w:pgSz>` to Landscape A4 when any table has ≥7 columns.
- [x] **PDF (`package:pdf`) Native `pw.Table` Rendering**:
  - Emit styled `pw.Table` with `pw.TableBorder.all(color: colorBorder, width: 0.5)`, shaded bold header row, alternating row tint, column alignments, and inline rich-text cells (`_buildPdfInlineRichText`) with smaller table font size (`8.5pt` / `7.5pt` for wide tables).
  - Automatically switch `pw.MultiPage(pageFormat: PdfPageFormat.a4.landscape)` when any table has ≥7 columns.
- [x] **Brand/Author Parameter & Optional Custom Export Hook**: Make author/footer branding configurable (instead of hardcoded `'TealKit Coder'`) and optionally allow host apps to hook or customize export behavior in `ChatBubble`.
- [x] **Unit Tests & Release**: Add unit tests verifying `.docx` ZIP `word/document.xml` contains `<w:tbl>` / `<w:tr>` / `<w:tc>` (and zero raw `|---|` separator paragraphs) and `generatePdfBytes` renders tables cleanly without throwing; bump `flutter_ui_mcp_core` version.

---

## 10. `dart_mcp_core` — Add Pure-Dart `fs_grep` Built-In Coding Tool (`coding_tools.dart`)

**File:** `dart_mcp_core/lib/src/tools/coding_tools.dart` (`CodingTools.createAll`, `TerminalExecTool`)

### Root Cause
1. On Windows, `TerminalExecTool` runs `cmd.exe /c` (line 511) — NOT PowerShell. Both `grep` and PowerShell's `Select-String` fail with *"is not recognized as an internal or external command"*.
2. Small and mid-sized coding models repeatedly attempt to run `grep` or `Select-String` via `terminal_exec` because `CodingTools.createAll()` only provides `fs_find` (filename search) and has no built-in file content search tool.

### Required Fixes
- [x] **Implement `FsGrepTool` (`fs_grep`) in `coding_tools.dart`**:
  - `ToolRiskLevel.read` (auto-approved with read tools).
  - Parameters: `pattern` (required string), `directory` (optional relative subpath), `filePattern` (optional glob e.g. `"*.dart"`, `"*.ts"`), `isRegex` (bool, default `false`), `caseSensitive` (bool, default `false`), `contextLines` (int, default `0`, max `5`), `maxResults` (int, default `50`).
  - Recursively scans workspace files skipping binary files (null-byte / extension check) and standard ignore dirs (`.git`, `.dart_tool`, `node_modules`, `bin`, `obj`, `build`, `.idea`, `.vscode`).
  - Returns concise `relative/path.ext:lineNum: matching line` output (plus optional context lines and truncation notice).
- [x] **Register in `CodingTools.createAll()`** alongside `FsFindTool`.
- [x] **Update `TerminalExecTool` Windows notice (line 559)** to explicitly recommend `fs_grep` alongside `fs_read_file` and `fs_find`.
- [x] **Unit Tests**: Add tests in `dart_mcp_core/test/` covering substring search, regex search, `filePattern` filtering, case sensitivity, `maxResults`, and binary/ignored-directory skipping.

---

## 11. `dart_mcp_core` — Mid-Stream Inter-Chunk Stall Timeout & Auto-Retry (`agents_engine.dart`)

**File:** `dart_mcp_core/lib/src/agents/agents_engine.dart` (lines 1370–1440)

### Root Cause
1. On congested OpenAI-compatible gateways (e.g. Hetzner `z-ai/glm-5.3` / `glm-5.3-flash`), a stream can freeze mid-sentence (e.g. `material_ui for `) for 2+ minutes, then trickle 1 token (`Adaptive`) and freeze again.
2. Because `stream.timeout(agent.llmConfig.timeout)` uses the full request timeout (e.g. `180s`–`600s`) and resets on every single chunk (even an empty SSE keep-alive frame), the automatic retry never triggers — whereas stopping and retrying on a fresh connection succeeds in seconds.

### Required Fixes
- [x] **Separate First-Token Timeout vs. Inter-Chunk Stall Timeout**:
  - Keep full `agent.llmConfig.timeout` while waiting for the **first** meaningful delta (allows slow local prefill or reasoning warmup).
  - Once streaming deltas have started arriving, enforce a tighter inter-chunk stall timeout (e.g. `min(agent.llmConfig.timeout, Duration(seconds: 45))`) so a mid-sentence freeze triggers `TimeoutException` and automatically retries on a fresh HTTP connection (`LLMService.clearCache()`).
- [x] **Ignore Empty Keep-Alive Chunks**: Do not reset the stall timer on chunks where `textDelta`, reasoning delta, and tool-call deltas are all empty.
- [x] **Unit Test**: Simulate a stream that emits 2 tokens and then stalls past the inter-chunk timeout, verifying automatic retry succeeds on attempt 2.

---

## 12. `dart_mcp_core` — Strict Jinja Role-Alternation Sanitizer for Local `llama.cpp` Models (`llm_service.dart`) *(Low Priority)*

**File:** `dart_mcp_core/lib/src/llm/llm_service.dart` (OpenAI-compatible message builder)

### Root Cause
When running Devstral 2 / Mistral / Qwen 3.8 14B on Windows `llama.cpp` (`llama-server`), strict Jinja chat templates throw HTTP 500 immediately after a tool call (e.g. `fs_find`):
> `Error: Jinja Exception: After the optional system message, conversation roles must alternate user and assistant roles except for tool calls and results. (status: 500)`

This occurs whenever the outgoing OpenAI `messages` array contains consecutive `user` or `assistant` messages, or a `tool` role message whose preceding `assistant` message does not carry a matching `tool_calls` entry (e.g. after compression, retries, or text-tool fallback).

### Required Fixes
- [x] **Sanitize `messages` role sequence before sending to `openai_compatible`**:
  - Ensure all `system` messages are merged at index 0 (already handled for Qwen3).
  - Ensure every `tool` message is strictly preceded by an `assistant` message with a matching `tool_calls` id (otherwise convert orphan tool results into a `user` message `[Tool Result: <name>]\n<content>`).
  - Merge any consecutive `user` messages or consecutive plain `assistant` messages so roles strictly alternate `user ↔ assistant` (with `assistant(tool_calls) → tool+` blocks intact).
- [x] **Unit Test**: Verify strict role alternation on mixed history containing tool calls, orphan tool results, and compressed summary messages.

---

## 13. `dart_mcp_core` & `flutter_ui_mcp_core` — Configurable Terminal Shell (`terminal_exec`) & Coding Settings (Windows Default: PowerShell)

**Files:**
- `dart_mcp_core/lib/src/tools/coding_tools.dart` (`TerminalExecTool`, `CodingTools.createAll`)
- `flutter_ui_mcp_core/lib/playground_controller.dart` & coding settings UI / storage

### Motivation
`TerminalExecTool` currently hardcodes `cmd.exe /c` on Windows and `/bin/sh -c` on Linux/macOS. On Windows, modern coding workflows and LLM-generated commands frequently expect PowerShell (`powershell.exe` / `pwsh`, e.g. `Select-String`, `Get-ChildItem`, pipe filters), while some users prefer `cmd.exe`, Git Bash, or `zsh`/`bash` on macOS/Linux.

### Required Fixes
- [x] **Configurable Shell in `TerminalExecTool` & `CodingTools.createAll` (`dart_mcp_core`)**:
  - Add an optional `String? shell` (or `TerminalShellConfig`) parameter to `TerminalExecTool` and `CodingTools.createAll({String? workingDirectory, String? shell})`.
  - **Platform Defaults**:
    - **Windows**: default to **`powershell`** (`powershell.exe -NoProfile -NonInteractive -Command <cmd>`, with selectable presets `powershell`, `pwsh`, `cmd`, `git-bash`, or custom executable path).
    - **Linux**: default to **`bash`** (`/bin/bash -lc` or `/bin/sh -c` fallback if `bash` is unavailable; presets `bash`, `sh`, `zsh`, or custom path).
    - **macOS**: default to **`zsh`** (`/bin/zsh -lc` or `/bin/sh -c` fallback; presets `zsh`, `bash`, `sh`, or custom path).
  - Include the active shell name in `TerminalExecTool.description` and in the Windows/OS environment error notice so the LLM generates commands matching the configured shell.
- [x] **Coding Config & UI (`flutter_ui_mcp_core`)**:
  - Add `terminalShell` (persisted per platform / coding settings, defaulting to `'powershell'` on Windows, `'bash'` on Linux, `'zsh'` on macOS) to the coding configuration model and `PlaygroundController`.
  - Add a **Terminal Shell** selector (preset dropdown + optional custom path) inside the Coding Settings UI so users can switch shells without editing config files.
  - Forward the configured shell when instantiating `CodingTools.createAll(workingDirectory: ..., shell: ...)`.
- [x] **Unit Tests**: Test shell resolution & argument construction for Windows (`powershell`, `pwsh`, `cmd`), Linux (`bash`, `sh`), macOS (`zsh`, `bash`), and custom executable paths.

---

## 14. `flutter_ui_mcp` & `flutter_ui_mcp_core` — Fix High GPU Usage (70–90% iGPU) & Excessive Rebuilds During Agent Thinking / Long Coding Sessions

**Files:**
- `flutter_ui_mcp/lib/flutter_ui_mcp_widget.dart` (`_buildConversationView`, `CircularProgressIndicator`, eager `ListView`)
- `flutter_ui_mcp_core/lib/src/widgets/chat_bubble.dart` (`_TypingIndicator`)
- `flutter_ui_mcp_core/lib/src/widgets/agent_inspector.dart` (`_AgentInspectorState.build`)
- `flutter_ui_mcp_core/lib/playground_controller.dart` (streaming `notifyListeners()` frequency)

### Root Causes Observed
When running a coding task in Assistant Mode on Windows (even while simply waiting on a cloud/OpenAI-compatible LLM response with `"Agent is thinking and processing tool calls..."`), Task Manager reports **70–90% `GPU 0 - 3D`** usage on integrated GPUs:
1. **Unisolated 60 FPS spinners (primary GPU killer):** `CircularProgressIndicator` in `flutter_ui_mcp_widget.dart` (~L2099) and `_TypingIndicator` (`AnimationController..repeat()`) in `chat_bubble.dart` (~L2088) have **no `RepaintBoundary`**. Because there are zero `RepaintBoundary` widgets anywhere in `flutter_ui_mcp` / `flutter_ui_mcp_core`, every 60 FPS frame of the 14×14px spinner invalidates and re-rasterizes the **entire desktop window** (chat history, Markdown/code blocks, and `AgentInspector`).
2. **Eager `ListView` in `flutter_ui_mcp_widget.dart` (~L2062):** Uses `ListView(children: [for (final msg in _controller.messages) ChatBubble(...)])` instead of `ListView.builder`. In long coding sessions (200+ tool calls / 400+ messages), every state update eagerly rebuilds all `ChatBubble` widgets instead of only visible ones.
3. **Unthrottled streaming rebuilds & `AgentInspector` full rescan:** Streaming SSE chunks call `notifyListeners()` without throttling, causing `AgentInspector` to re-iterate all messages and rebuild the full log list on every token.

### Required Fixes
- [x] **Isolate 60 FPS animations with `RepaintBoundary`:**
  - Wrap the `CircularProgressIndicator` in `flutter_ui_mcp_widget.dart` (~L2096) in a `RepaintBoundary`.
  - Wrap `_TypingIndicator` in `chat_bubble.dart` (~L2088) in a `RepaintBoundary`.
  - Wrap the main conversation `ListView` container and `AgentInspector` sidebar in their own `RepaintBoundary` so repaints in one pane never invalidate the other.
- [x] **Switch `flutter_ui_mcp_widget.dart` chat list to `ListView.builder`:**
  - Replace `ListView(children: [for (final msg in _controller.messages) ...])` (~L2062) with `ListView.builder` (matching `McpChatView`) and wrap each `ChatBubble` item in a `RepaintBoundary` (or rely on `addRepaintBoundaries: true`, the `ListView.builder` default).
- [x] **Throttle streaming `notifyListeners()` & optimize `AgentInspector`:**
  - Debounce/throttle streaming text chunk notifications in `PlaygroundController` (e.g., max once every 60–100 ms, flushing immediately on tool call / completion).
  - Avoid recomputing full token counts and rebuilding all `_LogEntry` items in `AgentInspector` on every frame/token when message count hasn't changed (or throttle inspector refreshes during streaming).
- [x] **Replace 60 FPS thinking spinners with low-FPS (~3 FPS) stepped indicator (Windows ANGLE D3D11 GPU fix):**
  - *Follow-up measurement:* After the fixes above, CPU dropped to **0%**, but `GPU 0 - 3D` (Intel UHD 620) remained at **~56%** while `"Agent is thinking and processing tool calls..."` because Flutter Windows (ANGLE D3D11) composites and presents the **entire full-screen framebuffer** on every frame scheduled by a 60 FPS `CircularProgressIndicator` / `AnimationController..repeat()`.
  - Replace the 60 FPS `CircularProgressIndicator` in `flutter_ui_mcp_widget.dart` (~L2117) and 60 FPS `_TypingIndicator` in `chat_bubble.dart` (~L2088) with a lightweight `Timer.periodic(Duration(milliseconds: 300))` (~3 FPS) stepped indicator (e.g., stepped rotating arc/icon or cycling `·` `··` `···` dots), cutting full-screen GPU swapchain presents by ~20×.
- [ ] **Verify on Windows Desktop:** Confirm GPU usage during `"Agent is thinking and processing tool calls..."` drops from ~56% to <5% on Intel iGPU.

---

## 15. `dart_mcp_core` — Fix `RetrieveMemoryTool` Exponential Context Explosion, `ContextCompressor` No-Op Loop & Episodic Memory Retention Limit

**Files:**
- `dart_mcp_core/lib/src/context/retrieve_memory_tool.dart` (`RetrieveMemoryTool.execute`)
- `dart_mcp_core/lib/src/context/context_compressor.dart` (`ContextCompressor.compress`, `EpisodicMemoryStore`)
- `dart_mcp_core/lib/src/agents/agents_engine.dart` (compression event emission)

### Root Causes Observed
1. **Exponential memory snowball (`22.9M` tokens → HTTP `413 request_body_too_large`):**
   - `RetrieveMemoryTool.execute()` dumps every raw message and full `m.toolResult.text` of up to `limit = 3` archives with **no size cap**.
   - When the model calls `retrieve_memory`, the huge verbatim dump enters the conversation as a `tool` message, gets re-archived into the next `EpisodicMemoryEntry`, and subsequent `retrieve_memory` calls amplify it exponentially until the request body exceeds tens of MBs.
2. **Repeated `0 turns archived` no-op spam (`116553 → 116553 tokens`):**
   - In `ContextCompressor.compress()`, during a single user turn with a long tool-call chain, walking `splitIndex` backwards past `tool` and `assistant(toolCall)` messages can reach `userIdx + 1` and return `compressedTurnCount: 0`, yet `AgentsEngine` still emits the `[Context Compressed]` event on every tool call without reducing tokens.
   - If a single giant `tool` result sits in `recentMessages`, compressing older turns barely reduces total tokens (`22924147 → 22890716`).
3. **Unbounded episodic memory growth on disk / in memory:**
   - `EpisodicMemoryStore` currently retains all archived entries indefinitely without a retention cap (e.g. max N files / entries).

### Required Fixes
- [x] **Cap `RetrieveMemoryTool` output & prevent recursive re-archiving (`retrieve_memory_tool.dart` & `context_compressor.dart`):**
  - Enforce a strict character cap on `RetrieveMemoryTool.execute()` output (e.g. max `12,000`–`16,000` chars total, max `1,500` chars per individual `toolResult`, default `limit: 1` or `2`).
  - When `ContextCompressor` archives `oldMessages` into `EpisodicMemoryStore`, strip or replace prior `retrieve_memory` tool results with a short placeholder (`[Previous retrieve_memory output omitted to prevent recursion]`) so archives never nest inside each other.
- [x] **Fix `ContextCompressor` single-turn split & no-op guard (`context_compressor.dart` & `agents_engine.dart`):**
  - Only emit `AgentContextCompressedEvent` when `compressedTurnCount > 0` and `compressedTokens < originalTokens`.
  - Fix the single-turn `splitIndex` backward scan so it stops at the **nearest** valid `assistant(toolCall)` boundary rather than walking all the way back past every consecutive tool call to `userIdx + 1`.
  - If `recentMessages` itself still exceeds `tokenThreshold` because of an oversized `tool` result, truncate the oversized `tool` result(s) in place (preserving head + tail) so the outgoing LLM request can never blow up to 413.
- [x] **Retention limit for Episodic Memory files/entries (`EpisodicMemoryStore`):**
  - Add configurable `maxArchives` / `maxMemoryFiles` (default `10`): whenever a new episodic memory archive is created and the count exceeds the limit, automatically delete the oldest archive entry/file(s) so disk and memory usage stay bounded.
- [x] **Unit Tests:**
  - Verify repeated `compress()` + `retrieve_memory` cycles stay strictly bounded (no exponential growth).
  - Verify `compress()` on a single user turn with 20+ consecutive tool calls actually compresses older tool pairs instead of returning `0 turns archived`.
  - Verify `EpisodicMemoryStore` prunes oldest entries/files once `maxArchives` (default `10`) is exceeded.

---

## 16. `dart_mcp_core` — Fix Local `llama.cpp` Tool Calling for Qwen3-Coder, Qwen2.5-Coder 14B, Gemma4 12B & OmniCoder

**Files:**
- `dart_mcp_core/lib/src/llm/llm_service.dart` (`_streamOpenAIWithClient`, `_generateOpenAIWithClient`, `_OpenAiCompatiblePatchClient._sanitizeChoices`, `_OpenAiCompatiblePatchClient.send`)

### Root Causes Found
1. **Qwen3-Coder / Gemma4 streaming `delta.tool_calls` silently wipes `name` & `id` (`llm_service.dart:883-888`) → `"The model returned an empty response."`:**
   - Currently:
     ```dart
     if (d.id != null) acc['id'] = d.id;
     if (d.function?.name != null) acc['name'] = d.function!.name;
     ```
   - `llama.cpp` sends `id` and `name` in chunk 1, then subsequent argument chunks include `"id": ""` and/or `"name": ""`. Because `.isNotEmpty` is not checked, chunk 2 **overwrites `acc['name']` with `""`**.
   - At line 951 (`if (name.isNotEmpty)`), the entire tool call is silently dropped, leaving `toolCalls: []` and `text: ""`, which causes `agents_engine.dart:1556` to output **`"The model returned an empty response."`**.
2. **`_sanitizeChoices` misses `"type": null` / `""` (`llm_service.dart:2152, 2169`) & unbuffered SSE line splitting (`llm_service.dart:2443-2469`):**
   - `if (tc is Map && !tc.containsKey('type'))` fails when `llama.cpp` sends `"type": null` or `"type": ""` (`containsKey` is `true`, leaving `type` null so `tc.type == 'function'` at line 595 skips the call or `openai_dart` fails deserialization).
   - In `_OpenAiCompatiblePatchClient.send()` streaming `StreamTransformer`, `text.split('\n')` runs per raw TCP byte chunk without buffering incomplete trailing lines across chunks; if a `data: {...}` tool-call SSE line spans 2 TCP packets, `jsonDecode` fails and skips `_sanitizeResponseMap`.
3. **Missing textual tool-call fallback parser in `dart_mcp_core` (Qwen2.5-Coder 14B fenced JSON, OmniCoder `<tool_call><function=...>` XML, Gemma4 `<|tool_call>call:...`):**
   - When `llama.cpp` falls back to `Chat format: Generic` or a model emits a textual tool call in `content` (`tool_calls: null`) — e.g. Qwen2.5-Coder fenced ```` ```json {"name":"fs_read_file","arguments":{...}} ``` ````, `<tool_call>{...}</tool_call>`, Qwen3/OmniCoder XML `<tool_call><function=NAME><parameter=KEY>VAL</parameter></function></tool_call>`, or Gemma4 `<|tool_call>call:NAME{...}<tool_call|>` — `dart_mcp_core` returns `toolCalls: []` and stops the coding loop.
4. **Double-encoded `arguments` JSON string (`llm_service.dart:598, 949`):**
   - Some local `llama.cpp` templates double-encode `function.arguments` as a JSON string inside a JSON string; `jsonDecode` returns a `String`, `as Map<String, dynamic>` throws, and `args` silently becomes `{}`.

### Required Fixes (`dart_mcp_core 1.5.22`)
- [x] **Fix streaming `delta.toolCalls` accumulation (`llm_service.dart:883-888`):**
  - Only assign `acc['id']` when `d.id != null && d.id!.isNotEmpty`.
  - Only update `acc['name']` when `fnName != null && fnName.isNotEmpty` (set if empty; append only if `fnName != existing` to support both repeated-name and chunked-name servers).
  - Decode `arguments` safely: if `jsonDecode(argsStr)` returns a `String`, attempt one second `jsonDecode` before casting `Map<String, dynamic>.from(...)`.
- [x] **Fix `_sanitizeChoices` & SSE line buffering (`llm_service.dart:595, 2152, 2169, 2443-2470`):**
  - Change `!tc.containsKey('type')` to `(tc['type'] == null || tc['type'].toString().isEmpty)` in both `delta['tool_calls']` and `msg['tool_calls']`.
  - In `_generateOpenAIWithClient` (line 595), accept `tc.type == null || tc.type.isEmpty || tc.type == 'function'`.
  - Buffer incomplete trailing lines across `handleData` chunks (and flush in `handleDone`) in `_OpenAiCompatiblePatchClient.send()` so split SSE JSON frames are always sanitized.
- [x] **Add strict, tool-name-validated textual tool-call fallback (`extractTextualToolCalls`):**
  - Run ONLY when `toolCalls.isEmpty && tools.isNotEmpty`.
  - Support:
    1. `<tool_call>...</tool_call>` / `<tools>...</tools>` (both JSON and `<function=NAME><parameter=KEY>VALUE</parameter></function>` XML)
    2. Fenced ```` ```json ... ``` ```` / ```` ``` ... ``` ```` blocks containing `{"name": ..., "arguments": ...}`
    3. Bare JSON object `{"name": ..., "arguments": ...}`
    4. Gemma4 `<|tool_call>call:NAME{...}<tool_call|>`
  - **Strict validation:** Only accept a parsed call if `name` matches an available tool in `tools` and `arguments` decodes to a `Map<String, dynamic>` (preventing arbitrary JSON code blocks in prose from ever executing).
  - Strip matched tool-call blocks from `response.text` when tool calls are extracted.
- [x] **Unit Tests:**
  - Streaming Qwen3/llama.cpp deltas where chunk 2+ sends `"id": ""` and `"name": ""` alongside argument fragments → preserves `id` & `name` and emits valid `LLMToolCall` (never `"The model returned an empty response."`).
  - SSE chunk split mid-JSON across two `handleData` byte chunks → properly buffered and sanitized.
  - Textual fallback parses Qwen2.5 fenced JSON, `<tool_call>{...}</tool_call>`, OmniCoder `<function=...><parameter=...>`, and Gemma4 `<|tool_call>call:...`, while ignoring JSON blocks whose `name` is not in `availableTools`.

---

## 17. `dart_mcp_core` — Early Stream Stop When a Complete Textual Tool Call Is Detected (Qwen2.5-Coder 14B)

**Files:**
- `dart_mcp_core/lib/src/llm/llm_service.dart` (`_streamOpenAIWithClient`)

### Root Cause Observed
- In `1.5.22`, `extractTextualToolCalls(finalText, tools)` only runs **after the entire SSE stream completes** (`llm_service.dart:982`).
- When `Qwen2.5-Coder-14B` on `llama.cpp` emits a fenced ```` ```json {"name": "fs_find", "arguments": {...}} ``` ```` block in Step 1, `llama.cpp` does not stop generation at the closing ```` ``` ```` (because it's in `content`, not native `tool_calls`).
- As a result, Qwen2.5-Coder keeps rambling through Step 2, Step 3, Step 4... for **6+ minutes** before EOS, delaying tool execution and hallucinating future steps before seeing Step 1's tool result.

### Required Fix (`dart_mcp_core 1.5.23`)
- [x] **Check for completed textual tool calls mid-stream (`_streamOpenAIWithClient`):**
  - Inside the `await for (final event in timedStream)` loop, whenever `toolCallAccumulators.isEmpty && tools.isNotEmpty` and the newly appended `content` contains a closing delimiter (` ``` `, `</tool_call>`, `</tools>`, `<tool_call|>`, or `<|tool_call|>`):
    - Run `extractTextualToolCalls(textBuffer.toString(), tools)`.
    - If `extracted.toolCalls.isNotEmpty`, immediately set `sawFinishReason = true`, `break` out of the stream loop (closing the SSE response cleanly so `llama.cpp` stops generating immediately!), and return `extracted.toolCalls` + `extracted.cleanedText`!
- [x] **Unit Test:**
  - Simulate a streaming SSE response where chunk 1–3 emit a complete fenced JSON `fs_find` call followed by chunk 4+ rambling `"### Step 2..."` — verify `_streamOpenAIWithClient` terminates immediately after the closing ```` ``` ```` and yields the extracted `fs_find` `LLMToolCall` without waiting for chunk 4+.

---

## 18. `dart_mcp_core` — Non-Blocking Isolate-Backed `fs_grep` & `fs_find` with Directory Pruning, Size & Output Caps

**File:** `dart_mcp_core/lib/src/tools/coding_tools.dart` (`FsFindTool` lines 53–179, `FsGrepTool` lines 182–463, `CodingTools.createAll` lines 1533–1553)

### Root Causes Observed
1. **Synchronous file reads on the Flutter UI main isolate (`0% CPU` freeze / `Keine Rückmeldung`):**
   - `FsGrepTool.execute` calls `entity.readAsBytesSync()` (line 378) directly on the caller's main isolate with **no file-size limit**.
   - While waiting on Windows NTFS disk I/O and Windows Defender scanning multi-MB files, CPU usage drops to `0%` while Flutter's UI event loop is blocked, causing Windows to mark the app unresponsive (`Keine Rückmeldung`) for several seconds until the scan finishes.
2. **Missing agent / IDE / build folders in `_ignoreDirs`:**
   - `_ignoreDirs` (lines 106–115 and 185–194) only skips `.git`, `.dart_tool`, `node_modules`, `bin`, `obj`, `build`, `.idea`, `.vscode`.
   - Agent and IDE directories such as `.thiescoder`, `.tealkit`, `.tealkitcoder`, `.vs`, `.settings`, `.pdm`, `.trash`, `dist`, `.venv`, `venv`, `__pycache__`, `.gradle`, and `target` are NOT ignored, so `fs_grep` scans 15–16+ MB JSON session archives in `.thiescoder/sessions/`.
3. **No pre-descent directory pruning:**
   - `dir.list(recursive: true)` (lines 122 and 353) still traverses every subdirectory inside ignored directories before Dart filters out the emitted file paths.
4. **Unbounded line length and total output size:**
   - `outputLines` (lines 413–421) appends full matching lines without per-line or total-character caps, allowing a single `fs_grep` match on minified files or single-line JSON session archives to return `369,045+` chars in one tool result.

### Required Fixes (`dart_mcp_core 1.5.24`)
- [x] **Execute `FsGrepTool` & `FsFindTool` in `Isolate.run(...)`:**
  - Move filesystem traversal, file reading, UTF-8/Latin-1 decoding, and regex matching into static/top-level helper functions invoked via `Isolate.run(...)` so heavy disk I/O and regex matching never block the Flutter UI isolate (no non-sendable closures captured).
- [x] **Pre-descent directory stack pruning:**
  - Replace `dir.list(recursive: true)` inside the isolate with an explicit `List<Directory>` stack using `listSync(recursive: false, followLinks: false)` (catching `FileSystemException` per directory) and skipping any subdirectory whose lowercase basename is in `ignoreDirs` **before** descending into it.
  - Still allow searching inside an ignored directory if it is explicitly targeted via `directory:` (e.g., `directory: '.thiescoder'`).
- [x] **Expand default ignored directories & binary extension filters:**
  - Add `.thiescoder`, `.tealkit`, `.tealkitcoder`, `.svn`, `.hg`, `.vs`, `.settings`, `.pdm`, `.trash`, `dist`, `__pycache__`, `.venv`, `venv`, `packages`, `.gradle`, `.next`, `.nuxt`, `target` to the default ignore set (and support optional `extraIgnoreDirs` / `ignoreDirs` override on `FsGrepTool`, `FsFindTool`, and `CodingTools.createAll`).
  - Expand binary extensions in `FsGrepTool` with `.docx`, `.xlsx`, `.pptx`, `.lib`, `.pdb`, `.hex`, `.elf`, `.vsix`, `.msix`.
- [x] **File-size, line-length, output-size & time-budget guards:**
  - Check `entity.lengthSync()` **before** reading in `FsGrepTool` and skip empty files or files exceeding `maxFileSizeBytes` (default `2 * 1024 * 1024` = `2 MB`).
  - Truncate any matching/context line exceeding `maxLineLength` (default `500` chars) with `… [truncated, N chars]`.
  - Cap total output buffer at `maxOutputChars` (default `48 * 1024` = `48 KB`) and enforce a safety time budget (`15 s` for `fs_grep` / `10 s` for `fs_find`), returning partial results plus a clear truncation/timeout notice.
- [x] **Unit Tests (`dart_mcp_core/test/`):**
  - Verify `FsGrepTool` finds source matches while pruning `.thiescoder/sessions/*.json`, `.git/`, and `build/`, yet searches `.thiescoder` when explicitly passed as `directory: '.thiescoder'`.
  - Verify `FsGrepTool` skips files larger than `maxFileSizeBytes`, truncates long lines exceeding `maxLineLength`, and respects `maxResults` and `maxOutputChars`.
  - Verify `FsFindTool` prunes `.thiescoder/` and `build/` before descending and respects `maxResults`.


---

## 19. `flutter_ui_mcp_core` — PDF / DOCX Attachment Text Extraction Hook in `PlaygroundController`

**File:** `flutter_ui_mcp_core/lib/playground_controller.dart` (`_preprocessMessages` lines 1943–1975, `sendMessage` lines 2340–2390)

### Root Cause Observed
When a user attaches a `.pdf` (or `.docx`) file via the paperclip button in `McpPlayground` (`_pickAttachments`), it is stored as a `MessageAttachment(mimeType: 'application/pdf', bytes: rawBytes)` without extracted text.
In `PlaygroundController._preprocessMessages`:
```dart
if (isText && att.bytes != null) {
  // Decodes UTF-8 and appends [Attached File: ...]
} else if (att.bytes != null && mime.startsWith('image/')) {
  imagesOnly.add(att);
}
```
Because `isTextFile('application/pdf', name)` is `false` and `mime.startsWith('image/')` is `false`, **attached PDFs and `.docx` files are silently dropped** before the message reaches `LLMService` (which also only forwards `image/*` from `msg.attachments` and `DocumentPart` when `part.textContent` is non-empty). As a result, the LLM never receives the attached document's content and falls back to searching the workspace or reading raw binary PDF operators with `fs_read_file`.

### Required Fixes (`flutter_ui_mcp_core 1.5.30`)
- [x] **Add pluggable `attachmentTextExtractor` callback on `PlaygroundController`:**
  - `Future<String?> Function(MessageAttachment attachment)? attachmentTextExtractor;`
  - Allows host apps (like TealKit with `pdfrx` + `archive` `.docx` XML extraction) to extract plain text from non-text binary document attachments (`.pdf`, `.docx`, `.xlsx`, etc.) without forcing native PDF/Office dependencies onto `flutter_ui_mcp_core`.
- [x] **Extract document attachments in `sendMessage` before persisting `userMsg`:**
  - For each attachment in `processedAttachments` where `!isTextFile(mime, name)` and `!mime.startsWith('image/')`:
    - If `attachmentTextExtractor != null`, await `attachmentTextExtractor!(att)`.
    - If non-empty text is returned, attach it as a `DocumentPart(fileName: att.name, mimeType: att.mimeType, textContent: extracted)` in `userMsg.parts` (or store extracted text so `_preprocessMessages` injects `[Attached File: ${att.name}]\n--- CONTENT START ---\n$extracted\n--- CONTENT END ---` for **all** LLM providers — including non-multimodal and local `llama.cpp` / Ollama / OpenAI-compatible models!).
  - Notice: in `_preprocessMessages`, ensure `DocumentPart` items in `m.parts` are preserved even when `isMultiModal == false` (currently line 1973 sets `parts: isMultiModal ? m.parts : null`, which would strip `DocumentPart` on text-only models!).
- [x] **Fallback notice when no extractor is registered:**
  - If a non-text, non-image attachment (e.g. `.pdf`) cannot be extracted, append a brief system/user note (`[Attached binary file: ${att.name} (${att.mimeType}) — text extraction unavailable]`) instead of silently dropping it, so the LLM knows what was attached.
- [x] **Unit Test (`flutter_ui_mcp_core/test/`):**
  - Verify `sendMessage` with an `application/pdf` `MessageAttachment` invokes `attachmentTextExtractor`, injects the extracted text into the prompt sent to `LLMService` (even when `isMultiModal == false`), and does not silently drop it.

---

## 20. `dart_mcp_core` — Sanitize Orphan `tool_result` & Unmatched `tool_use` Blocks in `_buildAnthropicMessages`

**File:** `dart_mcp_core/lib/src/llm/llm_service.dart` (`_buildAnthropicMessages`, lines 1455–1580)

### Root Cause Observed
When resuming or continuing a trimmed/interrupted coding session with Anthropic Claude (`claude-haiku-5-5`, `claude-sonnet-4-6`, etc.), the Anthropic Messages API rejects the request with:
```text
ApiException(400): messages.0.content.2: unexpected `tool_use_id` found in `tool_result` blocks: tool_1797018767474425_1.
Each `tool_result` block must have a corresponding `tool_use` block in the previous message.
```
In `_buildAnthropicMessages` (lines 1548–1562):
- Even when `currentToolUseIds` is empty (e.g. an orphan `ChatRole.tool` message at `messages.0` or after a `user` message), the method still emits `anthropic.InputContentBlock.toolResultText(toolUseId: toolUseId, text: msg.content)`.
- Similarly, if a session was cancelled mid-turn, an `assistant` message may contain `tool_use` blocks with no corresponding `tool_result` blocks in the next `user` message, which Anthropic also rejects with HTTP 400.

### Required Fixes (`dart_mcp_core 1.5.26`)
- [x] **Convert orphan `ChatRole.tool` messages to plain text in `_buildAnthropicMessages`:**
  - Track the `Set<String>` / `List<String>` of `tool_use` IDs strictly from the **immediately preceding `assistant` message** (reset whenever a `user` message is finalized or a new `assistant` turn starts).
  - Only emit `anthropic.InputContentBlock.toolResultText(toolUseId: resolvedId, text: msg.content)` if `grouped.isNotEmpty && grouped.last.key == anthropic.MessageRole.assistant` (or merging into a `user` message directly following that `assistant` message) AND `resolvedId` matches an unused `tool_use` ID from that immediately preceding `assistant` message.
  - For any orphan `ChatRole.tool` message (no matching `tool_use` in the immediately preceding `assistant` message), convert it to a plain text block: `anthropic.InputContentBlock.text('[Tool result (${msg.toolName ?? 'tool'}): ${msg.content}]')` — matching the orphan-tool fallback in `sanitizeOpenAiCompatibleMessages`.
- [x] **Handle unmatched `tool_use` blocks & leading `assistant` turns:**
  - After building `grouped`, verify that every `tool_use` block in an `assistant` message has a matching `tool_result` block in the immediately following `user` message; if not (e.g. cancelled turn or last message before a fresh user prompt), either append a synthetic `tool_result` (`'Tool call interrupted before completion.'`) or convert the unmatched `tool_use` block to a plain text summary so Anthropic never returns HTTP 400.
  - Ensure `grouped.first` is always `anthropic.MessageRole.user` (drop or convert leading `assistant` messages if a trimmed session starts with `assistant`).
- [x] **Unit Tests (`dart_mcp_core/test/anthropic_provider_test.dart`):**
  - Verify a history starting with `[ChatRole.user, ChatRole.tool(id: 'orphan_1'), ChatRole.user]` produces zero `tool_result` blocks in `messages[0]` and converts the orphan tool message to text.
  - Verify a history with an interrupted `assistant(toolCall)` followed immediately by `ChatRole.user` (without a `ChatRole.tool` response) does not leave an unmatched `tool_use` block.
  - Verify normal `user -> assistant(toolCall) -> tool(matching id) -> assistant` turns still emit proper `tool_use` / `tool_result` pairs.


---

## 21. `dart_mcp_core` — Recognize `[tool call] <name>({...})` Textual Tool Calls & Prevent Imitation Drift After Compression

**File:** `dart_mcp_core/lib/src/llm/llm_service.dart` (`extractTextualToolCalls`, `_streamOpenAIWithClient`, `sanitizeOpenAiCompatibleMessages`) & `dart_mcp_core/lib/src/context/context_compressor.dart`

### Root Cause Observed
In long multi-turn sessions (especially after context compression or model switching on DeepSeek-V4.1-Flash / GLM-5.3) and frequently on smaller local `llama.cpp` models (Qwen2.5-Coder, Qwen3-Coder, Gemma4), the LLM outputs plain text mimicking a transcript tool call instead of emitting a native `tool_calls` delta:
```text
[tool call] fs_read_file({"path":"tasks.md"})
```
or:
```text
[tool call] fs_replace_text({"file":"CHANGELOG.md","oldText":"...","newText":"..."})
```
Currently `LLMService.extractTextualToolCalls` recognizes fenced ```` ```json ````, `<tool_call>` / `<tools>`, OmniCoder XML, Gemma4 `<|tool_call>`, and bare JSON objects, **but does not recognize the `[tool call] <tool_name>({...})` format** — so the turn ends with literal `[tool call] ...` printed to the user and no tool is executed until the user manually prompts `"call the tool"`.

### Required Fixes (`dart_mcp_core 1.5.26`)
- [x] **Parse `[tool call] <name>({...})` in `LLMService.extractTextualToolCalls(text, tools)`:**
  - Add a bracketed-call parser matching `\[tool[\s_-]?call\]\s*([a-zA-Z0-9_.:-]+)\s*\(\s*(\{[\s\S]*?\})\s*\)` (using balanced brace scanning so nested JSON objects and escaped quotes inside `newText` / `content` parse reliably, not naive non-greedy regex!).
  - Validate the extracted `<name>` strictly against registered `tools` names (same safety check as other fallback patterns), parse the JSON argument object via `_decodeToolArguments`, emit an `LLMToolCall`, and strip the matched `[tool call] ...` span from `cleanedText`.
- [x] **Early stream stop in `_streamOpenAIWithClient`:**
  - Trigger the mid-stream `extractTextualToolCalls` check when `toolCallAccumulators.isEmpty && tools.isNotEmpty` and the latest chunk contains `})` (closing a `[tool call] name({...})` block) so local `llama.cpp` models stop immediately instead of rambling after writing the call.
- [x] **Prevent history imitation drift (`context_compressor.dart` & `sanitizeOpenAiCompatibleMessages`):**
  - Check where `[tool call]` strings are serialized into compressed summaries or orphan-tool fallback text, and avoid formatting past tool calls as executable `[tool call] name({...})` syntax (use neutral prose like `Executed tool <name>` instead) so smaller models and post-compression turns don't imitate it as a valid calling syntax.
- [x] **Unit Tests (`dart_mcp_core/test/llama_cpp_tool_calling_test.dart`):**
  - Verify `extractTextualToolCalls` extracts `[tool call] fs_read_file({"path":"tasks.md"})` and multiline nested JSON `[tool call] fs_replace_text({"file":"CHANGELOG.md","oldText":"---\n## [0.2.8]","newText":"..."})`.
  - Verify unregistered tool names in `[tool call] fake_tool({})` are ignored.
  - Verify `_streamOpenAIWithClient` terminates early once a complete `[tool call] fs_read_file({"path":"tasks.md"})` block closes mid-stream.


---



**Files:** `dart_mcp_core/lib/src/llm/llm_response.dart`, `dart_mcp_core/lib/src/llm/llm_service.dart`, `dart_mcp_core/lib/src/agents/agents_engine.dart`

### Root Cause Observed
When using reasoning models such as `zai-org/GLM-5.3` (high reasoning) on OpenAI-compatible providers (e.g. DeepInfra with `max_tokens: 0` falling back to an 8,192-token provider cap, or any tight `max_tokens` limit), the model can spend the entire output token budget inside its hidden `reasoning_content` / `reasoning` field and hit `finish_reason: "length"` before emitting any `content` or `tool_calls`:
1. **`LLMResponse` lacks `finishReason` and `hadReasoning`**: `LLMService` currently discards the actual `finish_reason` value (only tracking `bool sawFinishReason = true` in `_streamOpenAIWithClient`).
2. **Wasteful double-call during streaming**: In `_streamOpenAIWithClient` (`llm_service.dart`), when `textBuffer.isEmpty && toolCallAccumulators.isEmpty`, it unconditionally fires a second non-streaming `_generateOpenAIWithClient(...)` call — even when the stream already completed cleanly with `finish_reason: "length"` after emitting reasoning chunks. That doubles latency and burns another full 8,192+ reasoning tokens just to hit the same truncation again.
3. **Silent agent loop exit**: In `McpAgentEngine` (`agents_engine.dart`), when `response.toolCalls.isEmpty` and `response.text.trim().isEmpty`, it has no visibility into `finish_reason == "length"` — it emits `'Completed tool executions.'` (if `toolIterationCount > 0`) or `'The model returned an empty response.'` and exits (`continueLoop = false`) with no truncation warning and no recovery attempt.
4. **OpenAI-compatible thinking disable gap**: On OpenAI-compatible gateways (DeepInfra, Hetzner, vLLM, `llama.cpp`) serving GLM-5.3 / Qwen3, setting `reasoning_effort: "none"` forwards `reasoning_effort`, which some gateways ignore unless `chat_template_kwargs: {"enable_thinking": false}` is also supplied.

### Required Fixes (`dart_mcp_core 1.5.27`)
- [x] **Extend `LLMResponse` (`llm_response.dart`):**
  - Add optional `final String? finishReason;` (normalized lowercase, e.g. `'stop'`, `'length'`, `'tool_calls'`, `'max_tokens'`) and `final bool hadReasoning;` (default `false`) fields to `LLMResponse`.
  - Populate `finishReason` and `hadReasoning` in OpenAI/OpenAI-compatible (`_generateOpenAIWithClient` & `_streamOpenAIWithClient`), Anthropic (`stopReason` / `max_tokens` + `ThinkingBlock`), Gemini (`FinishReason.maxTokens` + thought parts), and Ollama (`doneReason` + thinking chunks).
- [x] **Avoid redundant non-streaming fallback on clean `finish_reason: "length"` (`llm_service.dart`):**
  - In `_streamOpenAIWithClient`, track `String? lastFinishReason` and `bool sawReasoningContent = false` (set `true` whenever `choice.delta.hasReasoningContent`).
  - When `textBuffer.isEmpty && toolCallAccumulators.isEmpty`, if `sawFinishReason && (lastFinishReason == 'length' || lastFinishReason == 'max_tokens')` (with no `streamError`), **do not** invoke `_generateOpenAIWithClient` fallback — immediately yield `isDone: true` with `LLMResponse(text: '', toolCalls: const [], usage: ..., finishReason: lastFinishReason, hadReasoning: sawReasoningContent)`.
- [x] **Handle truncated empty reasoning turns in `McpAgentEngine` (`agents_engine.dart`):**
  - Detect `response.toolCalls.isEmpty && response.text.trim().isEmpty && (response.finishReason == 'length' || response.finishReason == 'max_tokens')`.
  - Emit a clear `AgentLogEvent` warning: e.g. `⚠️ Response truncated (finish_reason=${response.finishReason}): model exhausted max_tokens${response.hadReasoning ? ' during internal reasoning' : ''} before emitting a reply or tool call. Increase max_tokens or lower reasoning_effort.`
  - Auto-retry **at most once** per user turn by injecting a concise transient nudge (e.g. instructing the model to keep internal reasoning brief and immediately output its next tool call or final answer).
  - If the retry still returns empty + truncated, emit a helpful user-facing truncation warning instead of `'Completed tool executions.'` or `'The model returned an empty response.'`.
- [x] **OpenAI-compatible `enable_thinking: false` when `reasoning_effort == 'none'` (`llm_service.dart`):**
  - In the OpenAI-compatible HTTP interceptor (`_OpenAiCompatibleHttpClient.send`), when `config.provider == LlmProvider.openaiCompatible` and `reasoningEffort?.toLowerCase() == 'none'` (explicitly disabling thinking), inject `chat_template_kwargs: {'enable_thinking': false}` if not already present (keeping default/unset untouched so strict providers that reject unknown fields are unaffected).
- [x] **Unit Tests:**
  - Verify `_streamOpenAIWithClient` with reasoning-only deltas + `finish_reason: "length"` does **not** trigger a second non-streaming HTTP request and returns `finishReason: 'length', hadReasoning: true`.
  - Verify `McpAgentEngine` logs the truncation warning, auto-retries once, and recovers when the retry emits a tool call or text (and surfaces a clear truncation message if the retry is also truncated).
  - Verify `chat_template_kwargs.enable_thinking = false` is injected only on `openaiCompatible` when `reasoningEffort == 'none'`.

---

## 23. `dart_mcp_core` — Core SSO/OAuth Auth Layer for LLM Providers (Device-Code Flow)

**Files:** `dart_mcp_core/lib/src/models/models.dart` (`LlmConfig`), new `dart_mcp_core/lib/src/auth/`

### Design
- New `auth/` module in `dart_mcp_core` (shared by tealkit CLI, cli.vscode, and the Flutter UI app):
  - `AuthMethod` enum on `LlmConfig`: `apiKey` (default, current behavior) | `oauthDeviceCode` | `oauthAuthorizationCode`.
  - `OAuthProviderConfig` model: `clientId`, `authorizeUrl`, `tokenUrl`, `deviceAuthUrl`, `scopes`, `redirectPort`.
  - Built-in provider presets: **Anthropic** (claude.ai OAuth, device-code), **OpenAI** (ChatGPT login flow), generic OIDC.
  - `TokenStore` interface + file-based implementation (`~/.tealkit/auth/<provider>.json`, chmod 600): stores `access_token`, `refresh_token`, `expires_at`.
  - `DeviceCodeFlow.start()` → POST `deviceAuthUrl` → surface `verification_uri` + `user_code` to the caller (CLI prints, UI shows dialog) → poll `tokenUrl` per RFC 8628 (`interval`, honor `slow_down`) → persist via `TokenStore`.
  - `AuthorizationCodeFlow` (UI targets only): loopback HTTP listener + system browser launch.
  - Auto-refresh: `AuthInterceptor`-style helper that checks `expires_at`, refreshes via `refresh_token` grant before attaching `Authorization: Bearer <token>`.

### Tasks
- [x] Add `AuthMethod`, `OAuthProviderConfig`, `TokenStore`, `FileTokenStore`, `DeviceCodeFlow` (`OAuthService`), `AuthorizationCodeFlow`, `AuthSession` (token + expiry + refresh) to `dart_mcp_core/lib/src/auth/`.
- [x] Isolate `dart:io` behind conditional `if (dart.library.io)` exports (`file_token_store_io.dart` / `_stub.dart`, `authorization_code_flow_io.dart` / `_stub.dart`) to keep `dart_mcp_core` 100% Web/WASM compatible.
- [x] Extend `LlmConfig` with `authMethod`, `oauthProviderId`, `oauthConfig` (nullable) and `resolvedOAuthProviderConfig`; keep `api_key` path fully backward-compatible.
- [x] Extend `LlmProvider` / `OAuthProviderConfig` presets: add `anthropic` / `openai` / `genericOidc` endpoints in a provider registry.
- [x] Wire token resolution into the SDK `AuthProvider` / HTTP transport layers in `llm_service.dart` (Anthropic `_OAuthAnthropicAuthProvider` with `BearerTokenCredentials`, Gemini `_OAuthGeminiAuthProvider`, OpenAI-compatible/Mistral header injection, and `fetchModels`): if `authMethod != apiKey`, attach refreshed OAuth bearer token and skip static `api_key` header.
- [x] Unit tests: device-code polling (success, `slow_down`, `authorization_pending`, `access_denied`, `expired_token`, timeout), token refresh on expiry (`AuthSession`), PKCE `AuthorizationCodeFlow` loopback, `FileTokenStore` round-trip, and `LLMService` header selection per `authMethod`.
- [ ] Manual test: real Anthropic device-code login from CLI.

---

## 24. `tealkit` CLI & `cli.vscode` — SSO Login UX (`tealkit login`)

Moved to [`../mobile_ai_agent/todo.md`](file:///c:/projects/ls/mobile_ai_agent/todo.md) (belongs to TealKit CLI & `cli.vscode`).

---

## 25. `flutter_ui_mcp_core` — Surface SSO Login in Settings UI (Optional, after #23)

**Files:** `flutter_ui_mcp_core/lib/src/widgets/llm_config_form.dart`, `flutter_ui_mcp_core/lib/src/widgets/llm_profiles_tab.dart` (consumed by example apps and TealKit UI)

### Tasks
- [x] Settings UI: per-profile auth method selector (`API key` / `SSO login`); SSO shows device-code dialog with `user_code`, `verification_uri`, copy button, and polling spinner (`SteppedThinkingSpinner`).
- [x] Mobile/web note: `AuthorizationCodeFlow` (loopback listener) only on desktop (`AuthorizationCodeFlow.isSupported` & `SsoLoginDialog.supportsDesktopLoopback`); mobile/web falls back to device-code.
- [x] Honor `TokenStore` abstraction with a `path_provider`-backed (desktop/mobile via `platform_io` + `AppTokenStore`) or host-injected (`FlutterAuthRegistry.configure`) store.
- [x] Tests: widget tests for the SSO dialog states (pending/complete/error, mobile/web fallback, `LlmConfigForm` / `LlmProfilesTab` SSO wiring) in `flutter_ui_mcp_core/test/sso_login_dialog_test.dart`.


---

## 26. `dart_mcp_core` & `flutter_ui_mcp_core` — Remove Legacy `hasDuplicateSignature` Force-No-Tools Short-Circuit

**Files:** `dart_mcp_core/lib/src/agents/agents_engine.dart` (`L1670-L1731`), `flutter_ui_mcp_core/lib/playground_controller.dart` (`L3001-L3064`)

### Root Cause Observed
Both `McpAgentEngine` and `PlaygroundController` still contain a legacy single-duplicate check (`executedSignatures.contains(signature)` / `_executedToolCallSignatures.contains(toolSignature)`) right below `ToolLoopGuard`:
- In coding sessions, re-reading a file (`fs_read_file`), re-running `git status`, or re-running tests (`cargo test` / `dart test`) after an edit is completely normal — yet `hasDuplicateSignature` triggers on the **very first repeat** of identical `toolName|arguments` within a step.
- When it triggers, it sets `forceNoToolCalls = true` / `_forceNoToolCallsNextTurn = true` and injects `"Do NOT call this tool or any other tool again..."`, stripping **all tools (`mcpTools = []`)** on the very next LLM turn:
  1. Models with no tool schema fall back to printing literal `[tool call] fs_read_file(...)` as text, which `LLMService.extractTextualToolCalls` intentionally skips when `tools.isEmpty` (and retrying works immediately because `forceNoToolCalls` resets).
  2. Smart models report *"tool budget exhausted mid-inspection"* even when `maxToolIterations` is `0` (unlimited).

### Required Fixes
- [x] **Remove `hasDuplicateSignature` short-circuit (`agents_engine.dart` & `playground_controller.dart`):**
  - Keep `hasDuplicateId` (only for true protocol duplicate tool-call IDs) and rely on `ToolLoopGuard` (already running immediately above) to detect genuine consecutive infinite loops without blocking legitimate re-reads or re-runs.
  - Ensure `forceNoToolCalls` is only triggered by `LoopAction.block` (true consecutive loop) or an explicit `maxToolIterations > 0` cap — never on a single repeated read/check.
- [x] **Unit Tests:**
  - Verify calling `fs_read_file({"path": "tasks.md"})` twice in a step (e.g. before and after an edit, or after another tool call) succeeds without triggering `forceNoToolCalls` or stripping `mcpTools`.
  - Verify `ToolLoopGuard` still blocks true consecutive infinite loops (`>= maxConsecutiveRepeats`).


---

## 27. `dart_mcp_core` & `flutter_ui_mcp_core` — Refined Human-in-the-Loop (Claude-Style `Accept Edits` Mode & `ToolRiskLevel.delete`)

**Files:** `dart_mcp_core/lib/src/mcp/local_tools.dart`, `dart_mcp_core/lib/src/tools/coding_tools.dart`, new `dart_mcp_core/lib/src/mcp/tool_permission_policy.dart`, `flutter_ui_mcp_core/lib/src/services/tool_permission_service.dart`, `flutter_ui_mcp_core/lib/playground_controller.dart`

### Design
- Split destructive file deletion out of generic `ToolRiskLevel.write` and centralize permission evaluation in `dart_mcp_core` so Flutter App, CLI, VS Code, Visual Studio, and ThiesCoder share one canonical policy engine:
  - **Add `ToolRiskLevel.delete`** in `local_tools.dart` and assign it to `FsDeleteFileTool` (`fs_delete`, `fs_delete_file`), keeping `fs_write_file`, `fs_replace_text`, `fs_patch_file`, `fs_create_dir` as `ToolRiskLevel.write`.
  - **Add pure-Dart `PermissionMode` & `ToolPermissionPolicy` in `dart_mcp_core`:**
    - `PermissionMode.ask`: auto-approve `read`; ask confirmation for `write`, `delete`, `execute`.
    - `PermissionMode.acceptEdits` *(Claude Code style)*: auto-approve `read` + `write` (create/edit/patch files & create dirs) **strictly when the canonicalized target path resolves inside `allowedProjectRoots`**; still require confirmation for `delete`, writes outside allowed project folders, and `execute` (`terminal_exec`).
    - `PermissionMode.fullAuto`: auto-approve `read`, `write`, `execute`, `network` (`delete` remains separately toggleable via `autoApproveDelete`, default `false`).
    - `PermissionMode.custom`: explicit per-category booleans (`read`, `write`, `delete`, `execute`, `network`).
  - **Path-containment evaluator**: `policy.shouldAutoApprove(toolName, arguments, riskLevel, allowedProjectRoots: ...)` canonicalizes relative/absolute target paths (`path` / `file` / `filePath` / `destination`) and verifies containment (`p.isWithin`) before auto-approving `write` in `acceptEdits` mode.

### Tasks
- [x] Add `ToolRiskLevel.delete` to `dart_mcp_core/lib/src/mcp/local_tools.dart` and update `FsDeleteFileTool` in `coding_tools.dart` (plus `inferRiskLevel` for `*delete*` / `*remove*`).
- [x] Add `PermissionMode` and `ToolPermissionPolicy` (`shouldAutoApprove`, YAML/JSON serialization, backward-compatible defaults) in `dart_mcp_core`.
- [x] Update `flutter_ui_mcp_core`'s `ToolPermissionSettings` & `PlaygroundController` (`L2671`, `L3102`) to delegate to `ToolPermissionPolicy` with the active workspace root(s) and add `ToolApprovalDecision.acceptEditsInWorkspace` to the approval card.
- [x] Unit tests: `acceptEdits` auto-approves `fs_write_file` / `fs_replace_text` inside `allowedProjectRoots`, rejects/prompts on `../escape` path traversal, prompts on `fs_delete_file` and `terminal_exec`, and preserves backward compatibility with existing `permissions.yaml`.


---

## 28. `flutter_ui_mcp_core` — Deduplicate Extracted `DocumentPart` Chip & Fix `0 KB` Size Display in `ChatBubble`

**File:** `flutter_ui_mcp_core/lib/src/widgets/chat_bubble.dart` (`_buildParts` `L1868-L1890`, `_buildDocumentPartChip` `L1950-L1988`)

### Root Cause Observed
When `PlaygroundController.attachmentTextExtractor` extracts text from an attached PDF/DOCX (`playground_controller.dart:2454`), it creates a text-only `DocumentPart(fileName: att.name, mimeType: att.mimeType, textContent: extracted)` (`bytes: null`) alongside the original `MessageAttachment` on `userMsg`:
1. In `chat_bubble.dart` (`_buildParts`, `L1880-L1889`), `ImagePart` is deduplicated against `msg.attachments`, **but `DocumentPart` is not deduplicated** — so the user message bubble renders **two chips** for the same PDF: `📎 file.pdf 12 KB` and `📄 file.pdf 0 KB`.
2. In `_buildDocumentPartChip` (`L1982`), size is computed solely from `part.bytes?.length ?? 0`, which displays misleading **`0 KB`** for any text-only `DocumentPart` (`bytes == null`, `textContent != null`).

### Required Fixes
- [x] **Deduplicate `DocumentPart` against `attachments` in `_buildParts` (`chat_bubble.dart`):**
  - Build `attNames = attachments?.map((a) => a.name.toLowerCase()).toSet() ?? <String>{}` and skip rendering a `DocumentPart` when `attNames.contains(p.fileName.toLowerCase())` (the attachment chip already renders the file name and real size).
- [x] **Show text length fallback in `_buildDocumentPartChip` (`chat_bubble.dart`):**
  - When rendering standalone `DocumentPart` chips with `part.bytes == null` and non-empty `part.textContent`, display the UTF-8 / character size (e.g. `~N KB` or `N chars`) instead of `0 KB`.
- [x] **Widget Test:**
  - Verify a `ChatMessage` carrying both `MessageAttachment(name: 'doc.pdf', sizeBytes: 12000)` and extracted `DocumentPart(fileName: 'doc.pdf', textContent: '...')` renders only a single chip with `12 KB` (no duplicate `0 KB` chip).

---

## 29. `dart_mcp_core` & `flutter_ui_mcp_core` — Display Live Hypura Prefill Progress During Streaming (`reasoning_content` / `hypura_status`)

**Code Recommendations:** See [`todo_src.md`](todo_src.md#section-29--live-hypura-prefill-progress-during-streaming-reasoning_content--hypura_status) for full drop-in snippets and Hypura SSE payload format.

**Files:**
- `dart_mcp_core/lib/src/llm/llm_service.dart` (lines 1402–1432)
- `flutter_ui_mcp_core/lib/playground_controller.dart` (lines 2945–2987)
- `flutter_ui_mcp_core/lib/src/widgets/chat_bubble.dart` (lines 208–215)
- `flutter_ui_mcp_core/lib/src/widgets/agent_inspector.dart` (line 314, optional)

### Context / Root Cause
When running large-context prompts (e.g. 25K–45K tokens with 20+ tools) against a local OpenAI-compatible server like **Hypura** (v0.3.1+), prompt prefill can take 1–10 minutes before the first generated token arrives.
- Hypura streams real-time prefill progress over SSE on every chunk via:
  1. `delta.reasoning_content`: human-readable status lines prefixed with `[Hypura]`, e.g. `[Hypura] Prefill: 10240/40863 tokens (25%, 59.8 tok/s, ETA ~8m 32s)` or `[Hypura] Restored 34686 cached prefix tokens — prefilling 1208 new tokens...`.
  2. Top-level `hypura_status` JSON object (`phase`, `processed_tokens`, `total_tokens`, `reused_tokens`, `percent`, `tok_per_sec`, `elapsed_secs`, `eta_secs`) on progress and heartbeat chunks.
- Currently in `dart_mcp_core/lib/src/llm/llm_service.dart` (lines 1402–1432), `choice.delta.hasReasoningContent` is detected, **but the actual text is discarded** and replaced with a hardcoded `statusMessage: 'Model reasoning...'` (throttled to `heartbeatInterval`), and `sawReasoningContent` is set to `true` unconditionally.
- In `flutter_ui_mcp_core/lib/playground_controller.dart` (lines 2962–2983), the streaming loop reads `chunk.textDelta` and `chunk.isDone` but **ignores `chunk.statusMessage`**, and `chat_bubble.dart` (lines 208–215) renders only `SteppedTypingIndicator()` with no status text until `message.content` becomes non-empty.

### Required Changes (see [`todo_src.md`](todo_src.md))
- [x] **1. Forward Hypura progress lines in `dart_mcp_core` (`llm_service.dart` lines 1402–1432):**
  - When `choice.delta.hasReasoningContent` is true, read `final reasoningText = choice.delta.reasoningContent?.trim() ?? '';` and check `isHypuraStatus = reasoningText.startsWith('[Hypura]')`.
  - Only set `sawReasoningContent = true` when `!isHypuraStatus` so server prefill progress does not falsely trigger `hadReasoning` truncation warnings.
  - When `isHypuraStatus`, yield `LLMStreamChunk(textDelta: '', statusMessage: reasoningText.replaceFirst('[Hypura] ', ''))` immediately (resetting `lastHeartbeatAt = DateTime.now()`), keeping the existing throttled `'Model reasoning...'` fallback for normal model thinking tokens.
  - Note: `agents_engine.dart` already logs and emits `AgentLogEvent(chunk.statusMessage!)`, so agent runs will automatically surface live prefill status.
  - Optional enhancement: parse `hypura_status` inside `_OpenAiCompatiblePatchClient._patchSseLine` if structured progress bar telemetry (`percent`, `processed_tokens`, `total_tokens`, `eta_secs`) is needed on `LLMStreamChunk`.
- [x] **2. Track `streamingStatus` in `PlaygroundController` (`playground_controller.dart` lines 2945–2987):**
  - Add `String? _streamingStatus;` and public getter `String? get streamingStatus => _streamingStatus;`.
  - Inside `await for (final chunk in LLMService.generateStream(...))`:
    - If `chunk.statusMessage != null && chunk.statusMessage!.isNotEmpty`: set `_streamingStatus = chunk.statusMessage;` and call `_notifyStreamingListeners();`.
    - When `chunk.textDelta.isNotEmpty`: clear `_streamingStatus = null;` before writing `textDelta`.
  - In the `finally` block: clear `_streamingStatus = null;`.
- [x] **3. Render live `streamingStatus` in `ChatBubble` (`chat_bubble.dart` lines 208–215) & `AgentInspector` (`agent_inspector.dart` line 314):**
  - When `showTypingIndicator` is true (`isActive && !isUser && message.content.isEmpty`), render `controller?.streamingStatus` in a muted monospace `Text` widget next to `SteppedTypingIndicator()` (inside a `Row` with `Flexible`).
  - Optionally show `widget.controller.streamingStatus ?? 'Processing'` in `agent_inspector.dart` line 314.
- [x] **4. Unit Tests (`dart_mcp_core/test/` & `flutter_ui_mcp_core/test/`):**
  - Verify `[Hypura] Prefill: ...` in `delta.reasoning_content` yields `LLMStreamChunk.statusMessage` without polluting `textDelta` or final `LLMResponse.text`.
  - Verify `PlaygroundController.streamingStatus` updates during prefill chunks and clears once `textDelta` arrives or streaming finishes.

---

## 30. `dart_mcp_core` & `flutter_ui_mcp_core` — Local Claude Code CLI Provider & Dedicated Engine (Desktop-Only)

**Reference Implementations:** `../mobile_ai_agent/docs/claude_code_engine_plan.md`, `../mobile_ai_agent/cli.vscode/src/claudeCodeBackend.ts`, `../mobile_ai_agent/cli.vs/Services/ClaudeCodeBackend.cs`

### Architecture & Naming Decision
- **Provider enum value**: Add `LlmProvider.claudeCode` (`configKey: 'claude_code'`, `displayName: 'Claude Code (Local CLI)'`) so it plugs cleanly into existing LLM profiles, persistence, and dropdown switching.
- **Dedicated service (NOT HTTP `LLMService.generate`)**: Implement a dedicated `ClaudeCodeService` communicating over stdin/stdout NDJSON (`claude -p --input-format stream-json --output-format stream-json --include-partial-messages --verbose`), because the local `claude` CLI is an autonomous agent engine with its own tool loop, session resume (`--resume <session_id>`), permission control handshake (`control_request` / `control_response`), and local auth (`claude login` — zero credentials stored by our app).
- **Desktop-only & WASM-safe**: Isolate `dart:io` `Process.start` behind conditional `if (dart.library.io)` exports (`claude_code_service_io.dart` / `claude_code_service_stub.dart`) and hide `LlmProvider.claudeCode` from the provider selector on Web, Android, and iOS.

### Phase 30.1 — `dart_mcp_core` Protocol & Subprocess Service
- [x] Add `LlmProvider.claudeCode` to `dart_mcp_core/lib/src/models/models.dart` and optional persistence fields on `LlmConfig` (`claudeCliPath`, `claudePermissionMode` [`default` | `acceptEdits` | `plan` | `auto`], `claudeAdditionalDirs` [`List<String>` for `--add-dir`], `shareTealKitMcp` — reusing `reasoningEffort` for `--effort` and `model` for `--model`).
- [x] Create pure-Dart `dart_mcp_core/lib/src/claude_code/claude_code_protocol.dart` (zero `dart:io`):
  - `ClaudeModelOption`, `ClaudeRateLimitWindow`, `ClaudeRateLimitInfo` (`fiveHour` & `sevenDay` utilization + `resetsAt`), `ClaudeParserState`, `FALLBACK_CLAUDE_MODELS`, `normalizeClaudeModels(...)`, `encodeClaudeProjectSlug(...)`, `buildClaudeMcpConfigObject(...)`.
  - Pure-Dart helper for parsing/updating `.claude/settings.local.json` `permissions` (`allow`, `ask`, `deny` arrays while preserving unrelated JSON keys), invoked via WASM-safe `platform_io` file helpers on desktop.
  - Defensive `translateClaudeStreamObject(...)` handling `system/init`, `control_response` (`models` / `supported_models` / `account.tokenSource`), `stream_event` (`text_delta`, `thinking_delta`, `content_block_start`), `assistant` (`tool_use`), `user` (`tool_result`), `control_request` (`can_use_tool`), `result` (usage + `total_cost_usd`), and `rate_limit_event`, safely ignoring unknown future event types/subtypes.
- [x] Create conditional `ClaudeCodeService` (`claude_code_service.dart`, `claude_code_service_io.dart`, `claude_code_service_stub.dart`) and export via `dart_mcp_core.dart`:
  - Binary auto-detection (`~/.local/bin/claude.exe`, `%APPDATA%\npm\claude.cmd`, `%LOCALAPPDATA%\Programs\claude\claude.exe`, `~/.claude/local/claude`, `PATH`, plus Windows Git Bash detection for `CLAUDE_CODE_GIT_BASH_PATH`).
  - `--version` probe and `control_request` `{"subtype":"initialize"}` handshake to query live account models, `supportsEffort`, `supportedEffortLevels`, and auth status before the first prompt.
  - Expose live `ClaudeRateLimitInfo`, `toolsCount`, `activeModel`, `loggedIn`, and `version`.
  - `sendPrompt(text, {images, contextFiles})`, `respondPermission(requestId, approved, {always})`, `--resume <session_id>`, `--effort` + `CLAUDE_CODE_EFFORT_LEVEL`, `--add-dir`, optional `--mcp-config <temp.json>`, `cancel()`, `clearSession()`, and `dispose()`.

### Phase 30.2 — `flutter_ui_mcp_core` Controller Routing, Dedicated Settings & Inspector UI
- [x] Route `PlaygroundController.sendMessage(...)` / `cancelGeneration()` / `clearChat()` to `ClaudeCodeService` when `activeLlmConfig.provider == LlmProvider.claudeCode` (bypassing `LLMService` completely):
  - Map `text_delta` → live streaming chat bubble, `thinking_delta` → `streamingStatus`, `tool_use` / `tool_result` → tool call/result bubbles & inspector logs, `can_use_tool` → existing `PendingToolApprovalCard` + `respondPermission(...)`, `result` → usage/cost & retained `sessionId`, `rate_limit_event` → live `claudeRateLimitInfo` getter.
  - Expose `claudeActiveModel`, `claudeToolsCount`, `claudeLoggedIn`, `claudeVersion`, and `.claude/settings.local.json` rule load/save helpers (backed by WASM-safe `platform_io`).
  - Keep session state independent when switching between standard LLM profiles and Claude Code.
- [x] Hide `LlmProvider.claudeCode` from `LlmConfigForm` / `LlmProfilesTab` dropdown on Web, Android, and iOS (`!kIsWeb && desktop platforms`).
- [x] Create dedicated `ClaudeCodeConfigPanel` (matching `cli.vs` / `cli.vscode` Settings) shown in `LlmConfigForm` / `LlmProfilesTab` whenever `LlmProvider.claudeCode` is selected:
  - **Hide incompatible controls**: Base URL, API Key, SSO Login, Temperature, Top-K/P, Max Tokens, Repeat Penalty, Seed, Streaming, Native Tool Call, and Global Tool Rules/Strategy.
  - **Card 1 — `Claude Code CLI Settings`**:
    - `Claude CLI Executable Path (optional)` (`Auto-detect 'claude' on PATH`, detected version & auth status, Refresh/Test button, non-blocking install & `claude auth login` guidance when missing).
    - Dynamically populated **Model** dropdown (from `initialize` handshake, e.g. `Default (recommended) (...)`, with fallback presets) + Refresh button.
    - **Permission Mode (`--permission-mode`)** dropdown (`default`, `acceptEdits`, `plan`, `auto`).
    - **Default Reasoning Effort (`--effort`)** dropdown (`Model Default`, `low`, `medium`, `high`, `xhigh`, `max` — filtered by `supportedEffortLevels` and disabled/hidden when `supportsEffort == false`, e.g. Haiku).
    - **Additional Allowed Directories (`--add-dir`, one per line)** multiline input.
    - Optional **Share MCP Servers (`--mcp-config`)** toggle.
    - Quick action buttons: `/compact Context`, open/create `CLAUDE.md`, open/create `.claude/settings.local.json`.
  - **Card 2 — `Permission Rules (.claude/settings.local.json)`**:
    - Rule type selector (`Allow` / `Ask` / `Deny`), pattern input (`e.g. Bash(dotnet test:*) or Read(//c/projects/**)`), `+ Add`, Refresh button, and removable rule chips (`ALLOW` / `ASK` / `DENY`).
- [x] Update `AgentInspector` (`agent_inspector.dart`) for `LlmProvider.claudeCode` mode to show **only Claude Code usage statistics & session status** (hiding the API per-1M-token pricing banner & static API context-window bar):
  - **`Claude Usage Limits (Pro / Max)`** card with **5-Hour Session Window** (`%` + progress bar + `Resets at <time>`) and **Weekly Limit (7 Days)** (`%` + progress bar + `Resets <day/time>`), fed live from `rate_limit_event`.
  - Compact Claude telemetry header/cards: active model, status (`Working...` / `Idle`), session token count (`N tok`), active tool count (`N tools`), and live execution logs.

### Phase 30.3 — Tests & Verification
- [x] Pure-Dart unit tests in `dart_mcp_core/test/claude_code_protocol_test.dart` covering NDJSON event translation (`rate_limit_event`, `control_response`, etc.), malformed/unknown event resilience, model normalization, effort capabilities, `buildClaudeMcpConfigObject`, and `.claude/settings.local.json` rule JSON round-trip.
- [x] Widget & controller tests in `flutter_ui_mcp_core/test/claude_code_ui_test.dart` verifying desktop-only dropdown visibility, `ClaudeCodeConfigPanel` field hiding & `.claude/settings.local.json` add/remove UI, dynamic model/effort switching, `AgentInspector` Claude mode (5h/7d usage limits shown, API pricing card hidden), and mocked streaming + permission bridge in `PlaygroundController`.
- [x] Sequential `dart analyze` / `dart test` / `flutter analyze` / `flutter test` and WASM-safety import check (no unconditional `dart:io` imports).

---

## 31. `dart_mcp_core` & `flutter_ui_mcp_core` — Keep System + Tools Prompt Prefix Deterministic for Local Disk KV Prefix Caching (Hypura / `llama.cpp`)

**Files:**
- `flutter_ui_mcp_core/lib/playground_controller.dart` (system prompt assembly lines 2815–2875 & tool list assembly)
- `dart_mcp_core/lib/src/agents/agents_engine.dart` (agent system prompt & tool list ordering)
- `dart_mcp_core/lib/src/llm/llm_service.dart` (OpenAI-compatible `tools` serialization & stream keep-alive timeout handling)

### Root Cause Observed
On hybrid recurrent/DeltaNet models (such as **`Qwen4-35B-A3B`** on **Hypura v0.3.3** with persistent Disk KV prefix caching in `~/.hypura/kv_cache/`), restoring a 35K-token 22-tool prefix takes **`~177 ms`** (`3,360 tok/s` effective prefill) vs **`~8–10 minutes`** for a cold prefill — **but only when token `0..sys_end` matches byte-for-byte**. Even a 1-token change inside the leading `system` prompt or tool schemas invalidates the entire 35K Disk KV snapshot:
1. **Dynamic date/time or session metadata in `system` prompt**: Injecting today's date (`2026-12-20` vs `2026-12-19`), current time, or volatile session IDs inside the `system` message causes a full cold prefill every day/session.
2. **Non-deterministic MCP tool ordering**: When multiple MCP servers connect asynchronously across app restarts, `_mcpManager.availableTools` / `mcpTools` can arrive in a different order, changing the serialized `tools` JSON block even though the exact same 22 tools are connected.
3. **Volatile mid-system blocks**: Appending mutable state (such as `[Active]`/`[Inactive]` skill flags or volatile memory snippets) ahead of static instructions/tool schemas breaks prefix reuse on subsequent turns.
4. **Client disconnect during long cold prefill**: If a client drops the SSE stream at ~80% prefill before the server finishes saving the system+tools Disk KV checkpoint, the next retry starts over from `0`.

### Required Changes
- [x] **1. Deterministic tool schema ordering (`dart_mcp_core` & `flutter_ui_mcp_core`):**
  - Sort the outgoing `tools` list deterministically by `tool.name` (and preserve deterministic key ordering in tool parameter schemas) before passing to `LLMService.generate` / `LLMService.generateStream` (in both `PlaygroundController` and `McpAgentEngine`, or centrally inside `LLMService._buildOpenAiTools`).
- [x] **2. Keep volatile date/time & session metadata out of the `system` prompt:**
  - Never inject `DateTime.now()` / current date / session timestamps into the leading `system` prompt block.
  - When temporal context (today's date, timezone, current workspace/file context) is needed by the model, inject it as a concise prefix on the **first `user` message** (or trailing per-turn context message) — *after* the static `system` + `tools` block so the 34K+ prefix remains 100% cacheable across days and restarts.
  - Also sort `_dynamicSkills` deterministically by `name` in `playground_controller.dart` (lines 2841–2857) and avoid mutating static prefix sections unnecessarily.
- [x] **3. Ensure SSE keep-alive / `[Hypura]` progress chunks reset stream inactivity timeout:**
  - Verify `timedStream` (`llm_service.dart` line 1380) treats every SSE chunk (including empty heartbeat chunks and `[Hypura] Prefill: ...` `reasoning_content` chunks emitted every chunk / 10s) as activity so long 7–10 min cold prefills never get aborted prematurely by the client before Hypura persists the Disk KV snapshot.
- [x] **4. Unit Tests (`dart_mcp_core/test/` & `flutter_ui_mcp_core/test/`):**
  - Verify two calls with the same MCP tools registered in different insertion orders produce **byte-identical** serialized OpenAI `tools` JSON payloads.
  - Verify dynamic date/context metadata is placed in the user turn rather than mutating the leading `system` message.

---

## 32. `dart_mcp_core` & `flutter_ui_mcp_core` — Windows Claude Code CLI Path Resolution, `.cmd` Space-Quoting, and Missing-CLI Install Prompt

**Files:**
- `dart_mcp_core/lib/src/claude_code/claude_code_service_io.dart` (`findClaudeCliPath`, `probeVersion`, `_probeInitializeHandshake`, `start`, `runCompletionStream`)
- `flutter_ui_mcp_core/lib/src/widgets/claude_code_config_panel.dart` (or `llm_config_form.dart` where Claude CLI detection/status is rendered)

### Root Cause Observed (Reported on Windows with Node.js / NVM symlink under `C:\Program Files\nodejs\claude.cmd`)
1. **Windows `.cmd` / `.bat` paths containing spaces fail when launched with `runInShell: true`:**
   - `claude_code_service_io.dart` calls `Process.run(bin, ..., runInShell: useShell)` (`probeVersion` L185) and `Process.start(cliPath, args, ..., runInShell: useShell)` (`_probeInitializeHandshake` L257, `start` L456, `runCompletionStream` L783) whenever `cliPath` ends in `.cmd` or `.bat`.
   - For npm-installed `@anthropic-ai/claude-code`, the package ships `cli.js` + `claude.cmd` (no `claude.exe` inside `node_modules/@anthropic-ai/claude-code/bin/`), so `_preferNativeWindowsBinary` returns `C:\Program Files\nodejs\claude.cmd`.
   - Passing a path containing spaces to `cmd.exe /c` via `runInShell: true` causes Windows `cmd.exe` to split on the space and fail with: `Der Befehl "C:\Program" ist entweder falsch geschrieben oder konnte nicht gefunden werden.` (exit code 1).
2. **Entering a directory as `claudeCliPath` fails instead of resolving `claude.exe` / `claude.cmd` inside it:**
   - `findClaudeCliPath()` only checks `File(explicit).existsSync()`, does not strip surrounding quotes from `explicit` or `PATH` entries, and does not check `Directory(explicit).existsSync()` (e.g. `C:\Program Files\nodejs` or `C:\Users\<user>\AppData\Roaming\nvm\v26.12.1`).
   - Standard Windows candidate search should also check `%NVM_SYMLINK%` and `%ProgramFiles%\nodejs` (`claude.exe` / `claude.cmd`).
3. **Missing CLI UX (`CLAUDE_NOT_FOUND`):**
   - Add a `findNpmCliPath()` helper so desktop UI (`ClaudeCodeConfigPanel` / error banner) can detect if `npm` is installed and offer a confirmation dialog to run `npm install -g @anthropic-ai/claude-code` (or show clear native installer / Node.js install instructions when `npm` is absent).

### Required Changes
- [x] **1. Safe Windows `.cmd` / `.bat` invocation in `claude_code_service_io.dart`:**
  - Replace all `runInShell: useShell` spawns/runs (`probeVersion`, `_probeInitializeHandshake`, `start`, `runCompletionStream`) with a shared helper that invokes `Platform.environment['ComSpec'] ?? 'cmd.exe'` with `runInShell: false` and explicit `/d`, `/s`, `/c` quoting (or directly executes `node.exe` + `<dir>/node_modules/@anthropic-ai/claude-code/cli.js` when present so no `cmd.exe` shell is needed at all!).
  - Ensure arguments containing spaces (e.g. `--add-dir`, `--mcp-config`, `--system-prompt-file`) are properly quoted.
- [x] **2. Directory & quote-safe `findClaudeCliPath()` in `claude_code_service_io.dart`:**
  - Strip surrounding `"` / `'` from configured `cliPath` and `PATH` entries.
  - If configured `cliPath` is a directory (`Directory(cleaned).existsSync()`), probe inside it for `claude.exe`, `claude.cmd`, `claude.bat`, `bin/claude.exe`, `bin/claude.cmd`, `node_modules/@anthropic-ai/claude-code/bin/claude.exe` (and `claude`, `bin/claude` on POSIX); never treat a directory as an executable.
  - Add `%NVM_SYMLINK%` and `%ProgramFiles%\nodejs` to Windows fallback candidates.
- [x] **3. `findNpmCliPath()` + Install Confirmation Popup in `flutter_ui_mcp_core`:**
  - Expose `ClaudeCodeService.findNpmCliPath()` (checking `PATH`, `%NVM_SYMLINK%`, `%ProgramFiles%\nodejs`, `%APPDATA%\npm`).
  - When `CLAUDE_NOT_FOUND` occurs or user clicks `Install Claude CLI` in `ClaudeCodeConfigPanel`, show a warning confirmation dialog offering to run `npm install -g @anthropic-ai/claude-code` if `npm` is found, or clear manual install instructions (`irm https://claude.ai/install.ps1 | iex` / Node.js + npm) if `npm` is missing.
- [x] **4. Unit Tests (`dart_mcp_core/test/`):**
  - Test resolving a directory containing `claude.cmd` / `claude.exe` and rejecting a directory with no `claude` binary.
  - Test spawning a `.cmd` script inside a temporary directory whose path contains spaces on Windows (e.g. `tealkit space test/claude.cmd`).

---

## 33. `dart_mcp_core`, `flutter_ui_mcp_core` & `flutter_ui_mcp` — Interactive Claude Code `AskUserQuestion` Support

*(Versions: `dart_mcp_core 1.5.33`, `flutter_ui_mcp_core 1.5.39`, `flutter_ui_mcp 1.5.39`, `flutter_ui_mcp_embedded 1.5.42`, `flutter_a2ui_mcp 1.2.23`)*

**Files:**
- `dart_mcp_core/lib/src/claude_code/claude_code_service_io.dart`
- `flutter_ui_mcp_core/lib/src/services/tool_permission_service.dart`
- `flutter_ui_mcp_core/lib/playground_controller.dart`
- `flutter_ui_mcp_core/lib/src/widgets/pending_tool_approval_card.dart`
- `flutter_ui_mcp_core/lib/src/widgets/mcp_chat_view.dart`
- `flutter_ui_mcp/lib/flutter_ui_mcp_widget.dart`
- `flutter_ui_mcp_core/test/claude_code_ui_test.dart`

### Root Cause Observed
In headless `stream-json` mode (`-p --permission-prompt-tool stdio`), Claude Code CLI sends `AskUserQuestion` as a `can_use_tool` control request and expects user answers in `control_response.response.updatedInput.answers` (`{ "<question text>": "<selected answer>" }`). Returning plain approval without `updatedInput.answers` (or auto-allowing `AskUserQuestion` via `updatedPermissions` / `--permission-mode auto`) caused Claude Code CLI to immediately return `"The user did not answer the questions."`.

### Completed Changes
- [x] **1. `dart_mcp_core` (`claude_code_service_io.dart`):**
  - Guarded `ClaudeCodeService.respondPermission` so `AskUserQuestion` never receives `updatedPermissions` auto-allow rules even if `always: true` is passed.
- [x] **2. `flutter_ui_mcp_core` (`tool_permission_service.dart`, `playground_controller.dart`, `pending_tool_approval_card.dart`, `mcp_chat_view.dart`):**
  - Added `AskUserQuestionHandler` typedef, `PendingToolApproval.answersCompleter`, and `isAskUserQuestion` getter.
  - Added `PlaygroundController.onAskUserQuestion` callback and `respondToAskUserQuestion(Map<String, String>? answers)` (safely completing/clearing `answersCompleter` in `cancelGeneration()`).
  - Intercepted `ClaudePermissionRequestEvent` for `AskUserQuestion` in `_sendMessageViaClaudeCode`, invoking `onAskUserQuestion` or falling back to a built-in inline `_AskUserQuestionCard` inside `PendingToolApprovalCard` (single-select, multi-select, custom answer override, and dismiss), and replying with `updatedInput: {...input, 'answers': answers}` (`always: false`).
  - Wired `onAskUserQuestionSubmitted: widget.controller.respondToAskUserQuestion` in `McpChatView`.
- [x] **3. `flutter_ui_mcp` (`flutter_ui_mcp_widget.dart`):**
  - Wired `onAskUserQuestionSubmitted: _controller.respondToAskUserQuestion` to `PendingToolApprovalCard`.
- [x] **4. Unit & Widget Tests (`flutter_ui_mcp_core/test/claude_code_ui_test.dart`):**
  - Added controller test verifying `onAskUserQuestion` returns `updatedInput.answers` with `always: false`.
  - Added widget test verifying inline `_AskUserQuestionCard` option selection, custom answer override, and dismiss (fixed `Material` background layering for `ListTile`/`CheckboxListTile` ink splashes).

---

## 34. `dart_mcp_core`, `flutter_ui_mcp_core` & `flutter_ui_mcp` — Antigravity-Style Prompt Queue & Mid-Turn Steering (Queue, Send Now `→`, Reorder `↑`/`↓`, Remove `✕`)

**Files:**
- `dart_mcp_core/lib/src/agents/agents_engine.dart` (`McpAgentEngine` mid-turn user steering)
- `dart_mcp_core/lib/src/claude_code/claude_code_service.dart`, `claude_code_service_io.dart`, `claude_code_service_stub.dart` (`steerPrompt` / mid-turn stdin injection)
- `flutter_ui_mcp_core/lib/src/models/queued_prompt.dart` (new pure model, exported via `flutter_ui_mcp_core.dart`)
- `flutter_ui_mcp_core/lib/playground_controller.dart` (queue state, auto-drain, mid-turn steering)
- `flutter_ui_mcp_core/lib/src/widgets/prompt_queue_panel.dart` (new compact Antigravity-style queue tray widget)
- `flutter_ui_mcp_core/lib/src/widgets/mcp_chat_input_bar.dart` (keep input & attachments active while generating + Queue & Stop buttons + `PromptQueuePanel`)
- `flutter_ui_mcp/lib/flutter_ui_mcp_widget.dart` (`_buildInputBar` wired to `PromptQueuePanel`, Queue + Stop buttons, and active input while generating)
- `dart_mcp_core/test/` & `flutter_ui_mcp_core/test/` (unit + widget tests)

### Goal / UX Specification
While an agent turn is running (`isGenerating == true`), the chat input box must remain **active and editable** (never idle/locked) so the user can compose follow-up prompts into an Antigravity-style **Prompt Queue** above the composer:
- **Queue while running:** Submitting text (and optional attachments/images) while `isGenerating == true` appends a `QueuedPrompt` to the queue and clears the composer immediately.
- **Auto-drain:** When the active turn finishes normally (not stopped via Cancel), the first queued prompt automatically starts as the next turn.
- **Keep queue on Stop:** Clicking **Stop (`cancelGeneration()`)** stops the active turn but preserves remaining queued items so the user can edit, reorder, remove, or trigger them manually.
- **Per-item controls in the Queue Tray:**
  - **`→` Send Now (Steer):** Immediately removes the item from the queue and injects it into the actively running agent engine without waiting for the current multi-step turn to finish.
  - **`↑` / `↓` Reorder:** Move queued prompts up or down in execution order (disabled at top/bottom bounds).
  - **`✕` Remove:** Delete an item from the queue (plus optional `Clear all` in the header).

### Required Changes

#### Phase 34.1 — `dart_mcp_core`: Mid-Turn Steering in `McpAgentEngine` & `ClaudeCodeService`
- [x] **`McpAgentEngine` (`agents_engine.dart`):**
  - Maintain a per-agent steering buffer (`Map<String, List<ChatMessage>> _pendingSteerMessages`) and emit a new `AgentSteerInjectedEvent(String message)` (sealed subtype of `AgentEvent`) when a steered prompt is consumed.
  - Add `bool injectUserMessage(String agentKey, String text, {List<ChatContentPart>? parts})` (returns `true` if `agentKey` is currently running and the message was queued for mid-turn injection, `false` otherwise).
  - At the top of each tool-loop iteration (and immediately after tool results are appended, before the next LLM call), drain `_pendingSteerMessages[agentKey]` into the conversation `messages` list as `ChatRole.user` messages and emit `AgentSteerInjectedEvent` so the LLM immediately adjusts its plan on the next step without losing completed tool work.
  - Clear any leftover `_pendingSteerMessages[agentKey]` on `cancel(agentKey)` / run completion.
- [x] **`ClaudeCodeService` (`claude_code_service.dart`, `claude_code_service_io.dart`, `claude_code_service_stub.dart`):**
  - Add `bool steerPrompt(String text, {List<({String mimeType, String base64Data})> images = const [], List<String> contextFiles = const []})`: when `isRunning && state.isTurnActive`, writes a `{"type":"user","message":{"role":"user","content":[...]}}` NDJSON frame directly to `stdin` (Claude Code `--input-format stream-json` natively injects mid-turn user frames) without resetting `state.isTurnActive` or emitting a duplicate `ClaudeStartEvent`.

#### Phase 34.2 — `flutter_ui_mcp_core`: `QueuedPrompt`, `PlaygroundController` Queue & `PromptQueuePanel`
- [x] **Model (`queued_prompt.dart`):**
  - `class QueuedPrompt { final String id; final String text; final List<MessageAttachment> attachments; final List<ChatContentPart> parts; final DateTime createdAt; }`
- [x] **Controller API (`playground_controller.dart`):**
  - Add `final List<QueuedPrompt> _promptQueue = [];` and `final List<ChatMessage> _pendingSteerMessages = [];`.
  - Expose:
    - `List<QueuedPrompt> get promptQueue => List.unmodifiable(_promptQueue);`
    - `QueuedPrompt enqueuePrompt(String text, {List<MessageAttachment>? attachments, List<ChatContentPart>? parts})`
    - `void moveQueuedPromptUp(String id)` / `void moveQueuedPromptDown(String id)` / `void reorderQueuedPrompt(int oldIndex, int newIndex)`
    - `void removeQueuedPrompt(String id)` / `void clearPromptQueue()`
    - `Future<void> sendQueuedPromptNow(String id)` — removes the item from `_promptQueue`:
      - If `!_generating`: immediately calls `sendMessage(item.text, attachments: item.attachments)`.
      - If `_generating && isClaudeCodeActive`: appends the user `ChatMessage` to `_messages`, logs `[Steer]`, and calls `_claudeCodeService!.steerPrompt(...)`.
      - If `_generating` (standard LLM / MCP tool loop): appends the user `ChatMessage` to `_messages`, pushes it into `_pendingSteerMessages` (drained at the top of `while (continueLoop)` before the next LLM call — and if currently mid-stream before any tool execution, optionally sets `_steerInterruptRequested = true` so the active stream yields immediately to the steered LLM turn without printing `⏹️ Generation stopped by user.`).
  - Update `sendMessage(String text, {List<MessageAttachment>? attachments})`:
    - When `_generating == true`: instead of silently returning, snapshot `attachments` + `_pendingParts`, call `enqueuePrompt(...)`, clear `_pendingParts`, and `notifyListeners()`.
    - In `finally` after `_generating = false`: if `!_cancelRequested && _promptQueue.isNotEmpty`, dequeue the first item (`_promptQueue.removeAt(0)`) and schedule `Future.microtask(() => sendMessage(next.text, attachments: next.attachments))`.
    - In `clearChat()`: clear `_promptQueue` and `_pendingSteerMessages`.
- [x] **Queue UI (`prompt_queue_panel.dart`):**
  - Render a compact, themed tray (max height ~150px scrollable) right above the input box whenever `controller.promptQueue.isNotEmpty`:
    - Header row: queue icon + `Queued (${queue.length})` + `Clear` action.
    - Compact item cards with index badge, single-line ellipsis preview + tooltip of full text, optional attachment count badge, and 4 compact icon buttons: **`→` (Send Now)**, **`↑` (Move Up)**, **`↓` (Move Down)**, **`✕` (Remove)**.
- [x] **Composer updates (`mcp_chat_input_bar.dart` & `flutter_ui_mcp_widget.dart`):**
  - Keep `SubPromptListEditor`, attach button, and clipboard paste button **enabled** while `isGenerating == true`.
  - Update `hintText` while generating to `'Add a follow-up to the queue...'`.
  - Render `PromptQueuePanel(controller: ...)` directly above the composer in both `McpChatInputBar` and `McpPlayground._buildInputBar`.
  - In `trailing` when `isGenerating == true`, render a compact `Row(mainAxisSize: MainAxisSize.min)` containing:
    1. **Queue/Send button** (enabled when composer has text or attachments; tooltip: `'Add to queue'`, calls `onSend` → `enqueuePrompt`).
    2. **Stop button** (`Icons.stop_rounded` in `errorContainer`, tooltip: `'Stop generation'`, calls `cancelGeneration()`).
  - Ensure `Enter` / submit shortcut while generating triggers `onSend` (queuing the prompt and clearing `_inputCtrl` + `_attachments`).

#### Phase 34.3 — Tests & Verification
- [x] `dart_mcp_core/test/`: unit test `McpAgentEngine.injectUserMessage(...)` verifying a steered user message is injected between tool-call iterations and emits `AgentSteerInjectedEvent`.
- [x] `flutter_ui_mcp_core/test/`:
  - Controller tests for `enqueuePrompt`, `moveQueuedPromptUp`/`Down`, `removeQueuedPrompt`, auto-drain after turn completion, preserving queue on `cancelGeneration()`, and `sendQueuedPromptNow` mid-turn steering (both standard loop and mocked Claude Code).
  - Widget tests for `PromptQueuePanel` and `McpChatInputBar` verifying composer stays enabled while `isGenerating == true`, buttons (`→`, `↑`, `↓`, `✕`) work, and `↑`/`↓` disable at list boundaries.

---

## 35. `dart_mcp_core` & `flutter_ui_mcp_core` — Fix Claude Code Accumulated Narration Re-Display, Compact 2–3 Line Intermediate Cards, and Background Task Auto-Continue

**Files:**
- `dart_mcp_core/lib/src/models/models.dart` (`ChatMessage` optional `bool isIntermediate` flag or `MessageType`)
- `dart_mcp_core/lib/src/claude_code/claude_code_protocol.dart` (`task_started`, `task_progress`, `task_notification`, `<task-notification>` XML)
- `dart_mcp_core/lib/src/claude_code/claude_code_service_io.dart` (active background tasks + 2.5s idle auto-continue)
- `flutter_ui_mcp_core/lib/playground_controller.dart` (`_sendMessageViaClaudeCode` L3784–4025)
- `flutter_ui_mcp_core/lib/src/widgets/chat_bubble.dart` (compact 2–3 line card with expand + existing `Icons.zoom_in` magnifier)
- `dart_mcp_core/test/claude_code_protocol_test.dart` & `flutter_ui_mcp_core/test/claude_code_ui_test.dart`

### Root Causes Observed (Screenshot in TealKit Desktop Coder Mode with `LlmProvider.claudeCode`)
1. **Same growing assistant bubble re-displayed below every tool approval / execution (`playground_controller.dart` L3808–3896):**
   - `_sendMessageViaClaudeCode` creates a single `assistantId` message and a single `textBuffer = StringBuffer()` for the entire multi-tool turn.
   - Every `ClaudeToolUseEvent` / `ClaudeToolResultEvent` calls `_messages.insert(idx, ...)` **above** `assistantId`, pushing that exact same `assistantId` bubble below every new tool card without ever flushing or clearing `textBuffer`.
   - Result: all 15+ intermediate narrations concatenate without separators (`...5.2.The build...sweep.With...sweep.gpu.rs...`) and the entire growing wall of text reappears below every single tool approval/execution.
2. **Stalling after starting a background command (`"I'm waiting for the background test/clippy run; once it reports, I'll rebuild..."`):**
   - Unlike `cli.vscode` (`0.1.35+`) and `cli.vs` (`0.1.15+`), `dart_mcp_core`'s `claude_code_protocol.dart` & `claude_code_service_io.dart` do not yet handle Claude Code's `system/task_started`, `system/task_progress`, `system/task_notification`, or `<task-notification>` XML events, nor do they auto-continue when all background tasks finish while idle.
   - When Claude ends its turn (`ClaudeDoneEvent`) waiting for a background command, `PlaygroundController` goes Idle and silently drops the subsequent `task_notification`, forcing the user to type `continue` manually.
3. **Intermediate narrations clutter the chat transcript:**
   - Intermediate assistant progress messages before tool calls do not need full-height bubbles; a compact 2–3 line card with the existing magnifier (`Icons.zoom_in` → `_showFullScreenOutput`) keeps the conversation clean while keeping the final answer full-size.

### Required Changes
- [x] **1. Flush & Split Intermediate Narration per Tool Step (`playground_controller.dart` `_sendMessageViaClaudeCode`):**
  - Maintain a mutable `currentAssistantId` and `textBuffer`.
  - When `ClaudeToolUseEvent` arrives:
    - If `textBuffer.toString().trim().isNotEmpty`, finalize the current `currentAssistantId` message in place (with `isIntermediate: true`), leave it **above** the tool call, call `textBuffer.clear()`, and allocate a fresh `currentAssistantId` placeholder **after** the tool call.
    - If `textBuffer` is empty, simply insert the tool call above the empty placeholder as before.
  - Ensure that if a new assistant text block starts after a previous block without an intervening tool call, a paragraph separator (`\n\n`) is inserted instead of gluing sentences together (`5.2.The build...`).
  - Only the final assistant message (when `ClaudeDoneEvent` arrives with no following tool call) keeps `isIntermediate: false` so it renders as a full assistant reply.
- [x] **2. Compact 2–3 Line Intermediate Card (`models.dart` & `chat_bubble.dart`):**
  - Add `final bool isIntermediate;` (default `false`, preserved in `copyWith` & JSON serialization) to `ChatMessage` (also usable by standard MCP tool-calling loops when the model outputs commentary alongside a tool call).
  - In `ChatBubble`, when `message.isIntermediate == true`:
    - Render a compact, subtly tinted card showing only **2–3 lines** (`maxLines: 3, overflow: TextOverflow.ellipsis` or collapsible preview ~64–72px high) with a small `Step note` / `Intermediate` badge, an inline expand/collapse toggle, and the existing **`Icons.zoom_in` magnifier** button to open the full text in `_showFullScreenOutput`.
- [x] **3. Background Task Tracking & Idle Auto-Continue (`claude_code_protocol.dart`, `claude_code_service_io.dart`, `playground_controller.dart`):**
  - Port `ClaudeBackgroundTaskInfo` and events `ClaudeBackgroundTaskStartedEvent`, `ClaudeBackgroundTaskProgressEvent`, `ClaudeBackgroundTaskDoneEvent` (`system/task_started`, `system/task_progress`, `system/task_notification`, plus deduplicated `<task-notification>` XML parsing — matching `cli.vscode/src/claudeCodeBackend.ts`).
  - Track active background tasks in `ClaudeCodeService` and expose `activeBackgroundTasks` + `autoContinueBackgroundTasks` (default `true` in `ClaudeCodeConfig`).
  - When all background tasks finish while idle (`!state.isTurnActive && activeBackgroundTasks.isEmpty`), schedule a 2.5s auto-continue timer (cancelled if Claude wakes up on its own via `start`/`chunk`) that automatically triggers a continuation turn in `PlaygroundController` (or shows a compact **Background task running / finished** banner with **`Continue`** button).
- [x] **4. Unit & Widget Tests:**
  - `dart_mcp_core/test/claude_code_protocol_test.dart`: test `task_started`, `task_progress`, `task_notification`, and `<task-notification>` XML deduplication.
  - `flutter_ui_mcp_core/test/claude_code_ui_test.dart`: test that multi-tool Claude turns emit separate `isIntermediate: true` messages above each tool call (without concatenating or re-showing prior narration below later tools), test that `ChatBubble` renders `isIntermediate: true` clamped to 3 lines with the `Icons.zoom_in` magnifier, and test auto-continue after `ClaudeBackgroundTaskDoneEvent`.
