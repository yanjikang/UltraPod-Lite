import '../../core/models/audio_models.dart';
import 'local_library_store_stub.dart'
    if (dart.library.io) 'local_library_store_io.dart' as impl;

/// 本地曲库与录音索引缓存统一仓库契约（移动端/桌面端基于 SQLite，Web 端自动降级内存索引）
abstract class LocalLibraryStore {
  factory LocalLibraryStore({String? overrideDbPath}) =>
      impl.createLocalLibraryStore(overrideDbPath: overrideDbPath);

  Future<void> init();
  Future<List<TrackModel>> loadAllTracks();
  Future<void> upsertTracks(List<TrackModel> tracks);
  Future<void> updateTrackFavorite(String trackId, bool isFavorite);
  Future<void> clearTracks();

  Future<List<VoiceMemoModel>> loadVoiceMemos();
  Future<void> upsertVoiceMemo(VoiceMemoModel memo);
  Future<void> deleteVoiceMemo(String memoId);

  Future<void> close();
}
