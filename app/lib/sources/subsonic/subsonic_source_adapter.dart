import 'dart:ui' show Color;
import '../../core/audio/audio_contracts.dart';
import '../../core/models/audio_models.dart';
import '../catalog_source_adapters.dart';
import '../local/local_library_store.dart';
import 'subsonic_auth.dart';
import 'subsonic_client.dart';
import 'subsonic_offline_cache.dart';

/// OpenSubsonic / Navidrome / Gonic 真实音源适配器（含分页浏览、LRC 歌词与离线缓存）
class SubsonicSourceAdapter extends AudioSourceAdapter {
  static const String configSettingKey = 'subsonic_config_v1';

  final SubsonicClient client;
  final LocalLibraryStore store;
  final SubsonicOfflineCacheManager offlineCache;
  final int albumPageSize;
  final int songPageSize;

  SubsonicConfig _config;
  SubsonicPingResult? _lastPingResult;
  bool _isSyncing = false;
  bool _hasMorePages = false;
  int _albumOffset = 0;
  int _songOffset = 0;
  String _activeSearchQuery = '';

  final List<AlbumModel> _remoteAlbums = [];
  final List<ArtistModel> _remoteArtists = [];
  final List<PlaylistModel> _remotePlaylists = [];
  final Map<String, String> _lyricsByTrackId = {};

  SubsonicSourceAdapter({
    SubsonicClient? client,
    LocalLibraryStore? store,
    SubsonicOfflineCacheManager? offlineCache,
    SubsonicConfig initialConfig = const SubsonicConfig(),
    this.albumPageSize = 30,
    this.songPageSize = 80,
  })  : client = client ?? SubsonicClient(),
        store = store ?? LocalLibraryStore(),
        _config = initialConfig,
        offlineCache = offlineCache ??
            SubsonicOfflineCacheManager(
              sourceType: AudioSourceType.subsonic,
              store: store ?? LocalLibraryStore(),
            );

  @override
  AudioSourceType get sourceType => AudioSourceType.subsonic;

  @override
  SourceCapabilities getCapabilities() {
    return const SourceCapabilities(
      canSearch: true,
      supportsLyrics: true,
      supportsOfflineCache: true,
      supportsPlaybackSpeed: true,
      supportsDirectControl: true,
      supportsQueueEdit: true,
    );
  }

  SubsonicConfig get config => _config;
  SubsonicPingResult? get lastPingResult => _lastPingResult;
  bool get isSyncing => _isSyncing;
  bool get hasRemoteCatalog => _remoteAlbums.isNotEmpty;
  bool get hasMorePages => _hasMorePages;
  String get activeSearchQuery => _activeSearchQuery;
  int get currentAlbumOffset => _albumOffset;
  int get currentSongOffset => _songOffset;

  /// 从 SQLite 恢复持久化的加盐 Token 配置与离线音频缓存索引
  Future<void> restorePersistedState() async {
    try {
      final raw = await store.loadSetting(configSettingKey);
      final parsed = SubsonicConfig.tryParse(raw);
      if (parsed != null) {
        _config = parsed;
      }
      await offlineCache.restoreFromStore();
    } catch (_) {}
  }

  /// 更新并持久化服务器配置（仅保存加盐后的 salt + token）
  Future<void> updateConfig(
    SubsonicConfig newConfig, {
    bool persist = true,
  }) async {
    _config = newConfig;
    if (persist) {
      try {
        await store.saveSetting(configSettingKey, newConfig.toJsonString());
      } catch (_) {}
    }
  }

  /// 执行服务器连通性与 OpenSubsonic 扩展探测
  Future<SubsonicPingResult> testConnection() async {
    final res = await client.ping(_config);
    _lastPingResult = res;
    return res;
  }

