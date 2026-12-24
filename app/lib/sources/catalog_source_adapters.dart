import '../core/audio/audio_contracts.dart';
import '../core/models/audio_models.dart';
import 'apple_music/apple_music_source_adapter.dart';
import 'local/local_library_store.dart';
import 'open/internet_archive_adapter.dart';
import 'open/jamendo_source_adapter.dart';
import 'open/soundcloud_source_adapter.dart';
import 'spotify/spotify_source_adapter.dart';
import 'subsonic/subsonic_source_adapter.dart';

/// 本地音乐音源适配器（支持文件夹浏览与本地扫描曲库注入）
class LocalAudioSourceAdapter extends AudioSourceAdapter {
  final List<TrackModel> _scannedTracks = [];

  @override
  AudioSourceType get sourceType => AudioSourceType.local;

  @override
  SourceCapabilities getCapabilities() {
    return const SourceCapabilities(
      canSearch: true,
      supportsLyrics: true,
      supportsOfflineCache: true,
      supportsPlaybackSpeed: true,
      supportsFolderBrowse: true,
      supportsDirectControl: true,
      supportsQueueEdit: true,
      supportsLocalScan: true,
    );
  }

  bool get hasScannedTracks => _scannedTracks.isNotEmpty;
  List<TrackModel> get scannedTracks => List.unmodifiable(_scannedTracks);

  /// 替换或恢复已扫描的本地缓存曲目
  void setScannedTracks(List<TrackModel> tracks) {
    _scannedTracks
      ..clear()
      ..addAll(tracks);
  }

  /// 增量合并新扫描到的本地曲目（按 URI 或 ID 去重）
  int mergeScannedTracks(List<TrackModel> incoming) {
    var added = 0;
    for (final track in incoming) {
      final idx = _scannedTracks.indexWhere(
        (t) => t.id == track.id || (t.uri != null && t.uri == track.uri),
      );
      if (idx >= 0) {
        _scannedTracks[idx] = track;
      } else {
        _scannedTracks.add(track);
        added++;
      }
    }
    return added;
  }

  List<TrackModel> _activeTracks() => List.unmodifiable(_scannedTracks);

  @override
  Future<List<TrackModel>> fetchTracks() async => _activeTracks();

  @override
  Future<List<AlbumModel>> fetchAlbums() async {
    return groupTracksIntoAlbums(sourceType, _activeTracks());
  }

  @override
  Future<List<ArtistModel>> fetchArtists() async {
    return groupAlbumsIntoArtists(sourceType, await fetchAlbums());
  }

  @override
  Future<List<PlaylistModel>> fetchPlaylists() async {
    final tracks = _activeTracks();
    if (tracks.isEmpty) return const [];
    final half = tracks.take((tracks.length + 1) ~/ 2).map((t) => t.id).toList();
    return [
      PlaylistModel(
        id: 'local-Playlist-walk',
        sourceType: sourceType,
        name: '最近导入本地精选',
        description: '本地独立歌单',
        trackIds: half,
      ),
    ];
  }

  @override
  Future<Map<String, List<TrackModel>>> fetchFolders() async {
    final map = <String, List<TrackModel>>{};
    for (final track in _activeTracks()) {
      final folder = (track.folderPath == null || track.folderPath!.isEmpty)
          ? 'Music/Default'
          : track.folderPath!;
      map.putIfAbsent(folder, () => []).add(track);
    }
    return map;
  }
}

/// 预设音源适配器（用于 Phase 2/3 接入前的独立音源隔离模型与能力边界验证）
class PresetCatalogSourceAdapter extends AudioSourceAdapter {
  @override
  final AudioSourceType sourceType;
  final SourceCapabilities capabilities;
  final List<AlbumModel> albums;

  PresetCatalogSourceAdapter({
    required this.sourceType,
    required this.capabilities,
    required this.albums,
  });

  @override
  SourceCapabilities getCapabilities() => capabilities;

  @override
  Future<List<AlbumModel>> fetchAlbums() async => albums;

  @override
  Future<List<TrackModel>> fetchTracks() async {
    return albums.expand((a) => a.tracks).toList(growable: false);
  }

  @override
  Future<List<ArtistModel>> fetchArtists() async {
    return groupAlbumsIntoArtists(sourceType, albums);
  }

  @override
  Future<List<PlaylistModel>> fetchPlaylists() async {
    final tracks = await fetchTracks();
    return [
      PlaylistModel(
        id: '${sourceType.name}-featured',
        sourceType: sourceType,
        name: '${sourceType.label} 精选歌单',
        trackIds: tracks.map((t) => t.id).toList(),
      ),
    ];
  }
}

