import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<Directory> _resolveSkinsDir() async {
  final base = await getApplicationSupportDirectory();
  final dir = Directory(p.join(base.path, 'skins'));
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  return dir;
}

String _sanitizeId(String skinId) {
  final cleaned = skinId.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  return cleaned.isEmpty ? 'custom_skin' : cleaned;
}

Future<void> persistUpskinFile(String skinId, Uint8List zipBytes) async {
  try {
    final dir = await _resolveSkinsDir();
    final target = File(p.join(dir.path, '${_sanitizeId(skinId)}.upskin'));
    await target.writeAsBytes(zipBytes, flush: true);
  } catch (_) {
    // 测试环境或受限沙盒无目录权限时静默跳过持久化
  }
}

Future<List<Uint8List>> loadPersistedUpskinFiles() async {
  try {
    final dir = await _resolveSkinsDir();
    final entities = await dir.list().toList();
    entities.sort((a, b) => a.path.compareTo(b.path));
    final result = <Uint8List>[];
    for (final entity in entities) {
      if (entity is File &&
          (entity.path.toLowerCase().endsWith('.upskin') ||
              entity.path.toLowerCase().endsWith('.zip'))) {
        result.add(await entity.readAsBytes());
      }
    }
    return result;
  } catch (_) {
    return const [];
  }
}

Future<void> deletePersistedUpskinFile(String skinId) async {
  try {
    final dir = await _resolveSkinsDir();
    final target = File(p.join(dir.path, '${_sanitizeId(skinId)}.upskin'));
    if (await target.exists()) {
      await target.delete();
    }
  } catch (_) {}
}

Future<Uint8List?> readLocalFileBytes(String path) async {
  try {
    final file = File(path);
    if (await file.exists()) {
      return await file.readAsBytes();
    }
  } catch (_) {}
  return null;
}
