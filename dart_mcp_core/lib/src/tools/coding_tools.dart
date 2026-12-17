import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../mcp/local_tools.dart';
import '../models/models.dart';

/// Default lowercase directory basenames pruned before descending during
/// workspace searches (`fs_find` and `fs_grep`).
const Set<String> kDefaultCodingIgnoreDirs = {
  // VCS
  '.git',
  '.svn',
  '.hg',
  // AI agents / tools
  '.thiescoder',
  '.tealkit',
  '.tealkitcoder',
  // IDEs / editors
  '.idea',
  '.vscode',
  '.vs',
  '.settings',
  '.eclipse',
  '.fleet',
  '.zed',
  // Temp / cache / trash
  '.trash',
  '.cache',
  '.tmp',
  '.temp',
  '.parcel-cache',
  '.turbo',
  '.pdm',
  // Dart / Flutter
  '.dart_tool',
  '.pub-cache',
  '.fvm',
  '.symlinks',
  'ephemeral',
  // JS / TS / Web frameworks
  'node_modules',
  '.angular',
  '.next',
  '.nuxt',
  '.svelte-kit',
  '.vite',
  '.output',
  '.vercel',
  '.netlify',
  'bower_components',
  'jspm_packages',
  'dist',
  'out',
  'coverage',
  '.nyc_output',
  // Python
  '__pycache__',
  '.venv',
  'venv',
  '.pytest_cache',
  '.mypy_cache',
  '.ruff_cache',
  '.tox',
  '.eggs',
  // .NET / Java / Rust / C++ / mobile / deps
  'bin',
  'obj',
  'build',
  'packages',
  '.gradle',
  'target',
  'pods',
  'deriveddata',
  '.cxx',
  'cmake-build-debug',
  'cmake-build-release',
  'vendor',
};

Set<String> _resolveIgnoreDirs(
  Set<String>? ignoreDirs,
  Set<String>? extraIgnoreDirs,
) {
  final base = ignoreDirs ?? kDefaultCodingIgnoreDirs;
  final resolved = <String>{
    for (final entry in base)
      if (entry.trim().isNotEmpty) entry.trim().toLowerCase(),
  };
  if (extraIgnoreDirs != null) {
    for (final entry in extraIgnoreDirs) {
      final clean = entry.trim().toLowerCase();
      if (clean.isNotEmpty) resolved.add(clean);
    }
  }
  return Set<String>.unmodifiable(resolved);
}

RegExp _globToRegex(String pattern) {
  if (pattern.isEmpty) return RegExp('.*');
  final normalized = pattern.replaceAll(r'\', '/');
  final escaped = RegExp.escape(normalized)
      .replaceAll(r'\*', '.*')
      .replaceAll(r'\?', '.');
  return RegExp('^$escaped\$', caseSensitive: false);
}

String _decodeTextBytes(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    try {
      return latin1.decode(bytes);
    } catch (_) {
      return utf8.decode(bytes, allowMalformed: true);
    }
  }
}

List<FileSystemEntity> _listChildrenSorted(Directory dir) {
  try {
    final entries = dir.listSync(recursive: false, followLinks: false);
    entries.sort((a, b) => a.path.compareTo(b.path));
    return entries;
  } on FileSystemException {
    return const [];
  }
}

class _FsFindParams {
  final String workingDirectory;
  final String targetDir;
  final String pattern;
  final int maxResults;
  final int maxOutputChars;
  final int timeoutMs;
  final Set<String> ignoreDirs;

  const _FsFindParams({
    required this.workingDirectory,
    required this.targetDir,
    required this.pattern,
    required this.maxResults,
    required this.maxOutputChars,
    required this.timeoutMs,
    required this.ignoreDirs,
  });
}

class _FsFindResult {
  final List<String> matches;
  final bool hitMaxResults;
  final bool hitOutputCap;
  final bool timedOut;

  const _FsFindResult({
    required this.matches,
    this.hitMaxResults = false,
    this.hitOutputCap = false,
    this.timedOut = false,
  });
}