/// 构建默认的全音源适配器注册表（7 个音源完全隔离）
Map<AudioSourceType, AudioSourceAdapter> createDefaultSourceAdapters({
  LocalAudioSourceAdapter? localAdapter,
  SubsonicSourceAdapter? subsonicAdapter,
  SpotifySourceAdapter? spotifyAdapter,
  AppleMusicSourceAdapter? appleMusicAdapter,
  InternetArchiveSourceAdapter? internetArchiveAdapter,
  JamendoSourceAdapter? jamendoAdapter,
  SoundCloudSourceAdapter? soundCloudAdapter,
  LocalLibraryStore? store,
}) {
  final local = localAdapter ?? LocalAudioSourceAdapter();
  final subsonic = subsonicAdapter ?? SubsonicSourceAdapter(store: store);
  final spotify = spotifyAdapter ?? SpotifySourceAdapter(store: store);
  final appleMusic =
      appleMusicAdapter ?? AppleMusicSourceAdapter(store: store);
  final archive = internetArchiveAdapter ?? InternetArchiveSourceAdapter();
  final jamendo = jamendoAdapter ?? JamendoSourceAdapter(store: store);
  final soundcloud = soundCloudAdapter ?? SoundCloudSourceAdapter(store: store);
  return {
    AudioSourceType.local: local,
    AudioSourceType.subsonic: subsonic,
    AudioSourceType.spotify: spotify,
    AudioSourceType.appleMusic: appleMusic,
    AudioSourceType.soundcloud: soundcloud,
    AudioSourceType.jamendo: jamendo,
    AudioSourceType.internetArchive: archive,
  };
}

/// 将单曲集合聚合为标准专辑列表
List<AlbumModel> groupTracksIntoAlbums(
  AudioSourceType source,
  List<TrackModel> tracks,
) {
  final grouped = <String, List<TrackModel>>{};
  for (final track in tracks) {
    grouped.putIfAbsent(track.albumId, () => []).add(track);
  }
  final albums = <AlbumModel>[];
  const years = ['2007', '2009', '2005', '2012', '2024', '1998'];
  var idx = 0;
  for (final entry in grouped.entries) {
    final list = List<TrackModel>.from(entry.value)
      ..sort((a, b) => a.trackNumber.compareTo(b.trackNumber));
    final first = list.first;
    final artOwner = list.cast<TrackModel?>().firstWhere(
          (t) =>
              (t?.artworkBytes != null && t!.artworkBytes!.isNotEmpty) ||
              (t?.artworkPath != null && t!.artworkPath!.isNotEmpty),
          orElse: () => first,
        )!;
    final motionOwner = list.cast<TrackModel?>().firstWhere(
          (t) =>
              (t?.motionArtworkUrl != null &&
                  t!.motionArtworkUrl!.trim().isNotEmpty) ||
              (t?.motionArtworkPath != null &&
                  t!.motionArtworkPath!.trim().isNotEmpty),
          orElse: () => first,
        )!;
    albums.add(
      AlbumModel(
        id: entry.key,
        sourceType: source,
        title: first.album,
        artist: first.artist,
        year: years[idx % years.length],
        artworkBytes: artOwner.artworkBytes,
        artworkPath: artOwner.artworkPath,
        motionArtworkUrl: motionOwner.motionArtworkUrl,
        motionArtworkPath: motionOwner.motionArtworkPath,
        coverPrimary: first.coverPrimary,
        coverSecondary: first.coverSecondary,
        tracks: list,
      ),
    );
    idx++;
  }
  return albums;
}

/// 将专辑集合聚合为标准艺术家列表
List<ArtistModel> groupAlbumsIntoArtists(
  AudioSourceType source,
  List<AlbumModel> albums,
) {
  final albumMap = <String, List<AlbumModel>>{};
  for (final album in albums) {
    albumMap.putIfAbsent(album.artist, () => []).add(album);
  }
  return albumMap.entries.map((entry) {
    final artistAlbums = entry.value;
    final artistTracks =
        artistAlbums.expand((a) => a.tracks).toList(growable: false);
    return ArtistModel(
      id: '${source.name}-artist-${entry.key.hashCode}',
      sourceType: source,
      name: entry.key,
      albums: artistAlbums,
      tracks: artistTracks,
    );
  }).toList();
}
