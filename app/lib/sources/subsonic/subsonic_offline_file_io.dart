import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<Directory> _resolveDir(String subDir, String? customRootDir) async {
  if (customRootDir != null && customRootDir.isNotEmpty) {
    final dir = Directory(p.join(customRootDir, subDir));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }
  try {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, subDir));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  } catch (_) {
    final dir = Directory(p.join(Directory.systemTemp.path, 'ultrapod_$subDir'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }
}

Future<String> writeOfflineAudioFile({
  required String subDir,
  required String fileName,
  required Uint8List bytes,
  String? customRootDir,
}) async {
  final dir = await _resolveDir(subDir, customRootDir);
  final file = File(p.join(dir.path, fileName));
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

Future<bool> offlineAudioFileExists(String path) async {
  if (path.isEmpty) return false;
  if (path.startsWith('data:')) return true;
  try {
    return await File(path).exists();
  } catch (_) {
    return false;
  }
}

Future<void> clearOfflineAudioDir({
  required String subDir,
  String? customRootDir,
}) async {
  try {
    final dir = await _resolveDir(subDir, customRootDir);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  } catch (_) {}
}
