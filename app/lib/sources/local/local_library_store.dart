import '../../core/models/audio_models.dart';
import 'local_library_store_stub.dart' as mem_impl;
import 'local_library_store_stub.dart'
    if (dart.library.io) 'local_library_store_io.dart' as impl;

/// 离线音频缓存记录条目
class OfflineTrackCacheEntry {
  final String trackId;
  final AudioSourceType sourceType;
  final String localPath;
  final int sizeBytes;
  final int cachedAtMs;

  const OfflineTrackCacheEntry({
    required this.trackId,
    required this.sourceType,
    required this.localPath,
    required this.sizeBytes,
    required this.cachedAtMs,
  });
}

/// 本地曲库、录音、音源配置与离线缓存统一仓库契约（移动端/桌面端基于 SQLite，Web 端自动降级内存索引）
abstract class LocalLibraryStore {
  factory LocalLibraryStore({String? overrideDbPath}) =>
      impl.createLocalLibraryStore(overrideDbPath: overrideDbPath);

  /// 纯内存索引仓库（供 Web 端与 Widget 虚拟时钟测试零 I/O 阻塞使用）
  factory LocalLibraryStore.inMemory() => mem_impl.createLocalLibraryStore();

  Future<void> init();
  Future<List<TrackModel>> loadAllTracks();
  Future<void> upsertTracks(List<TrackModel> tracks);
  Future<void> updateTrackFavorite(String trackId, bool isFavorite);
  Future<void> clearTracks();

  Future<List<VoiceMemoModel>> loadVoiceMemos();
  Future<void> upsertVoiceMemo(VoiceMemoModel memo);
  Future<void> deleteVoiceMemo(String memoId);

  /// 通用键值配置持久化（用于保存 Subsonic 加盐 Token、开放曲库 Client ID 及各音源独立断点会话）
  Future<String?> loadSetting(String key);
  Future<void> saveSetting(String key, String? value);

  /// 离线音频文件缓存索引管理
  Future<List<OfflineTrackCacheEntry>> loadOfflineCacheEntries(
    AudioSourceType sourceType,
  );
  Future<void> upsertOfflineCacheEntry(OfflineTrackCacheEntry entry);
  Future<void> deleteOfflineCacheEntries(AudioSourceType sourceType);

  Future<void> close();
}