_FsFindResult _runFsFindInIsolate(_FsFindParams params) {
  final reg = _globToRegex(params.pattern);
  final matches = <String>[];
  var usedChars = 0;
  var hitMaxResults = false;
  var hitOutputCap = false;
  var timedOut = false;

  final stopwatch = Stopwatch()..start();
  final stack = <Directory>[Directory(params.targetDir)];

  while (stack.isNotEmpty) {
    if (stopwatch.elapsedMilliseconds >= params.timeoutMs) {
      timedOut = true;
      break;
    }

    final current = stack.removeLast();
    final children = _listChildrenSorted(current);
    final subDirsToVisit = <Directory>[];

    for (final entity in children) {
      if (stopwatch.elapsedMilliseconds >= params.timeoutMs) {
        timedOut = true;
        break;
      }

      final basename = p.basename(entity.path);
      final isDir = entity is Directory;
      if (isDir && params.ignoreDirs.contains(basename.toLowerCase())) {
        continue;
      }

      final relative = p
          .relative(entity.path, from: params.workingDirectory)
          .replaceAll(r'\', '/');

      if (reg.hasMatch(basename) || reg.hasMatch(relative)) {
        final formatted = isDir ? '$relative/' : relative;
        final lineLen = formatted.length + 3; // "  " + "\n"
        if (matches.isNotEmpty && usedChars + lineLen > params.maxOutputChars) {
          hitOutputCap = true;
          break;
        }
        matches.add(formatted);
        usedChars += lineLen;

        if (matches.length >= params.maxResults) {
          hitMaxResults = true;
          break;
        }
      }

      if (isDir) {
        subDirsToVisit.add(entity);
      }
    }

    if (hitMaxResults || hitOutputCap || timedOut) {
      break;
    }

    for (var i = subDirsToVisit.length - 1; i >= 0; i--) {
      stack.add(subDirsToVisit[i]);
    }
  }

  return _FsFindResult(
    matches: matches,
    hitMaxResults: hitMaxResults,
    hitOutputCap: hitOutputCap,
    timedOut: timedOut,
  );
}

class _FsGrepParams {
  final String workingDirectory;
  final String targetDir;
  final String pattern;
  final String? filePattern;
  final bool isRegex;
  final bool caseSensitive;
  final int contextLines;
  final int maxResults;
  final int maxFileSizeBytes;
  final int maxLineLength;
  final int maxOutputChars;
  final int timeoutMs;
  final Set<String> ignoreDirs;
  final Set<String> binaryExtensions;

  const _FsGrepParams({
    required this.workingDirectory,
    required this.targetDir,
    required this.pattern,
    this.filePattern,
    required this.isRegex,
    required this.caseSensitive,
    required this.contextLines,
    required this.maxResults,
    required this.maxFileSizeBytes,
    required this.maxLineLength,
    required this.maxOutputChars,
    required this.timeoutMs,
    required this.ignoreDirs,
    required this.binaryExtensions,
  });
}

class _FsGrepResult {
  final List<String> outputLines;
  final int matchCount;
  final bool hitMaxResults;
  final bool hitOutputCap;
  final bool timedOut;

  const _FsGrepResult({
    required this.outputLines,
    required this.matchCount,
    this.hitMaxResults = false,
    this.hitOutputCap = false,
    this.timedOut = false,
  });
}

String _truncateGrepLine(String line, int maxLineLength) {
  if (maxLineLength <= 0 || line.length <= maxLineLength) {
    return line;
  }
  return '${line.substring(0, maxLineLength)}… [truncated, ${line.length} chars]';
}

_FsGrepResult _runFsGrepInIsolate(_FsGrepParams params) {
  final searchReg = RegExp(
    params.isRegex ? params.pattern : RegExp.escape(params.pattern),
    caseSensitive: params.caseSensitive,
  );
  final RegExp? fileGlobReg =
      (params.filePattern != null && params.filePattern!.isNotEmpty)
      ? _globToRegex(params.filePattern!)
      : null;

  final outputLines = <String>[];
  var matchCount = 0;
  var usedChars = 0;
  var hitMaxResults = false;
  var hitOutputCap = false;
  var timedOut = false;

  bool appendLine(String line) {
    final addedLen = (outputLines.isEmpty ? 0 : 1) + line.length;
    if (outputLines.isNotEmpty && usedChars + addedLen > params.maxOutputChars) {
      hitOutputCap = true;
      return false;
    }
    if (outputLines.isEmpty && line.length > params.maxOutputChars) {
      final keep = params.maxOutputChars > 32 ? params.maxOutputChars - 32 : params.maxOutputChars;
      final clipped = '${line.substring(0, keep)}… [output truncated]';
      outputLines.add(clipped);
      usedChars = clipped.length;
      hitOutputCap = true;
      return false;
    }
    outputLines.add(line);
    usedChars += addedLen;
    return true;
  }

  final stopwatch = Stopwatch()..start();
  final stack = <Directory>[Directory(params.targetDir)];

  while (stack.isNotEmpty) {
    if (stopwatch.elapsedMilliseconds >= params.timeoutMs) {
      timedOut = true;
      break;
    }

    final current = stack.removeLast();
    final children = _listChildrenSorted(current);
    final subDirsToVisit = <Directory>[];

    for (final entity in children) {
      if (stopwatch.elapsedMilliseconds >= params.timeoutMs) {
        timedOut = true;
        break;
      }

      final basename = p.basename(entity.path);
      if (entity is Directory) {
        if (!params.ignoreDirs.contains(basename.toLowerCase())) {
          subDirsToVisit.add(entity);
        }
        continue;
      }
      if (entity is! File) continue;

      final ext = p.extension(basename).toLowerCase();
      if (params.binaryExtensions.contains(ext)) continue;

      final relative = p
          .relative(entity.path, from: params.workingDirectory)
          .replaceAll(r'\', '/');

      if (fileGlobReg != null &&
          !fileGlobReg.hasMatch(basename) &&
          !fileGlobReg.hasMatch(relative)) {
        continue;
      }

      List<int> bytes;
      try {
        final size = entity.lengthSync();
        if (size <= 0 || size > params.maxFileSizeBytes) continue;
        bytes = entity.readAsBytesSync();
      } on FileSystemException {
        continue;
      } catch (_) {
        continue;
      }

      if (bytes.isEmpty) continue;
      final probeLen = bytes.length < 1024 ? bytes.length : 1024;
      var isBinary = false;
      for (var k = 0; k < probeLen; k++) {
        if (bytes[k] == 0) {
          isBinary = true;
          break;
        }
      }
      if (isBinary) continue;

      final textContent = _decodeTextBytes(bytes);
      final lines = const LineSplitter().convert(textContent);
      final emittedLines = <int>{};

      for (var lineIdx = 0; lineIdx < lines.length; lineIdx++) {
        if (!searchReg.hasMatch(lines[lineIdx])) continue;

        matchCount++;
        if (params.contextLines == 0) {
          final formatted =
              '$relative:${lineIdx + 1}: ${_truncateGrepLine(lines[lineIdx], params.maxLineLength)}';
          if (!appendLine(formatted)) break;
        } else {
          final start = (lineIdx - params.contextLines).clamp(
            0,
            lines.length - 1,
          );
          final end = (lineIdx + params.contextLines).clamp(
            0,
            lines.length - 1,
          );
          for (var c = start; c <= end; c++) {
            if (!emittedLines.add(c)) continue;
            final sep = c == lineIdx ? ':' : '-';
            final formatted =
                '$relative$sep${c + 1}$sep ${_truncateGrepLine(lines[c], params.maxLineLength)}';
            if (!appendLine(formatted)) break;
          }
          if (hitOutputCap) break;
        }

        if (matchCount >= params.maxResults) {
          hitMaxResults = true;
          break;
        }
      }

      if (hitMaxResults || hitOutputCap || timedOut) {
        break;
      }
    }

    if (hitMaxResults || hitOutputCap || timedOut) {
      break;
    }

    for (var i = subDirsToVisit.length - 1; i >= 0; i--) {
      stack.add(subDirsToVisit[i]);
    }
  }

  return _FsGrepResult(
    outputLines: outputLines,
    matchCount: matchCount,
    hitMaxResults: hitMaxResults,
    hitOutputCap: hitOutputCap,
    timedOut: timedOut,
  );
}

/// Base tool helper providing working directory resolution and normalization.
abstract class BaseCodingTool extends McpLocalTool {
  String workingDirectory;

  BaseCodingTool({String? workingDirectory})
      : workingDirectory = workingDirectory ?? Directory.current.path;

  /// Resolves relative path against [workingDirectory].
  String resolvePath(String relativeOrAbsolutePath) {
    if (p.isAbsolute(relativeOrAbsolutePath)) {
      return p.normalize(relativeOrAbsolutePath);
    }
    return p.normalize(p.join(workingDirectory, relativeOrAbsolutePath));
  }

  /// Verifies file or directory is inside workspace (or returns canonical path).
  String getCanonicalPath(String filePath) {
    return resolvePath(filePath);
  }

  /// Safely reads file text content supporting UTF-8, Latin-1 / ISO-8859-1 / Windows-1252,
  /// and malformed byte sequences without throwing FormatException.
  String readFileWithFallback(File file) {
    final bytes = file.readAsBytesSync();
    return _decodeTextBytes(bytes);
  }

  /// Safely reads file lines handling multi-encoding fallbacks.
  List<String> readFileLinesWithFallback(File file) {
    final content = readFileWithFallback(file);
    return const LineSplitter().convert(content);
  }
}

/// Tool: `fs_find` - Find files and directories using glob-like patterns.
class FsFindTool extends BaseCodingTool {
  /// Default ignored directories for `fs_find`.
  static const Set<String> defaultIgnoreDirs = kDefaultCodingIgnoreDirs;

  /// Default character cap on formatted `fs_find` output (48 KB).
  static const int defaultMaxOutputChars = 48 * 1024;

  /// Default traversal time budget for `fs_find`.
  static const Duration defaultTimeout = Duration(seconds: 10);

  /// Directory basenames pruned before descending (lowercased).
  final Set<String> ignoreDirs;

  /// Maximum output character count before truncating.
  final int maxOutputChars;

  /// Time budget before returning partial results.
  final Duration timeout;

  FsFindTool({
    super.workingDirectory,
    Set<String>? ignoreDirs,
    Set<String>? extraIgnoreDirs,
    this.maxOutputChars = defaultMaxOutputChars,
    this.timeout = defaultTimeout,
  }) : ignoreDirs = _resolveIgnoreDirs(ignoreDirs, extraIgnoreDirs);

  @override
  String get name => 'fs_find';

  @override
  String get description =>
      'Find files and directories in the workspace matching a pattern (e.g., "*.csproj", "*.dart", "global.json"). '
      'Prunes build/VCS/agent/cache directories (.git, .thiescoder, .tealkit, node_modules, build, dist, .dart_tool, etc.) by default.';

  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'pattern': {
            'type': 'string',
            'description':
                'Filename or wildcard pattern to search for (e.g., "*.csproj", "tasks.md", "README*").',
          },
          'directory': {
            'type': 'string',
            'description':
                'Relative subdirectory to search in. Defaults to root workspace.',
          },
          'maxResults': {
            'type': 'integer',
            'description': 'Maximum number of results to return. Default is 50.',
          },
        },
        'required': ['pattern'],
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    final pattern = (arguments['pattern'] as String? ?? '').trim();
    final subDir = arguments['directory'] as String?;
    final rawMax = (arguments['maxResults'] as int?) ?? 50;
    final maxResults = rawMax <= 0 ? 50 : rawMax;

    final targetDir = subDir != null && subDir.trim().isNotEmpty
        ? resolvePath(subDir)
        : workingDirectory;
    final dir = Directory(targetDir);

    if (!dir.existsSync()) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(
            type: 'text',
            text: 'Directory does not exist: $targetDir',
          ),
        ],
      );
    }

    try {
      final params = _FsFindParams(
        workingDirectory: workingDirectory,
        targetDir: targetDir,
        pattern: pattern.replaceAll(r'\', '/'),
        maxResults: maxResults,
        maxOutputChars: maxOutputChars > 0 ? maxOutputChars : defaultMaxOutputChars,
        timeoutMs: timeout.inMilliseconds > 0
            ? timeout.inMilliseconds
            : defaultTimeout.inMilliseconds,
        ignoreDirs: Set<String>.from(ignoreDirs),
      );
      final result = await Isolate.run(() => _runFsFindInIsolate(params));

      if (result.matches.isEmpty) {
        final suffix = result.timedOut
            ? ' Search timed out after ${timeout.inSeconds}s.'
            : '';
        return MCPToolResult(
          content: [
            MCPContent(
              type: 'text',
              text: 'No files or directories matching "$pattern" found.$suffix',
            ),
          ],
        );
      }

      final buf = StringBuffer(
        'Found ${result.matches.length} matches:\n${result.matches.map((m) => '  $m').join('\n')}',
      );
      if (result.timedOut) {
        buf.write(
          '\n\n[Search stopped after ${timeout.inSeconds}s time budget; partial results shown.]',
        );
      } else if (result.hitOutputCap) {
        buf.write(
          '\n\n[Truncated at ${params.maxOutputChars} chars output cap. Narrow directory or pattern to see more.]',
        );
      } else if (result.hitMaxResults) {
        buf.write(
          '\n\n[Truncated after $maxResults matches. Refine pattern or directory to see more.]',
        );
      }

      return MCPToolResult(
        content: [
          MCPContent(type: 'text', text: buf.toString()),
        ],
      );
    } catch (e) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Error searching directory: $e'),
        ],
      );
    }
  }
}

