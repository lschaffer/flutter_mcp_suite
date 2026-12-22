import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/models.dart';
import 'claude_code_protocol.dart';

/// Desktop (`dart:io`) subprocess driver for the local `claude` CLI using
/// NDJSON `stream-json` over stdin/stdout.
class ClaudeCodeService {
  static bool get isSupportedOnCurrentPlatform =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  final StreamController<ClaudeCodeEvent> _eventsController =
      StreamController<ClaudeCodeEvent>.broadcast();
  final ClaudeParserState state = ClaudeParserState();
  final void Function(String line)? onLog;
  final Duration autoContinueDelay;

  ClaudeCodeConfig _config;
  Process? _process;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;
  Timer? _autoContinueTimer;
  final List<({String taskId, String status, String description, String summary})>
      _pendingCompletedTasks = [];
  bool _isRunning = false;
  String _workspaceDir = Directory.current.path;
  String _mode = 'code';
  List<McpServerConfig> _lastMcpServers = const [];
  String? _detectedPath;
  String? _detectedVersion;
  File? _tempMcpConfigFile;

  ClaudeCodeService({
    ClaudeCodeConfig initialConfig = const ClaudeCodeConfig(),
    this.onLog,
    this.autoContinueDelay = const Duration(milliseconds: 2500),
  }) : _config = initialConfig;

  Stream<ClaudeCodeEvent> get events => _eventsController.stream;
  ClaudeCodeConfig get config => _config;
  List<ClaudeModelOption> get models => state.models;
  ClaudeRateLimitInfo? get rateLimit => state.rateLimit;
  List<ClaudeBackgroundTaskInfo> get activeBackgroundTasks =>
      List.unmodifiable(state.activeBackgroundTasks.values);
  bool get isRunning => _isRunning;
  String? get detectedVersion => _detectedVersion;
  String? get detectedPath => _detectedPath;

  void _log(String line) => onLog?.call(line);

  void _cancelAutoContinueTimer() {
    _autoContinueTimer?.cancel();
    _autoContinueTimer = null;
  }

  void _scheduleIdleAutoContinue() {
    _cancelAutoContinueTimer();
    if (!_config.autoContinueBackgroundTasks) return;
    if (!_isRunning ||
        state.isTurnActive ||
        state.activeBackgroundTasks.isNotEmpty) {
      return;
    }
    if (_pendingCompletedTasks.isEmpty) return;

    _autoContinueTimer = Timer(autoContinueDelay, () {
      _autoContinueTimer = null;
      if (!_isRunning ||
          state.isTurnActive ||
          state.activeBackgroundTasks.isNotEmpty) {
        return;
      }
      if (_pendingCompletedTasks.isEmpty) return;
      final finished = List.of(_pendingCompletedTasks);
      _pendingCompletedTasks.clear();
      final lines = finished.map((t) {
        final desc = t.description.isNotEmpty && t.description != t.summary
            ? '${t.description}: ${t.summary}'
            : (t.summary.isNotEmpty ? t.summary : t.description);
        return '- Task ${t.taskId} (${t.status}): $desc';
      });
      final prompt =
          '[Background task notification]\n${lines.join('\n')}\n\n'
          'All background tasks have finished. Please review their outputs and continue.';
      _log(
        '[ClaudeCode] Auto-continuing idle session after ${finished.length} background task(s) finished.',
      );
      _emit(
        const ClaudeStatusEvent(
          'Background task finished — resuming Claude automatically...',
        ),
      );
      sendPrompt(prompt);
    });
  }

  void _trackAutoContinueLifecycle(ClaudeCodeEvent event) {
    switch (event) {
      case ClaudeStartEvent():
      case ClaudeChunkEvent():
        _cancelAutoContinueTimer();
        _pendingCompletedTasks.clear();
      case ClaudeBackgroundTaskStartedEvent():
        _cancelAutoContinueTimer();
      case ClaudeBackgroundTaskDoneEvent(
          :final taskId,
          :final status,
          :final description,
          :final summary,
        ):
        _pendingCompletedTasks.add((
          taskId: taskId,
          status: status,
          description: description,
          summary: summary,
        ));
        _scheduleIdleAutoContinue();
      case ClaudeDoneEvent():
        if (_pendingCompletedTasks.isNotEmpty &&
            state.activeBackgroundTasks.isEmpty) {
          _scheduleIdleAutoContinue();
        }
      default:
        break;
    }
  }

  void _emit(ClaudeCodeEvent event) {
    _trackAutoContinueLifecycle(event);
    if (!_eventsController.isClosed) {
      _eventsController.add(event);
    }
  }

  static String _stripSurroundingQuotes(String raw) {
    var s = raw.trim();
    while (s.length >= 2 &&
        ((s.startsWith('"') && s.endsWith('"')) ||
            (s.startsWith("'") && s.endsWith("'")))) {
      s = s.substring(1, s.length - 1).trim();
    }
    return s;
  }

  static bool _isWindowsBatchFile(String path) =>
      Platform.isWindows &&
      RegExp(r'\.(cmd|bat)$', caseSensitive: false).hasMatch(path);

  static String? _resolveClaudeFromDirectory(String dirPath) {
    final relCandidates = Platform.isWindows
        ? <String>[
            'claude.exe',
            'claude.cmd',
            'claude.bat',
            p.join('bin', 'claude.exe'),
            p.join('bin', 'claude.cmd'),
            p.join(
              'node_modules',
              '@anthropic-ai',
              'claude-code',
              'bin',
              'claude.exe',
            ),
          ]
        : <String>[
            'claude',
            p.join('bin', 'claude'),
          ];
    for (final rel in relCandidates) {
      final candidate = p.join(dirPath, rel);
      if (File(candidate).existsSync()) {
        return _preferNativeWindowsBinary(candidate);
      }
    }
    return null;
  }

