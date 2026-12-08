import '../../core/models/audio_models.dart';
import '../local/local_library_store.dart';
import 'subsonic_client.dart';
import 'subsonic_offline_file_stub.dart'
    if (dart.library.io) 'subsonic_offline_file_io.dart' as file_ops;

/// 网络音源离线下载缓存管理器（按音源隔离落盘与 SQLite 索引持久化）
class SubsonicOfflineCacheManager {
  final AudioSourceType sourceType;
  final LocalLibraryStore store;
  final String? customRootDir;

  final Map<String, OfflineTrackCacheEntry> _entries = {};

  SubsonicOfflineCacheManager({
    this.sourceType = AudioSourceType.subsonic,
    required this.store,
    this.customRootDir,
  });

  String get _subDirName => '${sourceType.name}_offline_audio';

  int get cachedTrackCount => _entries.length;

  int get totalCachedBytes =>
      _entries.values.fold<int>(0, (sum, item) => sum + item.sizeBytes);

  String get formattedSize {
    final bytes = totalCachedBytes;
    if (bytes <= 0) return '0 MB';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  bool isTrackCached(String trackId) => _entries.containsKey(trackId);

  String? cachedLocalPath(String trackId) => _entries[trackId]?.localPath;

  /// 启动时从 SQLite 恢复已下载曲目的本地离线缓存索引
  Future<void> restoreFromStore() async {
    final persisted = await store.loadOfflineCacheEntries(sourceType);
    _entries.clear();
    for (final entry in persisted) {
      if (await file_ops.offlineAudioFileExists(entry.localPath)) {
        _entries[entry.trackId] = entry;
      }
    }
  }

  /// 下载并离线缓存单首曲目（返回落盘后的离线 TrackModel）
  Future<TrackModel> downloadTrack(
    TrackModel track,
    SubsonicClient client,
  ) async {
    final existing = _entries[track.id];
    if (existing != null &&
        await file_ops.offlineAudioFileExists(existing.localPath)) {
      return track.copyWith(uri: existing.localPath);
    }

    final remoteUri = track.uri;
    if (remoteUri == null || remoteUri.isEmpty) {
      throw StateError('该曲目无有效网络音频流地址');
    }

    final bytes = await client.downloadAudioBytes(remoteUri);
    final safeId = track.id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final ext = track.format.toLowerCase();
    final safeExt = ext.isEmpty ? 'flac' : ext;
    final savedPath = await file_ops.writeOfflineAudioFile(
      subDir: _subDirName,
      fileName: '$safeId.$safeExt',
      bytes: bytes,
      customRootDir: customRootDir,
    );

    final entry = OfflineTrackCacheEntry(
      trackId: track.id,
      sourceType: sourceType,
      localPath: savedPath,
      sizeBytes: bytes.length,
      cachedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _entries[track.id] = entry;
    await store.upsertOfflineCacheEntry(entry);
    return track.copyWith(uri: savedPath);
  }

  /// 将已下载的离线本地路径套用到曲目列表，使播放器优先离线无损播放
  TrackModel resolveOfflineTrack(TrackModel track) {
    final localPath = cachedLocalPath(track.id);
    if (localPath == null || localPath.isEmpty) return track;
    return track.copyWith(uri: localPath);
  }

  /// 清空当前音源的所有离线下载文件与数据库索引
  Future<void> clearAll() async {
    _entries.clear();
    await store.deleteOfflineCacheEntries(sourceType);
    await file_ops.clearOfflineAudioDir(
      subDir: _subDirName,
      customRootDir: customRootDir,
    );
  }
}