/// Tool: `fs_grep` - Search workspace files for text or regex patterns (pure Dart).
class FsGrepTool extends BaseCodingTool {
  /// Default ignored directories for `fs_grep`.
  static const Set<String> defaultIgnoreDirs = kDefaultCodingIgnoreDirs;

  /// Default binary file extensions skipped without reading.
  static const Set<String> defaultBinaryExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.bmp',
    '.ico',
    '.pdf',
    '.docx',
    '.xlsx',
    '.pptx',
    '.zip',
    '.tar',
    '.gz',
    '.7z',
    '.rar',
    '.xz',
    '.bz2',
    '.exe',
    '.dll',
    '.so',
    '.dylib',
    '.a',
    '.o',
    '.obj',
    '.lib',
    '.pdb',
    '.class',
    '.jar',
    '.pyc',
    '.wasm',
    '.gguf',
    '.bin',
    '.hex',
    '.elf',
    '.vsix',
    '.msix',
    '.apk',
    '.aab',
    '.ipa',
    '.dmg',
    '.msi',
    '.deb',
    '.nupkg',
    '.ttf',
    '.otf',
    '.woff',
    '.woff2',
    '.mp3',
    '.mp4',
    '.wav',
    '.mov',
    '.avi',
    '.db',
    '.sqlite',
    '.sqlite3',
    '.duckdb',
  };

  /// Default max file size read by `fs_grep` (2 MB).
  static const int defaultMaxFileSizeBytes = 2 * 1024 * 1024;

  /// Default per-line character limit before truncation.
  static const int defaultMaxLineLength = 500;

  /// Default character cap on formatted `fs_grep` output (48 KB).
  static const int defaultMaxOutputChars = 48 * 1024;

  /// Default traversal time budget for `fs_grep`.
  static const Duration defaultTimeout = Duration(seconds: 15);

  /// Directory basenames pruned before descending (lowercased).
  final Set<String> ignoreDirs;

  /// Maximum file size in bytes read during grep.
  final int maxFileSizeBytes;

  /// Maximum characters kept per matching or context line.
  final int maxLineLength;

  /// Maximum output character count before truncating.
  final int maxOutputChars;

  /// Time budget before returning partial results.
  final Duration timeout;

  FsGrepTool({
    super.workingDirectory,
    Set<String>? ignoreDirs,
    Set<String>? extraIgnoreDirs,
    this.maxFileSizeBytes = defaultMaxFileSizeBytes,
    this.maxLineLength = defaultMaxLineLength,
    this.maxOutputChars = defaultMaxOutputChars,
    this.timeout = defaultTimeout,
  }) : ignoreDirs = _resolveIgnoreDirs(ignoreDirs, extraIgnoreDirs);

  @override
  String get name => 'fs_grep';

  @override
  String get description =>
      'Pure-Dart text and regex search across workspace files (replaces grep / Select-String). '
      'Skips binary files, >2 MB files, and build/VCS/agent directories (.git, .thiescoder, .tealkit, node_modules, build, dist, .dart_tool, etc.).';

  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.read;

  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'pattern': {
            'type': 'string',
            'description': 'Substring or regular expression pattern to search for.',
          },
          'directory': {
            'type': 'string',
            'description':
                'Optional relative subdirectory to restrict search. Defaults to workspace root.',
          },
          'filePattern': {
            'type': 'string',
            'description':
                'Optional filename/path glob filter (e.g. "*.dart", "src/*.ts").',
          },
          'isRegex': {
            'type': 'boolean',
            'description':
                'Interpret pattern as a regular expression. Defaults to false (literal substring).',
          },
          'caseSensitive': {
            'type': 'boolean',
            'description': 'Case-sensitive search. Defaults to false.',
          },
          'contextLines': {
            'type': 'integer',
            'description':
                'Number of surrounding context lines before and after each match (0–5). Defaults to 0.',
          },
          'maxResults': {
            'type': 'integer',
            'description': 'Maximum number of matching lines to return. Defaults to 50.',
          },
        },
        'required': ['pattern'],
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    final pattern = (arguments['pattern'] as String? ?? '');
    if (pattern.isEmpty) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Pattern cannot be empty.'),
        ],
      );
    }

    final subDir = arguments['directory'] as String?;
    final filePattern = (arguments['filePattern'] as String?)?.trim();
    final isRegex = (arguments['isRegex'] as bool?) ?? false;
    final caseSensitive = (arguments['caseSensitive'] as bool?) ?? false;
    final contextLines = ((arguments['contextLines'] as int?) ?? 0).clamp(0, 5);
    final rawMax = (arguments['maxResults'] as int?) ?? 50;
    final maxResults = rawMax <= 0 ? 50 : rawMax;

    final targetDir = subDir != null && subDir.trim().isNotEmpty
        ? resolvePath(subDir)
        : workingDirectory;
    final dir = Directory(targetDir);

    if (!dir.existsSync()) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(
            type: 'text',
            text: 'Directory does not exist: $targetDir',
          ),
        ],
      );
    }

    try {
      RegExp(
        isRegex ? pattern : RegExp.escape(pattern),
        caseSensitive: caseSensitive,
      );
    } catch (e) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Invalid regex pattern "$pattern": $e'),
        ],
      );
    }

    try {
      final params = _FsGrepParams(
        workingDirectory: workingDirectory,
        targetDir: targetDir,
        pattern: pattern,
        filePattern: filePattern,
        isRegex: isRegex,
        caseSensitive: caseSensitive,
        contextLines: contextLines,
        maxResults: maxResults,
        maxFileSizeBytes: maxFileSizeBytes > 0
            ? maxFileSizeBytes
            : defaultMaxFileSizeBytes,
        maxLineLength: maxLineLength,
        maxOutputChars: maxOutputChars > 0 ? maxOutputChars : defaultMaxOutputChars,
        timeoutMs: timeout.inMilliseconds > 0
            ? timeout.inMilliseconds
            : defaultTimeout.inMilliseconds,
        ignoreDirs: Set<String>.from(ignoreDirs),
        binaryExtensions: Set<String>.from(defaultBinaryExtensions),
      );
      final result = await Isolate.run(() => _runFsGrepInIsolate(params));

      if (result.matchCount == 0) {
        final suffix = result.timedOut
            ? ' Search timed out after ${timeout.inSeconds}s.'
            : '';
        return MCPToolResult(
          content: [
            MCPContent(
              type: 'text',
              text: 'No matches found for "$pattern".$suffix',
            ),
          ],
        );
      }

      final buf = StringBuffer(result.outputLines.join('\n'));
      if (result.timedOut) {
        buf.write(
          '\n\n[Search stopped after ${timeout.inSeconds}s time budget; partial results shown.]',
        );
      } else if (result.hitOutputCap) {
        buf.write(
          '\n\n[Truncated at ${params.maxOutputChars} chars output cap. Refine pattern or directory to see more.]',
        );
      } else if (result.hitMaxResults) {
        buf.write(
          '\n\n[Truncated after $maxResults matches. Refine pattern or directory to see more.]',
        );
      }

      return MCPToolResult(
        content: [
          MCPContent(type: 'text', text: buf.toString()),
        ],
      );
    } catch (e) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Error grepping workspace: $e'),
        ],
      );
    }
  }
}

