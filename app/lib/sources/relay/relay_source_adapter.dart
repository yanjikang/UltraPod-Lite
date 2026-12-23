import 'dart:ui' show Color;

import '../../core/audio/audio_contracts.dart';
import '../../core/models/audio_models.dart';
import '../catalog_source_adapters.dart'
    show groupAlbumsIntoArtists, groupTracksIntoAlbums;
import '../local/local_library_store.dart';
import 'relay_auth_client.dart';

/// 自托管中继音源适配器（网易云 / QQ 音乐共用契约，状态严格按音源隔离）
class RelaySourceAdapter extends AudioSourceAdapter {
  @override
  final AudioSourceType sourceType;
  final RelayAuthClient authClient;

  List<TrackModel> _tracks = const [];
  List<AlbumModel> _albums = const [];
  List<ArtistModel> _artists = const [];
  List<PlaylistModel> _playlists = const [];
  bool _isSyncing = false;
  String? _syncError;
  String? _lastPlaybackError;

  RelaySourceAdapter({
    required this.sourceType,
    required LocalLibraryStore store,
    RelayAuthClient? authClient,
  })  : assert(
          sourceType == AudioSourceType.netease ||
              sourceType == AudioSourceType.qqMusic,
          'RelaySourceAdapter only supports netease or qqMusic',
        ),
        authClient = authClient ??
            RelayAuthClient(sourceType: sourceType, store: store);

  bool get isSyncing => _isSyncing;
  bool get hasRemoteCatalog => _tracks.isNotEmpty;
  String? get syncError => _syncError;
  String? get lastPlaybackError => _lastPlaybackError;
  bool get isLoggedIn => authClient.isLoggedIn;

  /// 清空内存中的已同步曲库缓存（退出登录时调用，防止旧曲目残留）
  void clearCatalog() {
    _tracks = const [];
    _albums = const [];
    _artists = const [];
    _playlists = const [];
    _syncError = null;
    _lastPlaybackError = null;
  }

  Color get _primaryColor => sourceType == AudioSourceType.netease
      ? const Color(0xFFC20C0C)
      : const Color(0xFF31C27C);
  Color get _secondaryColor => sourceType == AudioSourceType.netease
      ? const Color(0xFFF29191)
      : const Color(0xFFA3E6C5);

  @override
  SourceCapabilities getCapabilities() {
    return const SourceCapabilities(
      canSearch: false,
      supportsLyrics: true,
      supportsOfflineCache: false,
      supportsPlaybackSpeed: true,
      supportsFolderBrowse: false,
      supportsDirectControl: true,
      supportsQueueEdit: true,
      supportsLocalScan: false,
    );
  }

  @override
  List<String> get capabilityNotices => [
        authClient.isDirectMode
            ? '个人自用手机直连模式（免电脑中继）：登录 Cookie 仅存本机 SQLite'
            : '个人自用自托管中继音源：登录 Cookie 仅存本机并逐次携带至 ${authClient.baseUrl}',
        '受平台风控与会员权益限制，部分歌曲可能仅可试听或无法取流',
        '不支持离线导出；非官方接口可能随平台策略变化失效',
      ];

  Future<void> restorePersistedState() async {
    await authClient.restorePersistedState();
    if (!authClient.isLoggedIn) return;
    try {
      await syncLibrary();
    } catch (_) {
      // 首屏启动不因中继暂不可用而失败
    }
  }

