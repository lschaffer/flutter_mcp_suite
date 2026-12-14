import 'dart:io';

/// Native `dart:io` filesystem helpers for session log rotation.
int? fileLengthIfExistsSync(String path) {
  try {
    final file = File(path);
    if (file.existsSync()) return file.lengthSync();
  } catch (_) {}
  return null;
}

/// Ensures [dirPath] exists on disk.
void ensureDirectorySync(String dirPath) {
  final dir = Directory(dirPath);
  if (!dir.existsSync()) {
    dir.createSync(recursive: true);
  }
}