/// Tool: `fs_read_file` - Read text content from a file with line numbers & pagination.
class FsReadFileTool extends BaseCodingTool {
  FsReadFileTool({super.workingDirectory});

  @override
  String get name => 'fs_read_file';

  @override
  String get description =>
      'Read file content with line numbers. Supports optional startLine and endLine (1-indexed) to read slices of large files.';

  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Relative path to file in workspace.',
          },
          'startLine': {
            'type': 'integer',
            'description': 'Start line number (1-indexed).',
          },
          'endLine': {
            'type': 'integer',
            'description': 'End line number (inclusive, 1-indexed).',
          },
        },
        'required': ['path'],
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    final relPath = arguments['path'] as String? ?? '';
    final fullPath = resolvePath(relPath);
    final file = File(fullPath);

    if (!file.existsSync()) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(
            type: 'text',
            text: 'File does not exist: $relPath',
          ),
        ],
      );
    }

    try {
      final lines = readFileLinesWithFallback(file);
      final totalLines = lines.length;
      final start = (arguments['startLine'] as int?) ?? 1;
      final end = (arguments['endLine'] as int?) ?? totalLines;

      final int clampedStart = start.clamp(1, totalLines > 0 ? totalLines : 1);
      final int clampedEnd = end.clamp(clampedStart, totalLines > 0 ? totalLines : 1);

      if (totalLines == 0) {
        return MCPToolResult(
          content: [
            MCPContent(type: 'text', text: 'File "$relPath" is empty (0 lines).'),
          ],
        );
      }

      final hasExplicitRange = arguments['endLine'] != null || arguments['startLine'] != null;
      int effectiveEnd = clampedEnd;
      bool truncated = false;
      if (!hasExplicitRange && totalLines > 800) {
        effectiveEnd = (clampedStart + 799).clamp(clampedStart, totalLines);
        truncated = true;
      } else if (effectiveEnd - clampedStart > 800) {
        effectiveEnd = clampedStart + 799;
        truncated = true;
      }

      final buffer = StringBuffer();
      buffer.writeln('File: $relPath ($clampedStart-$effectiveEnd of $totalLines lines):');
      for (int i = clampedStart; i <= effectiveEnd; i++) {
        buffer.writeln('${i.toString().padLeft(4)}: ${lines[i - 1]}');
      }
      if (truncated) {
        buffer.writeln('');
        buffer.writeln(
          '[... Truncated: showing lines $clampedStart-$effectiveEnd of $totalLines lines. '
          'Use startLine=${effectiveEnd + 1} and endLine=${(effectiveEnd + 800).clamp(1, totalLines)} to view more ...]',
        );
      }

      return MCPToolResult(
        content: [MCPContent(type: 'text', text: buffer.toString())],
      );
    } catch (e) {
      return MCPToolResult(
        isError: true,
        content: [MCPContent(type: 'text', text: 'Error reading $relPath: $e')],
      );
    }
  }
}