  static String? _findNodeExePath({String? preferDir}) {
    if (!Platform.isWindows) return null;
    final pf = Platform.environment['ProgramFiles'] ?? '';
    final pf86 = Platform.environment['ProgramFiles(x86)'] ?? '';
    final nvmSymlink = Platform.environment['NVM_SYMLINK'] ?? '';
    final candidates = <String>[
      if (preferDir != null && preferDir.isNotEmpty)
        p.join(preferDir, 'node.exe'),
      if (nvmSymlink.isNotEmpty) p.join(nvmSymlink, 'node.exe'),
      if (pf.isNotEmpty) p.join(pf, 'nodejs', 'node.exe'),
      if (pf86.isNotEmpty) p.join(pf86, 'nodejs', 'node.exe'),
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    final pathEnv =
        Platform.environment['PATH'] ?? Platform.environment['Path'] ?? '';
    for (final dir in pathEnv.split(';')) {
      final cleanDir = _stripSurroundingQuotes(dir);
      if (cleanDir.isEmpty) continue;
      final candidate = p.join(cleanDir, 'node.exe');
      if (File(candidate).existsSync()) return candidate;
    }
    return null;
  }

  /// Resolves a safe `(executable, arguments)` pair for launching [cliPath]
  /// with `runInShell: false`.
  ///
  /// On Windows, `.cmd` / `.bat` wrappers whose paths or arguments contain
  /// spaces break when spawned with `runInShell: true`. When the npm package
  /// entrypoint (`node_modules/@anthropic-ai/claude-code/cli.js`) and
  /// `node.exe` are available, this runs `node.exe` directly with no shell.
  /// Otherwise it invokes `ComSpec` (`cmd.exe`) with `/d /c call <cliPath>`.
  static ({String executable, List<String> arguments}) resolveSpawnCommand(
    String cliPath,
    List<String> args,
  ) {
    if (!_isWindowsBatchFile(cliPath)) {
      return (executable: cliPath, arguments: args);
    }

    final dir = p.dirname(cliPath);
    final cliJs = p.join(
      dir,
      'node_modules',
      '@anthropic-ai',
      'claude-code',
      'cli.js',
    );
    if (File(cliJs).existsSync()) {
      final nodeExe = _findNodeExePath(preferDir: dir);
      if (nodeExe != null) {
        return (executable: nodeExe, arguments: [cliJs, ...args]);
      }
    }

    final comSpec =
        Platform.environment['ComSpec'] ??
        Platform.environment['COMSPEC'] ??
        'cmd.exe';
    return (
      executable: comSpec,
      arguments: ['/d', '/c', 'call', cliPath, ...args],
    );
  }

  /// Locates the local `npm` CLI executable via `PATH` and well-known
  /// Node.js / NVM installation locations.
  static String? findNpmCliPath() {
    final pathEnv =
        Platform.environment['PATH'] ?? Platform.environment['Path'] ?? '';
    final sep = Platform.isWindows ? ';' : ':';
    final exts =
        Platform.isWindows ? const ['.cmd', '.exe', '.bat'] : const [''];

    for (final dir in pathEnv.split(sep)) {
      final cleanDir = _stripSurroundingQuotes(dir);
      if (cleanDir.isEmpty) continue;
      for (final ext in exts) {
        final candidate = p.join(cleanDir, 'npm$ext');
        if (File(candidate).existsSync()) return candidate;
      }
    }

    if (Platform.isWindows) {
      final nvmSymlink = Platform.environment['NVM_SYMLINK'] ?? '';
      final pf = Platform.environment['ProgramFiles'] ?? '';
      final pf86 = Platform.environment['ProgramFiles(x86)'] ?? '';
      final appData = Platform.environment['APPDATA'] ?? '';
      final fallbackDirs = <String>[
        if (nvmSymlink.isNotEmpty) nvmSymlink,
        if (pf.isNotEmpty) p.join(pf, 'nodejs'),
        if (pf86.isNotEmpty) p.join(pf86, 'nodejs'),
        if (appData.isNotEmpty) p.join(appData, 'npm'),
      ];
      for (final dir in fallbackDirs) {
        for (final ext in exts) {
          final candidate = p.join(dir, 'npm$ext');
          if (File(candidate).existsSync()) return candidate;
        }
      }
    } else {
      for (final candidate in const [
        '/usr/local/bin/npm',
        '/opt/homebrew/bin/npm',
        '/usr/bin/npm',
      ]) {
        if (File(candidate).existsSync()) return candidate;
      }
    }
    return null;
  }

  /// Installs `@anthropic-ai/claude-code` globally via `npm`, streaming stdout
  /// and stderr lines to [onOutput].
  static Future<({bool success, int exitCode, String output})>
      installClaudeCliViaNpm({
    String? npmPath,
    void Function(String line)? onOutput,
  }) async {
    final npm = (npmPath != null && npmPath.trim().isNotEmpty)
        ? _stripSurroundingQuotes(npmPath)
        : findNpmCliPath();
    if (npm == null || !File(npm).existsSync()) {
      return (
        success: false,
        exitCode: -1,
        output: 'npm was not found on PATH.',
      );
    }

    final buffer = StringBuffer();
    void appendLine(String line) {
      if (buffer.isNotEmpty) buffer.writeln();
      buffer.write(line);
      onOutput?.call(line);
    }

    try {
      final cmd = resolveSpawnCommand(
        npm,
        const ['install', '-g', '@anthropic-ai/claude-code'],
      );
      final proc = await Process.start(
        cmd.executable,
        cmd.arguments,
        runInShell: false,
      );
      final outFuture = proc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .forEach(appendLine);
      final errFuture = proc.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .forEach(appendLine);
      final code = await proc.exitCode;
      await Future.wait([outFuture, errFuture]);
      return (
        success: code == 0,
        exitCode: code,
        output: buffer.toString(),
      );
    } catch (e) {
      appendLine('Failed to run npm: $e');
      return (
        success: false,
        exitCode: -1,
        output: buffer.toString(),
      );
    }
  }

  /// Locates the local `claude` CLI binary via [customPath], well-known
  /// installation locations, and `PATH`.
  String? findClaudeCliPath({String? customPath}) {
    final explicit = _stripSurroundingQuotes(customPath ?? _config.cliPath);
    if (explicit.isNotEmpty) {
      if (File(explicit).existsSync()) {
        final resolved = _preferNativeWindowsBinary(explicit);
        _detectedPath = resolved;
        return resolved;
      }
      if (Directory(explicit).existsSync()) {
        final resolved = _resolveClaudeFromDirectory(explicit);
        _detectedPath = resolved;
        return resolved;
      }
    }

    final home = Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        '';
    final appData = Platform.environment['APPDATA'] ??
        (home.isNotEmpty ? p.join(home, 'AppData', 'Roaming') : '');
    final localAppData = Platform.environment['LOCALAPPDATA'] ??
        (home.isNotEmpty ? p.join(home, 'AppData', 'Local') : '');
    final nvmSymlink = Platform.environment['NVM_SYMLINK'] ?? '';
    final programFiles = Platform.environment['ProgramFiles'] ?? '';

    final candidates = Platform.isWindows
        ? <String>[
            if (home.isNotEmpty) p.join(home, '.local', 'bin', 'claude.exe'),
            if (appData.isNotEmpty)
              p.join(
                appData,
                'npm',
                'node_modules',
                '@anthropic-ai',
                'claude-code',
                'bin',
                'claude.exe',
              ),
            if (appData.isNotEmpty) p.join(appData, 'npm', 'claude.cmd'),
            if (appData.isNotEmpty) p.join(appData, 'npm', 'claude.exe'),
            if (nvmSymlink.isNotEmpty) p.join(nvmSymlink, 'claude.exe'),
            if (nvmSymlink.isNotEmpty) p.join(nvmSymlink, 'claude.cmd'),
            if (programFiles.isNotEmpty)
              p.join(programFiles, 'nodejs', 'claude.exe'),
            if (programFiles.isNotEmpty)
              p.join(programFiles, 'nodejs', 'claude.cmd'),
            if (localAppData.isNotEmpty)
              p.join(localAppData, 'Programs', 'claude', 'claude.exe'),
            if (home.isNotEmpty) p.join(home, '.claude', 'local', 'claude.exe'),
          ]
        : <String>[
            if (home.isNotEmpty) p.join(home, '.local', 'bin', 'claude'),
            '/usr/local/bin/claude',
            '/opt/homebrew/bin/claude',
            if (home.isNotEmpty) p.join(home, '.claude', 'local', 'claude'),
          ];

    for (final c in candidates) {
      if (File(c).existsSync()) {
        final resolved = _preferNativeWindowsBinary(c);
        _detectedPath = resolved;
        return resolved;
      }
    }

    final pathEnv =
        Platform.environment['PATH'] ?? Platform.environment['Path'] ?? '';
    final sep = Platform.isWindows ? ';' : ':';
    final exts = Platform.isWindows ? const ['.exe', '.cmd', '.bat'] : const [''];
    for (final dir in pathEnv.split(sep)) {
      final cleanDir = _stripSurroundingQuotes(dir);
      if (cleanDir.isEmpty) continue;
      for (final ext in exts) {
        final candidate = p.join(cleanDir, 'claude$ext');
        if (File(candidate).existsSync()) {
          final resolved = _preferNativeWindowsBinary(candidate);
          _detectedPath = resolved;
          return resolved;
        }
      }
    }

    return null;
  }

  static String _preferNativeWindowsBinary(String candidate) {
    if (Platform.isWindows &&
        RegExp(r'\.(cmd|bat)$', caseSensitive: false).hasMatch(candidate)) {
      final native = p.join(
        p.dirname(candidate),
        'node_modules',
        '@anthropic-ai',
        'claude-code',
        'bin',
        'claude.exe',
      );
      if (File(native).existsSync()) {
        return native;
      }
    }
    return candidate;
  }

  static String? _detectGitBashPathOnWindows() {
    if (!Platform.isWindows) return null;
    final rawPath =
        Platform.environment['PATH'] ?? Platform.environment['Path'] ?? '';
    final candidates = <String>[];
    for (final rawDir in rawPath.split(';')) {
      final dir = rawDir.trim().replaceAll('"', '');
      if (dir.isEmpty) continue;
      final lower = dir.toLowerCase();
      if (lower.contains('system32') || lower.contains('windowsapps')) continue;
      if (File(p.join(dir, 'git-bash.exe')).existsSync()) {
        candidates.add(p.join(dir, 'bin', 'bash.exe'));
        candidates.add(p.join(dir, 'usr', 'bin', 'bash.exe'));
      }
      if (lower.contains('git') && File(p.join(dir, 'bash.exe')).existsSync()) {
        candidates.add(p.join(dir, 'bash.exe'));
      }
      if (File(p.join(dir, 'git.exe')).existsSync()) {
        final parent = p.dirname(dir);
        candidates.add(p.join(parent, 'bin', 'bash.exe'));
        candidates.add(p.join(parent, 'usr', 'bin', 'bash.exe'));
      }
    }
    final pf = Platform.environment['ProgramFiles'] ?? r'C:\Program Files';
    final pf86 =
        Platform.environment['ProgramFiles(x86)'] ?? r'C:\Program Files (x86)';
    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    candidates.addAll([
      p.join(pf, 'Git', 'bin', 'bash.exe'),
      p.join(pf, 'Git', 'usr', 'bin', 'bash.exe'),
      p.join(pf86, 'Git', 'bin', 'bash.exe'),
      p.join(pf86, 'Git', 'usr', 'bin', 'bash.exe'),
      if (localAppData.isNotEmpty)
        p.join(localAppData, 'Programs', 'Git', 'bin', 'bash.exe'),
      if (localAppData.isNotEmpty)
        p.join(localAppData, 'Programs', 'Git', 'usr', 'bin', 'bash.exe'),
    ]);
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    return null;
  }

  /// Probes `claude --version` with a 5-second timeout.
  Future<String?> probeVersion({String? customPath}) async {
    final bin = findClaudeCliPath(customPath: customPath);
    if (bin == null) {
      _detectedVersion = null;
      return null;
    }
    try {
      final cmd = resolveSpawnCommand(bin, const ['--version']);
      final result = await Process.run(
        cmd.executable,
        cmd.arguments,
        runInShell: false,
      ).timeout(const Duration(seconds: 5));
      if (result.exitCode == 0) {
        final firstLine =
            result.stdout.toString().trim().split(RegExp(r'\r?\n')).first.trim();
        if (firstLine.isNotEmpty) {
          _detectedVersion = firstLine;
        }
      }
    } catch (_) {}
    return _detectedVersion;
  }

  /// Probes binary existence, version, and (when idle) performs a short-lived
  /// `initialize` handshake to discover live models & auth state.
  Future<ClaudeCodeDetectedInfo> probeCli({
    String? customPath,
    String? workspaceDir,
  }) async {
    final bin = findClaudeCliPath(customPath: customPath);
    if (bin == null) {
      _detectedVersion = null;
      return const ClaudeCodeDetectedInfo(available: false);
    }

    final version = await probeVersion(customPath: bin);
    if (!_isRunning) {
      await _probeInitializeHandshake(
        bin,
        workspaceDir ?? _workspaceDir,
      );
    }

    return ClaudeCodeDetectedInfo(
      available: true,
      path: bin,
      version: version,
      loggedIn: state.loggedIn,
      rateLimit: state.rateLimit,
    );
  }

  Future<void> _probeInitializeHandshake(
    String bin,
    String workspaceDir,
  ) async {
    Process? probeProc;
    try {
      final env = Map<String, String>.from(Platform.environment);
      if (Platform.isWindows &&
          (env['CLAUDE_CODE_GIT_BASH_PATH'] ?? '').trim().isEmpty) {
        final bash = _detectGitBashPathOnWindows();
        if (bash != null) env['CLAUDE_CODE_GIT_BASH_PATH'] = bash;
      }
      final cwd = Directory(workspaceDir).existsSync()
          ? workspaceDir
          : Directory.current.path;

      final cmd = resolveSpawnCommand(
        bin,
        const [
          '-p',
          '--input-format',
          'stream-json',
          '--output-format',
          'stream-json',
          '--verbose',
          '--safe-mode',
          '--no-session-persistence',
        ],
      );
      probeProc = await Process.start(
        cmd.executable,
        cmd.arguments,
        workingDirectory: cwd,
        environment: env,
        runInShell: false,
      );

      final done = Completer<void>();
      final sub = probeProc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('{')) return;
        try {
          final parsed = jsonDecode(trimmed);
          if (parsed is! Map<String, dynamic>) return;
          final mapped = translateClaudeStreamObject(parsed, state);
          for (final ev in mapped) {
            if (ev is ClaudeModelsEvent || ev is ClaudeAuthStatusEvent) {
              _emit(ev);
            }
          }
          if (parsed['type'] == 'control_response' && !done.isCompleted) {
            done.complete();
          }
        } catch (_) {}
      });

