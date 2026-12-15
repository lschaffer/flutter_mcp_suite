import 'package:test/test.dart';
import 'package:dart_mcp_core/dart_mcp_core.dart';

void main() {
  group('ContextCompressor', () {
    test('estimateTokens calculates reasonable token approximation', () {
      const compressor = ContextCompressor();
      final messages = [
        ChatMessage(
          id: '1',
          content: 'Hello world, this is a short test message.',
          role: ChatRole.user,
          timestamp: DateTime.now(),
        ),
        ChatMessage(
          id: '2',
          content: 'Response from assistant with some details.',
          role: ChatRole.assistant,
          timestamp: DateTime.now(),
        ),
      ];

      final tokens = compressor.estimateTokens(messages, systemPrompt: 'System instructions');
      expect(tokens, greaterThan(15));
      expect(tokens, lessThan(100));
    });

    test('shouldCompress returns false when under threshold or too few messages', () {
      const compressor = ContextCompressor(tokenThreshold: 1000, preserveRecentCount: 4);
      final messages = [
        ChatMessage(
          id: '1',
          content: 'Short message 1',
          role: ChatRole.user,
          timestamp: DateTime.now(),
        ),
        ChatMessage(
          id: '2',
          content: 'Short message 2',
          role: ChatRole.assistant,
          timestamp: DateTime.now(),
        ),
      ];

      // Too few messages (<= preserveRecentCount + 1)
      expect(compressor.shouldCompress(messages), isFalse);

      // Enough messages but under token threshold
      final manyShort = List.generate(
        8,
        (i) => ChatMessage(
          id: '$i',
          content: 'Turn $i: short content',
          role: i % 2 == 0 ? ChatRole.user : ChatRole.assistant,
          timestamp: DateTime.now(),
        ),
      );
      expect(compressor.shouldCompress(manyShort), isFalse);
    });

    test('shouldCompress returns true when token count exceeds threshold with sufficient messages', () {
      const compressor = ContextCompressor(tokenThreshold: 50, preserveRecentCount: 2);
      final messages = List.generate(
        6,
        (i) => ChatMessage(
          id: '$i',
          content: 'Turn $i: This is a longer message that contains multiple words to exceed 50 tokens rapidly when combined.',
          role: i % 2 == 0 ? ChatRole.user : ChatRole.assistant,
          timestamp: DateTime.now(),
        ),
      );

      expect(compressor.shouldCompress(messages), isTrue);
    });

    test('compress preserves recent turns and creates summary message', () async {
      const compressor = ContextCompressor(tokenThreshold: 50, preserveRecentCount: 2);
      final messages = List.generate(
        6,
        (i) => ChatMessage(
          id: '$i',
          content:
              'Conversation turn $i: ${'detailed information and context for task step number $i. ' * 10}',
          role: i % 2 == 0 ? ChatRole.user : ChatRole.assistant,
          timestamp: DateTime.now(),
        ),
      );

      const llmConfig = LlmConfig(
        provider: LlmProvider.openaiCompatible,
        model: 'test-model',
        apiKey: 'test',
        baseUrl: 'http://localhost:99999/v1',
      );

      // Will trigger fallback summarization because dummy endpoint is unreachable
      final result = await compressor.compress(
        messages: messages,
        llmConfig: llmConfig,
      );

      expect(result.compressedTurnCount, equals(4)); // 6 - 2 = 4
      expect(result.compressedMessages.length, equals(3)); // 1 summary + 2 preserved
      expect(result.compressedMessages.first.role, equals(ChatRole.system));
      expect(result.compressedMessages.first.content, contains('[Prior Conversation Summary]'));
      expect(result.compressedMessages[1].id, equals('4'));
      expect(result.compressedMessages[2].id, equals('5'));
      expect(result.originalTokens, greaterThan(result.compressedTokens));
    });

    test('Agent copyWith supports contextCompressor', () {
      final agent = Agent(
        key: 'test_agent',
        name: 'Test Agent',
        llmConfig: const LlmConfig(
          provider: LlmProvider.openai,
          model: 'gpt-4o',
          apiKey: 'key',
        ),
      );
      expect(agent.contextCompressor, isNull);

      final updated = agent.copyWith(
        contextCompressor: const ContextCompressor(tokenThreshold: 2000),
      );
      expect(updated.contextCompressor, isNotNull);
      expect(updated.contextCompressor!.tokenThreshold, equals(2000));
    });

    test('compresses in-flight tool turns after initial summary without thrashing loop', () async {
      final memoryStore = EpisodicMemoryStore();
      final compressor = ContextCompressor(
        tokenThreshold: 200,
        preserveRecentCount: 4,
        memoryStore: memoryStore,
      );

      final messages = <ChatMessage>[
        ChatMessage(
          id: 'sys_summary_0',
          content: '[Prior Conversation Summary] (Archive ID: mem_prev0001):\n- Earlier setup completed.',
          role: ChatRole.system,
          type: MessageType.log,
          timestamp: DateTime.now(),
        ),
        ChatMessage(
          id: 'active_user_prompt',
          content: 'Inspect all 20 modules and refactor the database layer.',
          role: ChatRole.user,
          timestamp: DateTime.now(),
        ),
      ];

      // Add 20 large tool call/result pairs within the single active user turn
      for (int i = 0; i < 20; i++) {
        messages.add(
          ChatMessage(
            id: 'call_$i',
            content: '',
            role: ChatRole.assistant,
            type: MessageType.toolCall,
            toolName: 'fs_read_file',
            toolArguments: {'path': 'lib/module_$i.dart'},
            timestamp: DateTime.now(),
          ),
        );
        messages.add(
          ChatMessage(
            id: 'res_$i',
            content: 'File lib/module_$i.dart contents: ${'class Module$i { void run() {} }\n' * 12}',
            role: ChatRole.tool,
            type: MessageType.toolResponse,
            toolName: 'fs_read_file',
            timestamp: DateTime.now(),
          ),
        );
      }

      const llmConfig = LlmConfig(
        provider: LlmProvider.openaiCompatible,
        model: 'test-model',
        apiKey: 'test',
        baseUrl: 'http://localhost:99999/v1',
      );

      // 1. First pass must compress the prior summary + older tool turns (not just messages[0])
      final firstResult = await compressor.compress(
        messages: messages,
        llmConfig: llmConfig,
      );

      expect(firstResult.compressedTurnCount, greaterThan(1));
      expect(firstResult.compressedTokens, lessThan(firstResult.originalTokens));
      expect(firstResult.compressedMessages[0].role, equals(ChatRole.system));
      expect(firstResult.compressedMessages[0].content, contains('[Prior Conversation Summary]'));
      expect(firstResult.compressedMessages[1].id, equals('active_user_prompt'));
      expect(firstResult.compressedMessages[1].role, equals(ChatRole.user));
      expect(memoryStore.entries.length, equals(1));

      // 2. Second pass on already-compressed list must be a no-op (must NOT re-summarize messages[0] alone)
      final secondResult = await compressor.compress(
        messages: firstResult.compressedMessages,
        llmConfig: llmConfig,
      );

      expect(secondResult.compressedTurnCount, equals(0));
      expect(secondResult.compressedTokens, equals(secondResult.originalTokens));
      expect(secondResult.compressedMessages.length, equals(firstResult.compressedMessages.length));
      expect(memoryStore.entries.length, equals(1));
    });

    test('compresses single user turn with 20+ consecutive tool pairs WITHOUT prior summary', () async {
      final memoryStore = EpisodicMemoryStore();
      final compressor = ContextCompressor(
        tokenThreshold: 200,
        preserveRecentCount: 4,
        memoryStore: memoryStore,
      );

      final messages = <ChatMessage>[
        ChatMessage(
          id: 'active_user_prompt',
          content: 'Inspect 20 files and summarize everything.',
          role: ChatRole.user,
          timestamp: DateTime.now(),
        ),
      ];

      for (int i = 0; i < 20; i++) {
        messages.add(
          ChatMessage(
            id: 'call_$i',
            content: '',
            role: ChatRole.assistant,
            type: MessageType.toolCall,
            toolName: 'fs_read_file',
            toolArguments: {'path': 'lib/file_$i.dart'},
            timestamp: DateTime.now(),
          ),
        );
        messages.add(
          ChatMessage(
            id: 'res_$i',
            content: 'Contents of file $i: ${'int value$i = $i;\n' * 10}',
            role: ChatRole.tool,
            type: MessageType.toolResponse,
            toolName: 'fs_read_file',
            timestamp: DateTime.now(),
          ),
        );
      }

      const llmConfig = LlmConfig(
        provider: LlmProvider.openaiCompatible,
        model: 'test-model',
        apiKey: 'test',
        baseUrl: 'http://localhost:99999/v1',
      );

      final result = await compressor.compress(
        messages: messages,
        llmConfig: llmConfig,
      );

      expect(result.compressedTurnCount, equals(36)); // 40 tool msgs - 4 preserved
      expect(result.compressedTokens, lessThan(result.originalTokens));
      expect(result.compressedMessages[0].role, equals(ChatRole.system));
      expect(result.compressedMessages[1].id, equals('active_user_prompt'));
      // Recent boundary must keep intact assistant(toolCall) -> tool pairs
      expect(result.compressedMessages[2].role, equals(ChatRole.assistant));
      expect(result.compressedMessages[2].type, equals(MessageType.toolCall));
      expect(result.compressedMessages[2].id, equals('call_18'));
      expect(result.compressedMessages[3].id, equals('res_18'));
      expect(memoryStore.entries.length, equals(1));
    });

    test('repeated compress + retrieve_memory cycles remain strictly bounded', () async {
      final memoryStore = EpisodicMemoryStore();
      final compressor = ContextCompressor(
        tokenThreshold: 250,
        preserveRecentCount: 4,
        memoryStore: memoryStore,
      );
      final tool = RetrieveMemoryTool(
        memoryStore: memoryStore,
        maxTotalChars: 3000,
        maxToolResultChars: 500,
        maxMessageContentChars: 500,
        defaultLimit: 2,
      );

      const llmConfig = LlmConfig(
        provider: LlmProvider.openaiCompatible,
        model: 'test-model',
        apiKey: 'test',
        baseUrl: 'http://localhost:99999/v1',
      );

      var messages = <ChatMessage>[
        ChatMessage.user('Start refactoring module A'),
        ChatMessage(
          id: 'tc_0',
          content: '',
          role: ChatRole.assistant,
          type: MessageType.toolCall,
          toolName: 'fs_read_file',
          timestamp: DateTime.now(),
        ),
        ChatMessage(
          id: 'tr_0',
          content: 'Huge legacy dump: ${'X' * 5000}',
          role: ChatRole.tool,
          type: MessageType.toolResponse,
          toolName: 'fs_read_file',
          toolResult: MCPToolResult.text('Result dump: ${'Y' * 5000}'),
          timestamp: DateTime.now(),
        ),
        ChatMessage.assistant('Analyzed module A.'),
        ChatMessage.user('Next check module B'),
        ChatMessage.assistant('Checking module B.'),
      ];

      for (int cycle = 0; cycle < 5; cycle++) {
        final comp = await compressor.compress(
          messages: messages,
          llmConfig: llmConfig,
        );
        messages = List<ChatMessage>.from(comp.compressedMessages);

        // Agent recalls memory repeatedly across turns
        final recall = await tool.execute({'query': ''});
        expect(recall.text.length, lessThanOrEqualTo(3000));

        messages.add(
          ChatMessage(
            id: 'recall_call_$cycle',
            content: '',
            role: ChatRole.assistant,
            type: MessageType.toolCall,
            toolName: 'retrieve_memory',
            timestamp: DateTime.now(),
          ),
        );
        messages.add(
          ChatMessage(
            id: 'recall_res_$cycle',
            content: recall.text,
            role: ChatRole.tool,
            type: MessageType.toolResponse,
            toolName: 'retrieve_memory',
            toolResult: recall,
            timestamp: DateTime.now(),
          ),
        );
        messages.add(ChatMessage.assistant('Used recalled memory $cycle.'));
        messages.add(ChatMessage.user('Continue step ${cycle + 1} with ${'Z' * 1200}'));
        messages.add(ChatMessage.assistant('Working on step ${cycle + 1}.'));
      }

      // Final recall must remain strictly under maxTotalChars and archives must not contain nested ARCHIVE dumps
      final finalRecall = await tool.execute({'query': ''});
      expect(finalRecall.text.length, lessThanOrEqualTo(3000));

      for (final entry in memoryStore.entries) {
        for (final raw in entry.rawMessages) {
          if (raw.toolName == 'retrieve_memory' && raw.role == ChatRole.tool) {
            expect(raw.content, equals(ContextCompressor.omittedRetrieveMemoryPlaceholder));
            expect(raw.toolResult?.text, equals(ContextCompressor.omittedRetrieveMemoryPlaceholder));
          }
        }
      }
    });

    test('truncates oversized tool result in recentMessages to avoid context overflow', () async {
      final compressor = ContextCompressor(
        tokenThreshold: 1000,
        preserveRecentCount: 4,
      );

      final hugeOutput = 'HEAD_MARKER_${'A' * 12000}_TAIL_MARKER';
      final messages = <ChatMessage>[
        ChatMessage.user('Read a huge file'),
        ChatMessage(
          id: 'tc_huge',
          content: '',
          role: ChatRole.assistant,
          type: MessageType.toolCall,
          toolName: 'fs_read_file',
          timestamp: DateTime.now(),
        ),
        ChatMessage(
          id: 'tr_huge',
          content: hugeOutput,
          role: ChatRole.tool,
          type: MessageType.toolResponse,
          toolName: 'fs_read_file',
          toolResult: MCPToolResult.text(hugeOutput),
          timestamp: DateTime.now(),
        ),
        ChatMessage.assistant('Done reading.'),
      ];

      expect(compressor.shouldCompress(messages), isTrue);

      const llmConfig = LlmConfig(
        provider: LlmProvider.openaiCompatible,
        model: 'test-model',
        apiKey: 'test',
        baseUrl: 'http://localhost:99999/v1',
      );

      final result = await compressor.compress(
        messages: messages,
        llmConfig: llmConfig,
      );

      expect(result.compressedTurnCount, greaterThan(0));
      expect(result.compressedTokens, lessThan(result.originalTokens));
      final trimmedTool = result.compressedMessages.firstWhere((m) => m.id == 'tr_huge');
      expect(trimmedTool.content.length, lessThan(hugeOutput.length));
      expect(trimmedTool.content, startsWith('HEAD_MARKER_'));
      expect(trimmedTool.content, endsWith('_TAIL_MARKER'));
      expect(trimmedTool.content, contains('truncated'));
    });

    test('EpisodicMemoryStore enforces maxArchives retention limit and invokes eviction callback', () {
      final evictedIds = <String>[];
      final store = EpisodicMemoryStore(
        maxArchives: 3,
        onEntryEvicted: (e) => evictedIds.add(e.archiveId),
      );

      for (int i = 0; i < 6; i++) {
        store.addEntry(
          EpisodicMemoryEntry(
            archiveId: 'mem_$i',
            startTurnIndex: i * 2,
            endTurnIndex: i * 2 + 2,
            timestamp: DateTime.now(),
            rawMessages: [ChatMessage.user('Msg $i')],
            summary: 'Summary $i',
          ),
        );
      }

      expect(store.entries.length, equals(3));
      expect(store.entries.map((e) => e.archiveId).toList(), equals(['mem_3', 'mem_4', 'mem_5']));
      expect(evictedIds, equals(['mem_0', 'mem_1', 'mem_2']));

      // Also enforce default maxArchives = 10 on default store
      final defaultStore = EpisodicMemoryStore();
      expect(defaultStore.maxArchives, equals(10));
      for (int i = 0; i < 15; i++) {
        defaultStore.addEntry(
          EpisodicMemoryEntry(
            archiveId: 'def_$i',
            startTurnIndex: i,
            endTurnIndex: i + 1,
            timestamp: DateTime.now(),
            rawMessages: [ChatMessage.user('Def $i')],
            summary: 'Def summary $i',
          ),
        );
      }
      expect(defaultStore.entries.length, equals(10));
      expect(defaultStore.entries.first.archiveId, equals('def_5'));
      expect(defaultStore.entries.last.archiveId, equals('def_14'));
    });

    test('RetrieveMemoryTool formats archived tool calls as neutral prose without bracketed [tool call] syntax', () async {
      final store = EpisodicMemoryStore();
      store.addEntry(
        EpisodicMemoryEntry(
          archiveId: 'mem_prose_1',
          startTurnIndex: 0,
          endTurnIndex: 2,
          timestamp: DateTime.now(),
          summary: 'Read tasks.md earlier.',
          rawMessages: [
            ChatMessage(
              id: 'call_1',
              content: '',
              role: ChatRole.assistant,
              type: MessageType.toolCall,
              toolName: 'fs_read_file',
              toolArguments: const {'path': 'tasks.md'},
              timestamp: DateTime.now(),
            ),
            ChatMessage(
              id: 'res_1',
              content: '- Task 1',
              role: ChatRole.tool,
              type: MessageType.toolResponse,
              toolName: 'fs_read_file',
              toolResult: MCPToolResult.text('- Task 1'),
              timestamp: DateTime.now(),
            ),
          ],
        ),
      );

      final tool = RetrieveMemoryTool(memoryStore: store);
      final res = await tool.execute({'archiveId': 'mem_prose_1'});
      expect(
        res.text,
        contains('Executed tool fs_read_file with arguments: {path: tasks.md}'),
      );
      expect(res.text, contains('Tool output: - Task 1'));
      expect(res.text.toLowerCase(), isNot(contains('[tool called:')));
      expect(res.text.toLowerCase(), isNot(contains('[tool call]')));
    });
  });
}