/// Tool: `fs_write_file` - Create or overwrite a file.
class FsWriteFileTool extends BaseCodingTool {
  FsWriteFileTool({super.workingDirectory});

  @override
  String get name => 'fs_write_file';

  @override
  String get description =>
      'Create a new file or completely overwrite an existing file with the provided content. Creates parent directories automatically.';

  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.write;

  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Relative path to file in workspace.',
          },
          'content': {
            'type': 'string',
            'description': 'Full text content to write into file.',
          },
        },
        'required': ['path', 'content'],
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    final relPath = arguments['path'] as String? ?? '';
    final content = arguments['content'] as String? ?? '';
    final fullPath = resolvePath(relPath);
    final file = File(fullPath);

    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
      final lineCount = content.split('\n').length;
      return MCPToolResult(
        content: [
          MCPContent(
            type: 'text',
            text: 'Successfully wrote $lineCount lines to $relPath.',
          ),
        ],
      );
    } catch (e) {
      return MCPToolResult(
        isError: true,
        content: [MCPContent(type: 'text', text: 'Error writing to $relPath: $e')],
      );
    }
  }
}

/// Tool: `fs_replace_text` - Surgical search and replace of exact text in a file.
class FsReplaceTextTool extends BaseCodingTool {
  FsReplaceTextTool({super.workingDirectory});

  @override
  String get name => 'fs_replace_text';

  @override
  String get description =>
      'Replace an exact, unique target code snippet with replacement text in a file. Very reliable for modifying specific blocks, config lines, or functions without rewriting the entire file.';

  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.write;

  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Relative path to file in workspace.',
          },
          'search': {
            'type': 'string',
            'description':
                'Exact string snippet to search for. Must be unique in the file to avoid accidental multi-edits.',
          },
          'replace': {
            'type': 'string',
            'description': 'Replacement string snippet.',
          },
        },
        'required': ['path', 'search', 'replace'],
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    final relPath = arguments['path'] as String? ?? '';
    final search = arguments['search'] as String? ?? '';
    final replace = arguments['replace'] as String? ?? '';

    final fullPath = resolvePath(relPath);
    final file = File(fullPath);

    if (!file.existsSync()) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'File does not exist: $relPath'),
        ],
      );
    }

    try {
      final content = readFileWithFallback(file);
      final normalizedContent = content.replaceAll('\r\n', '\n');
      final normalizedSearch = search.replaceAll('\r\n', '\n');
      final normalizedReplace = replace.replaceAll('\r\n', '\n');

      if (!normalizedContent.contains(normalizedSearch)) {
        return MCPToolResult(
          isError: true,
          content: [
            MCPContent(
              type: 'text',
              text:
                  'Target search text not found in $relPath. Verify whitespace and line numbers using fs_read_file.',
            ),
          ],
        );
      }

      final occurrences = normalizedSearch.allMatches(normalizedContent).length;
      if (occurrences > 1) {
        return MCPToolResult(
          isError: true,
          content: [
            MCPContent(
              type: 'text',
              text:
                  'Search text occurred $occurrences times in $relPath. Please provide a more unique code snippet with surrounding context lines.',
            ),
          ],
        );
      }

      final updated =
          normalizedContent.replaceFirst(normalizedSearch, normalizedReplace);
      final finalContent = content.contains('\r\n')
          ? updated.replaceAll('\n', '\r\n')
          : updated;

      file.writeAsStringSync(finalContent);

      return MCPToolResult(
        content: [
          MCPContent(
            type: 'text',
            text:
                'Successfully replaced target text block in $relPath (1 substitution applied).',
          ),
        ],
      );
    } catch (e) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Error editing file $relPath: $e'),
        ],
      );
    }
  }
}

/// Tool: `terminal_exec` - Run CLI commands in the workspace (e.g. dotnet build, git diff, dart test).
class TerminalExecTool extends BaseCodingTool {
  /// Optional configured shell (`'powershell'`, `'pwsh'`, `'cmd'`, `'git-bash'`,
  /// `'bash'`, `'zsh'`, `'sh'`, or a custom executable path). When `null`,
  /// defaults to `'powershell'` on Windows, `'zsh'` on macOS, and `'bash'` on Linux.
  String? shell;

  TerminalExecTool({super.workingDirectory, this.shell});

  /// Selectable shell presets on Windows.
  static const List<String> windowsShellPresets = [
    'powershell',
    'pwsh',
    'cmd',
    'git-bash',
  ];

  /// Selectable shell presets on macOS and Linux.
  static const List<String> unixShellPresets = [
    'bash',
    'zsh',
    'sh',
  ];