      probeProc.stdin.writeln(
        jsonEncode({
          'type': 'control_request',
          'request_id': 'probe_${DateTime.now().millisecondsSinceEpoch}',
          'request': {'subtype': 'initialize'},
        }),
      );
      await probeProc.stdin.flush();

      await done.future.timeout(const Duration(seconds: 6), onTimeout: () {});
      await sub.cancel();
    } catch (_) {
      // Non-fatal: fallback models remain available.
    } finally {
      try {
        probeProc?.kill();
      } catch (_) {}
    }
  }

  String _effectivePermissionMode() {
    if (_mode == 'architect' || _mode == 'ask' || _mode == 'plan') {
      return 'plan';
    }
    final mode = _config.permissionMode.trim();
    return mode.isEmpty ? 'default' : mode;
  }

  Map<String, String> _loadDotEnvMap() {
    final out = Map<String, String>.from(Platform.environment);
    final home = Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        '';
    final files = [
      if (home.isNotEmpty) p.join(home, '.tealkitcoder', '.env'),
      p.join(_workspaceDir, '.tealkit', '.env'),
      p.join(_workspaceDir, '.env'),
    ];
    for (final f in files) {
      try {
        final file = File(f);
        if (!file.existsSync()) continue;
        for (final rawLine in file.readAsLinesSync()) {
          final line = rawLine.trim();
          if (line.isEmpty || line.startsWith('#')) continue;
          final eq = line.indexOf('=');
          if (eq <= 0) continue;
          final k = line.substring(0, eq).trim();
          var v = line.substring(eq + 1).trim();
          if (v.length >= 2 &&
              ((v.startsWith('"') && v.endsWith('"')) ||
                  (v.startsWith("'") && v.endsWith("'")))) {
            v = v.substring(1, v.length - 1);
          }
          if (k.isNotEmpty) out[k] = v;
        }
      } catch (_) {}
    }
    return out;
  }

  void _cleanupTempMcpConfig() {
    final tmp = _tempMcpConfigFile;
    _tempMcpConfigFile = null;
    if (tmp != null) {
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
    }
  }

  String? _writeSharedMcpConfigIfEnabled() {
    _cleanupTempMcpConfig();
    if (!_config.shareTealKitMcp || _lastMcpServers.isEmpty) return null;
    try {
      final payload = buildClaudeMcpConfigObject(
        _lastMcpServers,
        envLookup: _loadDotEnvMap(),
      );
      final map = payload['mcpServers'] as Map;
      if (map.isEmpty) return null;
      final tmp = File(
        p.join(
          Directory.systemTemp.path,
          'tealkit-claude-mcp-$pid-${DateTime.now().millisecondsSinceEpoch}.json',
        ),
      );
      tmp.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(payload));
      _tempMcpConfigFile = tmp;
      _log('[ClaudeCode] Forwarding ${map.length} local MCP server(s) via --mcp-config');
      return tmp.path;
    } catch (e) {
      _log('[ClaudeCode] Failed to build --mcp-config: $e');
      return null;
    }
  }

  /// Updates the active configuration, restarting the CLI process if running and changed.
  void updateConfig(ClaudeCodeConfig next, {bool restartIfRunning = true}) {
    final changed = next.cliPath != _config.cliPath ||
        next.permissionMode != _config.permissionMode ||
        next.effort != _config.effort ||
        next.model != _config.model ||
        next.shareTealKitMcp != _config.shareTealKitMcp ||
        jsonEncode(next.additionalDirs) != jsonEncode(_config.additionalDirs);

    _config = next;
    _detectedPath = null;
    if (changed && restartIfRunning && _isRunning) {
      unawaited(
        start(
          workspaceDir: _workspaceDir,
          mode: _mode,
          mcpServers: _lastMcpServers,
        ),
      );
    }
  }

  /// Launches the `claude` CLI subprocess and initiates the `initialize` handshake.
  Future<void> start({
    required String workspaceDir,
    String mode = 'code',
    List<McpServerConfig> mcpServers = const [],
  }) async {
    await _stopProcessOnly();
    _workspaceDir =
        workspaceDir.trim().isNotEmpty ? workspaceDir.trim() : Directory.current.path;
    _mode = mode;
    _lastMcpServers = mcpServers;

    final cliPath = findClaudeCliPath();
    if (cliPath == null) {
      const msg =
          'Claude Code CLI (`claude`) was not found on PATH. Install it with '
          '`npm install -g @anthropic-ai/claude-code`, run `claude auth login`, '
          'or set the executable path in Settings.';
      _log('[ClaudeCode ERROR] $msg');
      _emit(const ClaudeErrorEvent(msg, code: 'CLAUDE_NOT_FOUND'));
      _emit(ClaudeModelsEvent(state.models));
      return;
    }

    final args = <String>[
      '-p',
      '--input-format',
      'stream-json',
      '--output-format',
      'stream-json',
      '--include-partial-messages',
      '--verbose',
      '--permission-prompt-tool',
      'stdio',
      '--permission-mode',
      _effectivePermissionMode(),
    ];

    if (_config.model.isNotEmpty && _config.model != 'default') {
      args.addAll(['--model', _config.model]);
    }
    if (_config.effort.isNotEmpty) {
      args.addAll(['--effort', _config.effort]);
    }
    final mcpPath = _writeSharedMcpConfigIfEnabled();
    if (mcpPath != null) {
      args.addAll(['--mcp-config', mcpPath]);
    }

    final seenDirs = <String>{p.normalize(p.absolute(_workspaceDir)).toLowerCase()};
    for (final rawDir in _config.additionalDirs) {
      final trimmed = rawDir.trim();
      if (trimmed.isEmpty) continue;
      final abs = p.isAbsolute(trimmed)
          ? p.normalize(trimmed)
          : p.normalize(p.join(_workspaceDir, trimmed));
      if (seenDirs.add(abs.toLowerCase()) && Directory(abs).existsSync()) {
        args.addAll(['--add-dir', abs]);
      }
    }

    if (state.sessionId != null && state.sessionId!.isNotEmpty) {
      args.addAll(['--resume', state.sessionId!]);
    }

    final env = Map<String, String>.from(Platform.environment);
    if (_config.effort.isNotEmpty) {
      env['CLAUDE_CODE_EFFORT_LEVEL'] = _config.effort;
    }
    if (Platform.isWindows &&
        (env['CLAUDE_CODE_GIT_BASH_PATH'] ?? '').trim().isEmpty) {
      final bash = _detectGitBashPathOnWindows();
      if (bash != null) env['CLAUDE_CODE_GIT_BASH_PATH'] = bash;
    }

    final cwd = Directory(_workspaceDir).existsSync()
        ? _workspaceDir
        : Directory.current.path;
    final cmd = resolveSpawnCommand(cliPath, args);
    _log('[ClaudeCode] Launching: ${cmd.executable} ${cmd.arguments.join(' ')}');

    try {
      final proc = await Process.start(
        cmd.executable,
        cmd.arguments,
        workingDirectory: cwd,
        environment: env,
        runInShell: false,
      );
      _process = proc;
      _isRunning = true;

      _stdoutSub = proc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
        if (_process != proc) return;
        final trimmed = line.trim();
        if (trimmed.isEmpty) return;
        if (!trimmed.startsWith('{')) {
          _log('[ClaudeCode RAW] $trimmed');
          return;
        }
        try {
          final parsed = jsonDecode(trimmed);
          if (parsed is Map<String, dynamic>) {
            for (final ev in translateClaudeStreamObject(parsed, state)) {
              _emit(ev);
            }
          }
        } catch (_) {
          _log('[ClaudeCode MALFORMED] ${trimmed.length > 200 ? trimmed.substring(0, 200) : trimmed}');
        }
      });

      _stderrSub = proc.stderr.transform(utf8.decoder).listen((text) {
        if (_process != proc) return;
        _log('[ClaudeCode STDERR] $text');
        if (RegExp(
          r'not logged in|authentication|unauthorized|please run.*login',
          caseSensitive: false,
        ).hasMatch(text)) {
          _emit(
            ClaudeErrorEvent(
              'Claude Code authentication error: ${text.trim()} (run `claude auth login` in a terminal)',
              code: 'CLAUDE_AUTH',
            ),
          );
        }
      });

      unawaited(
        proc.exitCode.then((code) {
          if (_process != proc) return;
          _cancelAutoContinueTimer();
          _pendingCompletedTasks.clear();
          state.activeBackgroundTasks.clear();
          _isRunning = false;
          _process = null;
          state.isTurnActive = false;
          _log('[ClaudeCode] Process exited with code $code');
          _emit(ClaudeProcessClosedEvent(code));
        }),
      );

      _emit(
        ClaudeReadyEvent(
          model: _config.model.isNotEmpty ? _config.model : state.activeModel,
          toolsCount: state.toolsCount,
          sessionId: state.sessionId,
        ),
      );
      _emit(ClaudeModelsEvent(state.models));

      _writeStdin({
        'type': 'control_request',
        'request_id': 'init_${DateTime.now().millisecondsSinceEpoch}',
        'request': {'subtype': 'initialize'},
      });

      unawaited(probeVersion(customPath: cliPath));
    } catch (e) {
      _isRunning = false;
      _emit(
        ClaudeErrorEvent(
          'Failed to start Claude Code CLI: $e',
          code: 'SPAWN_ERROR',
        ),
      );
    }
  }

  /// Sends a user prompt (text + optional base64 images & `@file` context refs).
  void sendPrompt(
    String text, {
    List<({String mimeType, String base64Data})> images = const [],
    List<String> contextFiles = const [],
  }) {
    if (_process == null || !_isRunning) return;

    final contentBlocks = <Map<String, dynamic>>[];
    var fullText = text;
    if (contextFiles.isNotEmpty) {
      final refs = contextFiles.map((f) => '@$f').join(' ');
      fullText = '$refs\n\n$fullText';
    }
    if (fullText.trim().isNotEmpty) {
      contentBlocks.add({'type': 'text', 'text': fullText});
    }
    for (final img in images) {
      final cleaned =
          img.base64Data.replaceFirst(RegExp(r'^data:[^;]+;base64,'), '');
      if (cleaned.isEmpty) continue;
      contentBlocks.add({
        'type': 'image',
        'source': {
          'type': 'base64',
          'media_type': img.mimeType,
          'data': cleaned,
        },
      });
    }
    if (contentBlocks.isEmpty) return;

    _cancelAutoContinueTimer();
    _pendingCompletedTasks.clear();
    state.isTurnActive = true;
    state.streamedTextInTurn = false;
    _emit(const ClaudeStartEvent());

    _writeStdin({
      'type': 'user',
      'message': {
        'role': 'user',
        'content': contentBlocks,
      },
    });
  }

  /// Injects a mid-turn user steering frame directly into the active Claude
  /// Code CLI `stream-json` stdin without resetting [ClaudeParserState.isTurnActive]
  /// or emitting a duplicate [ClaudeStartEvent].
  ///
  /// Returns `true` if the steering frame was sent; `false` if no turn is active.
  bool steerPrompt(
    String text, {
    List<({String mimeType, String base64Data})> images = const [],
    List<String> contextFiles = const [],
  }) {
    if (_process == null || !_isRunning || !state.isTurnActive) return false;

    final contentBlocks = <Map<String, dynamic>>[];
    var fullText = text;
    if (contextFiles.isNotEmpty) {
      final refs = contextFiles.map((f) => '@$f').join(' ');
      fullText = '$refs\n\n$fullText';
    }
    if (fullText.trim().isNotEmpty) {
      contentBlocks.add({'type': 'text', 'text': fullText});
    }
    for (final img in images) {
      final cleaned =
          img.base64Data.replaceFirst(RegExp(r'^data:[^;]+;base64,'), '');
      if (cleaned.isEmpty) continue;
      contentBlocks.add({
        'type': 'image',
        'source': {
          'type': 'base64',
          'media_type': img.mimeType,
          'data': cleaned,
        },
      });
    }
    if (contentBlocks.isEmpty) return false;

    _cancelAutoContinueTimer();
    _writeStdin({
      'type': 'user',
      'message': {
        'role': 'user',
        'content': contentBlocks,
      },
    });
    return true;
  }

  /// Sends a `control_response` replying to a pending `can_use_tool` request.
  void respondPermission(
    String requestId, {
    required bool approved,
    bool always = false,
    Map<String, dynamic>? updatedInput,
  }) {
    final pending = state.pendingControlRequests.remove(requestId);
    final allowAlways =
        always && pending != null && pending.toolName != 'AskUserQuestion';
    final updatedPerms = allowAlways
        ? ((pending.permissionSuggestions != null &&
                pending.permissionSuggestions!.isNotEmpty)
            ? pending.permissionSuggestions
            : [
                {
                  'type': 'addRules',
                  'rules': [
                    {'toolName': pending.toolName},
                  ],
                  'behavior': 'allow',
                  'destination': 'session',
                },
              ])
        : null;

    final responseBody = approved
        ? <String, dynamic>{
            'behavior': 'allow',
            'updatedInput': updatedInput ?? pending?.input ?? <String, dynamic>{},
            'updatedPermissions': ?updatedPerms,
          }
        : <String, dynamic>{
            'behavior': 'deny',
            'message': 'Denied by user.',
          };

    _writeStdin({
      'type': 'control_response',
      'response': {
        'subtype': 'success',
        'request_id': requestId,
        'response': responseBody,
      },
    });
  }

  /// Sends `/compact` to compact the active Claude Code conversation context.
  void compactContext() => sendPrompt('/compact');

  /// Interrupts the active turn and restarts with `--resume` so context survives.
  void cancel() {
    if (_process == null || !_isRunning) return;
    state.isTurnActive = false;
    state.streamedTextInTurn = false;
    unawaited(() async {
      await _stopProcessOnly();
      await start(
        workspaceDir: _workspaceDir,
        mode: _mode,
        mcpServers: _lastMcpServers,
      );
    }());
  }

  /// Resets the Claude session ID and restarts fresh if running.
  void clearSession() {
    _cancelAutoContinueTimer();
    _pendingCompletedTasks.clear();
    state.reset();
    if (_isRunning) {
      unawaited(
        start(
          workspaceDir: _workspaceDir,
          mode: _mode,
          mcpServers: _lastMcpServers,
        ),
      );
    }
  }

  void _writeStdin(Map<String, dynamic> payload) {
    final proc = _process;
    if (proc == null || !_isRunning) return;
    try {
      proc.stdin.writeln(jsonEncode(payload));
    } catch (e) {
      _log('[ClaudeCode STDIN ERROR] $e');
    }
  }

  Future<void> _stopProcessOnly() async {
    _cancelAutoContinueTimer();
    _pendingCompletedTasks.clear();
    state.activeBackgroundTasks.clear();
    final oldStdout = _stdoutSub;
    final oldStderr = _stderrSub;
    _stdoutSub = null;
    _stderrSub = null;
    await oldStdout?.cancel();
    await oldStderr?.cancel();

    final old = _process;
    _process = null;
    _isRunning = false;
    if (old != null) {
      try {
        await old.stdin.close();
      } catch (_) {}
      try {
        old.kill();
      } catch (_) {}
    }
  }

  /// Runs a single-turn, stateless completion against the local `claude` CLI
  /// with built-in CLI tools disabled (`--tools ""`). Suitable for host-managed
  /// tool loops such as `LLMService.generateStream`, `McpAgentEngine`,
  /// `EvalRunner`, and `flutter_a2ui_mcp`.
  static Stream<ClaudeCodeEvent> runCompletionStream({
    required LlmConfig config,
    required String prompt,
    String? systemPrompt,
    List<({String mimeType, String base64Data})> images = const [],
    void Function(String line)? onLog,
  }) {
    final controller = StreamController<ClaudeCodeEvent>();
    final parserState = ClaudeParserState();
    Process? proc;
    StreamSubscription<String>? stdoutSub;
    StreamSubscription<String>? stderrSub;
    bool cancelled = false;
    bool sawDone = false;
    bool sawError = false;

    void emit(ClaudeCodeEvent event) {
      if (!controller.isClosed) {
        controller.add(event);
      }
    }

    Future<void> closeController() async {
      if (!controller.isClosed) {
        await controller.close();
      }
    }

    Future<void> cleanupProcess() async {
      final sOut = stdoutSub;
      final sErr = stderrSub;
      stdoutSub = null;
      stderrSub = null;
      await sOut?.cancel();
      await sErr?.cancel();
      final pRef = proc;
      proc = null;
      if (pRef != null) {
        try {
          pRef.kill();
        } catch (_) {}
      }
    }

    controller.onCancel = () async {
      cancelled = true;
      await cleanupProcess();
    };

    unawaited(() async {
      final cliPath = ClaudeCodeService(
        initialConfig: ClaudeCodeConfig.fromLlmConfig(config),
        onLog: onLog,
      ).findClaudeCliPath();

      if (cliPath == null) {
        emit(
          const ClaudeErrorEvent(
            'Claude Code CLI (`claude`) was not found on PATH. Install it with '
            '`npm install -g @anthropic-ai/claude-code`, run `claude auth login`, '
            'or set the executable path in Settings.',
            code: 'CLAUDE_NOT_FOUND',
          ),
        );
        await closeController();
        return;
      }

      final args = <String>[
        '-p',
        '--input-format',
        'stream-json',
        '--output-format',
        'stream-json',
        '--include-partial-messages',
        '--verbose',
        '--safe-mode',
        '--tools',
        '',
        '--strict-mcp-config',
        '--no-session-persistence',
        '--permission-prompts',
        'none',
        '--disable-slash-commands',
      ];
      final model = config.model.trim();
      if (model.isNotEmpty && model != 'default') {
        args.addAll(['--model', model]);
      }
      final effort = (config.reasoningEffort ?? '').trim();
      if (effort.isNotEmpty) {
        args.addAll(['--effort', effort]);
      }

      File? tempSysPromptFile;
      final effectivePrompt = prompt;
      final trimmedSys = systemPrompt?.trim() ?? '';
      if (trimmedSys.isNotEmpty) {
        tempSysPromptFile = File(
          p.join(
            Directory.systemTemp.path,
            'tealkit-claude-sys-$pid-${DateTime.now().microsecondsSinceEpoch}.txt',
          ),
        );
        tempSysPromptFile.writeAsStringSync(trimmedSys);
        args.addAll(['--system-prompt-file', tempSysPromptFile.path]);
      }

      final env = Map<String, String>.from(Platform.environment);
      if (effort.isNotEmpty) {
        env['CLAUDE_CODE_EFFORT_LEVEL'] = effort;
      }
      if (Platform.isWindows &&
          (env['CLAUDE_CODE_GIT_BASH_PATH'] ?? '').trim().isEmpty) {
        final bash = _detectGitBashPathOnWindows();
        if (bash != null) env['CLAUDE_CODE_GIT_BASH_PATH'] = bash;
      }

      final contentBlocks = <Map<String, dynamic>>[];
      if (effectivePrompt.trim().isNotEmpty) {
        contentBlocks.add({'type': 'text', 'text': effectivePrompt});
      }
      for (final img in images) {
        final cleaned =
            img.base64Data.replaceFirst(RegExp(r'^data:[^;]+;base64,'), '');
        if (cleaned.isEmpty) continue;
        contentBlocks.add({
          'type': 'image',
          'source': {
            'type': 'base64',
            'media_type': img.mimeType,
            'data': cleaned,
          },
        });
      }
      if (contentBlocks.isEmpty) {
        contentBlocks.add({'type': 'text', 'text': ''});
      }

      final stderrBuffer = StringBuffer();
      try {
        final cmd = resolveSpawnCommand(cliPath, args);
        onLog?.call(
          '[ClaudeCode completion] Launching: ${cmd.executable} ${cmd.arguments.join(' ')}',
        );
        final started = await Process.start(
          cmd.executable,
          cmd.arguments,
          workingDirectory: Directory.systemTemp.path,
          environment: env,
          runInShell: false,
        );
        if (cancelled) {
          try {
            started.kill();
          } catch (_) {}
          return;
        }
        proc = started;

        stdoutSub = started.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen((line) {
          if (cancelled) return;
          final trimmed = line.trim();
          if (trimmed.isEmpty) return;
          if (!trimmed.startsWith('{')) {
            onLog?.call('[ClaudeCode RAW] $trimmed');
            return;
          }
          try {
            final parsed = jsonDecode(trimmed);
            if (parsed is Map<String, dynamic>) {
              for (final ev in translateClaudeStreamObject(parsed, parserState)) {
                if (ev is ClaudeErrorEvent) {
                  sawError = true;
                }
                emit(ev);
                if (ev is ClaudeDoneEvent) {
                  sawDone = true;
                  unawaited(() async {
                    await closeController();
                    await cleanupProcess();
                  }());
                  return;
                }
              }
            }
          } catch (_) {
            onLog?.call(
              '[ClaudeCode MALFORMED] ${trimmed.length > 200 ? trimmed.substring(0, 200) : trimmed}',
            );
          }
        });

        stderrSub = started.stderr.transform(utf8.decoder).listen((text) {
          if (cancelled) return;
          stderrBuffer.write(text);
          onLog?.call('[ClaudeCode STDERR] $text');
          if (!sawError &&
              RegExp(
                r'not logged in|authentication|unauthorized|please run.*login',
                caseSensitive: false,
              ).hasMatch(text)) {
            sawError = true;
            emit(
              ClaudeErrorEvent(
                'Claude Code authentication error: ${text.trim()} (run `claude auth login` in a terminal)',
                code: 'CLAUDE_AUTH',
              ),
            );
          }
        });

        parserState.isTurnActive = true;
        parserState.streamedTextInTurn = false;
        emit(const ClaudeStartEvent());

        try {
          started.stdin.writeln(
            jsonEncode({
              'type': 'user',
              'message': {
                'role': 'user',
                'content': contentBlocks,
              },
            }),
          );
          await started.stdin.flush();
          await started.stdin.close();
        } catch (e) {
          onLog?.call('[ClaudeCode STDIN ERROR] $e');
        }

        final exitCode = await started.exitCode;
        if (!cancelled && !sawDone && !sawError) {
          if (exitCode != 0) {
            final stderrText = stderrBuffer.toString().trim();
            final summary = stderrText.length > 500
                ? stderrText.substring(0, 500)
                : stderrText;
            emit(
              ClaudeErrorEvent(
                summary.isNotEmpty
                    ? 'Claude Code CLI exited with code $exitCode: $summary'
                    : 'Claude Code CLI exited with code $exitCode.',
                code: 'CLAUDE_EXIT_$exitCode',
              ),
            );
          }
        }
      } catch (e) {
        if (!cancelled && !sawDone && !sawError) {
          sawError = true;
          emit(
            ClaudeErrorEvent(
              'Failed to start Claude Code CLI: $e',
              code: 'SPAWN_ERROR',
            ),
          );
        }
      } finally {
        await cleanupProcess();
        if (tempSysPromptFile != null) {
          try {
            if (tempSysPromptFile.existsSync()) {
              tempSysPromptFile.deleteSync();
            }
          } catch (_) {}
        }
        await closeController();
      }
    }());

    return controller.stream;
  }

  Future<void> dispose() async {
    _cancelAutoContinueTimer();
    _pendingCompletedTasks.clear();
    await _stopProcessOnly();
    _cleanupTempMcpConfig();
    await _eventsController.close();
  }
}
