import 'dart:async';
import 'dart:io';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui_mcp_core/flutter_ui_mcp_core.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryStorageDelegate extends McpPlaygroundStorageDelegate {
  @override
  Future<LlmConfig?> loadLlmConfig() async => null;

  @override
  Future<void> saveLlmConfig(LlmConfig config) async {}

  @override
  Future<({List<LlmConfig> configs, String? selectedId})?>
      loadLlmConfigs() async => null;

  @override
  Future<void> saveLlmConfigs(
    List<LlmConfig> configs, {
    String? selectedId,
  }) async {}

  @override
  Future<List<McpServerConfig>> loadServers() async => const [];

  @override
  Future<void> saveServers(List<McpServerConfig> servers) async {}

  @override
  Future<List<SavedPlaygroundSetup>> loadSetups() async => const [];

  @override
  Future<void> saveSetups(List<SavedPlaygroundSetup> setups) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Todo #27: ToolPermissionSettings & HITL UI', () {
    test('ToolPermissionSettings loads legacy permissions.yaml and persists acceptEdits + delete', () {
      final tempDir = Directory.systemTemp.createTempSync('hitl_perm_test_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final yamlPath = p.join(tempDir.path, 'permissions.yaml');
      File(yamlPath).writeAsStringSync('''
# Legacy permissions
auto_approve_read: true
auto_approve_write: true
auto_approve_execute: false
auto_approve_network: true
''');

      final loadedLegacy = ToolPermissionSettings.load(yamlPath);
      expect(loadedLegacy.mode, PermissionMode.custom);
      expect(loadedLegacy.autoApproveWrite, isTrue);
      expect(loadedLegacy.autoApproveDelete, isFalse);
      expect(loadedLegacy.isAutoApproved(ToolRiskLevel.delete), isFalse);

      loadedLegacy.mode = PermissionMode.acceptEdits;
      loadedLegacy.save(yamlPath);

      final reloaded = ToolPermissionSettings.load(yamlPath);
      expect(reloaded.mode, PermissionMode.acceptEdits);
      expect(
        reloaded.shouldAutoApprove(
          'fs_write_file',
          {'path': 'lib/main.dart'},
          allowedProjectRoots: [tempDir.path],
        ),
        isTrue,
      );
      expect(
        reloaded.shouldAutoApprove(
          'fs_write_file',
          {'path': '../escape.dart'},
          allowedProjectRoots: [tempDir.path],
        ),
        isFalse,
      );
      expect(
        reloaded.shouldAutoApprove(
          'fs_delete_file',
          {'path': 'lib/main.dart'},
          allowedProjectRoots: [tempDir.path],
        ),
        isFalse,
      );
    });

    test('PlaygroundController propagates workspaceDirectory to allowedProjectRoots', () {
      SharedPreferences.setMockInitialValues({});
      final controller = PlaygroundController(
        storageDelegate: _InMemoryStorageDelegate(),
      );

      controller.workspaceDirectory = r'C:\projects\demo';
      controller.permissions = ToolPermissionSettings(
        mode: PermissionMode.acceptEdits,
      );

      expect(controller.allowedProjectRoots, equals([r'C:\projects\demo']));
      expect(
        controller.permissions.shouldAutoApprove(
          'fs_write_file',
          {'path': r'lib\app.dart'},
          allowedProjectRoots: controller.allowedProjectRoots,
        ),
        isTrue,
      );
      expect(
        controller.permissions.shouldAutoApprove(
          'fs_write_file',
          {'path': r'..\outside.dart'},
          allowedProjectRoots: controller.allowedProjectRoots,
        ),
        isFalse,
      );
      expect(
        controller.permissions.shouldAutoApprove(
          'fs_delete',
          {'path': r'lib\app.dart'},
          allowedProjectRoots: controller.allowedProjectRoots,
        ),
        isFalse,
      );
    });

    testWidgets(
      'PendingToolApprovalCard offers Accept Edits in Workspace for write tools and emits decision',
      (tester) async {
        ToolApprovalDecision? chosen;
        final approval = PendingToolApproval(
          id: 'req-write-1',
          toolName: 'fs_write_file',
          arguments: {'path': 'lib/main.dart', 'content': '// hi'},
          riskLevel: ToolRiskLevel.write,
          completer: Completer<ToolApprovalDecision>(),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: PendingToolApprovalCard(
                  approval: approval,
                  showAcceptEditsInWorkspace: true,
                  onDecision: (d) => chosen = d,
                ),
              ),
            ),
          ),
        );

        expect(find.text('WRITE'), findsOneWidget);
        expect(find.text('Accept Edits in Workspace'), findsOneWidget);

        await tester.tap(find.text('Accept Edits in Workspace'));
        await tester.pump();
        expect(chosen, equals(ToolApprovalDecision.acceptEditsInWorkspace));
      },
    );

    testWidgets(
      'PendingToolApprovalCard renders DELETE badge without Accept Edits in Workspace button',
      (tester) async {
        final approval = PendingToolApproval(
          id: 'req-delete-1',
          toolName: 'fs_delete',
          arguments: {'path': 'lib/obsolete.dart'},
          riskLevel: ToolRiskLevel.delete,
          completer: Completer<ToolApprovalDecision>(),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: PendingToolApprovalCard(
                  approval: approval,
                  showAcceptEditsInWorkspace: true,
                  onDecision: (_) {},
                ),
              ),
            ),
          ),
        );

        expect(find.text('DELETE'), findsOneWidget);
        expect(find.text('Accept Edits in Workspace'), findsNothing);
      },
    );
  });
}
