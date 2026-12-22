import 'dart:convert';
import 'dart:io';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('LlmProvider.claudeCode & LlmConfig persistence', () {
    test('configKey, displayName, fromConfigKey, and isConfigured', () {
      expect(LlmProvider.claudeCode.configKey, 'claude_code');
      expect(LlmProvider.claudeCode.displayName, 'Claude Code (Local CLI)');
      expect(
        LlmProvider.fromConfigKey('claude_code'),
        LlmProvider.claudeCode,
      );
      expect(
        LlmProvider.fromConfigKey('claudecode'),
        LlmProvider.claudeCode,
      );
      expect(
        LlmProvider.fromConfigKey('claude-code'),
        LlmProvider.claudeCode,
      );

      const cfg = LlmConfig(
        provider: LlmProvider.claudeCode,
        model: 'opus',
        apiKey: '',
        reasoningEffort: 'high',
        claudeCliPath: r'C:\tools\claude.exe',
        claudePermissionMode: 'acceptEdits',
        claudeAdditionalDirs: [r'C:\projects\shared'],
        shareTealKitMcp: true,
      );
      expect(cfg.isConfigured, isTrue);

      final roundTripped = LlmConfig.fromJson(cfg.toJson());
      expect(roundTripped.provider, LlmProvider.claudeCode);
      expect(roundTripped.model, 'opus');
      expect(roundTripped.reasoningEffort, 'high');
      expect(roundTripped.claudeCliPath, r'C:\tools\claude.exe');
      expect(roundTripped.claudePermissionMode, 'acceptEdits');
      expect(roundTripped.claudeAdditionalDirs, [r'C:\projects\shared']);
      expect(roundTripped.shareTealKitMcp, isTrue);
    });

    test('LLMService routes LlmProvider.claudeCode via claudeCodeHandler and claudeCodeStreamHandler', () async {
      const cfg = LlmConfig(
        provider: LlmProvider.claudeCode,
        model: 'sonnet',
        apiKey: '',
      );
      addTearDown(() {
        LLMService.claudeCodeHandler = null;
        LLMService.claudeCodeStreamHandler = null;
      });

      LLMService.claudeCodeHandler = ({
        required LlmConfig config,
        required List<ChatMessage> messages,
        required List<MCPTool> tools,
        String? systemPrompt,
      }) async {
        expect(config.provider, LlmProvider.claudeCode);
        return const LLMResponse(text: 'Hello from Claude Code handler');
      };

      final resp = await LLMService.generate(
        config: cfg,
        messages: [ChatMessage.user('Hi')],
        tools: const [],
      );
      expect(resp.text, 'Hello from Claude Code handler');

      LLMService.claudeCodeStreamHandler = ({
        required LlmConfig config,
        required List<ChatMessage> messages,
        required List<MCPTool> tools,
        String? systemPrompt,
      }) async* {
        yield const LLMStreamChunk(textDelta: 'Stream ');
        yield const LLMStreamChunk(
          textDelta: 'ok',
          isDone: true,
          finalResponse: LLMResponse(text: 'Stream ok'),
        );
      };

      final chunks = await LLMService.generateStream(
        config: cfg,
        messages: [ChatMessage.user('Hi')],
        tools: const [],
      ).toList();
      expect(chunks.map((c) => c.textDelta).join(), 'Stream ok');
      expect(chunks.last.isDone, isTrue);
      expect(chunks.last.finalResponse?.text, 'Stream ok');
    });

    test('LLMService.buildClaudeCodeCompletionInput formats system, tools, history, and images', () {
      const tool = MCPTool(
        name: 'search_stays',
        description: 'Searches hotels and stays',
        inputSchema: {
          'type': 'object',
          'properties': {
            'city': {'type': 'string'},
          },
          'required': ['city'],
        },
      );

      final input = LLMService.buildClaudeCodeCompletionInput(
        systemPrompt: 'You are a travel assistant.',
        tools: const [tool],
        messages: [
          ChatMessage.system('Extra system guidance.'),
          ChatMessage.user(
            'Find stays in Barcelona',
            parts: const [
              ImagePart(base64: 'YWJj', mimeType: 'image/png'),
              DocumentPart(fileName: 'notes.txt', textContent: 'Near beach'),
            ],
          ),
          ChatMessage(
            id: 'call_1',
            content: '',
            role: ChatRole.assistant,
            type: MessageType.toolCall,
            toolName: 'search_stays',
            toolArguments: const {'city': 'Barcelona'},
            timestamp: DateTime(2026),
          ),
          ChatMessage(
            id: 'res_1',
            content: '{"stays": []}',
            role: ChatRole.tool,
            type: MessageType.toolResponse,
            toolName: 'search_stays',
            timestamp: DateTime(2026),
          ),
        ],
      );

      expect(input.systemPrompt, contains('You are a travel assistant.'));
      expect(input.systemPrompt, contains('Extra system guidance.'));
      expect(input.systemPrompt, contains('<tool_call>'));
      expect(input.systemPrompt, contains('search_stays'));
      expect(input.systemPrompt, contains('Searches hotels and stays'));
      expect(input.prompt, contains('User:\nFind stays in Barcelona'));
      expect(input.prompt, contains('[Attached File: notes.txt]\nNear beach'));
      expect(input.prompt, contains('"name":"search_stays"'));
      expect(input.prompt, contains('Tool Result (search_stays):\n{"stays": []}'));
      expect(input.images, [(mimeType: 'image/png', base64Data: 'YWJj')]);
    });

    test('LLMService dispatches ClaudeCodeEvent to registered listeners until removed', () {
      final received = <ClaudeCodeEvent>[];
      void listener(ClaudeCodeEvent event) => received.add(event);

      LLMService.addClaudeCodeEventListener(listener);
      addTearDown(() => LLMService.removeClaudeCodeEventListener(listener));

      const ev = ClaudeRateLimitEvent(
        ClaudeRateLimitInfo(
          status: 'allowed',
          fiveHour: ClaudeRateLimitWindow(utilization: 0.25),
          updatedAtMs: 123,
        ),
      );
      LLMService.dispatchClaudeCodeEvent(ev);
      expect(received, [ev]);

      LLMService.removeClaudeCodeEventListener(listener);
      LLMService.dispatchClaudeCodeEvent(ev);
      expect(received.length, 1);
    });

    test('LLMService.extractTextualToolCalls parses <tool_call> JSON and strips block', () {
      const tool = MCPTool(
        name: 'search_stays',
        description: 'Searches hotels and stays',
        inputSchema: {
          'type': 'object',
          'properties': {
            'city': {'type': 'string'},
          },
        },
      );
      final parsed = LLMService.extractTextualToolCalls(
        'Checking now.\n<tool_call>{"name": "search_stays", "arguments": {"city": "Barcelona"}}</tool_call>',
        const [tool],
      );
      expect(parsed.toolCalls.length, 1);
      expect(parsed.toolCalls.first.name, 'search_stays');
      expect(parsed.toolCalls.first.arguments, {'city': 'Barcelona'});
      expect(parsed.cleanedText.trim(), 'Checking now.');
    });
  });

  group('Claude Code protocol translation', () {
    test('normalizeClaudeModels extracts effort levels and falls back cleanly', () {
      final live = normalizeClaudeModels([
        {
          'value': 'opus',
          'displayName': 'Opus 5.5',
          'resolvedModel': 'claude-opus-5-5',
          'supportedEffortLevels': ['low', 'medium', 'high', 'max'],
        },
        {
          'value': 'haiku',
          'displayName': 'Haiku 4.5',
          'supportsEffort': false,
        },
      ]);
      expect(live, hasLength(2));
      expect(live[0].resolvedModel, 'claude-opus-5-5');
      expect(live[0].supportsEffort, isTrue);
      expect(live[0].supportedEffortLevels, ['low', 'medium', 'high', 'max']);
      expect(live[1].supportsEffort, isFalse);
      expect(live[1].supportedEffortLevels, isEmpty);

      expect(
        normalizeClaudeModels(const []),
        hasLength(kFallbackClaudeModels.length),
      );
    });

    test('translateClaudeStreamObject maps init, control_response, stream, tool, permission, rate_limit, and result', () {
      final state = ClaudeParserState();

      final initEvents = translateClaudeStreamObject(
        {
          'type': 'system',
          'subtype': 'init',
          'session_id': 'sess_123',
          'model': 'claude-opus-5-5',
          'tools': ['Bash', 'Read', 'Edit'],
        },
        state,
        nowMs: 1000,
      );
      expect(state.sessionId, 'sess_123');
      expect(state.toolsCount, 3);
      expect(initEvents.whereType<ClaudeReadyEvent>().single.model, 'claude-opus-5-5');

      final ctrlEvents = translateClaudeStreamObject(
        {
          'type': 'control_response',
          'response': {
            'response': {
              'models': [
                {
                  'value': 'sonnet',
                  'displayName': 'Sonnet 4.6',
                  'supportedEffortLevels': ['low', 'high'],
                },
              ],
              'account': {'tokenSource': 'oauth'},
            },
          },
        },
        state,
        nowMs: 1100,
      );
      expect(ctrlEvents.whereType<ClaudeModelsEvent>().single.models.single.name, 'sonnet');
      expect(ctrlEvents.whereType<ClaudeAuthStatusEvent>().single.loggedIn, isTrue);

      final deltaEvents = translateClaudeStreamObject(
        {
          'type': 'stream_event',
          'event': {
            'type': 'content_block_delta',
            'delta': {'type': 'text_delta', 'text': 'Hello '},
          },
        },
        state,
        nowMs: 1200,
      );
      expect(deltaEvents.whereType<ClaudeStartEvent>(), hasLength(1));
      expect(deltaEvents.whereType<ClaudeChunkEvent>().single.text, 'Hello ');

      final toolUseEvents = translateClaudeStreamObject(
        {
          'type': 'assistant',
          'message': {
            'content': [
              {
                'type': 'tool_use',
                'id': 'tu_1',
                'name': 'Bash',
                'input': {'command': 'dart test'},
              },
            ],
          },
        },
        state,
        nowMs: 1300,
      );
      expect(toolUseEvents.whereType<ClaudeToolUseEvent>().single.toolName, 'Bash');

      final toolResEvents = translateClaudeStreamObject(
        {
          'type': 'user',
          'message': {
            'content': [
              {
                'type': 'tool_result',
                'tool_use_id': 'tu_1',
                'content': 'All tests passed',
                'is_error': false,
              },
            ],
          },
        },
        state,
        nowMs: 1400,
      );
      final res = toolResEvents.whereType<ClaudeToolResultEvent>().single;
      expect(res.toolName, 'Bash');
      expect(res.output, 'All tests passed');
      expect(res.isError, isFalse);

      final permEvents = translateClaudeStreamObject(
        {
          'type': 'control_request',
          'request_id': 'perm_1',
          'request': {
            'subtype': 'can_use_tool',
            'tool_name': 'Bash',
            'input': {'command': 'rm -rf tmp'},
          },
        },
        state,
        nowMs: 1500,
      );
      final perm = permEvents.whereType<ClaudePermissionRequestEvent>().single;
      expect(perm.requestId, 'perm_1');
      expect(perm.riskLevel, ToolRiskLevel.execute);
      expect(state.pendingControlRequests.containsKey('perm_1'), isTrue);

      final rateEvents = translateClaudeStreamObject(
        {
          'type': 'rate_limit_event',
          'rate_limit_info': {
            'status': 'allowed',
            'unifiedWindows': {
              'five_hour': {'utilization': 0.23, 'resetsAt': 1766170000},
              'seven_day': {'utilization': 0.08, 'resetsAt': 1766500000},
            },
          },
        },
        state,
        nowMs: 1600,
      );
      final rl = rateEvents.whereType<ClaudeRateLimitEvent>().single.rateLimit;
      expect(rl.fiveHour?.percent, 23);
      expect(rl.sevenDay?.percent, 8);

      final resultEvents = translateClaudeStreamObject(
        {
          'type': 'result',
          'usage': {
            'input_tokens': 120,
            'cache_read_input_tokens': 30,
            'output_tokens': 50,
          },
          'total_cost_usd': 0.012,
        },
        state,
        nowMs: 1700,
      );
      final usage = resultEvents.whereType<ClaudeUsageEvent>().single;
      expect(usage.promptTokens, 150);
      expect(usage.completionTokens, 50);
      expect(usage.totalTokens, 200);
      expect(usage.estimatedCostUsd, closeTo(0.012, 0.0001));
      expect(resultEvents.whereType<ClaudeDoneEvent>().single.sessionId, 'sess_123');

      // Unknown future event type is ignored cleanly
      final unknown = translateClaudeStreamObject(
        {'type': 'future_event_v99', 'payload': 42},
        state,
        nowMs: 1800,
      );
      expect(unknown, isEmpty);
    });

    test('buildClaudeMcpConfigObject expands env vars, splits commands, and skips disabled/remote servers', () {
      final cfg = buildClaudeMcpConfigObject(
        const [
          McpServerConfig(
            id: '1',
            name: 'local_fs',
            url: '',
            isLocal: true,
            enabled: true,
            customLaunchCommand: r'npx -y @org/fs "${ROOT_DIR}"',
            localEnvVars: {'API_TOKEN': r'${SECRET_TOK}'},
          ),
          McpServerConfig(
            id: '2',
            name: 'disabled_srv',
            url: '',
            isLocal: true,
            enabled: false,
            localCommand: 'node server.js',
          ),
          McpServerConfig(
            id: '3',
            name: 'remote_srv',
            url: 'https://example.com',
            isLocal: false,
            enabled: true,
          ),
        ],
        envLookup: const {
          'ROOT_DIR': '/workspace/app',
          'SECRET_TOK': 'tok_123',
        },
      );

      final servers = cfg['mcpServers'] as Map<String, dynamic>;
      expect(servers.keys, ['local_fs']);
      final entry = servers['local_fs'] as Map<String, dynamic>;
      expect(entry['command'], 'npx');
      expect(entry['args'], ['-y', '@org/fs', '/workspace/app']);
      expect(entry['env'], {'API_TOKEN': 'tok_123'});
    });

    test('parse & merge .claude/settings.local.json preserves unrelated keys and deduplicates rules', () {
      const existing = '''
{
  "env": { "FOO": "bar" },
  "permissions": {
    "defaultMode": "default",
    "allow": ["Read(//c/projects/**)"]
  }
}
''';
      final parsed = parseClaudeLocalSettingsPermissions(existing);
      expect(parsed.allow, ['Read(//c/projects/**)']);
      expect(parsed.ask, isEmpty);
      expect(parsed.deny, isEmpty);

      final merged = mergeClaudeLocalSettingsPermissions(
        existing,
        const ClaudePermissionRules(
          allow: ['Read(//c/projects/**)', '  Bash(dart test:*)  ', 'Bash(dart test:*)'],
          ask: ['WebFetch'],
          deny: ['Bash(rm -rf:*)'],
        ),
      );
      final json = jsonDecode(merged) as Map<String, dynamic>;
      expect(json['env'], {'FOO': 'bar'});
      final perms = json['permissions'] as Map<String, dynamic>;
      expect(perms['defaultMode'], 'default');
      expect(perms['allow'], ['Read(//c/projects/**)', 'Bash(dart test:*)']);
      expect(perms['ask'], ['WebFetch']);
      expect(perms['deny'], ['Bash(rm -rf:*)']);
    });

    test('encodeClaudeProjectSlug replaces non-alphanumerics with dashes', () {
      expect(
        encodeClaudeProjectSlug(r'C:\projects\ls\mcp_playground'),
        'C--projects-ls-mcp-playground',
      );
    });

    test('ClaudeModelOption.formattedLabel displays resolved model version without duplicating', () {
      const def = ClaudeModelOption(
        name: 'default',
        model: 'claude-opus-5-5',
        resolvedModel: 'claude-opus-5-5',
        displayName: 'Default (recommended)',
        isDefault: true,
      );
      expect(def.formattedLabel, 'Default (recommended) (claude-opus-5-5)');

      const sonnet = ClaudeModelOption(
        name: 'sonnet',
        model: 'claude-sonnet-5',
        resolvedModel: 'claude-sonnet-5',
        displayName: 'Sonnet',
      );
      expect(sonnet.formattedLabel, 'Sonnet (claude-sonnet-5)');

      const haiku = ClaudeModelOption(
        name: 'haiku',
        model: 'claude-haiku-4-5-20251001',
        resolvedModel: 'claude-haiku-4-5-20251001',
        displayName: 'Haiku',
        supportsEffort: false,
        supportedEffortLevels: [],
      );
      expect(haiku.formattedLabel, 'Haiku (claude-haiku-4-5-20251001)');

      const alreadyIncluded = ClaudeModelOption(
        name: 'opus',
        model: 'claude-opus-5-5',
        resolvedModel: 'claude-opus-5-5',
        displayName: 'Opus (claude-opus-5-5)',
      );
      expect(alreadyIncluded.formattedLabel, 'Opus (claude-opus-5-5)');
    });

    test('translateClaudeStreamObject detects logged-in status from modern account fields without tokenSource', () {
      final state = ClaudeParserState();
      final events = translateClaudeStreamObject({
        'type': 'control_response',
        'response': {
          'subtype': 'success',
          'response': {
            'account': {
              'email': 'user@example.com',
              'subscriptionType': 'Claude Pro',
              'apiProvider': 'firstParty',
            },
          },
        },
      }, state);

      expect(state.loggedIn, isTrue);
      final authEvent = events.whereType<ClaudeAuthStatusEvent>().single;
      expect(authEvent.loggedIn, isTrue);
      expect(authEvent.tokenSource, 'Claude Pro');
    });
  });

  group('ClaudeCodeService path resolution & Windows .cmd quoting (Todo #32)', () {
    test('resolves claude binary inside directory and strips surrounding quotes', () {
      final tmpDir = Directory.systemTemp.createTempSync('cc_dir_test_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));

      final fileName = Platform.isWindows ? 'claude.cmd' : 'claude';
      final fakeBin = File(p.join(tmpDir.path, fileName))
        ..writeAsStringSync('@echo off\r\necho 2.1.1\r\n');

      final svc = ClaudeCodeService();
      expect(
        svc.findClaudeCliPath(customPath: tmpDir.path),
        fakeBin.path,
      );
      expect(
        svc.findClaudeCliPath(customPath: '"${tmpDir.path}"'),
        fakeBin.path,
      );
    });

    test('prefers claude.exe over claude.cmd inside a directory on Windows', () {
      if (!Platform.isWindows) return;
      final tmpDir = Directory.systemTemp.createTempSync('cc_exe_pref_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));

      File(p.join(tmpDir.path, 'claude.cmd')).writeAsStringSync('@echo cmd\r\n');
      final exe = File(p.join(tmpDir.path, 'claude.exe'))
        ..writeAsStringSync('stub');

      final svc = ClaudeCodeService();
      expect(svc.findClaudeCliPath(customPath: tmpDir.path), exe.path);
    });

    test('rejects a directory containing no claude binary without falling through to PATH', () {
      final emptyDir = Directory.systemTemp.createTempSync('cc_empty_dir_');
      addTearDown(() => emptyDir.deleteSync(recursive: true));

      final svc = ClaudeCodeService();
      expect(svc.findClaudeCliPath(customPath: emptyDir.path), isNull);
      expect(svc.findClaudeCliPath(customPath: '"${emptyDir.path}"'), isNull);
    });

    test('Windows .cmd spawn handles spaces in both script path and arguments', () async {
      if (!Platform.isWindows) return;
      final root = Directory.systemTemp.createTempSync('cc_spaced_root_');
      addTearDown(() => root.deleteSync(recursive: true));

      final spacedDir = Directory(p.join(root.path, 'tealkit space test'))
        ..createSync(recursive: true);
      final cmdFile = File(p.join(spacedDir.path, 'claude.cmd'))
        ..writeAsStringSync(
          '@echo off\r\n'
          'if "%~1"=="--version" (\r\n'
          '  echo 2.1.999\r\n'
          ') else (\r\n'
          '  echo ARG1=%~1\r\n'
          ')\r\n',
        );

      // Without cli.js, falls back to ComSpec /d /c call
      final fallback = ClaudeCodeService.resolveSpawnCommand(
        cmdFile.path,
        const ['--version'],
      );
      expect(fallback.executable.toLowerCase(), contains('cmd'));
      expect(fallback.arguments.take(4).toList(), ['/d', '/c', 'call', cmdFile.path]);

      // Probe version with spaced path succeeds cleanly
      final svc = ClaudeCodeService();
      expect(await svc.probeVersion(customPath: cmdFile.path), '2.1.999');

      // Spawning with an argument that also contains spaces stays intact
      final spacedArgCmd = ClaudeCodeService.resolveSpawnCommand(
        cmdFile.path,
        const ['hello world arg'],
      );
      final res = await Process.run(
        spacedArgCmd.executable,
        spacedArgCmd.arguments,
        runInShell: false,
      );
      expect(res.exitCode, 0);
      expect(res.stdout.toString(), contains('ARG1=hello world arg'));
    });

    test('Windows resolveSpawnCommand invokes node.exe + cli.js directly when present', () {
      if (!Platform.isWindows) return;
      final tmpDir = Directory.systemTemp.createTempSync('cc_node_direct_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));

      final cmdFile = File(p.join(tmpDir.path, 'claude.cmd'))
        ..writeAsStringSync('@echo off\r\n');
      final nodeExe = File(p.join(tmpDir.path, 'node.exe'))
        ..writeAsStringSync('stub');
      final cliJs = File(
        p.join(
          tmpDir.path,
          'node_modules',
          '@anthropic-ai',
          'claude-code',
          'cli.js',
        ),
      )
        ..createSync(recursive: true)
        ..writeAsStringSync('// stub');

      final resolved = ClaudeCodeService.resolveSpawnCommand(
        cmdFile.path,
        const ['--version'],
      );
      expect(resolved.executable, nodeExe.path);
      expect(resolved.arguments, [cliJs.path, '--version']);
    });
  });

  group('Todo #35: Background tasks, XML deduplication & ChatMessage.isIntermediate', () {
    test('translates task_started, task_progress, task_notification and deduplicates XML notification', () {
      final state = ClaudeParserState();

      final started = translateClaudeStreamObject({
        'type': 'system',
        'subtype': 'task_started',
        'task_id': 'task_bg_1',
        'task_type': 'bash',
        'description': 'Running cargo test',
      }, state, nowMs: 1000);
      expect(started.single, isA<ClaudeBackgroundTaskStartedEvent>());
      expect(state.activeBackgroundTasks.length, 1);

      final progress = translateClaudeStreamObject({
        'type': 'system',
        'subtype': 'task_progress',
        'task_id': 'task_bg_1',
        'last_tool_name': 'Bash',
        'summary': '12/40 tests passed',
      }, state, nowMs: 2000);
      final pEvent = progress.single as ClaudeBackgroundTaskProgressEvent;
      expect(pEvent.task.summary, '12/40 tests passed');
      expect(pEvent.task.lastToolName, 'Bash');

      final done = translateClaudeStreamObject({
        'type': 'system',
        'subtype': 'task_notification',
        'task_id': 'task_bg_1',
        'status': 'completed',
        'summary': 'All 40 tests passed',
        'output_file': '/tmp/task_bg_1.log',
      }, state, nowMs: 3000);
      final dEvent = done.single as ClaudeBackgroundTaskDoneEvent;
      expect(dEvent.status, 'completed');
      expect(dEvent.summary, 'All 40 tests passed');
      expect(dEvent.outputFile, '/tmp/task_bg_1.log');
      expect(dEvent.remainingCount, 0);
      expect(state.activeBackgroundTasks, isEmpty);

      // Duplicate XML notification for same task_id must be ignored
      final dupXml = translateClaudeStreamObject({
        'type': 'user',
        'message': {
          'role': 'user',
          'content':
              '<task-notification><task-id>task_bg_1</task-id><status>completed</status><summary>Duplicate</summary></task-notification>',
        },
      }, state, nowMs: 3500);
      expect(dupXml, isEmpty);

      // Distinct XML notification parses and emits done
      final xmlDone = translateClaudeStreamObject({
        'type': 'user',
        'message': {
          'role': 'user',
          'content': [
            {
              'type': 'text',
              'text':
                  '<task-notification><task-id>task_bg_2</task-id><status>failed</status><summary>Clippy error</summary><output-file>/tmp/clippy.log</output-file></task-notification>',
            },
          ],
        },
      }, state, nowMs: 4000);
      final xmlEvent = xmlDone.single as ClaudeBackgroundTaskDoneEvent;
      expect(xmlEvent.taskId, 'task_bg_2');
      expect(xmlEvent.status, 'failed');
      expect(xmlEvent.summary, 'Clippy error');
      expect(xmlEvent.outputFile, '/tmp/clippy.log');
    });

    test('emits paragraph separator on subsequent text content_block_start in same turn', () {
      final state = ClaudeParserState();
      final e1 = translateClaudeStreamObject({
        'type': 'stream_event',
        'event': {
          'type': 'content_block_delta',
          'delta': {'type': 'text_delta', 'text': 'First sentence.'},
        },
      }, state);
      expect(e1.whereType<ClaudeChunkEvent>().map((c) => c.text).toList(), [
        'First sentence.',
      ]);

      final sep = translateClaudeStreamObject({
        'type': 'stream_event',
        'event': {
          'type': 'content_block_start',
          'content_block': {'type': 'text'},
        },
      }, state);
      expect(sep.whereType<ClaudeChunkEvent>().single.text, '\n\n');
    });

    test('ChatMessage.isIntermediate round-trips through copyWith and JSON', () {
      final msg = ChatMessage.assistant('Checking...', isIntermediate: true);
      expect(msg.isIntermediate, isTrue);
      final json = msg.toJson();
      expect(json['isIntermediate'], isTrue);
      final restored = ChatMessage.fromJson(json);
      expect(restored.isIntermediate, isTrue);
      expect(restored.copyWith(isIntermediate: false).isIntermediate, isFalse);

      final normal = ChatMessage.assistant('Final answer');
      expect(normal.isIntermediate, isFalse);
      expect(normal.toJson().containsKey('isIntermediate'), isFalse);
      expect(ChatMessage.fromJson(normal.toJson()).isIntermediate, isFalse);
    });
  });
}
