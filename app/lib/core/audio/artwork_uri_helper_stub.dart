import 'dart:typed_data';

/// Web/无文件系统平台占位：仅直接返回合法的 http/https 封面地址
Future<Uri?> resolveSystemArtworkUri({
  String? artworkPath,
  Uint8List? artworkBytes,
  required String trackId,
}) async {
  final raw = artworkPath?.trim();
  if (raw == null || raw.isEmpty) return null;
  if (raw.startsWith('https://')) return Uri.tryParse(raw);
  if (raw.startsWith('http://')) {
    return Uri.tryParse('https://${raw.substring('http://'.length)}');
  }
  return null;
}