  /// 同步远程曲库（首屏分页拉取专辑、歌曲、艺术家与歌单）
  Future<SubsonicPingResult> syncRemoteCatalog({
    String query = '',
  }) async {
    if (!_config.isConfigured) {
      const fail = SubsonicPingResult(
        ok: false,
        message: '未配置 Navidrome / Subsonic 服务器凭证',
      );
      _lastPingResult = fail;
      return fail;
    }

    _isSyncing = true;
    try {
      final pingRes = await client.ping(_config);
      _lastPingResult = pingRes;
      if (!pingRes.ok) {
        return pingRes;
      }

      _activeSearchQuery = query.trim();
      _albumOffset = 0;
      _songOffset = 0;
      _remoteAlbums.clear();
      _remoteArtists.clear();
      _remotePlaylists.clear();

      await _appendCatalogPage();

      if (_activeSearchQuery.isEmpty) {
        try {
          final (playlists, plTracks) =
              await client.fetchPlaylistsWithTracks(_config);
          _remotePlaylists
            ..clear()
            ..addAll(playlists);
          _mergeTracksIntoAlbums(plTracks);
        } catch (_) {}
      }

      return SubsonicPingResult(
        ok: true,
        serverType: pingRes.serverType,
        serverVersion: pingRes.serverVersion,
        isOpenSubsonic: pingRes.isOpenSubsonic,
        supportsStructuredLyrics: pingRes.supportsStructuredLyrics,
        message:
            '${pingRes.message} · 已加载 ${_remoteAlbums.length} 张专辑',
      );
    } catch (e) {
      final fail = SubsonicPingResult(
        ok: false,
        message: '曲库同步失败: $e',
      );
      _lastPingResult = fail;
      return fail;
    } finally {
      _isSyncing = false;
    }
  }

  /// 分页加载下一页专辑与曲目（`offset` 递增）
  Future<int> loadNextPage() async {
    if (!_config.isConfigured || _isSyncing) return 0;
    _isSyncing = true;
    try {
      return await _appendCatalogPage();
    } finally {
      _isSyncing = false;
    }
  }

  Future<int> _appendCatalogPage() async {
    final slice = await client.searchCatalog(
      _config,
      query: _activeSearchQuery,
      albumCount: albumPageSize,
      albumOffset: _albumOffset,
      songCount: songPageSize,
      songOffset: _songOffset,
    );

    var addedTracks = slice.songs.length;
    var incomingAlbums = List<AlbumModel>.from(slice.albums);

    // 若部分服务器 search3 未直接附带曲目，退回 getAlbumList2 + getAlbum 补全首屏曲目
    if (incomingAlbums.isEmpty &&
        slice.songs.isEmpty &&
        _activeSearchQuery.isEmpty) {
      final pageAlbums = await client.fetchAlbumListPage(
        _config,
        size: albumPageSize,
        offset: _albumOffset,
      );
      final hydrated = <AlbumModel>[];
      for (final summary in pageAlbums) {
        try {
          final detail = await client.fetchAlbumDetail(_config, summary.id);
          if (detail != null) {
            hydrated.add(detail);
            addedTracks += detail.tracks.length;
            continue;
          }
        } catch (_) {}
        hydrated.add(summary);
      }
      incomingAlbums = hydrated;
    } else {
      // 对 search3 返回但尚无曲目的专辑按需补拉详情（限制前 10 张防请求风暴）
      var hydratedBudget = 10;
      for (var i = 0; i < incomingAlbums.length && hydratedBudget > 0; i++) {
        if (incomingAlbums[i].tracks.isEmpty) {
          hydratedBudget--;
          try {
            final detail =
                await client.fetchAlbumDetail(_config, incomingAlbums[i].id);
            if (detail != null && detail.tracks.isNotEmpty) {
              incomingAlbums[i] = detail;
              addedTracks += detail.tracks.length;
            }
          } catch (_) {}
        }
      }
    }

    for (final album in incomingAlbums) {
      final idx = _remoteAlbums.indexWhere((a) => a.id == album.id);
      if (idx >= 0) {
        if (_remoteAlbums[idx].tracks.isEmpty && album.tracks.isNotEmpty) {
          _remoteAlbums[idx] = album;
        }
      } else {
        _remoteAlbums.add(album);
      }
    }

    _albumOffset += incomingAlbums.length;
    _songOffset += slice.songs.length;
    _hasMorePages = incomingAlbums.length >= albumPageSize ||
        slice.songs.length >= songPageSize;

    _remoteArtists
      ..clear()
      ..addAll(groupAlbumsIntoArtists(sourceType, _decoratedRemoteAlbums()));

    return addedTracks;
  }