  /// Returns selectable shell presets for [operatingSystem] (defaults to current host OS).
  static List<String> shellPresetsForPlatform({String? operatingSystem}) {
    final os = (operatingSystem ?? Platform.operatingSystem).toLowerCase();
    return os == 'windows' ? windowsShellPresets : unixShellPresets;
  }

  /// Returns the default shell preset name for [operatingSystem].
  static String defaultShellForPlatform({String? operatingSystem}) {
    final os = (operatingSystem ?? Platform.operatingSystem).toLowerCase();
    return switch (os) {
      'windows' => 'powershell',
      'macos' => 'zsh',
      _ => 'bash',
    };
  }

  /// Resolves executable, argument list, and human-readable shell label for [command].
  static ({String executable, List<String> arguments, String displayName})
      resolveShellInvocation(
    String command, {
    String? shell,
    String? operatingSystem,
    bool Function(String path)? fileExists,
  }) {
    final os = (operatingSystem ?? Platform.operatingSystem).toLowerCase();
    final isWin = os == 'windows';
    final exists = fileExists ?? ((path) => File(path).existsSync());
    final selected = (shell != null && shell.trim().isNotEmpty)
        ? shell.trim()
        : defaultShellForPlatform(operatingSystem: os);
    final lower = selected.toLowerCase();

    if (isWin) {
      switch (lower) {
        case 'powershell':
        case 'powershell.exe':
          return (
            executable: 'powershell.exe',
            arguments: ['-NoProfile', '-NonInteractive', '-Command', command],
            displayName: 'powershell.exe',
          );
        case 'pwsh':
        case 'pwsh.exe':
          return (
            executable: 'pwsh',
            arguments: ['-NoProfile', '-NonInteractive', '-Command', command],
            displayName: 'pwsh',
          );
        case 'cmd':
        case 'cmd.exe':
          return (
            executable: 'cmd.exe',
            arguments: ['/c', command],
            displayName: 'cmd.exe',
          );
        case 'git-bash':
        case 'gitbash':
          const gitBashPaths = [
            r'C:\Program Files\Git\bin\bash.exe',
            r'C:\Program Files (x86)\Git\bin\bash.exe',
          ];
          String bashExe = 'bash.exe';
          for (final candidate in gitBashPaths) {
            if (exists(candidate)) {
              bashExe = candidate;
              break;
            }
          }
          return (
            executable: bashExe,
            arguments: ['-lc', command],
            displayName: 'git-bash',
          );
        default:
          if (lower.endsWith('cmd.exe') || lower == 'cmd') {
            return (
              executable: selected,
              arguments: ['/c', command],
              displayName: selected,
            );
          }
          if (lower.contains('powershell') || lower.contains('pwsh')) {
            return (
              executable: selected,
              arguments: ['-NoProfile', '-NonInteractive', '-Command', command],
              displayName: selected,
            );
          }
          return (
            executable: selected,
            arguments: ['-c', command],
            displayName: selected,
          );
      }
    }

    // macOS / Linux / POSIX
    switch (lower) {
      case 'zsh':
      case '/bin/zsh':
        if (exists('/bin/zsh')) {
          return (
            executable: '/bin/zsh',
            arguments: ['-lc', command],
            displayName: '/bin/zsh',
          );
        }
        return (
          executable: '/bin/sh',
          arguments: ['-c', command],
          displayName: '/bin/sh',
        );
      case 'bash':
      case '/bin/bash':
        if (exists('/bin/bash')) {
          return (
            executable: '/bin/bash',
            arguments: ['-lc', command],
            displayName: '/bin/bash',
          );
        }
        return (
          executable: '/bin/sh',
          arguments: ['-c', command],
          displayName: '/bin/sh',
        );
      case 'sh':
      case '/bin/sh':
        return (
          executable: '/bin/sh',
          arguments: ['-c', command],
          displayName: '/bin/sh',
        );
      default:
        return (
          executable: selected,
          arguments: ['-c', command],
          displayName: selected,
        );
    }
  }

  @override
  String get name => 'terminal_exec';

  @override
  String get description {
    final os = Platform.operatingSystem;
    final invocation = resolveShellInvocation('', shell: shell);
    final isWin = Platform.isWindows;
    final osNotice = isWin
        ? ' Running on Windows (${invocation.displayName}). Use commands compatible with ${invocation.displayName}, or pure-Dart tools (fs_grep, fs_read_file, fs_find) for searching/reading files.'
        : ' Running on $os (${invocation.displayName}). Pure-Dart file tools (fs_grep, fs_read_file, fs_find) are also available.';
    return 'Execute a command line command in the terminal inside the workspace directory (e.g., "dotnet --version", "dotnet build", "git status", "dart test").$osNotice Returns stdout and stderr.';
  }

  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.execute;

  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'command': {
            'type': 'string',
            'description': 'The terminal command string to execute.',
          },
          'timeoutSeconds': {
            'type': 'integer',
            'description':
                'Maximum execution time in seconds. Defaults to 60 seconds.',
          },
        },
        'required': ['command'],
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    final command = (arguments['command'] as String? ?? '').trim();
    final timeoutSec = (arguments['timeoutSeconds'] as int?) ?? 60;

    if (command.isEmpty) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Command cannot be empty.'),
        ],
      );
    }

    try {
      final invocation = resolveShellInvocation(command, shell: shell);

      final result = await Process.run(
        invocation.executable,
        invocation.arguments,
        workingDirectory: workingDirectory,
        runInShell: false,
      ).timeout(
        Duration(seconds: timeoutSec),
        onTimeout: () => ProcessResult(
          -1,
          -1,
          '',
          'Command timed out after $timeoutSec seconds.',
        ),
      );

      final buffer = StringBuffer();
      buffer.writeln('Exit Code: ${result.exitCode}');
      if (result.stdout.toString().trim().isNotEmpty) {
        buffer.writeln('STDOUT:\n${result.stdout.toString().trim()}');
      }
      if (result.stderr.toString().trim().isNotEmpty) {
        buffer.writeln('STDERR:\n${result.stderr.toString().trim()}');
      }

      if (result.exitCode != 0 && Platform.isWindows) {
        final errText = result.stderr.toString().toLowerCase();
        final cmdLower = command.toLowerCase();
        final hasUnixPipe = cmdLower.contains('| head') ||
            cmdLower.contains('| grep') ||
            cmdLower.contains('| tail') ||
            cmdLower.contains('| cat') ||
            cmdLower.contains('| sed') ||
            cmdLower.contains('| awk');
        final hasNotRecognized = errText.contains('not recognized') ||
            errText.contains('cannot find the path') ||
            errText.contains('is not recognized as an internal or external command');
        if (hasUnixPipe || hasNotRecognized) {
          buffer.writeln(
            '\n[Windows Environment Notice]: The host OS is Windows (${invocation.displayName}). '
            'Linux utilities such as "head", "tail", "cat", or "grep" may not be available. '
            'Please use ${invocation.displayName}-compatible commands, native CLI flags (e.g. "git log -n <count>", "git status --short"), '
            'or pure-Dart tools (fs_grep, fs_read_file, fs_find).',
          );
        }
      }

      return MCPToolResult(
        isError: result.exitCode != 0,
        content: [
          MCPContent(type: 'text', text: buffer.toString().trim()),
        ],
      );
    } catch (e) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(
            type: 'text',
            text: 'Failed to run command "$command": $e',
          ),
        ],
      );
    }
  }
}

