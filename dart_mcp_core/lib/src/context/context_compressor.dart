import 'package:uuid/uuid.dart';
import '../models/models.dart';
import '../llm/llm_service.dart';

/// Result returned after a context compression pass.
class CompressionResult {
  /// The updated message list with older turns replaced by a summary.
  final List<ChatMessage> compressedMessages;

  /// Estimated tokens in the message history before compression.
  final int originalTokens;

  /// Estimated tokens in the message history after compression.
  final int compressedTokens;

  /// The generated summary text.
  final String summary;

  /// The number of conversation turns that were compressed into the summary.
  final int compressedTurnCount;

  /// Optional archive ID referencing the stashed raw messages in [EpisodicMemoryStore].
  final String? archiveId;

  const CompressionResult({
    required this.compressedMessages,
    required this.originalTokens,
    required this.compressedTokens,
    required this.summary,
    required this.compressedTurnCount,
    this.archiveId,
  });

  /// Ratio of compressed tokens to original tokens (e.g. 0.35 means 65% reduction).
  double get compressionRatio =>
      originalTokens > 0 ? compressedTokens / originalTokens : 1.0;
}

/// Represents a stashed chunk of raw conversation turns in episodic memory.
class EpisodicMemoryEntry {
  final String archiveId;
  final int startTurnIndex;
  final int endTurnIndex;
  final DateTime timestamp;
  final List<ChatMessage> rawMessages;
  final String summary;

  const EpisodicMemoryEntry({
    required this.archiveId,
    required this.startTurnIndex,
    required this.endTurnIndex,
    required this.timestamp,
    required this.rawMessages,
    required this.summary,
  });

  Map<String, dynamic> toJson() => {
    'archiveId': archiveId,
    'startTurnIndex': startTurnIndex,
    'endTurnIndex': endTurnIndex,
    'timestamp': timestamp.toIso8601String(),
    'rawMessages': rawMessages.map((m) => m.toJson()).toList(),
    'summary': summary,
  };

  factory EpisodicMemoryEntry.fromJson(Map<String, dynamic> json) =>
      EpisodicMemoryEntry(
        archiveId: json['archiveId'] as String,
        startTurnIndex: json['startTurnIndex'] as int? ?? 0,
        endTurnIndex: json['endTurnIndex'] as int? ?? 0,
        timestamp:
            DateTime.tryParse(json['timestamp'] as String? ?? '') ??
            DateTime.now(),
        rawMessages: (json['rawMessages'] as List? ?? [])
            .map((m) => ChatMessage.fromJson(m as Map<String, dynamic>))
            .toList(),
        summary: json['summary'] as String? ?? '',
      );
}

/// In-memory and indexable episodic memory store for compressed conversation turns.
class EpisodicMemoryStore {
  final List<EpisodicMemoryEntry> _entries = [];

  /// Maximum number of archive entries to retain (0 = unlimited).
  final int maxArchives;

  /// Optional callback invoked when the oldest archive entry is evicted due to [maxArchives].
  final void Function(EpisodicMemoryEntry evicted)? onEntryEvicted;

  EpisodicMemoryStore({
    List<EpisodicMemoryEntry>? initialEntries,
    this.maxArchives = 10,
    this.onEntryEvicted,
  }) {
    if (initialEntries != null) {
      _entries.addAll(initialEntries);
      _pruneIfNeeded();
    }
  }

  List<EpisodicMemoryEntry> get entries => List.unmodifiable(_entries);

  void _pruneIfNeeded() {
    if (maxArchives <= 0) return;
    while (_entries.length > maxArchives) {
      final evicted = _entries.removeAt(0);
      onEntryEvicted?.call(evicted);
    }
  }

  void addEntry(EpisodicMemoryEntry entry) {
    _entries.add(entry);
    _pruneIfNeeded();
  }