  void _mergeTracksIntoAlbums(List<TrackModel> extraTracks) {
    if (extraTracks.isEmpty) return;
    final existingTrackIds = _remoteAlbums
        .expand((a) => a.tracks)
        .map((t) => t.id)
        .toSet();
    final missing =
        extraTracks.where((t) => !existingTrackIds.contains(t.id)).toList();
    if (missing.isEmpty) return;

    final extraAlbums = groupTracksIntoAlbums(sourceType, missing);
    for (final extra in extraAlbums) {
      final idx = _remoteAlbums.indexWhere((a) => a.id == extra.id);
      if (idx >= 0) {
        final merged = [
          ..._remoteAlbums[idx].tracks,
          ...extra.tracks,
        ];
        _remoteAlbums[idx] = _remoteAlbums[idx].copyWith(tracks: merged);
      } else {
        _remoteAlbums.add(extra);
      }
    }
  }

  List<AlbumModel> _decoratedRemoteAlbums() {
    return _remoteAlbums
        .map(
          (album) => album.copyWith(
            tracks: album.tracks.map(_decorateTrack).toList(growable: false),
          ),
        )
        .toList(growable: false);
  }

  TrackModel _decorateTrack(TrackModel track) {
    var result = offlineCache.resolveOfflineTrack(track);
    final cachedLyrics = _lyricsByTrackId[track.id];
    if (cachedLyrics != null && cachedLyrics.isNotEmpty) {
      result = result.copyWith(lyrics: cachedLyrics);
    }
    return result;
  }

  /// 按需获取并缓存单曲 LRC 同步歌词
  Future<String?> fetchAndCacheLyrics(TrackModel track) async {
    if (track.sourceType != AudioSourceType.subsonic) return track.lyrics;
    final cached = _lyricsByTrackId[track.id];
    if (cached != null && cached.isNotEmpty) return cached;
    if (track.lyrics != null &&
        track.lyrics!.isNotEmpty &&
        !_config.isConfigured) {
      return track.lyrics;
    }
    if (!_config.isConfigured) return track.lyrics;

    final fetched = await client.fetchLyrics(_config, track);
    if (fetched != null && fetched.isNotEmpty) {
      _lyricsByTrackId[track.id] = fetched;
      return fetched;
    }
    return track.lyrics;
  }

  /// 下载单首曲目至本地离线缓存
  Future<TrackModel> downloadTrackOffline(TrackModel track) async {
    // 若当前 track.uri 已经是本地路径则直接返回，否则用最新远程 stream URI 下载
    TrackModel target = track;
    if (_config.isConfigured &&
        (target.uri == null || !target.uri!.startsWith('http'))) {
      final rawId = SubsonicClient.toRawId(track.id);
      final streamUri = _config.buildEndpointUri('stream', {
        'id': rawId,
        'maxBitRate': '0',
      }).toString();
      target = track.copyWith(uri: streamUri);
    }
    return offlineCache.downloadTrack(target, client);
  }

  /// 清空 Subsonic 离线音频缓存
  Future<void> clearOfflineCache() => offlineCache.clearAll();

