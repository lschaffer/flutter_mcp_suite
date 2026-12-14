/// Stub filesystem helpers for platforms without `dart:io` (Web / WASM).
int? fileLengthIfExistsSync(String path) => null;

void ensureDirectorySync(String dirPath) {}
