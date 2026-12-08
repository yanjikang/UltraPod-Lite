import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../core/models/audio_models.dart';
import 'audio_metadata_parser.dart';
import 'local_library_store.dart';
import 'local_music_scanner_stub.dart'
    if (dart.library.io) 'local_music_scanner_io.dart' as dir_scanner;

class LocalScanSummary {
  final int scannedCount;
  final String message;

  const LocalScanSummary(this.scannedCount, this.message);
}

/// 本地音乐扫描与索引管理器：协调文件/文件夹拾取、二进制标签解析与 SQLite 持久化
class LocalMusicScanner {
  final LocalLibraryStore store;

  const LocalMusicScanner({required this.store});

  /// 扫描指定本地目录路径并写入 SQLite 缓存
  Future<List<TrackModel>> scanDirectoryAndCache(String directoryPath) async {
    final tracks = await dir_scanner.scanLocalDirectoryTracks(directoryPath);
    if (tracks.isNotEmpty) {
      await store.upsertTracks(tracks);
    }
    return tracks;
  }

  /// 调起文件夹选择器递归扫描本地音乐
  Future<LocalScanSummary?> pickDirectoryAndScan() async {
    if (kIsWeb) {
      return pickFilesAndImport();
    }
    final dirUri = await FilePicker.pickDirectory(
      dialogTitle: '选择本地音乐文件夹',
    );
    if (dirUri == null) return null;

    final dirPath = dirUri.scheme == 'file' ? dirUri.toFilePath() : dirUri.path;
    if (dirPath.isEmpty) {
      return const LocalScanSummary(0, '无法读取所选目录路径');
    }
    final tracks = await scanDirectoryAndCache(dirPath);
    return LocalScanSummary(
      tracks.length,
      tracks.isEmpty
          ? '所选目录中未发现支持的音频文件'
          : '已扫描并缓存 ${tracks.length} 首本地音乐',
    );
  }

  /// 调起多文件选择器批量导入本地音频文件并写入 SQLite 缓存
  Future<LocalScanSummary?> pickFilesAndImport() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: '导入本地音频文件 (MP3 / FLAC / M4A / WAV / OGG)',
      type: FileType.custom,
      allowedExtensions: AudioMetadataParser.supportedExtensions.toList(),
    );
    if (files.isEmpty) return null;

    final tracks = <TrackModel>[];
    for (final picked in files) {
      try {
        final bytes = await picked.readAsBytes();
        if (bytes.isEmpty) continue;
        final filePath = picked.path ?? picked.uri.toString();
        final folder = picked.path != null
            ? p.basename(p.dirname(picked.path!))
            : 'Imported';
        final track = AudioMetadataParser.parseToTrack(
          fileName: picked.name,
          bytes: bytes,
          filePath: filePath,
          folderPath: 'Music/$folder',
          totalFileSize: bytes.length,
        );
        tracks.add(track);
      } catch (_) {}
    }

    if (tracks.isNotEmpty) {
      await store.upsertTracks(tracks);
    }
    return LocalScanSummary(
      tracks.length,
      tracks.isEmpty ? '未能解析所选音频文件' : '已导入并缓存 ${tracks.length} 首音频',
    );
  }
}
