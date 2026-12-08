import 'dart:typed_data';

Future<Uint8List?> readCachedArtworkFromDisk(
  String cacheFileName, {
  String? customCacheDir,
}) async =>
    null;

Future<void> writeCachedArtworkToDisk(
  String cacheFileName,
  Uint8List bytes, {
  String? customCacheDir,
}) async {}

Future<Uint8List?> readLocalArtworkFile(String filePath) async => null;

Future<void> clearDiskArtworkCache({String? customCacheDir}) async {}