  /// 拉取用户歌单与曲目并刷新本音源曲库（不影响其它音源）
  Future<bool> syncLibrary() async {
    if (_isSyncing) return false;
    if (!authClient.isLoggedIn && !await authClient.checkStatus()) {
      _syncError = '尚未登录，请先在中继配置页完成登录';
      return false;
    }
    _isSyncing = true;
    _syncError = null;
    try {
      final rawPlaylists = await authClient.fetchPlaylists();
      final seen = <String>{};
      final tracks = <TrackModel>[];
      final playlists = <PlaylistModel>[];

      for (final raw in rawPlaylists) {
        final id = (raw['id'] as String?)?.trim() ?? '';
        if (id.isEmpty) continue;
        final detail = await authClient.fetchPlaylistDetail(id);
        final rawTracks = (detail['tracks'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        final ids = <String>[];
        for (var i = 0; i < rawTracks.length; i++) {
          final t = _mapTrack(rawTracks[i], i);
          if (t.id.isEmpty) continue;
          ids.add(t.id);
          if (seen.add(t.id)) tracks.add(t);
        }
        final pl = (detail['playlist'] as Map<String, dynamic>?) ?? raw;
        playlists.add(
          PlaylistModel(
            id: id,
            sourceType: sourceType,
            name: (pl['name'] as String?)?.trim().isNotEmpty == true
                ? pl['name'] as String
                : '未命名歌单',
            description: pl['description'] as String?,
            trackIds: ids,
          ),
        );
      }

      _tracks = List.unmodifiable(tracks);
      _playlists = List.unmodifiable(playlists);
      _albums = List.unmodifiable(groupTracksIntoAlbums(sourceType, _tracks));
      _artists = List.unmodifiable(groupAlbumsIntoArtists(sourceType, _albums));
      return true;
    } catch (e) {
      _syncError = e.toString();
      return false;
    } finally {
      _isSyncing = false;
    }
  }

  TrackModel _mapTrack(Map<String, dynamic> raw, int index) {
    final id = (raw['id'] as String?)?.trim() ?? '';
    final albumName = (raw['album'] as String?)?.trim() ?? '未知专辑';
    final albumId = (raw['albumId'] as String?)?.trim();
    return TrackModel(
      id: id,
      sourceType: sourceType,
      title: (raw['title'] as String?)?.trim().isNotEmpty == true
          ? raw['title'] as String
          : '未知曲目',
      artist: (raw['artist'] as String?)?.trim().isNotEmpty == true
          ? raw['artist'] as String
          : '未知歌手',
      album: albumName,
      albumId: (albumId == null || albumId.isEmpty)
          ? '${sourceType.name}-$albumName'
          : albumId,
      trackNumber: (raw['trackNumber'] as num?)?.toInt() ?? (index + 1),
      duration: Duration(
        milliseconds: (raw['durationMs'] as num?)?.toInt() ?? 0,
      ),
      artworkPath: (raw['artworkUrl'] as String?)?.trim().isNotEmpty == true
          ? raw['artworkUrl'] as String
          : null,
      coverPrimary: _primaryColor,
      coverSecondary: _secondaryColor,
      format: 'STREAM',
    );
  }

  @override
  Future<List<TrackModel>> fetchTracks() async => _tracks;

  @override
  Future<List<AlbumModel>> fetchAlbums() async => _albums;

  @override
  Future<List<ArtistModel>> fetchArtists() async => _artists;

  @override
  Future<List<PlaylistModel>> fetchPlaylists() async => _playlists;

  /// 播放前换取有时效的签名播放地址（凭据不进入 URL）
  Future<TrackModel?> resolvePlayableTrack(TrackModel track) async {
    if (track.sourceType != sourceType) return null;
    if (track.uri != null && track.uri!.isNotEmpty) return track;
    try {
      final data = await authClient.fetchTrackUrl(track.id);
      final url = (data['url'] as String?)?.trim() ?? '';
      if (data['available'] != true || url.isEmpty) {
        _lastPlaybackError = (data['reason'] as String?) ?? '无法获取播放地址';
        return null;
      }
      _lastPlaybackError = null;
      return track.copyWith(uri: url);
    } catch (e) {
      _lastPlaybackError = e.toString();
      return null;
    }
  }

  /// 按曲目拉取 LRC 歌词
  Future<String?> fetchLyrics(TrackModel track) async {
    if (track.sourceType != sourceType) return null;
    try {
      final lrc = await authClient.fetchLyric(track.id);
      return lrc.trim().isEmpty ? null : lrc;
    } catch (_) {
      return null;
    }
  }

  /// 释放自托管中继 HTTP 客户端
  void dispose() => authClient.httpClient.close();
}
