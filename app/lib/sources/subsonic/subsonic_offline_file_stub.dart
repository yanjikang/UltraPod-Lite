import 'dart:typed_data';

Future<String> writeOfflineAudioFile({
  required String subDir,
  required String fileName,
  required Uint8List bytes,
  String? customRootDir,
}) async {
  // Web / 无文件系统环境返回内存 data URI 以便播放器直接读取
  return Uri.dataFromBytes(bytes, mimeType: 'audio/mpeg').toString();
}

Future<bool> offlineAudioFileExists(String path) async {
  return path.startsWith('data:');
}

Future<void> clearOfflineAudioDir({
  required String subDir,
  String? customRootDir,
}) async {}