  /// Searches archived turns by keyword query across summary, message content, and tool results.
  List<EpisodicMemoryEntry> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return entries;
    return _entries.where((e) {
      if (e.summary.toLowerCase().contains(q)) return true;
      for (final m in e.rawMessages) {
        if (m.content.toLowerCase().contains(q)) return true;
        if (m.toolName != null && m.toolName!.toLowerCase().contains(q)) {
          return true;
        }
        if (m.toolResult != null &&
            m.toolResult!.text.toLowerCase().contains(q)) {
          return true;
        }
      }
      return false;
    }).toList();
  }

  /// Looks up an entry by its archive ID.
  EpisodicMemoryEntry? getById(String archiveId) {
    try {
      return _entries.firstWhere((e) => e.archiveId == archiveId);
    } catch (_) {
      return null;
    }
  }

  void clear() {
    _entries.clear();
  }

  /// Bulk loads entries into the episodic memory store.
  /// If [replace] is true (default is false), clears existing entries first.
  void loadEntries(List<EpisodicMemoryEntry> entries, {bool replace = false}) {
    if (replace) {
      _entries.clear();
    }
    _entries.addAll(entries);
    _pruneIfNeeded();
  }

  /// Bulk loads entries from a serialized list of JSON maps (e.g. from DuckDB or disk).
  void loadFromJsonList(List<dynamic> jsonList, {bool replace = false}) {
    final parsed = jsonList
        .whereType<Map<String, dynamic>>()
        .map(EpisodicMemoryEntry.fromJson)
        .toList();
    loadEntries(parsed, replace: replace);
  }

  /// Serializes all entries to a list of JSON-encodable maps.
  List<Map<String, dynamic>> toJsonList() =>
      _entries.map((e) => e.toJson()).toList();

  /// Bulk serialization of all entries into a map.
  Map<String, dynamic> toJson() => {'entries': toJsonList()};

  /// Restores an [EpisodicMemoryStore] from a serialized map.
  factory EpisodicMemoryStore.fromJson(
    Map<String, dynamic> json, {
    int maxArchives = 10,
    void Function(EpisodicMemoryEntry evicted)? onEntryEvicted,
  }) {
    final store = EpisodicMemoryStore(
      maxArchives: maxArchives,
      onEntryEvicted: onEntryEvicted,
    );
    final rawEntries = json['entries'];
    if (rawEntries is List) {
      store.loadFromJsonList(rawEntries, replace: true);
    }
    return store;
  }
}

/// Context window auto-compressor for long-running agent workflows and SLMs.
///
/// Monitors the estimated token count of conversation history. When the
/// token threshold is exceeded, it prompts the model to summarize earlier
/// conversation turns into a compact summary, preserving key facts, user intents,
/// tool results, and decisions while keeping the most recent turns untouched.
class ContextCompressor {
  /// Placeholder substituted when archiving or recalling prior `retrieve_memory` outputs
  /// to prevent exponential recursive nesting across compression cycles.
  static const String omittedRetrieveMemoryPlaceholder =
      '[Previous retrieve_memory output omitted to prevent recursion]';

  /// Minimum character length before a single `ChatRole.tool` output is considered
  /// oversized and eligible for in-place head+tail budget truncation.
  static const int minOversizedToolChars = 2000;

  /// Maximum character length sent to the summarization LLM prompt.
  static const int _maxSummaryPromptChars = 24000;

  /// Estimated token count threshold above which auto-compression is triggered.
  /// Defaults to 4000 tokens (ideal for 8k on-device models like Gemini Nano).
  final int tokenThreshold;

  /// Number of most recent messages to keep uncompressed.
  /// Defaults to 4 (e.g. latest user prompt, tool call, and responses).
  final int preserveRecentCount;

  /// Custom prompt instructions for generating the summary.
  final String? customSummaryPrompt;

  /// Optional episodic memory store for stashing raw conversation turns before compression.
  final EpisodicMemoryStore? memoryStore;

  static const Uuid _uuid = Uuid();

  const ContextCompressor({
    this.tokenThreshold = 4000,
    this.preserveRecentCount = 4,
    this.customSummaryPrompt,
    this.memoryStore,
  });

  /// Returns true if [m] is an output produced by `retrieve_memory` or already contains
  /// serialized `=== ARCHIVE [` blocks.
  static bool isRetrieveMemoryMessage(ChatMessage m) {
    if (m.toolName == 'retrieve_memory' &&
        (m.role == ChatRole.tool || m.type == MessageType.toolResponse)) {
      return true;
    }
    if (m.content.trimLeft().startsWith('=== ARCHIVE [')) {
      return true;
    }
    if (m.toolResult != null &&
        m.toolResult!.text.trimLeft().startsWith('=== ARCHIVE [')) {
      return true;
    }
    return false;
  }

  static List<ChatMessage> _sanitizeForArchive(List<ChatMessage> msgs) {
    return msgs.map((m) {
      if (!isRetrieveMemoryMessage(m)) return m;
      return m.copyWith(
        content: omittedRetrieveMemoryPlaceholder,
        toolResult: m.toolResult != null
            ? MCPToolResult.text(
                omittedRetrieveMemoryPlaceholder,
                isError: m.toolResult!.isError,
              )
            : null,
      );
    }).toList();
  }

