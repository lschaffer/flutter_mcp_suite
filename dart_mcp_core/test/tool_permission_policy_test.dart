import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:test/test.dart';

void main() {
  group('ToolRiskLevel.delete & risk inference', () {
    test('FsDeleteTool uses ToolRiskLevel.delete while write tools stay write', () {
      expect(FsDeleteTool().riskLevel, ToolRiskLevel.delete);
      expect(FsWriteFileTool().riskLevel, ToolRiskLevel.write);
      expect(FsReplaceTextTool().riskLevel, ToolRiskLevel.write);
      expect(FsCreateDirTool().riskLevel, ToolRiskLevel.write);
      expect(FsMoveTool().riskLevel, ToolRiskLevel.write);
      expect(TerminalExecTool().riskLevel, ToolRiskLevel.execute);
      expect(FetchWebTool().riskLevel, ToolRiskLevel.network);
      expect(FsReadFileTool().riskLevel, ToolRiskLevel.read);
    });

    test('inferRiskLevel classifies delete/remove tools separately from write/execute', () {
      expect(
        ToolPermissionPolicy.inferRiskLevel('fs_delete'),
        ToolRiskLevel.delete,
      );
      expect(
        ToolPermissionPolicy.inferRiskLevel('fs_delete_file'),
        ToolRiskLevel.delete,
      );
      expect(
        ToolPermissionPolicy.inferRiskLevel('remove_directory'),
        ToolRiskLevel.delete,
      );
      expect(
        ToolPermissionPolicy.inferRiskLevel('unlink_asset'),
        ToolRiskLevel.delete,
      );
      expect(
        ToolPermissionPolicy.inferRiskLevel('fs_write_file'),
        ToolRiskLevel.write,
      );
      expect(
        ToolPermissionPolicy.inferRiskLevel('fs_replace_text'),
        ToolRiskLevel.write,
      );
      expect(
        ToolPermissionPolicy.inferRiskLevel('fs_patch_file'),
        ToolRiskLevel.write,
      );
      expect(
        ToolPermissionPolicy.inferRiskLevel('fs_create_dir'),
        ToolRiskLevel.write,
      );
      expect(
        ToolPermissionPolicy.inferRiskLevel('terminal_exec'),
        ToolRiskLevel.execute,
      );
    });
  });

  group('ToolPermissionPolicy modes & path containment', () {
    test('PermissionMode.ask auto-approves read & network; prompts write, delete, execute', () {
      const policy = ToolPermissionPolicy(mode: PermissionMode.ask);
      const roots = ['/workspace/proj'];

      expect(
        policy.shouldAutoApprove(
          'fs_read_file',
          {'path': 'lib/main.dart'},
          ToolRiskLevel.read,
          allowedProjectRoots: roots,
        ),
        isTrue,
      );
      expect(
        policy.shouldAutoApprove(
          'fetch_web',
          {'url': 'https://example.com'},
          ToolRiskLevel.network,
          allowedProjectRoots: roots,
        ),
        isTrue,
      );
      expect(
        policy.shouldAutoApprove(
          'fs_write_file',
          {'path': 'lib/main.dart'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
      expect(
        policy.shouldAutoApprove(
          'fs_delete_file',
          {'path': 'lib/main.dart'},
          ToolRiskLevel.delete,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
      expect(
        policy.shouldAutoApprove(
          'terminal_exec',
          {'command': 'dart test'},
          ToolRiskLevel.execute,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
    });

    test('PermissionMode.acceptEdits auto-approves writes strictly inside POSIX allowedProjectRoots', () {
      const policy = ToolPermissionPolicy(mode: PermissionMode.acceptEdits);
      const roots = ['/workspace/proj'];

      expect(
        policy.shouldAutoApprove(
          'fs_write_file',
          {'path': 'lib/app.dart', 'content': 'void main() {}'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isTrue,
      );
      expect(
        policy.shouldAutoApprove(
          'fs_replace_text',
          {'file': '/workspace/proj/src/a.dart'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isTrue,
      );
      expect(
        policy.shouldAutoApprove(
          'fs_patch_file',
          {'filePath': './test/widget_test.dart'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isTrue,
      );
      expect(
        policy.shouldAutoApprove(
          'fs_move',
          {
            'sourcePath': 'lib/old.dart',
            'destination': 'lib/new.dart',
          },
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isTrue,
      );
      expect(
        policy.shouldAutoApprove(
          'fs_create_dir',
          {'path': '.'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isTrue,
      );
    });

    test('PermissionMode.acceptEdits supports Windows drive paths and case/separator handling', () {
      const policy = ToolPermissionPolicy(mode: PermissionMode.acceptEdits);
      const roots = [r'C:\Users\dev\repo'];

      expect(
        policy.shouldAutoApprove(
          'fs_write_file',
          {'path': r'lib\src\feature.dart'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isTrue,
      );
      expect(
        policy.shouldAutoApprove(
          'fs_replace_text',
          {'path': r'C:\Users\dev\repo\README.md'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isTrue,
      );
      expect(
        policy.shouldAutoApprove(
          'fs_write_file',
          {'path': r'..\escape.txt'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
      expect(
        policy.shouldAutoApprove(
          'fs_write_file',
          {'path': r'D:\other\secret.txt'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
    });

    test('PermissionMode.acceptEdits rejects path traversal, outside roots, prefix collisions, and missing paths', () {
      const policy = ToolPermissionPolicy(mode: PermissionMode.acceptEdits);
      const roots = ['/workspace/proj'];

      // Path traversal with POSIX or backslash separators
      expect(
        policy.shouldAutoApprove(
          'fs_write_file',
          {'path': '../escape.txt'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
      expect(
        policy.shouldAutoApprove(
          'fs_replace_text',
          {'path': 'sub/../../escape.txt'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
      expect(
        policy.shouldAutoApprove(
          'fs_write_file',
          {'path': r'..\escape.txt'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
      // Sibling prefix collision (/workspace/proj vs /workspace/proj_other)
      expect(
        policy.shouldAutoApprove(
          'fs_write_file',
          {'path': '/workspace/proj_other/hack.dart'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
      // Absolute outside path
      expect(
        policy.shouldAutoApprove(
          'fs_write_file',
          {'path': '/etc/passwd'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
      // Move with destination outside workspace
      expect(
        policy.shouldAutoApprove(
          'fs_move',
          {
            'source': 'lib/a.dart',
            'destination': '../outside/a.dart',
          },
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
      // Empty allowedProjectRoots
      expect(
        policy.shouldAutoApprove(
          'fs_write_file',
          {'path': 'lib/a.dart'},
          ToolRiskLevel.write,
          allowedProjectRoots: const [],
        ),
        isFalse,
      );
      // Missing or empty path argument
      expect(
        policy.shouldAutoApprove(
          'fs_write_file',
          {'content': 'no path'},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
      expect(
        policy.shouldAutoApprove(
          'fs_write_file',
          {'path': '   '},
          ToolRiskLevel.write,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
    });

    test('PermissionMode.acceptEdits always prompts for fs_delete_file and terminal_exec', () {
      const policy = ToolPermissionPolicy(
        mode: PermissionMode.acceptEdits,
        autoApproveDelete: true,
        autoApproveExecute: true,
      );
      const roots = ['/workspace/proj'];

      expect(
        policy.shouldAutoApprove(
          'fs_delete_file',
          {'path': 'lib/temp.dart'},
          ToolRiskLevel.delete,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
      expect(
        policy.shouldAutoApprove(
          'fs_delete',
          {'path': '/workspace/proj/lib/temp.dart'},
          ToolRiskLevel.delete,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
      expect(
        policy.shouldAutoApprove(
          'terminal_exec',
          {'command': 'rm -rf build'},
          ToolRiskLevel.execute,
          allowedProjectRoots: roots,
        ),
        isFalse,
      );
    });

    test('PermissionMode.fullAuto auto-approves read/write/execute/network and gates delete via autoApproveDelete', () {
      const safeFullAuto = ToolPermissionPolicy(
        mode: PermissionMode.fullAuto,
        autoApproveDelete: false,
      );
      const unrestrictedFullAuto = ToolPermissionPolicy(
        mode: PermissionMode.fullAuto,
        autoApproveDelete: true,
      );

      expect(
        safeFullAuto.shouldAutoApprove(
          'terminal_exec',
          {'command': 'dart test'},
          ToolRiskLevel.execute,
        ),
        isTrue,
      );
      expect(
        safeFullAuto.shouldAutoApprove(
          'fs_write_file',
          {'path': '/anywhere/file.txt'},
          ToolRiskLevel.write,
        ),
        isTrue,
      );
      expect(
        safeFullAuto.shouldAutoApprove(
          'fs_delete_file',
          {'path': '/workspace/file.txt'},
          ToolRiskLevel.delete,
        ),
        isFalse,
      );
      expect(
        unrestrictedFullAuto.shouldAutoApprove(
          'fs_delete_file',
          {'path': '/workspace/file.txt'},
          ToolRiskLevel.delete,
        ),
        isTrue,
      );
    });
  });

  group('ToolPermissionPolicy YAML & JSON serialization & legacy compat', () {
    test('YAML and JSON round-trip all PermissionMode variants and autoApproveDelete', () {
      const original = ToolPermissionPolicy(
        mode: PermissionMode.acceptEdits,
        autoApproveRead: true,
        autoApproveWrite: false,
        autoApproveDelete: false,
        autoApproveExecute: false,
        autoApproveNetwork: true,
      );

      final fromYaml = ToolPermissionPolicy.fromYaml(original.toYaml());
      expect(fromYaml, equals(original));

      final fromJson = ToolPermissionPolicy.fromJson(original.toJson());
      expect(fromJson, equals(original));

      expect(PermissionMode.tryParse('accept_edits'), PermissionMode.acceptEdits);
      expect(PermissionMode.tryParse('acceptEdits'), PermissionMode.acceptEdits);
      expect(PermissionMode.tryParse('full_auto'), PermissionMode.fullAuto);
      expect(PermissionMode.tryParse('fullAuto'), PermissionMode.fullAuto);
    });

    test('preserves backward compatibility with legacy permissions.yaml without mode or delete keys', () {
      const legacyDefaultYaml = '''
# TealKit Human-in-the-Loop Tool Permissions
auto_approve_read: true
auto_approve_write: false
auto_approve_execute: false
auto_approve_network: true
''';
      final defaultPolicy = ToolPermissionPolicy.fromYaml(legacyDefaultYaml);
      expect(defaultPolicy.mode, PermissionMode.ask);
      expect(defaultPolicy.autoApproveRead, isTrue);
      expect(defaultPolicy.autoApproveWrite, isFalse);
      expect(defaultPolicy.autoApproveDelete, isFalse);
      expect(defaultPolicy.autoApproveExecute, isFalse);
      expect(defaultPolicy.autoApproveNetwork, isTrue);

      const legacyWriteEnabledYaml = '''
auto_approve_read: true
auto_approve_write: true
auto_approve_execute: false
auto_approve_network: false
''';
      final customPolicy = ToolPermissionPolicy.fromYaml(legacyWriteEnabledYaml);
      expect(customPolicy.mode, PermissionMode.custom);
      expect(customPolicy.autoApproveWrite, isTrue);
      expect(customPolicy.autoApproveDelete, isFalse);
      expect(customPolicy.autoApproveNetwork, isFalse);
      expect(
        customPolicy.shouldAutoApprove(
          'fs_write_file',
          {'path': 'a.dart'},
          ToolRiskLevel.write,
        ),
        isTrue,
      );
      expect(
        customPolicy.shouldAutoApprove(
          'fs_delete_file',
          {'path': 'a.dart'},
          ToolRiskLevel.delete,
        ),
        isFalse,
      );
    });
  });
}
