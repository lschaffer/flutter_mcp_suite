import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Native (`dart:io`) platform helpers.
String get platformOperatingSystem => Platform.operatingSystem;

bool get isMobilePlatform => Platform.isAndroid || Platform.isIOS;
bool get isWindowsPlatform => Platform.isWindows;
bool get isMacOSPlatform => Platform.isMacOS;
bool get isLinuxPlatform => Platform.isLinux;
bool get isAndroidPlatform => Platform.isAndroid;
bool get isIOSPlatform => Platform.isIOS;

String? platformEnvVar(String key) {
  try {
    return Platform.environment[key];
  } catch (_) {
    return null;
  }
}

bool directoryExistsSync(String path) {
  try {
    return path.isNotEmpty && Directory(path).existsSync();
  } catch (_) {
    return false;
  }
}

bool isWritableDirectorySync(String dirPath) {
  try {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return false;
    final probe = File(
      p.join(dirPath, '.export_probe_${DateTime.now().microsecondsSinceEpoch}'),
    );
    probe.writeAsBytesSync(const []);
    probe.deleteSync();
    return true;
  } catch (_) {
    return false;
  }
}

String? readTextFileSync(String path) {
  try {
    final file = File(path);
    if (!file.existsSync()) return null;
    return file.readAsStringSync();
  } catch (_) {
    return null;
  }
}

void writeTextFileSync(
  String path,
  String content, {
  bool createParent = false,
}) {
  final file = File(path);
  if (createParent) {
    file.parent.createSync(recursive: true);
  }
  file.writeAsStringSync(content);
}

Future<void> writeBytesFile(String path, List<int> bytes) async {
  await File(path).writeAsBytes(bytes);
}

String currentWorkingDirectoryPath() {
  try {
    return Directory.current.path;
  } catch (_) {
    return '';
  }
}

Future<String> resolveDefaultExportDirectory(
  String? workspaceDirectory,
) async {
  if (workspaceDirectory != null &&
      workspaceDirectory.isNotEmpty &&
      isWritableDirectorySync(workspaceDirectory)) {
    return workspaceDirectory;
  }

  try {
    if (Platform.isAndroid) {
      const publicDocs = '/storage/emulated/0/Documents';
      if (isWritableDirectorySync(publicDocs)) return publicDocs;
      final extDir = await getExternalStorageDirectory();
      if (extDir != null && extDir.existsSync()) return extDir.path;
      final appDocs = await getApplicationDocumentsDirectory();
      return appDocs.path;
    }

    if (Platform.isIOS) {
      final appDocs = await getApplicationDocumentsDirectory();
      return appDocs.path;
    }

    if (Platform.isWindows) {
      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile != null) {
        final docs = p.join(userProfile, 'Documents');
        if (Directory(docs).existsSync()) return docs;
        final downloads = p.join(userProfile, 'Downloads');
        if (Directory(downloads).existsSync()) return downloads;
      }
      final appDocs = await getApplicationDocumentsDirectory();
      return appDocs.path;
    }

    if (Platform.isMacOS || Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home != null) {
        final docs = p.join(home, 'Documents');
        if (isWritableDirectorySync(docs)) return docs;
      }
      final appDocs = await getApplicationDocumentsDirectory();
      return appDocs.path;
    }
  } catch (_) {}

  return Directory.current.path;
}

Future<void> openOrShareExportedFile({
  required String savedPath,
  required String fileName,
  required String mimeType,
  required Uint8List bytes,
  Rect? sharePositionOrigin,
}) async {
  if (Platform.isAndroid || Platform.isIOS) {
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            bytes,
            name: fileName,
            mimeType: mimeType,
          ),
        ],
        text: fileName,
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  } else if (Platform.isWindows) {
    await Process.run('cmd.exe', ['/c', 'start', '', savedPath]);
  } else if (Platform.isMacOS) {
    await Process.run('open', [savedPath]);
  } else {
    await Process.run('xdg-open', [savedPath]);
  }
}

/// Resolves the persistent OAuth token storage directory on native platforms.
///
/// Desktop targets check `TEALKIT_AUTH_DIR` then `~/.tealkit/auth` so tokens
/// stay aligned with the CLI, falling back to [getApplicationSupportDirectory].
/// Mobile targets store tokens under `<ApplicationSupportDirectory>/auth`.
Future<String?> resolveAppAuthDirectory() async {
  try {
    if (Platform.isAndroid || Platform.isIOS) {
      final supportDir = await getApplicationSupportDirectory();
      return p.join(supportDir.path, 'auth');
    }
    final envDir = Platform.environment['TEALKIT_AUTH_DIR'];
    if (envDir != null && envDir.trim().isNotEmpty) {
      return envDir.trim();
    }
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home != null && home.trim().isNotEmpty) {
      return p.join(home.trim(), '.tealkit', 'auth');
    }
    final supportDir = await getApplicationSupportDirectory();
    return p.join(supportDir.path, 'auth');
  } catch (_) {
    return null;
  }
}