  static String _truncateHeadTail(String text, int budget) {
    if (text.length <= budget || budget <= 0) return text;
    final truncatedChars = text.length - budget;
    final marker =
        '\n... [truncated $truncatedChars chars to fit context budget] ...\n';
    if (budget <= marker.length + 20) {
      return text.substring(0, budget);
    }
    final available = budget - marker.length;
    final headLen = (available * 0.6).floor();
    final tailLen = available - headLen;
    return '${text.substring(0, headLen)}$marker${text.substring(text.length - tailLen)}';
  }

  ({List<ChatMessage> messages, int truncatedCount}) _truncateOversizedToolResults(
    List<ChatMessage> msgs, {
    String? systemPrompt,
  }) {
    final tokens = estimateTokens(msgs, systemPrompt: systemPrompt);
    if (tokens < tokenThreshold) {
      return (messages: msgs, truncatedCount: 0);
    }

    final oversizedIndices = <int>[];
    int nonOversizedChars = systemPrompt?.length ?? 0;

    for (var i = 0; i < msgs.length; i++) {
      final m = msgs[i];
      final contentLen = m.content.length;
      final toolResultLen = m.toolResult?.text.length ?? 0;
      final isOversizedTool = m.role == ChatRole.tool &&
          (contentLen > minOversizedToolChars ||
              toolResultLen > minOversizedToolChars);
      if (isOversizedTool) {
        oversizedIndices.add(i);
      } else {
        nonOversizedChars += contentLen + toolResultLen;
        if (m.toolName != null) nonOversizedChars += m.toolName!.length + 10;
      }
    }

    if (oversizedIndices.isEmpty) {
      return (messages: msgs, truncatedCount: 0);
    }

    final targetTotalChars = (tokenThreshold * 4 * 0.7).round();
    final remainingChars = targetTotalChars - nonOversizedChars;
    final rawPerTool = remainingChars > 0
        ? remainingChars ~/ oversizedIndices.length
        : 500;
    final perToolBudget = rawPerTool.clamp(500, 12000);

    final updated = List<ChatMessage>.from(msgs);
    int truncatedCount = 0;

    for (final idx in oversizedIndices) {
      final m = updated[idx];
      var changed = false;
      var newContent = m.content;
      var newToolResult = m.toolResult;

      if (m.content.length > perToolBudget &&
          m.content.length > minOversizedToolChars) {
        newContent = _truncateHeadTail(m.content, perToolBudget);
        changed = true;
      }
      if (m.toolResult != null &&
          m.toolResult!.text.length > perToolBudget &&
          m.toolResult!.text.length > minOversizedToolChars) {
        newToolResult = MCPToolResult.text(
          _truncateHeadTail(m.toolResult!.text, perToolBudget),
          isError: m.toolResult!.isError,
          requestStop: m.toolResult!.requestStop,
          metadata: m.toolResult!.metadata,
        );
        changed = true;
      }

      if (changed) {
        updated[idx] = m.copyWith(
          content: newContent,
          toolResult: newToolResult,
        );
        truncatedCount++;
      }
    }

    return (messages: updated, truncatedCount: truncatedCount);
  }

  /// Fast pure-Dart estimation of token count (~4 characters per token average).
  int estimateTokens(List<ChatMessage> messages, {String? systemPrompt}) {
    int charCount = systemPrompt?.length ?? 0;
    for (final m in messages) {
      charCount += m.content.length;
      if (m.toolName != null) charCount += m.toolName!.length + 10;
      if (m.toolResult != null) {
        charCount += m.toolResult!.text.length;
      }
    }
    return (charCount / 4).ceil();
  }

  /// Determines whether [messages] exceed [tokenThreshold] and can be compressed.
  bool shouldCompress(List<ChatMessage> messages, {String? systemPrompt}) {
    final tokens = estimateTokens(messages, systemPrompt: systemPrompt);
    if (tokens < tokenThreshold) return false;
    if (messages.length > preserveRecentCount) return true;
    return messages.any(
      (m) =>
          m.role == ChatRole.tool &&
          (m.content.length > minOversizedToolChars ||
              (m.toolResult?.text.length ?? 0) > minOversizedToolChars),
    );
  }

