# Code Recommendations for `todo.md`

Companion implementation snippets referenced from [`todo.md`](todo.md).

---

## Section 29 — Live Hypura Prefill Progress During Streaming (`reasoning_content` / `hypura_status`)

### Hypura SSE Wire Format (v0.3.1+)
During long prompt prefills (`POST /v1/chat/completions` with `"stream": true`), Hypura emits standard OpenAI-compatible SSE chunks before the first content token:

```json
{
  "id": "chatcmpl-...",
  "object": "chat.completion.chunk",
  "created": 1766143000,
  "model": "qwen4-35b-a3b-q4_k_m",
  "choices": [
    {
      "index": 0,
      "delta": {
        "reasoning_content": "[Hypura] Prefill: 10240/40863 tokens (25%, 59.8 tok/s, ETA ~8m 32s)\n"
      },
      "finish_reason": null
    }
  ],
  "hypura_status": {
    "phase": "prefill",
    "processed_tokens": 10240,
    "total_tokens": 40863,
    "reused_tokens": 0,
    "percent": 25.06,
    "tok_per_sec": 59.8,
    "elapsed_secs": 171.3,
    "eta_secs": 512.0
  }
}
```

- `phase` values: `"cache_hit"` | `"prefill"` | `"prefill_done"`.
- `delta.content` is **never** populated by progress chunks, so final response text and `<tool_call>` parsing remain untouched.
- `delta.reasoning_content` emission can be toggled in Hypura Settings (`HYPURA_STREAM_PREFILL_REASONING=1` / `0`, enabled by default).

---

### 1. `dart_mcp_core/lib/src/llm/llm_service.dart` (lines 1402–1432)

Forward `[Hypura]` prefill lines directly on `LLMStreamChunk.statusMessage`, and avoid setting `sawReasoningContent = true` for server-emitted `[Hypura]` status chunks (so truncation diagnostics only flag real model reasoning):

```dart
final reasoningText = choice.delta.hasReasoningContent
    ? (choice.delta.reasoningContent?.trim() ?? '')
    : '';
final isHypuraStatus = reasoningText.startsWith('[Hypura]');
if (choice.delta.hasReasoningContent && !isHypuraStatus) {
  sawReasoningContent = true;
}

final content = choice.delta.content;
if (content != null && content.isNotEmpty) {
  textBuffer.write(content);
  yield LLMStreamChunk(textDelta: content);

  if (toolCallAccumulators.isEmpty && tools.isNotEmpty) {
    final currentText = textBuffer.toString();
    if (_hasCompletedToolCallDelimiter(currentText, content)) {
      final extracted = extractTextualToolCalls(currentText, tools);
      if (extracted.toolCalls.isNotEmpty) {
        earlyTextualExtraction = extracted;
        sawFinishReason = true;
        break;
      }
    }
  }
} else if (isHypuraStatus) {
  lastHeartbeatAt = DateTime.now();
  yield LLMStreamChunk(
    textDelta: '',
    statusMessage: reasoningText.replaceFirst('[Hypura] ', ''),
  );
} else if (choice.delta.hasReasoningContent) {
  final now = DateTime.now();
  if (lastHeartbeatAt == null ||
      now.difference(lastHeartbeatAt) >= heartbeatInterval) {
    lastHeartbeatAt = now;
    yield const LLMStreamChunk(
      textDelta: '',
      statusMessage: 'Model reasoning...',
    );
  }
}
```

*(Note: `dart_mcp_core/lib/src/agents/agents_engine.dart` already logs and emits `AgentLogEvent(chunk.statusMessage!)` whenever `chunk.statusMessage` is non-empty.)*

---

### 2. `flutter_ui_mcp_core/lib/playground_controller.dart` (lines 2945–2987)

Add a `streamingStatus` field/getter on `PlaygroundController`:

```dart
String? _streamingStatus;
String? get streamingStatus => _streamingStatus;
```

Update the `LLMService.generateStream(...)` consumption loop:

```dart
try {
  _streamingStatus = null;
  await for (final chunk in LLMService.generateStream(
    config: activeLlmConfig,
    messages: requestMsgs,
    tools: mcpTools,
    systemPrompt: systemPrompt,
  )) {
    if (_cancelRequested) break;
    if (chunk.statusMessage != null && chunk.statusMessage!.isNotEmpty) {
      _streamingStatus = chunk.statusMessage;
      _notifyStreamingListeners();
    }
    if (chunk.textDelta.isNotEmpty) {
      _streamingStatus = null;
      textBuffer.write(chunk.textDelta);
      final idx = _messages.indexWhere((m) => m.id == assistantId);
      if (idx != -1) {
        _messages[idx] = streamMsg.copyWith(
          content: textBuffer.toString(),
        );
        _notifyStreamingListeners();
      }
    }
    if (chunk.isDone) {
      _streamingStatus = null;
      finalResponse = chunk.finalResponse;
      _flushStreamingListeners();
    }
  }
} finally {
  _streamingStatus = null;
  _cancelStreamingThrottle();
  _messages.removeWhere((m) => m.id == assistantId);
}
```

---

### 3. `flutter_ui_mcp_core/lib/src/widgets/chat_bubble.dart` (lines 208–215)

Render `controller?.streamingStatus` beside `SteppedTypingIndicator()` while `showTypingIndicator` is true (`isActive && !isUser && message.content.isEmpty`):

```dart
if (showTypingIndicator)
  Padding(
    padding: const EdgeInsets.symmetric(
      vertical: 8.0,
      horizontal: 4.0,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SteppedTypingIndicator(),
        if (controller?.streamingStatus != null) ...[
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              controller!.streamingStatus!,
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ],
    ),
  )
```

---

### 4. `flutter_ui_mcp_core/lib/src/widgets/agent_inspector.dart` (line 314, optional)

Show live prefill progress in the inspector status badge instead of static `'Processing'`:

```dart
widget.controller.isGenerating
    ? (widget.controller.streamingStatus ?? 'Processing')
    : 'Idle',
```

---

### 5. Suggested Unit Test Skeleton (`dart_mcp_core/test/`)

```dart
test('forwards [Hypura] reasoning_content lines as statusMessage without polluting textDelta', () async {
  // Mock SSE response containing:
  // 1) delta.reasoning_content: "[Hypura] Prefill: 10240/40863 tokens (25%, 59.8 tok/s, ETA ~8m 32s)\n"
  // 2) delta.content: "Hello!"
  // 3) finish_reason: "stop"
  //
  // Assert:
  // - status chunk has statusMessage == "Prefill: 10240/40863 tokens (25%, 59.8 tok/s, ETA ~8m 32s)"
  // - status chunk has textDelta == ""
  // - final LLMResponse.text == "Hello!"
  // - final LLMResponse.hadReasoning == false
});
```
