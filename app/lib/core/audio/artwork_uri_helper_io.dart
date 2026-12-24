import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 将网络 URL / 本地文件 / asset 封面 / 内嵌字节转为 iOS 锁屏与控制中心可读取的 `Uri`
Future<Uri?> resolveSystemArtworkUri({
  String? artworkPath,
  Uint8List? artworkBytes,
  required String trackId,
}) async {
  final raw = artworkPath?.trim();
  if (raw != null && raw.isNotEmpty) {
    if (raw.startsWith('https://')) {
      return Uri.tryParse(raw);
    }
    if (raw.startsWith('http://')) {
      // iOS MPNowPlayingInfoCenter / audio_service 优先 HTTPS（网易云/QQ 音乐 CDN 均支持 HTTPS）
      return Uri.tryParse('https://${raw.substring('http://'.length)}');
    }
    if (raw.startsWith('file://')) {
      return Uri.tryParse(raw);
    }
    if (raw.startsWith('asset:')) {
      try {
        final assetPath = raw.substring('asset:'.length).trim();
        final data = await rootBundle.load(assetPath);
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        return _writeTempArtworkFile('asset_$assetPath', bytes);
      } catch (_) {
        return null;
      }
    }
    if (!raw.startsWith('data:')) {
      final f = File(raw);
      if (await f.exists()) {
        return Uri.file(f.path);
      }
    }
  }

  if (artworkBytes != null && artworkBytes.isNotEmpty) {
    return _writeTempArtworkFile('mem_$trackId', artworkBytes);
  }
  return null;
}

Future<Uri?> _writeTempArtworkFile(String cacheKey, Uint8List bytes) async {
  if (bytes.isEmpty) return null;
  try {
    final tmp = await getTemporaryDirectory();
    final dir = Directory(p.join(tmp.path, 'ultrapod_lockscreen_art'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final hash = md5.convert(utf8.encode(cacheKey)).toString();
    final ext = (bytes.length >= 4 &&
            bytes[0] == 0x89 &&
            bytes[1] == 0x50 &&
            bytes[2] == 0x4E &&
            bytes[3] == 0x47)
        ? 'png'
        : 'jpg';
    final outFile = File(p.join(dir.path, '$hash.$ext'));
    if (!await outFile.exists() || await outFile.length() != bytes.length) {
      await outFile.writeAsBytes(bytes, flush: true);
    }
    return Uri.file(outFile.path);
  } catch (_) {
    return null;
  }
}
