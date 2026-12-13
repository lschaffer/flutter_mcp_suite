import 'dart:io';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('Isolate-backed FsGrepTool & FsFindTool', () {
    late Directory tempRoot;

    setUp(() {
      tempRoot = Directory.systemTemp.createTempSync('coding_tools_fs_test_');
    });

    tearDown(() {
      if (tempRoot.existsSync()) {
        tempRoot.deleteSync(recursive: true);
      }
    });

    void writeTempFile(String relPath, String content) {
      final file = File(p.join(tempRoot.path, relPath));
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    test(
      'FsGrepTool prunes agent, VCS, IDE, and build directories while finding source matches',
      () async {
        writeTempFile('lib/main.dart', 'final needle = "MATCH_ME";\n');

        const ignoredDirs = [
          '.thiescoder/sessions',
          '.tealkit',
          '.tealkitcoder',
          '.git',
          '.svn',
          '.hg',
          '.vscode',
          '.vs',
          '.settings',
          '.pdm',
          '.trash',
          '.angular',
          '.next',
          '.nuxt',
          'node_modules',
          'build',
          'dist',
          '__pycache__',
          '.venv',
          'venv',
          'packages',
          '.gradle',
          'target',
        ];
        for (final dir in ignoredDirs) {
          writeTempFile('$dir/archive.json', '{"needle": "MATCH_ME"}');
        }

        final grepTool = FsGrepTool(workingDirectory: tempRoot.path);
        final res = await grepTool.execute({'pattern': 'MATCH_ME'});

        expect(res.isError, isFalse);
        expect(res.text, contains('lib/main.dart:1:'));
        for (final dir in ignoredDirs) {
          expect(res.text, isNot(contains(dir)));
        }

        // Explicitly targeting an ignored directory must still search inside it.
        final targeted = await grepTool.execute({
          'pattern': 'MATCH_ME',
          'directory': '.thiescoder',
        });
        expect(targeted.isError, isFalse);
        expect(targeted.text, contains('.thiescoder/sessions/archive.json:1:'));
      },
    );

    test(
      'FsGrepTool skips files exceeding maxFileSizeBytes and binary extensions',
      () async {
        writeTempFile('lib/small.dart', 'const token = "FIND_TOKEN";\n');
        writeTempFile(
          'lib/huge.txt',
          '${'A' * 2048}\nFIND_TOKEN\n',
        );

        const skippedBinaryExts = [
          '.docx',
          '.xlsx',
          '.pptx',
          '.lib',
          '.pdb',
          '.hex',
          '.elf',
          '.vsix',
          '.msix',
        ];
        for (final ext in skippedBinaryExts) {
          writeTempFile('assets/artifact$ext', 'FIND_TOKEN binary stub');
        }

        final grepTool = FsGrepTool(
          workingDirectory: tempRoot.path,
          maxFileSizeBytes: 1024,
        );
        final res = await grepTool.execute({'pattern': 'FIND_TOKEN'});

        expect(res.isError, isFalse);
        expect(res.text, contains('lib/small.dart:1:'));
        expect(res.text, isNot(contains('lib/huge.txt')));
        for (final ext in skippedBinaryExts) {
          expect(res.text, isNot(contains('artifact$ext')));
        }
      },
    );

    test(
      'FsGrepTool truncates long lines and enforces maxResults and maxOutputChars',
      () async {
        final longLine = 'prefix_${'x' * 700}_NEEDLE_suffix';
        writeTempFile('lib/long.txt', '$longLine\n');

        final lineCapTool = FsGrepTool(
          workingDirectory: tempRoot.path,
          maxLineLength: 100,
        );
        final longRes = await lineCapTool.execute({'pattern': 'NEEDLE'});
        expect(longRes.isError, isFalse);
        expect(
          longRes.text,
          contains('… [truncated, ${longLine.length} chars]'),
        );

        final manyLines = List.generate(
          20,
          (i) => 'line_$i MULTI_HIT_${'y' * 20}',
        ).join('\n');
        writeTempFile('lib/many.txt', manyLines);

        final maxResTool = FsGrepTool(workingDirectory: tempRoot.path);
        final cappedByResults = await maxResTool.execute({
          'pattern': 'MULTI_HIT',
          'maxResults': 3,
        });
        expect(cappedByResults.isError, isFalse);
        expect(
          cappedByResults.text,
          contains('[Truncated after 3 matches'),
        );

        final outputCapTool = FsGrepTool(
          workingDirectory: tempRoot.path,
          maxOutputChars: 120,
        );
        final cappedByChars = await outputCapTool.execute({
          'pattern': 'MULTI_HIT',
          'maxResults': 50,
        });
        expect(cappedByChars.isError, isFalse);
        expect(
          cappedByChars.text,
          contains('[Truncated at 120 chars output cap'),
        );
      },
    );

    test(
      'FsFindTool prunes ignored directories before descending, supports explicit directory targeting, and respects maxResults',
      () async {
        writeTempFile('lib/a.dart', '// a');
        writeTempFile('lib/b.dart', '// b');
        writeTempFile('lib/c.dart', '// c');
        writeTempFile('.thiescoder/sessions/s1.dart', '// ignored');
        writeTempFile('.vscode/settings.dart', '// ignored');
        writeTempFile('.angular/cache.dart', '// ignored');
        writeTempFile('node_modules/pkg/index.dart', '// ignored');
        writeTempFile('build/out.dart', '// ignored');

        final findTool = FsFindTool(workingDirectory: tempRoot.path);
        final allRes = await findTool.execute({'pattern': '*.dart'});
        expect(allRes.isError, isFalse);
        expect(allRes.text, contains('lib/a.dart'));
        expect(allRes.text, contains('lib/b.dart'));
        expect(allRes.text, contains('lib/c.dart'));
        expect(allRes.text, isNot(contains('.thiescoder')));
        expect(allRes.text, isNot(contains('.vscode')));
        expect(allRes.text, isNot(contains('.angular')));
        expect(allRes.text, isNot(contains('node_modules')));
        expect(allRes.text, isNot(contains('build/out.dart')));

        final cappedRes = await findTool.execute({
          'pattern': '*.dart',
          'maxResults': 2,
        });
        expect(cappedRes.text, contains('Found 2 matches:'));
        expect(cappedRes.text, contains('[Truncated after 2 matches'));

        final targetedRes = await findTool.execute({
          'pattern': '*.dart',
          'directory': '.thiescoder',
        });
        expect(targetedRes.text, contains('.thiescoder/sessions/s1.dart'));
      },
    );

    test(
      'CodingTools.createAll forwards ignoreDirs and extraIgnoreDirs to FsFindTool and FsGrepTool',
      () async {
        writeTempFile('lib/keep.dart', 'SHARED_KEY');
        writeTempFile('custom_skip/secret.dart', 'SHARED_KEY');

        final tools = CodingTools.createAll(
          workingDirectory: tempRoot.path,
          extraIgnoreDirs: {'custom_skip'},
        );
        final findTool = tools.whereType<FsFindTool>().single;
        final grepTool = tools.whereType<FsGrepTool>().single;

        final findRes = await findTool.execute({'pattern': '*.dart'});
        expect(findRes.text, contains('lib/keep.dart'));
        expect(findRes.text, isNot(contains('custom_skip')));

        final grepRes = await grepTool.execute({'pattern': 'SHARED_KEY'});
        expect(grepRes.text, contains('lib/keep.dart'));
        expect(grepRes.text, isNot(contains('custom_skip')));

        // Custom ignoreDirs override replaces defaults cleanly.
        writeTempFile('dist/bundle.dart', 'DIST_KEY');
        final customTools = CodingTools.createAll(
          workingDirectory: tempRoot.path,
          ignoreDirs: {'custom_skip'},
        );
        final customGrep = customTools.whereType<FsGrepTool>().single;
        final distRes = await customGrep.execute({'pattern': 'DIST_KEY'});
        expect(distRes.text, contains('dist/bundle.dart'));
      },
    );
  });
}
