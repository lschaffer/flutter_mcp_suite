// Stub implementation of coding tools for web/wasm where dart:io is unavailable.
import '../mcp/local_tools.dart';
import '../models/models.dart';

const Set<String> kDefaultCodingIgnoreDirs = {
  '.git',
  '.svn',
  '.hg',
  '.thiescoder',
  '.tealkit',
  '.tealkitcoder',
  '.idea',
  '.vscode',
  '.vs',
  '.settings',
  '.eclipse',
  '.fleet',
  '.zed',
  '.trash',
  '.cache',
  '.tmp',
  '.temp',
  '.parcel-cache',
  '.turbo',
  '.pdm',
  '.dart_tool',
  '.pub-cache',
  '.fvm',
  '.symlinks',
  'ephemeral',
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
  '__pycache__',
  '.venv',
  'venv',
  '.pytest_cache',
  '.mypy_cache',
  '.ruff_cache',
  '.tox',
  '.eggs',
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

abstract class BaseCodingTool extends McpLocalTool {
  String workingDirectory;
  BaseCodingTool({String? workingDirectory}) : workingDirectory = workingDirectory ?? '';
  String resolvePath(String relativeOrAbsolutePath) => relativeOrAbsolutePath;
  String getCanonicalPath(String filePath) => filePath;
}

class FsFindTool extends BaseCodingTool {
  static const Set<String> defaultIgnoreDirs = kDefaultCodingIgnoreDirs;
  static const int defaultMaxOutputChars = 48 * 1024;
  static const Duration defaultTimeout = Duration(seconds: 10);

  final Set<String> ignoreDirs;
  final int maxOutputChars;
  final Duration timeout;

  FsFindTool({
    super.workingDirectory,
    Set<String>? ignoreDirs,
    Set<String>? extraIgnoreDirs,
    this.maxOutputChars = defaultMaxOutputChars,
    this.timeout = defaultTimeout,
  }) : ignoreDirs = ignoreDirs ?? kDefaultCodingIgnoreDirs;

  @override
  String get name => 'fs_find';
  @override
  String get description => 'Find files and directories in the workspace.';
  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {'pattern': {'type': 'string'}},
      };
  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    throw UnsupportedError('FsFindTool is not supported on this platform.');
  }
}

class FsGrepTool extends BaseCodingTool {
  static const Set<String> defaultIgnoreDirs = kDefaultCodingIgnoreDirs;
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
  static const int defaultMaxFileSizeBytes = 2 * 1024 * 1024;
  static const int defaultMaxLineLength = 500;
  static const int defaultMaxOutputChars = 48 * 1024;
  static const Duration defaultTimeout = Duration(seconds: 15);

  final Set<String> ignoreDirs;
  final int maxFileSizeBytes;
  final int maxLineLength;
  final int maxOutputChars;
  final Duration timeout;

  FsGrepTool({
    super.workingDirectory,
    Set<String>? ignoreDirs,
    Set<String>? extraIgnoreDirs,
    this.maxFileSizeBytes = defaultMaxFileSizeBytes,
    this.maxLineLength = defaultMaxLineLength,
    this.maxOutputChars = defaultMaxOutputChars,
    this.timeout = defaultTimeout,
  }) : ignoreDirs = ignoreDirs ?? kDefaultCodingIgnoreDirs;

  @override
  String get name => 'fs_grep';
  @override
  String get description => 'Search workspace files for text or regex patterns.';
  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {'pattern': {'type': 'string'}},
      };
  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    throw UnsupportedError('FsGrepTool is not supported on this platform.');
  }
}

class FsReadFileTool extends BaseCodingTool {
  FsReadFileTool({super.workingDirectory});
  @override
  String get name => 'fs_read_file';
  @override
  String get description => 'Read file contents.';
  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {'path': {'type': 'string'}},
      };
  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    throw UnsupportedError('FsReadFileTool is not supported on this platform.');
  }
}

