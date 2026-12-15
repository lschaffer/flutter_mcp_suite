import '../mcp/local_tools.dart';
import '../models/models.dart';
import 'context_compressor.dart';

/// MCP local tool that allows an agent to recall verbatim conversation turns
/// from an [EpisodicMemoryStore] stashed during context compression.
class RetrieveMemoryTool extends McpLocalTool {
  final EpisodicMemoryStore memoryStore;
  final void Function(String archiveId, int recalledTurnCount, String? query)?
      onMemoryRetrieved;

  /// Hard upper bound on the returned response length in characters.
  final int maxTotalChars;

  /// Hard upper bound on each individual tool result dumped in the recall.
  final int maxToolResultChars;

  /// Hard upper bound on each individual message's content dumped in the recall.
  final int maxMessageContentChars;

  /// Default maximum number of archived blocks returned when `limit` is omitted.
  final int defaultLimit;

  /// Maximum allowed `limit` argument value.
  final int maxLimit;

  RetrieveMemoryTool({
    required this.memoryStore,
    this.onMemoryRetrieved,
    this.maxTotalChars = 14000,
    this.maxToolResultChars = 1500,
    this.maxMessageContentChars = 2000,
    this.defaultLimit = 2,
    this.maxLimit = 5,
  });

  @override
  String get name => 'retrieve_memory';

  @override
  String get description =>
      'Recalls verbatim historical conversation turns from episodic memory archives. '
      'Useful when a prior conversation turn was compressed and you need exact code snippets, '
      'raw tool outputs, filenames, or specific parameters.';

  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'query': {
            'type': 'string',
            'description':
                'Search keyword or question to locate relevant past turns.',
          },
          'archiveId': {
            'type': 'string',
            'description':
                'Optional specific archive ID (e.g. mem_a1b2c3d4) to retrieve directly.',
          },
          'limit': {
            'type': 'integer',
            'description':
                'Maximum number of archived memory blocks to return (defaults to $defaultLimit, max $maxLimit).',
          },
        },
      };

  static String _truncateField(String text, int maxChars) {
    if (maxChars <= 0 || text.length <= maxChars) return text;
    final omitted = text.length - maxChars;
    final suffix = '... [truncated $omitted chars]';
    if (maxChars <= suffix.length) {
      return text.substring(0, maxChars);
    }
    return '${text.substring(0, maxChars - suffix.length)}$suffix';
  }

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    final query = arguments['query'] as String? ?? '';
    final archiveId = arguments['archiveId'] as String?;
    final rawLimit = (arguments['limit'] as num?)?.toInt() ?? defaultLimit;
    final effectiveMaxLimit = maxLimit < 1 ? 1 : maxLimit;
    final limit = rawLimit.clamp(1, effectiveMaxLimit);

    final results = <EpisodicMemoryEntry>[];
    if (archiveId != null && archiveId.isNotEmpty) {
      final entry = memoryStore.getById(archiveId);
      if (entry != null) results.add(entry);
    } else {
      results.addAll(memoryStore.search(query).take(limit));
    }

    if (results.isEmpty) {
      return MCPToolResult.text(
        'No matching episodic memories found in archive.',
      );
    }

    final buffer = StringBuffer();
    int totalRecalledTurns = 0;
    bool truncatedByBudget = false;

    for (final entry in results) {
      if (buffer.length >= maxTotalChars) {
        truncatedByBudget = true;
        break;
      }

      totalRecalledTurns += entry.rawMessages.length;
      buffer.writeln(
        '=== ARCHIVE [${entry.archiveId}] (${entry.timestamp.toLocal()}) ===',
      );
      buffer.writeln('Summary: ${entry.summary}');
      buffer.writeln('--- Verbatim Messages ---');

      for (final m in entry.rawMessages) {
        if (buffer.length >= maxTotalChars) {
          truncatedByBudget = true;
          break;
        }

        if (ContextCompressor.isRetrieveMemoryMessage(m)) {
          buffer.writeln(
            '[${m.role.name.toUpperCase()}]: ${ContextCompressor.omittedRetrieveMemoryPlaceholder}',
          );
          continue;
        }

        final content = _truncateField(m.content, maxMessageContentChars);
        buffer.writeln('[${m.role.name.toUpperCase()}]: $content');

        if (m.toolName != null) {
          final argsStr = _truncateField('${m.toolArguments ?? {}}', 400);
          buffer.writeln('Executed tool ${m.toolName} with arguments: $argsStr');
        }
        if (m.toolResult != null) {
          final toolText = _truncateField(
            m.toolResult!.text,
            maxToolResultChars,
          );
          buffer.writeln('Tool output: $toolText');
        }
      }
      buffer.writeln();
      if (truncatedByBudget) break;
    }

    onMemoryRetrieved?.call(
      results.first.archiveId,
      totalRecalledTurns,
      query.isEmpty ? null : query,
    );

    var output = buffer.toString().trim();
    if (maxTotalChars > 0 && output.length > maxTotalChars) {
      const notice =
          '\n... [Output truncated to char limit. Narrow query or specify archiveId.]';
      if (maxTotalChars <= notice.length) {
        output = output.substring(0, maxTotalChars);
      } else {
        output = '${output.substring(0, maxTotalChars - notice.length)}$notice';
      }
    }

    return MCPToolResult.text(output);
  }
}