  List<AlbumModel> _activeAlbums() {
    if (_remoteAlbums.isNotEmpty) {
      return _decoratedRemoteAlbums();
    }
    return _fallbackDemoAlbums
        .map(
          (a) => a.copyWith(
            tracks: a.tracks.map(_decorateTrack).toList(growable: false),
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<List<AlbumModel>> fetchAlbums() async => _activeAlbums();

  @override
  Future<List<TrackModel>> fetchTracks() async {
    return _activeAlbums()
        .expand((a) => a.tracks)
        .toList(growable: false);
  }

  @override
  Future<List<ArtistModel>> fetchArtists() async {
    if (_remoteArtists.isNotEmpty) {
      return groupAlbumsIntoArtists(sourceType, _activeAlbums());
    }
    return groupAlbumsIntoArtists(sourceType, _activeAlbums());
  }

  @override
  Future<List<PlaylistModel>> fetchPlaylists() async {
    if (_remotePlaylists.isNotEmpty) {
      return List.unmodifiable(_remotePlaylists);
    }
    final tracks = await fetchTracks();
    return [
      PlaylistModel(
        id: 'subsonic-featured',
        sourceType: sourceType,
        name: _config.isConfigured ? 'Navidrome 最近同步' : 'Navidrome 精选歌单',
        trackIds: tracks.map((t) => t.id).toList(),
      ),
    ];
  }

  static final List<AlbumModel> _fallbackDemoAlbums = groupTracksIntoAlbums(
    AudioSourceType.subsonic,
    const [
      TrackModel(
        id: 's1-t1',
        sourceType: AudioSourceType.subsonic,
        title: 'OpenSubsonic Stream',
        artist: 'Navidrome Server',
        album: 'Home NAS Collection',
        albumId: 's1',
        trackNumber: 1,
        duration: Duration(seconds: 185),
        coverPrimary: Color(0xFF312E81),
        coverSecondary: Color(0xFF818CF8),
        lyrics: '[00:00.00]OpenSubsonic Stream — Navidrome Server\n'
            '[00:12.00]Self-hosted lossless streaming\n'
            '[00:24.00]Salted MD5 token ready',
      ),
      TrackModel(
        id: 's1-t2',
        sourceType: AudioSourceType.subsonic,
        title: 'FLAC Direct',
        artist: 'Navidrome Server',
        album: 'Home NAS Collection',
        albumId: 's1',
        trackNumber: 2,
        duration: Duration(seconds: 209),
        coverPrimary: Color(0xFF312E81),
        coverSecondary: Color(0xFF818CF8),
        lyrics: '[00:00.00]FLAC Direct — Navidrome Server\n'
            '[00:14.00]Bit-perfect audio from home NAS',
      ),
      TrackModel(
        id: 's1-t3',
        sourceType: AudioSourceType.subsonic,
        title: 'Remote Library',
        artist: 'Navidrome Server',
        album: 'Home NAS Collection',
        albumId: 's1',
        trackNumber: 3,
        duration: Duration(seconds: 233),
        coverPrimary: Color(0xFF312E81),
        coverSecondary: Color(0xFF818CF8),
      ),
      TrackModel(
        id: 's2-t1',
        sourceType: AudioSourceType.subsonic,
        title: 'Velvet Sax',
        artist: 'Blue Note Trio',
        album: 'Late Night Jazz',
        albumId: 's2',
        trackNumber: 1,
        duration: Duration(seconds: 198),
        coverPrimary: Color(0xFF4C1D95),
        coverSecondary: Color(0xFFC084FC),
      ),
      TrackModel(
        id: 's2-t2',
        sourceType: AudioSourceType.subsonic,
        title: 'Rainy Corner',
        artist: 'Blue Note Trio',
        album: 'Late Night Jazz',
        albumId: 's2',
        trackNumber: 2,
        duration: Duration(seconds: 222),
        coverPrimary: Color(0xFF4C1D95),
        coverSecondary: Color(0xFFC084FC),
      ),
      TrackModel(
        id: 's2-t3',
        sourceType: AudioSourceType.subsonic,
        title: 'Midnight Bass',
        artist: 'Blue Note Trio',
        album: 'Late Night Jazz',
        albumId: 's2',
        trackNumber: 3,
        duration: Duration(seconds: 246),
        coverPrimary: Color(0xFF4C1D95),
        coverSecondary: Color(0xFFC084FC),
      ),
    ],
  );
}
