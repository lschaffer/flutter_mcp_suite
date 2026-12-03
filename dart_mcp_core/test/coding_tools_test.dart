import 'dart:io';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:test/test.dart';

void main() {
  group('CodingTools Factory and Core Tools', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('mcp_coding_test_');
    });

    tearDown(() {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('CodingTools.createAll returns standard 11 coding tools including fs_grep', () {
      final tools = CodingTools.createAll(workingDirectory: tempDir.path);
      expect(tools.length, 11);
      final names = tools.map((t) => t.name).toList();
      expect(names, containsAll([
        'fs_find',
        'fs_grep',
        'fs_list_dir',
        'fs_read_file',
        'fs_write_file',
        'fs_replace_text',
        'fs_create_dir',
        'fs_move',
        'fs_delete',
        'terminal_exec',
        'fetch_web',
      ]));
    });

    test('FsFindTool matches patterns like src/*.cs and src\\*.cs across platforms', () async {
      final writeTool = FsWriteFileTool(workingDirectory: tempDir.path);
      final findTool = FsFindTool(workingDirectory: tempDir.path);

      await writeTool.execute({'path': 'src/Core/Model.cs', 'content': 'class Model {}'});
      await writeTool.execute({'path': 'src/Utils/Helper.cs', 'content': 'class Helper {}'});
      await writeTool.execute({'path': 'test/ModelTest.cs', 'content': 'class ModelTest {}'});
      await writeTool.execute({'path': 'README.md', 'content': '# Readme'});

      // Test with src/*.cs wildcard
      final res1 = await findTool.execute({'pattern': 'src/*.cs'});
      expect(res1.isError, isFalse);
      expect(res1.content.first.text, contains('src/Core/Model.cs'));
      expect(res1.content.first.text, contains('src/Utils/Helper.cs'));
      expect(res1.content.first.text, isNot(contains('README.md')));

      // Test with Windows backslash pattern src\*.cs
      final res2 = await findTool.execute({'pattern': r'src\*.cs'});
      expect(res2.isError, isFalse);
      expect(res2.content.first.text, contains('src/Core/Model.cs'));
    });

    test('FsCreateDirTool, FsListDirTool, FsMoveTool, and FsDeleteTool operations', () async {
      final createDir = FsCreateDirTool(workingDirectory: tempDir.path);
      final listDir = FsListDirTool(workingDirectory: tempDir.path);
      final moveTool = FsMoveTool(workingDirectory: tempDir.path);
      final deleteTool = FsDeleteTool(workingDirectory: tempDir.path);
      final writeTool = FsWriteFileTool(workingDirectory: tempDir.path);

      // 1. Create directory
      final createRes = await createDir.execute({'path': 'src/Modules/Auth'});
      expect(createRes.isError, isFalse);
      expect(Directory('${tempDir.path}/src/Modules/Auth').existsSync(), isTrue);

      // 2. Write file and list directory
      await writeTool.execute({'path': 'src/Modules/Auth/User.cs', 'content': 'public class User {}'});
      final listRes = await listDir.execute({'path': 'src/Modules/Auth'});
      expect(listRes.isError, isFalse);
      expect(listRes.content.first.text, contains('User.cs'));

      // 3. Move / rename file
      final moveRes = await moveTool.execute({
        'sourcePath': 'src/Modules/Auth/User.cs',
        'destinationPath': 'src/Modules/Auth/Account.cs',
      });
      expect(moveRes.isError, isFalse);
      expect(File('${tempDir.path}/src/Modules/Auth/User.cs').existsSync(), isFalse);
      expect(File('${tempDir.path}/src/Modules/Auth/Account.cs').existsSync(), isTrue);

      // 4. Move / rename directory
      final moveDirRes = await moveTool.execute({
        'sourcePath': 'src/Modules/Auth',
        'destinationPath': 'src/Modules/Identity',
      });
      expect(moveDirRes.isError, isFalse);
      expect(Directory('${tempDir.path}/src/Modules/Identity').existsSync(), isTrue);
      expect(File('${tempDir.path}/src/Modules/Identity/Account.cs').existsSync(), isTrue);

      // 5. Delete file
      final delFileRes = await deleteTool.execute({'path': 'src/Modules/Identity/Account.cs'});
      expect(delFileRes.isError, isFalse);
      expect(File('${tempDir.path}/src/Modules/Identity/Account.cs').existsSync(), isFalse);

      // 6. Delete directory recursively
      final delDirRes = await deleteTool.execute({'path': 'src/Modules', 'recursive': true});
      expect(delDirRes.isError, isFalse);
      expect(Directory('${tempDir.path}/src/Modules').existsSync(), isFalse);
    });

    test('FsWriteFileTool and FsReadFileTool with line numbers', () async {
      final writeTool = FsWriteFileTool(workingDirectory: tempDir.path);
      final readTool = FsReadFileTool(workingDirectory: tempDir.path);

      final writeRes = await writeTool.execute({
        'path': 'nested/test.txt',
        'content': 'Alpha\nBeta\nGamma\nDelta',
      });
      expect(writeRes.isError, isFalse);

      final readRes = await readTool.execute({
        'path': 'nested/test.txt',
        'startLine': 2,
        'endLine': 3,
      });
      expect(readRes.isError, isFalse);
      expect(readRes.content.first.text, contains('Beta'));
      expect(readRes.content.first.text, contains('Gamma'));
      expect(readRes.content.first.text, isNot(contains('Alpha')));
      expect(readRes.content.first.text, isNot(contains('Delta')));
    });

    test('FsReplaceTextTool surgical replacement', () async {
      final writeTool = FsWriteFileTool(workingDirectory: tempDir.path);
      final replaceTool = FsReplaceTextTool(workingDirectory: tempDir.path);

      await writeTool.execute({
        'path': 'MyApp.csproj',
        'content': '<Project>\n  <TargetFramework>net8.0</TargetFramework>\n</Project>',
      });

      final replaceRes = await replaceTool.execute({
        'path': 'MyApp.csproj',
        'search': '<TargetFramework>net8.0</TargetFramework>',
        'replace': '<TargetFramework>net9.0</TargetFramework>',
      });
      expect(replaceRes.isError, isFalse);

      final updated = File('${tempDir.path}/MyApp.csproj').readAsStringSync();
      expect(updated, contains('<TargetFramework>net9.0</TargetFramework>'));
    });

    test('FetchWebTool schema and invalid URL rejection', () async {
      final fetchTool = FetchWebTool(workingDirectory: tempDir.path);
      expect(fetchTool.name, 'fetch_web');
      expect(fetchTool.riskLevel, ToolRiskLevel.network);

      final errRes = await fetchTool.execute({'url': 'ftp://invalid-scheme.com'});
      expect(errRes.isError, isTrue);
      expect(errRes.content.first.text, contains('Only http:// and https:// are supported'));
    });

    test('FsReadFileTool and FsReplaceTextTool handle non-UTF-8 / Latin-1 files without error', () async {
      final readTool = FsReadFileTool(workingDirectory: tempDir.path);
      final replaceTool = FsReplaceTextTool(workingDirectory: tempDir.path);

      // Write a file containing Latin-1 / Windows-1252 bytes that are invalid UTF-8 sequences (e.g. 0xE4, 0xF6, 0xFC)
      final nonUtf8File = File('${tempDir.path}/legacy_header.h');
      nonUtf8File.writeAsBytesSync([
        0x2F, 0x2A, 0x20, 0xE4, 0xF6, 0xFC, 0x20, 0x2A, 0x2F, 0x0A, // /* äöü */\n
        0x23, 0x64, 0x65, 0x66, 0x69, 0x6E, 0x65, 0x20, 0x4D, 0x41, 0x58, 0x20, 0x31, 0x30, 0x30, 0x0A, // #define MAX 100\n
      ]);

      final readRes = await readTool.execute({'path': 'legacy_header.h'});
      expect(readRes.isError, isFalse);
      expect(readRes.content.first.text, contains('#define MAX 100'));

      final replaceRes = await replaceTool.execute({
        'path': 'legacy_header.h',
        'search': '#define MAX 100',
        'replace': '#define MAX 200',
      });
      expect(replaceRes.isError, isFalse);

      final readRes2 = await readTool.execute({'path': 'legacy_header.h'});
      expect(readRes2.isError, isFalse);
      expect(readRes2.content.first.text, contains('#define MAX 200'));
    });

    test('FsGrepTool searches substring, regex, filePattern, caseSensitive, contextLines, maxResults, and skips binaries/ignored dirs', () async {
      final grepTool = FsGrepTool(workingDirectory: tempDir.path);
      final writeTool = FsWriteFileTool(workingDirectory: tempDir.path);

      expect(grepTool.riskLevel, ToolRiskLevel.read);

      await writeTool.execute({
        'path': 'lib/app.dart',
        'content': 'void main() {\n  final greeting = "Hello World";\n  print(greeting);\n}',
      });
      await writeTool.execute({
        'path': 'lib/other.ts',
        'content': 'const msg = "hello world";\nconst count = 42;',
      });
      await writeTool.execute({
        'path': 'build/generated.dart',
        'content': 'final greeting = "Hello World";',
      });
      final binDir = Directory('${tempDir.path}/assets')..createSync(recursive: true);
      File('${binDir.path}/logo.png').writeAsBytesSync([0x89, 0x50, 0x4E, 0x47, 0x00, 0x48, 0x65, 0x6C, 0x6C, 0x6F]);

      // Case-insensitive substring across non-ignored files
      final r1 = await grepTool.execute({'pattern': 'hello world'});
      expect(r1.isError, isFalse);
      expect(r1.content.first.text, contains('lib/app.dart:2:'));
      expect(r1.content.first.text, contains('lib/other.ts:1:'));
      expect(r1.content.first.text, isNot(contains('build/generated.dart')));
      expect(r1.content.first.text, isNot(contains('logo.png')));

      // Case-sensitive search
      final rCase = await grepTool.execute({
        'pattern': 'Hello World',
        'caseSensitive': true,
      });
      expect(rCase.content.first.text, contains('lib/app.dart:2:'));
      expect(rCase.content.first.text, isNot(contains('lib/other.ts')));

      // filePattern filter + regex + contextLines
      final rRegex = await grepTool.execute({
        'pattern': r'count\s*=\s*\d+',
        'isRegex': true,
        'filePattern': '*.ts',
        'contextLines': 1,
      });
      expect(rRegex.isError, isFalse);
      expect(rRegex.content.first.text, contains('lib/other.ts:2: const count = 42;'));
      expect(rRegex.content.first.text, contains('lib/other.ts-1-'));

      // maxResults truncation notice
      await writeTool.execute({
        'path': 'lib/many.txt',
        'content': 'needle 1\nneedle 2\nneedle 3',
      });
      final rMax = await grepTool.execute({
        'pattern': 'needle',
        'maxResults': 2,
      });
      expect(rMax.isError, isFalse);
      expect(rMax.content.first.text, contains('Truncated after 2 matches'));
    });

    test('TerminalExecTool.resolveShellInvocation supports Windows, Linux, macOS, and custom paths', () {
      // Windows defaults to powershell
      final winDefault = TerminalExecTool.resolveShellInvocation(
        'Get-ChildItem',
        operatingSystem: 'windows',
      );
      expect(winDefault.executable, 'powershell.exe');
      expect(winDefault.arguments, ['-NoProfile', '-NonInteractive', '-Command', 'Get-ChildItem']);

      final winPwsh = TerminalExecTool.resolveShellInvocation(
        'ls',
        shell: 'pwsh',
        operatingSystem: 'windows',
      );
      expect(winPwsh.executable, 'pwsh');
      expect(winPwsh.arguments, ['-NoProfile', '-NonInteractive', '-Command', 'ls']);

      final winCmd = TerminalExecTool.resolveShellInvocation(
        'dir',
        shell: 'cmd',
        operatingSystem: 'windows',
      );
      expect(winCmd.executable, 'cmd.exe');
      expect(winCmd.arguments, ['/c', 'dir']);

      final winGitBash = TerminalExecTool.resolveShellInvocation(
        'ls -la',
        shell: 'git-bash',
        operatingSystem: 'windows',
        fileExists: (path) => path == r'C:\Program Files\Git\bin\bash.exe',
      );
      expect(winGitBash.executable, r'C:\Program Files\Git\bin\bash.exe');
      expect(winGitBash.arguments, ['-lc', 'ls -la']);

      // Linux defaults to bash, falls back to /bin/sh if bash missing
      final linuxBash = TerminalExecTool.resolveShellInvocation(
        'ls',
        operatingSystem: 'linux',
        fileExists: (path) => path == '/bin/bash',
      );
      expect(linuxBash.executable, '/bin/bash');
      expect(linuxBash.arguments, ['-lc', 'ls']);

      final linuxFallback = TerminalExecTool.resolveShellInvocation(
        'ls',
        shell: 'bash',
        operatingSystem: 'linux',
        fileExists: (_) => false,
      );
      expect(linuxFallback.executable, '/bin/sh');
      expect(linuxFallback.arguments, ['-c', 'ls']);

      // macOS defaults to zsh
      final macZsh = TerminalExecTool.resolveShellInvocation(
        'pwd',
        operatingSystem: 'macos',
        fileExists: (path) => path == '/bin/zsh',
      );
      expect(macZsh.executable, '/bin/zsh');
      expect(macZsh.arguments, ['-lc', 'pwd']);

      // Custom executable path
      final custom = TerminalExecTool.resolveShellInvocation(
        'echo hi',
        shell: '/usr/local/bin/fish',
        operatingSystem: 'linux',
      );
      expect(custom.executable, '/usr/local/bin/fish');
      expect(custom.arguments, ['-c', 'echo hi']);
    });
  });
}