class FsWriteFileTool extends BaseCodingTool {
  FsWriteFileTool({super.workingDirectory});
  @override
  String get name => 'fs_write_file';
  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.write;
  @override
  String get description => 'Write file contents.';
  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'path': {'type': 'string'},
          'content': {'type': 'string'},
        },
      };
  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    throw UnsupportedError('FsWriteFileTool is not supported on this platform.');
  }
}

class FsReplaceTextTool extends BaseCodingTool {
  FsReplaceTextTool({super.workingDirectory});
  @override
  String get name => 'fs_replace_text';
  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.write;
  @override
  String get description => 'Replace text in file.';
  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {'path': {'type': 'string'}},
      };
  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    throw UnsupportedError('FsReplaceTextTool is not supported on this platform.');
  }
}

class TerminalExecTool extends BaseCodingTool {
  String? shell;
  TerminalExecTool({super.workingDirectory, this.shell});

  static const List<String> windowsShellPresets = [
    'powershell',
    'pwsh',
    'cmd',
    'git-bash',
  ];

  static const List<String> unixShellPresets = [
    'bash',
    'zsh',
    'sh',
  ];

  static List<String> shellPresetsForPlatform({String? operatingSystem}) {
    final os = (operatingSystem ?? 'linux').toLowerCase();
    return os == 'windows' ? windowsShellPresets : unixShellPresets;
  }

  static String defaultShellForPlatform({String? operatingSystem}) {
    final os = (operatingSystem ?? 'linux').toLowerCase();
    return switch (os) {
      'windows' => 'powershell',
      'macos' => 'zsh',
      _ => 'bash',
    };
  }

  static ({String executable, List<String> arguments, String displayName})
      resolveShellInvocation(
    String command, {
    String? shell,
    String? operatingSystem,
    bool Function(String path)? fileExists,
  }) =>
      throw UnsupportedError('TerminalExecTool is not supported on this platform.');

  @override
  String get name => 'terminal_exec';
  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.execute;
  @override
  String get description => 'Execute terminal commands.';
  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {'command': {'type': 'string'}},
      };
  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    throw UnsupportedError('TerminalExecTool is not supported on this platform.');
  }
}

class FetchWebTool extends BaseCodingTool {
  FetchWebTool({super.workingDirectory});
  @override
  String get name => 'fetch_web';
  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.network;
  @override
  String get description => 'Fetch web content.';
  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {'url': {'type': 'string'}},
      };
  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    throw UnsupportedError('FetchWebTool is not supported on this platform.');
  }
}

class FsListDirTool extends BaseCodingTool {
  FsListDirTool({super.workingDirectory});
  @override
  String get name => 'fs_list_dir';
  @override
  String get description => 'List directory contents.';
  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {'directory': {'type': 'string'}},
      };
  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    throw UnsupportedError('FsListDirTool is not supported on this platform.');
  }
}

class FsCreateDirTool extends BaseCodingTool {
  FsCreateDirTool({super.workingDirectory});
  @override
  String get name => 'fs_create_dir';
  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.write;
  @override
  String get description => 'Create directory.';
  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {'path': {'type': 'string'}},
      };
  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    throw UnsupportedError('FsCreateDirTool is not supported on this platform.');
  }
}

class FsMoveTool extends BaseCodingTool {
  FsMoveTool({super.workingDirectory});
  @override
  String get name => 'fs_move';
  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.write;
  @override
  String get description => 'Move or rename file/directory.';
  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'source': {'type': 'string'},
          'destination': {'type': 'string'},
        },
      };
  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    throw UnsupportedError('FsMoveTool is not supported on this platform.');
  }
}

class FsDeleteTool extends BaseCodingTool {
  FsDeleteTool({super.workingDirectory});
  @override
  String get name => 'fs_delete';
  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.delete;
  @override
  String get description => 'Delete file or directory.';
  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {'path': {'type': 'string'}},
      };
  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    throw UnsupportedError('FsDeleteTool is not supported on this platform.');
  }
}

/// Helper factory for creating standard coding tools for agents.
class CodingTools {
  static const Set<String> defaultIgnoreDirs = kDefaultCodingIgnoreDirs;

  /// Instantiates all standard coding tools bound to [workingDirectory].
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
