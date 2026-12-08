import '../../core/models/audio_models.dart';
import 'local_library_store.dart';

LocalLibraryStore createLocalLibraryStore({String? overrideDbPath}) =>
    _MemoryLocalLibraryStore();

class _MemoryLocalLibraryStore implements LocalLibraryStore {
  final Map<String, TrackModel> _tracks = {};
  final List<VoiceMemoModel> _memos = [];
  final Map<String, String> _settings = {};
  final Map<String, OfflineTrackCacheEntry> _offlineEntries = {};

  @override
  Future<void> init() async {}

  @override
  Future<List<TrackModel>> loadAllTracks() async =>
      _tracks.values.toList(growable: false);

  @override
  Future<void> upsertTracks(List<TrackModel> tracks) async {
    for (final t in tracks) {
      _tracks[t.id] = t;
    }
  }

  @override
  Future<void> updateTrackFavorite(String trackId, bool isFavorite) async {
    final existing = _tracks[trackId];
    if (existing != null) {
      _tracks[trackId] = existing.copyWith(isFavorite: isFavorite);
    }
  }

  @override
  Future<void> clearTracks() async => _tracks.clear();

  @override
  Future<List<VoiceMemoModel>> loadVoiceMemos() async =>
      List.unmodifiable(_memos);

  @override
  Future<void> upsertVoiceMemo(VoiceMemoModel memo) async {
    final idx = _memos.indexWhere((m) => m.id == memo.id);
    if (idx >= 0) {
      _memos[idx] = memo;
    } else {
      _memos.insert(0, memo);
    }
  }

  @override
  Future<void> deleteVoiceMemo(String memoId) async {
    _memos.removeWhere((m) => m.id == memoId);
  }

  @override
  Future<String?> loadSetting(String key) async => _settings[key];

  @override
  Future<void> saveSetting(String key, String? value) async {
    if (value == null) {
      _settings.remove(key);
    } else {
      _settings[key] = value;
    }
  }

  @override
  Future<List<OfflineTrackCacheEntry>> loadOfflineCacheEntries(
    AudioSourceType sourceType,
  ) async {
    return _offlineEntries.values
        .where((e) => e.sourceType == sourceType)
        .toList(growable: false);
  }

  @override
  Future<void> upsertOfflineCacheEntry(OfflineTrackCacheEntry entry) async {
    _offlineEntries[entry.trackId] = entry;
  }

  @override
  Future<void> deleteOfflineCacheEntries(AudioSourceType sourceType) async {
    _offlineEntries.removeWhere((_, v) => v.sourceType == sourceType);
  }

  @override
  Future<void> close() async {}
}
