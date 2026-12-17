import 'dart:io';

/// Deletes [filePath] only if its resolved real path resides inside [rootDir].
Future<void> deleteOwnedDownloadFile(Directory rootDir, String filePath) async {
  try {
    final root = await rootDir.resolveSymbolicLinks();
    final file = File(filePath);
    if (await FileSystemEntity.type(filePath, followLinks: false) ==
        FileSystemEntityType.notFound) {
      return;
    }
    final resolved = await file.resolveSymbolicLinks();
    final normalizedRoot = root.replaceAll('\\', '/').toLowerCase();
    final normalized = resolved.replaceAll('\\', '/').toLowerCase();
    if (normalized != normalizedRoot &&
        !normalized.startsWith('$normalizedRoot/')) {
      return;
    }
    await file.delete();
    if (await file.exists()) {
      throw FileSystemException('Download file deletion incomplete', filePath);
    }
  } on ArgumentError catch (_) {
    // Invalid persisted paths do not authorize a file deletion.
  }
}
