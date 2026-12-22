import 'dart:async';

import '../models/models.dart';
import 'claude_code_protocol.dart';

/// Web/WASM/non-IO stub for [ClaudeCodeService].
class ClaudeCodeService {
  static bool get isSupportedOnCurrentPlatform => false;

  final StreamController<ClaudeCodeEvent> _eventsController =
      StreamController<ClaudeCodeEvent>.broadcast();
  final ClaudeParserState state = ClaudeParserState();
  final Duration autoContinueDelay;
  ClaudeCodeConfig _config;

  ClaudeCodeService({
    ClaudeCodeConfig initialConfig = const ClaudeCodeConfig(),
    this.autoContinueDelay = const Duration(milliseconds: 2500),
  }) : _config = initialConfig;

  Stream<ClaudeCodeEvent> get events => _eventsController.stream;
  ClaudeCodeConfig get config => _config;
  List<ClaudeModelOption> get models => state.models;
  ClaudeRateLimitInfo? get rateLimit => state.rateLimit;
  List<ClaudeBackgroundTaskInfo> get activeBackgroundTasks => const [];
  bool get isRunning => false;
  String? get detectedVersion => null;
  String? get detectedPath => null;

  static ({String executable, List<String> arguments}) resolveSpawnCommand(
    String cliPath,
    List<String> args,
  ) =>
      (executable: cliPath, arguments: args);

  static String? findNpmCliPath() => null;

  static Future<({bool success, int exitCode, String output})>
      installClaudeCliViaNpm({
    String? npmPath,
    void Function(String line)? onOutput,
  }) async =>
      (
        success: false,
        exitCode: -1,
        output: 'Claude Code CLI installation is only supported on desktop platforms.',
      );

  String? findClaudeCliPath({String? customPath}) => null;

  Future<String?> probeVersion({String? customPath}) async => null;

  Future<ClaudeCodeDetectedInfo> probeCli({
    String? customPath,
    String? workspaceDir,
  }) async {
    return const ClaudeCodeDetectedInfo(available: false);
  }

  void updateConfig(ClaudeCodeConfig next, {bool restartIfRunning = true}) {
    _config = next;
  }

  Future<void> start({
    required String workspaceDir,
    String mode = 'code',
    List<McpServerConfig> mcpServers = const [],
  }) async {
    _eventsController.add(
      const ClaudeErrorEvent(
        'Claude Code CLI is only supported on desktop platforms (Windows, macOS, Linux).',
        code: 'CLAUDE_UNSUPPORTED',
      ),
    );
  }

  void sendPrompt(
    String text, {
    List<({String mimeType, String base64Data})> images = const [],
    List<String> contextFiles = const [],
  }) {}

  bool steerPrompt(
    String text, {
    List<({String mimeType, String base64Data})> images = const [],
    List<String> contextFiles = const [],
  }) =>
      false;

  void respondPermission(
    String requestId, {
    required bool approved,
    bool always = false,
    Map<String, dynamic>? updatedInput,
  }) {}

  void compactContext() {}

  void cancel() {}

  void clearSession() {
    state.reset();
  }

  static Stream<ClaudeCodeEvent> runCompletionStream({
    required LlmConfig config,
    required String prompt,
    String? systemPrompt,
    List<({String mimeType, String base64Data})> images = const [],
    void Function(String line)? onLog,
  }) async* {
    yield const ClaudeErrorEvent(
      'Claude Code CLI is only supported on desktop platforms (Windows, macOS, Linux).',
      code: 'CLAUDE_UNSUPPORTED',
    );
  }

  Future<void> dispose() async {
    await _eventsController.close();
  }
}
