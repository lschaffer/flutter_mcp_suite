import 'dart:typed_data';
import 'dart:ui' show Rect;

/// Web / WASM stub platform helpers without `dart:io`, `path_provider`, or `share_plus`.
String get platformOperatingSystem => 'web';

bool get isMobilePlatform => false;
bool get isWindowsPlatform => false;
bool get isMacOSPlatform => false;
bool get isLinuxPlatform => false;
bool get isAndroidPlatform => false;
bool get isIOSPlatform => false;

String? platformEnvVar(String key) => null;

bool directoryExistsSync(String path) => false;

bool isWritableDirectorySync(String dirPath) => false;

String? readTextFileSync(String path) => null;

void writeTextFileSync(
  String path,
  String content, {
  bool createParent = false,
}) {}

Future<void> writeBytesFile(String path, List<int> bytes) async {}

String currentWorkingDirectoryPath() => '';

Future<String> resolveDefaultExportDirectory(
  String? workspaceDirectory,
) async => '';

Future<void> openOrShareExportedFile({
  required String savedPath,
  required String fileName,
  required String mimeType,
  required Uint8List bytes,
  Rect? sharePositionOrigin,
}) async {}

/// Web/WASM targets have no filesystem directory for [FileTokenStore].
Future<String?> resolveAppAuthDirectory() async => null;