/// Tool: `fetch_web` - Fetch content from a URL via HTTP GET request (useful for pub.dev API, NuGet, docs, and JSON endpoints).
class FetchWebTool extends BaseCodingTool {
  FetchWebTool({super.workingDirectory});

  @override
  String get name => 'fetch_web';

  @override
  String get description =>
      'Fetch web page content, API JSON, or documentation via HTTP GET request (e.g., https://pub.dev/api/packages/dart_mcp_core, https://registry.npmjs.org/express/latest).';

  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.network;

  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'url': {
            'type': 'string',
            'description': 'The full HTTP/HTTPS URL to fetch.',
          },
          'maxChars': {
            'type': 'integer',
            'description':
                'Maximum characters of response body to return. Defaults to 20000.',
          },
        },
        'required': ['url'],
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    final urlStr = (arguments['url'] as String? ?? '').trim();
    final maxChars = (arguments['maxChars'] as int?) ?? 20000;

    if (urlStr.isEmpty) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'URL parameter cannot be empty.'),
        ],
      );
    }

    final uri = Uri.tryParse(urlStr);
    if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(
            type: 'text',
            text: 'Invalid URL scheme. Only http:// and https:// are supported.',
          ),
        ],
      );
    }

    try {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 15);
      final request = await client.getUrl(uri);
      request.headers.set('User-Agent', 'TealKit-Agent/1.1.1 (Dart/Pure)');
      request.headers.set('Accept', 'application/json, text/plain, text/html, */*');

      final response = await request.close().timeout(const Duration(seconds: 20));
      final rawBody = await response.transform(utf8.decoder).join();
      client.close();

      final truncatedBody = rawBody.length > maxChars
          ? '${rawBody.substring(0, maxChars)}\n\n[... truncated ${rawBody.length - maxChars} additional characters ...]'
          : rawBody;

      return MCPToolResult(
        isError: response.statusCode >= 400,
        content: [
          MCPContent(
            type: 'text',
            text:
                'HTTP ${response.statusCode} (${response.reasonPhrase})\n\n$truncatedBody',
          ),
        ],
      );
    } catch (e) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Failed to fetch "$urlStr": $e'),
        ],
      );
    }
  }
}

/// Tool: `fs_list_dir` - List contents of a directory.
class FsListDirTool extends BaseCodingTool {
  FsListDirTool({super.workingDirectory});

  @override
  String get name => 'fs_list_dir';

  @override
  String get description =>
      'List files and subdirectories in a directory with file sizes and type tags.';

  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.read;

  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description':
                'Relative path of directory to list. Defaults to workspace root (".").',
          },
          'recursive': {
            'type': 'boolean',
            'description': 'Whether to list subdirectories recursively. Default is false.',
          },
          'maxResults': {
            'type': 'integer',
            'description': 'Maximum number of items to return. Default is 100.',
          },
        },
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    final relPath = (arguments['path'] as String? ?? '.').trim();
    final recursive = (arguments['recursive'] as bool?) ?? false;
    final maxResults = (arguments['maxResults'] as int?) ?? 100;

    final targetPath = resolvePath(relPath.isEmpty ? '.' : relPath);
    final dir = Directory(targetPath);

    if (!dir.existsSync()) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(
            type: 'text',
            text: 'Directory not found: $relPath',
          ),
        ],
      );
    }

    try {
      final entries = <String>[];

      await for (final e in dir
          .list(recursive: recursive, followLinks: false)
          .handleError((_) {
        // Silently skip inaccessible entries
      })) {
        final rel = p.relative(e.path, from: workingDirectory).replaceAll(r'\', '/');
        if (e is Directory) {
          entries.add('[DIR]  $rel/');
        } else if (e is File) {
          int size = 0;
          try {
            size = await e.length();
          } catch (_) {}
          entries.add('[FILE] $rel ($size bytes)');
        } else {
          entries.add('[OTHER] $rel');
        }
        if (entries.length >= maxResults) break;
      }

      if (entries.isEmpty) {
        return MCPToolResult(
          content: [
            MCPContent(
              type: 'text',
              text: 'Directory "$relPath" is empty.',
            ),
          ],
        );
      }

      return MCPToolResult(
        content: [
          MCPContent(
            type: 'text',
            text:
                'Directory listing for "$relPath" (${entries.length} items):\n${entries.join('\n')}',
          ),
        ],
      );
    } catch (e) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Failed to list directory "$relPath": $e'),
        ],
      );
    }
  }
}

/// Tool: `fs_create_dir` - Create directory and parent directories.
class FsCreateDirTool extends BaseCodingTool {
  FsCreateDirTool({super.workingDirectory});

  @override
  String get name => 'fs_create_dir';

  @override
  String get description =>
      'Create a new directory (and any missing parent directories) in the workspace.';

  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.write;

  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Relative path of directory to create (e.g., "src/Core/Models").',
          },
        },
        'required': ['path'],
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    final relPath = (arguments['path'] as String? ?? '').trim();
    if (relPath.isEmpty) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Path parameter cannot be empty.'),
        ],
      );
    }

    final targetPath = resolvePath(relPath);
    final dir = Directory(targetPath);

    try {
      if (dir.existsSync()) {
        return MCPToolResult(
          content: [
            MCPContent(
              type: 'text',
              text: 'Directory already exists: $relPath',
            ),
          ],
        );
      }

      dir.createSync(recursive: true);
      return MCPToolResult(
        content: [
          MCPContent(
            type: 'text',
            text: 'Successfully created directory: $relPath',
          ),
        ],
      );
    } catch (e) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Failed to create directory "$relPath": $e'),
        ],
      );
    }
  }
}

