import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<String> prepareNewMemoFilePath({required bool preferWav}) async {
  final ext = preferWav ? 'wav' : 'm4a';
  final name = 'memo_${DateTime.now().millisecondsSinceEpoch}.$ext';
  try {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'voice_memos'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return p.join(dir.path, name);
  } catch (_) {
    return p.join(Directory.systemTemp.path, name);
  }
}

Future<void> deleteMemoFileIfExists(String? filePath) async {
  if (filePath == null || filePath.trim().isEmpty) return;
  try {
    final f = File(filePath);
    if (await f.exists()) {
      await f.delete();
    }
  } catch (_) {}
}
