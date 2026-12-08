import 'dart:ui' show Color;
import '../core/audio/audio_contracts.dart';
import '../core/models/audio_models.dart';

/// 本地音乐音源适配器（支持文件夹浏览、本地扫描曲库注入与内置预置曲目兜底）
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

  List<TrackModel> _activeTracks() {
    if (_scannedTracks.isNotEmpty) {
      return List.unmodifiable(_scannedTracks);
    }
    return _defaultDemoTracks;
  }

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
    final half = tracks.take((tracks.length + 1) ~/ 2).map((t) => t.id).toList();
    return [
      PlaylistModel(
        id: 'local-Playlist-walk',
        sourceType: sourceType,
        name: _scannedTracks.isNotEmpty ? '最近导入本地精选' : '深夜散步歌单',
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

  static final List<TrackModel> _defaultDemoTracks = [
    ..._makeAlbumTracks(
      source: AudioSourceType.local,
      albumId: 'l1',
      albumTitle: 'Midnight Analog',
      artist: 'City Tape',
      folder: 'Music/Synthwave',
      primary: const Color(0xFF1E3A8A),
      secondary: const Color(0xFF38BDF8),
      titles: const [
        'Neon Walkman',
        'Click Wheel Dreams',
        'Cassette Rain',
        'Track 04',
      ],
    ),
    ..._makeAlbumTracks(
      source: AudioSourceType.local,
      albumId: 'l2',
      albumTitle: 'Silver Aluminum',
      artist: 'Mono Craft',
      folder: 'Music/Acoustic',
      primary: const Color(0xFF374151),
      secondary: const Color(0xFFD1D5DB),
      titles: const ['Brushed Metal', '01:45 AM', 'Headphone Jack'],
    ),
    ..._makeAlbumTracks(
      source: AudioSourceType.local,
      albumId: 'l3',
      albumTitle: 'Sunset Drive',
      artist: 'FM 88.4',
      folder: 'Music/FM_Tapes',
      primary: const Color(0xFF9A3412),
      secondary: const Color(0xFFFB923C),
      titles: const ['Coastline', 'Golden Hour', 'Static Glow'],
    ),
    ..._makeAlbumTracks(
      source: AudioSourceType.local,
      albumId: 'l4',
      albumTitle: 'Lossless Archive',
      artist: 'Studio Master',
      folder: 'Music/HiRes_FLAC',
      primary: const Color(0xFF065F46),
      secondary: const Color(0xFF34D399),
      titles: const ['FLAC 24bit Test', 'Warm Tube', 'Silent Room'],
    ),
  ];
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
}) {
  final local = localAdapter ?? LocalAudioSourceAdapter();
  return {
    AudioSourceType.local: local,
    AudioSourceType.subsonic: PresetCatalogSourceAdapter(
      sourceType: AudioSourceType.subsonic,
      capabilities: const SourceCapabilities(
        canSearch: true,
        supportsLyrics: true,
        supportsOfflineCache: true,
        supportsPlaybackSpeed: true,
      ),
      albums: groupTracksIntoAlbums(AudioSourceType.subsonic, [
        ..._makeAlbumTracks(
          source: AudioSourceType.subsonic,
          albumId: 's1',
          albumTitle: 'Home NAS Collection',
          artist: 'Navidrome Server',
          primary: const Color(0xFF312E81),
          secondary: const Color(0xFF818CF8),
          titles: const ['OpenSubsonic Stream', 'FLAC Direct', 'Remote Library'],
        ),
        ..._makeAlbumTracks(
          source: AudioSourceType.subsonic,
          albumId: 's2',
          albumTitle: 'Late Night Jazz',
          artist: 'Blue Note Trio',
          primary: const Color(0xFF4C1D95),
          secondary: const Color(0xFFC084FC),
          titles: const ['Velvet Sax', 'Rainy Corner', 'Midnight Bass'],
        ),
      ]),
    ),
    AudioSourceType.spotify: PresetCatalogSourceAdapter(
      sourceType: AudioSourceType.spotify,
      capabilities: const SourceCapabilities(
        canSearch: true,
        supportsLyrics: false,
        supportsOfflineCache: false,
        supportsPlaybackSpeed: false,
      ),
      albums: groupTracksIntoAlbums(
        AudioSourceType.spotify,
        _makeAlbumTracks(
          source: AudioSourceType.spotify,
          albumId: 'sp1',
          albumTitle: 'Spotify Connect Mix',
          artist: 'Discover Weekly',
          primary: const Color(0xFF14532D),
          secondary: const Color(0xFF1DB954),
          titles: const ['Green Pulse', 'Algorithm Free', 'Daily Mix 01'],
        ),
      ),
    ),
    AudioSourceType.appleMusic: PresetCatalogSourceAdapter(
      sourceType: AudioSourceType.appleMusic,
      capabilities: const SourceCapabilities(
        canSearch: true,
        supportsLyrics: true,
        supportsOfflineCache: false,
        supportsPlaybackSpeed: false,
      ),
      albums: groupTracksIntoAlbums(
        AudioSourceType.appleMusic,
        _makeAlbumTracks(
          source: AudioSourceType.appleMusic,
          albumId: 'am1',
          albumTitle: 'Spatial Classics',
          artist: 'Apple Music Library',
          primary: const Color(0xFF881337),
          secondary: const Color(0xFFFB7185),
          titles: const ['Lossless ALAC', 'AirPlay 2 Ready', 'MusicKit Track'],
        ),
      ),
    ),
    AudioSourceType.soundcloud: PresetCatalogSourceAdapter(
      sourceType: AudioSourceType.soundcloud,
      capabilities: const SourceCapabilities(
        canSearch: true,
        supportsLyrics: false,
        supportsPlaybackSpeed: true,
      ),
      albums: groupTracksIntoAlbums(
        AudioSourceType.soundcloud,
        _makeAlbumTracks(
          source: AudioSourceType.soundcloud,
          albumId: 'sc1',
          albumTitle: 'Bedroom Beats Vol.1',
          artist: 'Indie Waveform',
          primary: const Color(0xFF9A3412),
          secondary: const Color(0xFFFF5500),
          titles: const ['Lo-Fi Rooftop', 'Tape Saturation', 'Cloud Demo'],
        ),
      ),
    ),
    AudioSourceType.jamendo: PresetCatalogSourceAdapter(
      sourceType: AudioSourceType.jamendo,
      capabilities: const SourceCapabilities(
        canSearch: true,
        supportsLyrics: false,
        supportsPlaybackSpeed: true,
      ),
      albums: groupTracksIntoAlbums(
        AudioSourceType.jamendo,
        _makeAlbumTracks(
          source: AudioSourceType.jamendo,
          albumId: 'jm1',
          albumTitle: 'Commons Instrumental',
          artist: 'Jamendo Open Studio',
          primary: const Color(0xFF0F766E),
          secondary: const Color(0xFF2DD4BF),
          titles: const ['Creative Horizon', 'Acoustic Commons'],
        ),
      ),
    ),
    AudioSourceType.internetArchive: PresetCatalogSourceAdapter(
      sourceType: AudioSourceType.internetArchive,
      capabilities: const SourceCapabilities(
        canSearch: true,
        supportsLyrics: false,
        supportsOfflineCache: true,
        supportsPlaybackSpeed: true,
      ),
      albums: groupTracksIntoAlbums(
        AudioSourceType.internetArchive,
        _makeAlbumTracks(
          source: AudioSourceType.internetArchive,
          albumId: 'oa1',
          albumTitle: 'Public Domain Tapes',
          artist: 'Internet Archive',
          primary: const Color(0xFF78350F),
          secondary: const Color(0xFFFBBF24),
          titles: const [
            '78rpm Vinyl Transfer',
            'CC-BY Ambient',
            'Radio Static',
          ],
        ),
      ),
    ),
  };
}

List<TrackModel> _makeAlbumTracks({
  required AudioSourceType source,
  required String albumId,
  required String albumTitle,
  required String artist,
  required Color primary,
  required Color secondary,
  required List<String> titles,
  String? folder,
}) {
  return List.generate(titles.length, (i) {
    return TrackModel(
      id: '$albumId-t${i + 1}',
      sourceType: source,
      title: titles[i],
      artist: artist,
      album: albumTitle,
      albumId: albumId,
      trackNumber: i + 1,
      duration: Duration(seconds: 185 + i * 24),
      folderPath: folder,
      coverPrimary: primary,
      coverSecondary: secondary,
      lyrics: '[00:00.00]${titles[i]} — $artist\n'
          '[00:12.00]Click wheel spinning in the night\n'
          '[00:24.00]Lossless waves in monochrome light',
    );
  });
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
    albums.add(
      AlbumModel(
        id: entry.key,
        sourceType: source,
        title: first.album,
        artist: first.artist,
        year: years[idx % years.length],
        artworkBytes: artOwner.artworkBytes,
        artworkPath: artOwner.artworkPath,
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