/// Tool: `fs_move` - Rename or move a file or directory.
class FsMoveTool extends BaseCodingTool {
  FsMoveTool({super.workingDirectory});

  @override
  String get name => 'fs_move';

  @override
  String get description =>
      'Move or rename a file or directory within the workspace (e.g., rename folder or file).';

  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.write;

  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'sourcePath': {
            'type': 'string',
            'description': 'Current relative path of the file or directory.',
          },
          'destinationPath': {
            'type': 'string',
            'description': 'New relative path / destination.',
          },
          'overwrite': {
            'type': 'boolean',
            'description': 'Overwrite destination if it already exists. Default is false.',
          },
        },
        'required': ['sourcePath', 'destinationPath'],
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    final srcStr = (arguments['sourcePath'] as String? ?? '').trim();
    final destStr = (arguments['destinationPath'] as String? ?? '').trim();
    final overwrite = (arguments['overwrite'] as bool?) ?? false;

    if (srcStr.isEmpty || destStr.isEmpty) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(
            type: 'text',
            text: 'Both sourcePath and destinationPath are required.',
          ),
        ],
      );
    }

    final srcResolved = resolvePath(srcStr);
    final destResolved = resolvePath(destStr);

    final isFile = File(srcResolved).existsSync();
    final isDir = Directory(srcResolved).existsSync();

    if (!isFile && !isDir) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Source path not found: $srcStr'),
        ],
      );
    }

    try {
      if (isFile) {
        final srcFile = File(srcResolved);
        final destFile = File(destResolved);
        if (destFile.existsSync() && !overwrite) {
          return MCPToolResult(
            isError: true,
            content: [
              MCPContent(
                type: 'text',
                text: 'Destination file already exists: $destStr (set overwrite=true to replace).',
              ),
            ],
          );
        }
        destFile.parent.createSync(recursive: true);
        if (destFile.existsSync() && overwrite) {
          destFile.deleteSync();
        }
        srcFile.renameSync(destResolved);
        return MCPToolResult(
          content: [
            MCPContent(
              type: 'text',
              text: 'Successfully moved file from "$srcStr" to "$destStr".',
            ),
          ],
        );
      } else {
        final srcDir = Directory(srcResolved);
        final destDir = Directory(destResolved);
        if (destDir.existsSync()) {
          if (!overwrite) {
            return MCPToolResult(
              isError: true,
              content: [
                MCPContent(
                  type: 'text',
                  text: 'Destination directory already exists: $destStr',
                ),
              ],
            );
          }
          destDir.deleteSync(recursive: true);
        }
        destDir.parent.createSync(recursive: true);
        srcDir.renameSync(destResolved);
        return MCPToolResult(
          content: [
            MCPContent(
              type: 'text',
              text: 'Successfully moved directory from "$srcStr" to "$destStr".',
            ),
          ],
        );
      }
    } catch (e) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Failed to move "$srcStr" to "$destStr": $e'),
        ],
      );
    }
  }
}

/// Tool: `fs_delete` - Delete file(s) or directory.
class FsDeleteTool extends BaseCodingTool {
  FsDeleteTool({super.workingDirectory});

  @override
  String get name => 'fs_delete';

  @override
  String get description =>
      'Delete a file or directory within the workspace. For non-empty directories, set recursive=true.';

  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.delete;

  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Relative path of file or directory to delete.',
          },
          'recursive': {
            'type': 'boolean',
            'description':
                'If true, deletes directories and all their contents recursively. Default is false.',
          },
        },
        'required': ['path'],
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    final relPath = (arguments['path'] as String? ?? '').trim();
    final recursive = (arguments['recursive'] as bool?) ?? false;

    if (relPath.isEmpty) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Path parameter cannot be empty.'),
        ],
      );
    }

    final targetPath = resolvePath(relPath);

    // Prevent accidental deletion of workspace root
    if (p.normalize(targetPath) == p.normalize(workingDirectory)) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(
            type: 'text',
            text: 'Refusing to delete the workspace root directory.',
          ),
        ],
      );
    }

    final file = File(targetPath);
    final dir = Directory(targetPath);

    try {
      if (file.existsSync()) {
        file.deleteSync();
        return MCPToolResult(
          content: [
            MCPContent(type: 'text', text: 'Successfully deleted file: $relPath'),
          ],
        );
      } else if (dir.existsSync()) {
        dir.deleteSync(recursive: recursive);
        return MCPToolResult(
          content: [
            MCPContent(
              type: 'text',
              text: 'Successfully deleted directory: $relPath',
            ),
          ],
        );
      } else {
        return MCPToolResult(
          isError: true,
          content: [
            MCPContent(type: 'text', text: 'Path does not exist: $relPath'),
          ],
        );
      }
    } catch (e) {
      return MCPToolResult(
        isError: true,
        content: [
          MCPContent(type: 'text', text: 'Failed to delete "$relPath": $e'),
        ],
      );
    }
  }
}

/// Helper factory for creating standard coding tools for agents.
class CodingTools {
  /// Default ignored directories shared across workspace search tools.
  static const Set<String> defaultIgnoreDirs = kDefaultCodingIgnoreDirs;

  /// Instantiates all standard coding tools bound to [workingDirectory] and
  /// optional [shell] for [TerminalExecTool], plus optional [ignoreDirs] or
  /// [extraIgnoreDirs] overrides for [FsFindTool] and [FsGrepTool].
  static List<McpLocalTool> createAll({
    String? workingDirectory,
    String? shell,
    Set<String>? ignoreDirs,
    Set<String>? extraIgnoreDirs,
  }) =>
      [
        FsFindTool(
          workingDirectory: workingDirectory,
          ignoreDirs: ignoreDirs,
          extraIgnoreDirs: extraIgnoreDirs,
        ),
        FsGrepTool(
          workingDirectory: workingDirectory,
          ignoreDirs: ignoreDirs,
          extraIgnoreDirs: extraIgnoreDirs,
        ),
        FsListDirTool(workingDirectory: workingDirectory),
        FsReadFileTool(workingDirectory: workingDirectory),
        FsWriteFileTool(workingDirectory: workingDirectory),
        FsReplaceTextTool(workingDirectory: workingDirectory),
        FsCreateDirTool(workingDirectory: workingDirectory),
        FsMoveTool(workingDirectory: workingDirectory),
        FsDeleteTool(workingDirectory: workingDirectory),
        TerminalExecTool(workingDirectory: workingDirectory, shell: shell),
        FetchWebTool(workingDirectory: workingDirectory),
      ];
}
