import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<Directory> _resolveCacheDir(String? customCacheDir) async {
  if (customCacheDir != null && customCacheDir.isNotEmpty) {
    final dir = Directory(customCacheDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }
  try {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'artwork_cache_v1'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  } catch (_) {
    final dir = Directory(p.join(Directory.systemTemp.path, 'ultrapod_artwork_cache'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }
}

Future<Uint8List?> readCachedArtworkFromDisk(
  String cacheFileName, {
  String? customCacheDir,
}) async {
  try {
    final dir = await _resolveCacheDir(customCacheDir);
    final file = File(p.join(dir.path, cacheFileName));
    if (await file.exists()) {
      final bytes = await file.readAsBytes();
      if (bytes.isNotEmpty) return bytes;
    }
  } catch (_) {}
  return null;
}

Future<void> writeCachedArtworkToDisk(
  String cacheFileName,
  Uint8List bytes, {
  String? customCacheDir,
}) async {
  if (bytes.isEmpty) return;
  try {
    final dir = await _resolveCacheDir(customCacheDir);
    final file = File(p.join(dir.path, cacheFileName));
    await file.writeAsBytes(bytes, flush: true);
  } catch (_) {}
}

Future<Uint8List?> readLocalArtworkFile(String filePath) async {
  try {
    final normalized = filePath.startsWith('file://')
        ? Uri.parse(filePath).toFilePath()
        : filePath;
    final file = File(normalized);
    if (await file.exists()) {
      final bytes = await file.readAsBytes();
      if (bytes.isNotEmpty) return bytes;
    }
  } catch (_) {}
  return null;
}

Future<void> clearDiskArtworkCache({String? customCacheDir}) async {
  try {
    final dir = await _resolveCacheDir(customCacheDir);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  } catch (_) {}
}