  /// Compresses [messages] by asking [LLMService.generate] to summarize the older portion
  /// (from index 0 to `messages.length - preserveRecentCount`).
  ///
  /// Returns a [CompressionResult] with the new messages list:
  /// 1. A summary system message containing the distilled historical context.
  /// 2. The untouched [preserveRecentCount] latest messages (with any oversized
  ///    tool outputs trimmed to stay within the token budget).
  Future<CompressionResult> compress({
    required List<ChatMessage> messages,
    required LlmConfig llmConfig,
    String? systemPrompt,
  }) async {
    final totalMessages = messages.length;
    final originalTokens = estimateTokens(messages, systemPrompt: systemPrompt);

    CompressionResult buildNoOpOrOversizedTrim() {
      final trimmed = _truncateOversizedToolResults(
        messages,
        systemPrompt: systemPrompt,
      );
      if (trimmed.truncatedCount > 0) {
        final newTokens = estimateTokens(
          trimmed.messages,
          systemPrompt: systemPrompt,
        );
        if (newTokens < originalTokens) {
          return CompressionResult(
            compressedMessages: trimmed.messages,
            originalTokens: originalTokens,
            compressedTokens: newTokens,
            summary:
                'Truncated ${trimmed.truncatedCount} oversized tool result(s) to fit context window.',
            compressedTurnCount: trimmed.truncatedCount,
          );
        }
      }
      return CompressionResult(
        compressedMessages: List.of(messages),
        originalTokens: originalTokens,
        compressedTokens: originalTokens,
        summary: '',
        compressedTurnCount: 0,
      );
    }

    // Find the latest user message index
    int lastUserIdx = -1;
    for (int k = messages.length - 1; k >= 0; k--) {
      if (messages[k].role == ChatRole.user) {
        lastUserIdx = k;
        break;
      }
    }

    final List<ChatMessage> oldMessages;
    List<ChatMessage> recentMessages;
    final ChatMessage? preservedUserPrompt;

    // Only split cleanly at lastUserIdx when there is real non-system conversation
    // history before it. If messages[0..lastUserIdx-1] contains only prior
    // ChatRole.system summary message(s), fall through to single-turn in-flight
    // tool-call compression instead of re-summarizing the summary in an infinite loop.
    final hasPriorNonSystem =
        lastUserIdx > 0 &&
        messages.sublist(0, lastUserIdx).any((m) => m.role != ChatRole.system);

    if (hasPriorNonSystem) {
      // Multiple user turns exist: split cleanly at the latest user turn boundary
      oldMessages = messages.sublist(0, lastUserIdx);
      recentMessages = messages.sublist(lastUserIdx);
      preservedUserPrompt = null;
    } else {
      // Single in-flight user turn with extensive tool executions (optionally
      // preceded by prior ChatRole.system summary messages):
      // Preserve the active user prompt and compress any prior summary together
      // with older tool calls/results of the current turn.
      final userIdx = lastUserIdx >= 0 ? lastUserIdx : 0;
      var splitIndex = totalMessages - preserveRecentCount;
      if (splitIndex < userIdx + 1) {
        splitIndex = userIdx + 1;
      }

      // Move splitIndex back if it lands on a tool result so recentMessages
      // never starts with an orphan ChatRole.tool; then only coalesce contiguous
      // parallel assistant(toolCall) messages in the SAME batch (never walk past
      // a preceding tool result).
      while (splitIndex > userIdx + 1 &&
          splitIndex < totalMessages &&
          messages[splitIndex].role == ChatRole.tool) {
        splitIndex--;
      }
      while (splitIndex > userIdx + 1 &&
          splitIndex < totalMessages &&
          messages[splitIndex].role == ChatRole.assistant &&
          messages[splitIndex].type == MessageType.toolCall &&
          messages[splitIndex - 1].role == ChatRole.assistant &&
          messages[splitIndex - 1].type == MessageType.toolCall) {
        splitIndex--;
      }

      if (splitIndex <= userIdx + 1) {
        return buildNoOpOrOversizedTrim();
      }

      preservedUserPrompt = messages[userIdx];
      oldMessages = <ChatMessage>[
        if (userIdx > 0) ...messages.sublist(0, userIdx),
        ...messages.sublist(userIdx + 1, splitIndex),
      ];
      recentMessages = messages.sublist(splitIndex);
    }

    // No-op guard: never call the LLM to re-summarize only prior system summaries
    // or fewer than 2 non-system messages.
    final nonSystemOldCount = oldMessages
        .where((m) => m.role != ChatRole.system)
        .length;
    if (nonSystemOldCount < 2) {
      return buildNoOpOrOversizedTrim();
    }

    // Strip any prior retrieve_memory outputs before archiving/summarizing so
    // archives never nest recursively across compression cycles.
    final sanitizedOldMessages = _sanitizeForArchive(oldMessages);

    // If recentMessages alone exceeds the token budget due to oversized tool outputs,
    // trim those oversized tool outputs in place so outgoing LLM requests stay bounded.
    final recentTokens = estimateTokens(
      recentMessages,
      systemPrompt: systemPrompt,
    );
    if (recentTokens >= tokenThreshold) {
      recentMessages = _truncateOversizedToolResults(
        recentMessages,
        systemPrompt: systemPrompt,
      ).messages;
    }

    // Build the transcript text for older messages (bounded so summarization itself cannot 413)
    final buffer = StringBuffer();
    for (final msg in sanitizedOldMessages) {
      if (buffer.length >= _maxSummaryPromptChars) {
        buffer.writeln('... [additional older messages omitted from prompt]');
        break;
      }
      final roleStr = msg.role.name.toUpperCase();
      final msgContent = msg.content.length > 800
          ? '${msg.content.substring(0, 800)}...[truncated]'
          : msg.content;
      buffer.writeln('[$roleStr]: $msgContent');
      if (msg.toolName != null) {
        buffer.writeln('[TOOL CALLED: ${msg.toolName}]');
      }
      if (msg.toolResult != null) {
        final t = msg.toolResult!.text;
        final snippet = t.length > 400
            ? '${t.substring(0, 400)}...[truncated]'
            : t;
        buffer.writeln('[TOOL RESULT]: $snippet');
      }
    }

    final instructions =
        customSummaryPrompt ??
        'Summarize the following conversation history concisely in bullet points. '
            'Retain all key facts, user goals, decisions, constraints, and tool results. '
            'Do not add commentary, output only the bulleted summary:';
    final promptText = '$instructions\n\n$buffer';

    final summaryRequest = [
      ChatMessage(
        id: _uuid.v4(),
        content: promptText,
        role: ChatRole.user,
        timestamp: DateTime.now(),
      ),
    ];

    String summary;
    try {
      final response = await LLMService.generate(
        config: llmConfig,
        messages: summaryRequest,
        tools: const [],
        systemPrompt:
            'You are a conversation summarizer. Distill history into dense, factual bullet points.',
      ).timeout(llmConfig.timeout);
      summary = response.text.trim();
    } catch (_) {
      // Fallback: create a basic truncated outline if model call fails
      summary = sanitizedOldMessages
          .where((m) => m.content.isNotEmpty)
          .take(5)
          .map((m) {
            final preview = m.content.length > 80
                ? '${m.content.substring(0, 80)}...'
                : m.content;
            return '- ${m.role.name}: ${preview.replaceAll('\n', ' ')}';
          })
          .join('\n');
    }

    final archiveId = 'mem_${_uuid.v4().substring(0, 8)}';

    final summaryMessage = ChatMessage(
      id: _uuid.v4(),
      content:
          '[Prior Conversation Summary] (Archive ID: $archiveId):\n$summary\n\n'
          '(Tip: If verbatim details, code snippets, or parameters from earlier turns are needed, '
          'use retrieve_memory tool with archiveId: "$archiveId" or a search query.)',
      role: ChatRole.system,
      type: MessageType.log,
      timestamp: DateTime.now(),
    );

    final compressedList = <ChatMessage>[
      summaryMessage,
      ?preservedUserPrompt,
      ...recentMessages,
    ];

    final compressedTokens = estimateTokens(
      compressedList,
      systemPrompt: systemPrompt,
    );

    // Anti-inflation guard: abort replacing messages if compression did not
    // reduce token count, preventing thrashing loops.
    if (compressedTokens >= originalTokens) {
      return CompressionResult(
        compressedMessages: List.of(messages),
        originalTokens: originalTokens,
        compressedTokens: originalTokens,
        summary: '',
        compressedTurnCount: 0,
      );
    }

    if (memoryStore != null) {
      final entry = EpisodicMemoryEntry(
        archiveId: archiveId,
        startTurnIndex: 0,
        endTurnIndex: sanitizedOldMessages.length,
        timestamp: DateTime.now(),
        rawMessages: List.unmodifiable(sanitizedOldMessages),
        summary: summary,
      );
      memoryStore!.addEntry(entry);
    }

    return CompressionResult(
      compressedMessages: compressedList,
      originalTokens: originalTokens,
      compressedTokens: compressedTokens,
      summary: summary,
      compressedTurnCount: sanitizedOldMessages.length,
      archiveId: archiveId,
    );
  }
}
