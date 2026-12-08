import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import '../../core/models/audio_models.dart';
import 'audio_metadata_parser.dart';

const int _maxHeaderReadBytes = 3 * 1024 * 1024; // 3 MB 头部窗口（足够容纳高清内嵌封面）

Future<List<TrackModel>> scanLocalDirectoryTracks(String directoryPath) async {
  final rootDir = Directory(directoryPath);
  if (!await rootDir.exists()) return const [];

  final audioFiles = <File>[];
  await for (final entity
      in rootDir.list(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final baseName = p.basename(entity.path);
    if (baseName.startsWith('.')) continue;
    if (AudioMetadataParser.isSupportedFileName(baseName)) {
      audioFiles.add(entity);
    }
  }

  audioFiles.sort((a, b) => a.path.compareTo(b.path));
  final folderCoverCache = <String, Uint8List?>{};
  final results = <TrackModel>[];

  for (final file in audioFiles) {
    try {
      final totalLen = await file.length();
      if (totalLen <= 0) continue;

      final bytes = await _readMetadataWindow(file, totalLen);
      final parentDir = p.dirname(file.path);
      final relFolder = _computeFolderDisplay(rootDir.path, parentDir);

      // 查找同名外部 .lrc 歌词
      String? externalLrc;
      final lrcPath = p.setExtension(file.path, '.lrc');
      final lrcFile = File(lrcPath);
      if (await lrcFile.exists()) {
        final rawLrc = await lrcFile.readAsBytes();
        externalLrc = utf8.decode(rawLrc, allowMalformed: true);
      }

      // 查找目录级封面图兜底
      Uint8List? folderCover;
      if (folderCoverCache.containsKey(parentDir)) {
        folderCover = folderCoverCache[parentDir];
      } else {
        folderCover = await _findFolderCover(parentDir);
        folderCoverCache[parentDir] = folderCover;
      }

      final track = AudioMetadataParser.parseToTrack(
        fileName: p.basename(file.path),
        bytes: bytes,
        filePath: file.path,
        folderPath: relFolder,
        totalFileSize: totalLen,
        externalLyrics: externalLrc,
        externalArtwork: folderCover,
      );
      results.add(track);
    } catch (_) {
      // 单个损坏音频文件不阻断整目录扫描
    }
  }

  return results;
}

Future<Uint8List> _readMetadataWindow(File file, int totalLength) async {
  if (totalLength <= _maxHeaderReadBytes + 128) {
    return file.readAsBytes();
  }
  final raf = await file.open(mode: FileMode.read);
  try {
    final head = await raf.read(_maxHeaderReadBytes);
    await raf.setPosition(totalLength - 128);
    final tail = await raf.read(128);
    final combined = Uint8List(head.length + tail.length);
    combined.setRange(0, head.length, head);
    combined.setRange(head.length, combined.length, tail);
    return combined;
  } finally {
    await raf.close();
  }
}

String _computeFolderDisplay(String rootPath, String parentPath) {
  final rootName = p.basename(rootPath);
  final rel = p.relative(parentPath, from: rootPath).replaceAll('\\', '/');
  if (rel == '.' || rel.isEmpty) {
    return rootName.isEmpty ? 'Music' : rootName;
  }
  return '$rootName/$rel';
}

Future<Uint8List?> _findFolderCover(String dirPath) async {
  const candidates = [
    'cover.jpg',
    'cover.jpeg',
    'cover.png',
    'folder.jpg',
    'album.jpg',
    'front.jpg',
  ];
  for (final name in candidates) {
    final f = File(p.join(dirPath, name));
    if (await f.exists()) {
      final len = await f.length();
      if (len > 0 && len <= 5 * 1024 * 1024) {
        return f.readAsBytes();
      }
    }
  }
  return null;
}
