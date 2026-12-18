import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Color;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../core/audio/audio_contracts.dart';
import '../../core/models/audio_models.dart';
import '../catalog_source_adapters.dart';
import '../local/local_library_store.dart';
import 'apple_music_channel.dart';

/// Apple Music 官方音源适配器（iOS 原生 MusicKit + Android MusicKit SDK / REST API）
class AppleMusicSourceAdapter extends AudioSourceAdapter
    implements ExternalPlaybackBackend {
  static const String developerTokenSettingKey =
      'apple_music_developer_token_v1';
  static const String musicUserTokenSettingKey =
      'apple_music_user_token_v1';

  final LocalLibraryStore store;
  final AppleMusicPlatformBridge bridge;
  final bool? forceLinuxReceiverMode;
  final Duration timeout;
  http.Client? _httpClient;

  String _developerToken;
  String _musicUserToken;
  AppleMusicPlatformStatus _platformStatus = const AppleMusicPlatformStatus(
    platform: 'unknown',
    authStatus: AppleMusicAuthStatus.notDetermined,
  );
  bool _isSyncing = false;
  String? _lastStatusMessage;
  final List<AlbumModel> _remoteAlbums = [];
  final List<PlaylistModel> _remotePlaylists = [];

  AppleMusicSourceAdapter({
    LocalLibraryStore? store,
    AppleMusicPlatformBridge? bridge,
    http.Client? httpClient,
    String initialDeveloperToken = '',
    String initialMusicUserToken = '',
    this.forceLinuxReceiverMode,
    this.timeout = const Duration(seconds: 15),
  })  : store = store ?? LocalLibraryStore(),
        bridge = bridge ?? MethodChannelAppleMusicBridge(),
        _developerToken = initialDeveloperToken.trim(),
        _musicUserToken = initialMusicUserToken.trim() {
    _httpClient = httpClient;
  }

  http.Client get _client => _httpClient ??= http.Client();

  bool get isLinuxReceiverMode {
    if (forceLinuxReceiverMode != null) return forceLinuxReceiverMode!;
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;
  }

  @override
  AudioSourceType get sourceType => AudioSourceType.appleMusic;

  @override
  ExternalPlaybackBackend? get externalPlayback => this;

  @override
  SourceCapabilities getCapabilities() {
    if (isLinuxReceiverMode) {
      return const SourceCapabilities(
        canSearch: false,
        supportsLyrics: false,
        supportsOfflineCache: false,
        supportsPlaybackSpeed: false,
        supportsFolderBrowse: false,
        supportsDirectControl: false,
        supportsQueueEdit: false,
        isReceiverOnly: true,
      );
    }
    return const SourceCapabilities(
      canSearch: true,
      supportsLyrics: false,
      supportsOfflineCache: false,
      supportsPlaybackSpeed: false,
      supportsFolderBrowse: false,
      supportsDirectControl: true,
      supportsQueueEdit: false,
    );
  }

  @override
  List<String> get capabilityNotices {
    if (isLinuxReceiverMode) {
      return const [
        '开发板 Apple Music 仅作为 AirPlay 2 投屏接收端运行',
        '请使用 iPhone / iPad 将音乐隔空播放到 UltraPod-Lite',
      ];
    }
    return const [
      'Apple Music 受 DRM 保护，不支持离线文件导出与自定义缓存',
      'MusicKit 原生播放器不支持 0.1x–2.0x 变速播放',
      '播放队列由系统 MusicKit 托管，不支持自由重排远程队列',
    ];
  }

  /// 生成针对特定能力的能力降级说明文案
  String degradedFeatureHint(String featureKey) {
    switch (featureKey) {
      case 'speed':
        return 'Apple Music 受 MusicKit 限制，不支持 0.1x–2.0x 倍速播放';
      case 'offline':
        return 'Apple Music 受 DRM 版权保护，不支持离线音频文件导出';
      case 'queue':
        return 'Apple Music 队列由系统播放器托管，暂不支持手动重排';
      case 'lyrics':
        return 'Apple Music 官方 MusicKit 不向第三方开放同步歌词文本';
      case 'receiver':
        return 'Linux 开发板模式仅支持 AirPlay 2 接收投屏';
      default:
        return '当前音源不支持此项操作';
    }
  }

  String get developerToken => _developerToken;
  String get musicUserToken => _musicUserToken;
  bool get hasDeveloperToken => _developerToken.isNotEmpty;
  bool get hasMusicUserToken => _musicUserToken.isNotEmpty;
  AppleMusicPlatformStatus get platformStatus => _platformStatus;
  bool get isAuthorized =>
      _platformStatus.isAuthorized ||
      (hasDeveloperToken && hasMusicUserToken);
  bool get isSyncing => _isSyncing;
  bool get hasRemoteCatalog => _remoteAlbums.isNotEmpty;
  String? get lastStatusMessage => _lastStatusMessage;

  @override
  bool get isExternalPlaybackReady =>
      !isLinuxReceiverMode &&
      _platformStatus.isAuthorized &&
      _platformStatus.nativePlaybackReady;

  @override
  Stream<RemotePlaybackSnapshot> get playbackStateStream =>
      bridge.playbackEvents;

  String get maskedDeveloperToken {
    if (_developerToken.isEmpty) return '未设置';
    if (_developerToken.length <= 10) return '已配置';
    return '${_developerToken.substring(0, 6)}…${_developerToken.substring(_developerToken.length - 4)}';
  }

  Future<void> restorePersistedState() async {
    try {
      final savedDev = await store.loadSetting(developerTokenSettingKey);
      if (savedDev != null && savedDev.trim().isNotEmpty) {
        _developerToken = savedDev.trim();
      }
      final savedUser = await store.loadSetting(musicUserTokenSettingKey);
      if (savedUser != null && savedUser.trim().isNotEmpty) {
        _musicUserToken = savedUser.trim();
      }
    } catch (_) {}
  }

  Future<void> updateDeveloperToken(
    String token, {
    bool persist = true,
  }) async {
    _developerToken = token.trim();
    if (persist) {
      try {
        await store.saveSetting(
          developerTokenSettingKey,
          _developerToken.isEmpty ? null : _developerToken,
        );
      } catch (_) {}
    }
  }

  Future<void> _saveMusicUserToken(String token) async {
    _musicUserToken = token.trim();
    try {
      await store.saveSetting(
        musicUserTokenSettingKey,
        _musicUserToken.isEmpty ? null : _musicUserToken,
      );
    } catch (_) {}
  }

  Future<AppleMusicPlatformStatus> refreshPlatformStatus() async {
    if (isLinuxReceiverMode) {
      _platformStatus = const AppleMusicPlatformStatus(
        platform: 'linux',
        authStatus: AppleMusicAuthStatus.unsupported,
        message: '开发板模式：Apple Music 作为 AirPlay 2 接收端等待投屏',
      );
      return _platformStatus;
    }
    _platformStatus = await bridge.getStatus();
    if ((_platformStatus.musicUserToken ?? '').isNotEmpty) {
      await _saveMusicUserToken(_platformStatus.musicUserToken!);
    }
    return _platformStatus;
  }

  /// 发起 Apple Music 授权（iOS 调用系统 MusicKit 弹窗；Android 呼起官方 App 授权）
  Future<String> authorize() async {
    if (isLinuxReceiverMode) {
      _lastStatusMessage = degradedFeatureHint('receiver');
      return _lastStatusMessage!;
    }
    final status = await bridge.authorize(developerToken: _developerToken);
    _platformStatus = status;
    if ((status.musicUserToken ?? '').isNotEmpty) {
      await _saveMusicUserToken(status.musicUserToken!);
    }
    if (status.isAuthorized) {
      if (!status.hasActiveSubscription && status.platform == 'ios') {
        _lastStatusMessage = '已授权访问媒体资料库（当前账号无有效 Apple Music 订阅，仅可播本地同步曲目）';
      } else {
        _lastStatusMessage = status.message ?? 'Apple Music 授权成功';
      }
    } else {
      _lastStatusMessage =
          status.message ?? 'Apple Music 授权状态：${status.authStatus.label}';
    }
    return _lastStatusMessage!;
  }

  /// 同步 Apple Music 资料库（优先走 iOS 原生 MusicKit；Android / REST 回退 Apple Music API）
  Future<String> syncLibrary({int limit = 60}) async {
    if (isLinuxReceiverMode) {
      _lastStatusMessage = degradedFeatureHint('receiver');
      return _lastStatusMessage!;
    }
    if (_isSyncing) return '正在同步 Apple Music 资料库...';

    _isSyncing = true;
    try {
      // 1. 尝试通过原生通道拉取资料库（iOS MusicLibraryRequest 直接免 Developer Token）
      final nativePayload = await bridge.fetchLibraryCatalog(limit: limit);
      if (nativePayload.tracks.isNotEmpty) {
        _applyRawCatalog(
          rawTracks: nativePayload.tracks,
          rawPlaylists: nativePayload.playlists,
        );
        _lastStatusMessage =
            '已从 Apple Music 同步 ${_countTracks()} 首曲目 / ${_remotePlaylists.length} 个歌单';
        return _lastStatusMessage!;
      }

      // 2. 若持有 Developer Token + Music User Token（Android 授权后），通过官方 REST API 拉取
      if (hasDeveloperToken && hasMusicUserToken) {
        final restTracks = await _fetchRestLibrarySongs(limit: limit);
        final restPlaylists = await _fetchRestLibraryPlaylists(limit: 20);
        if (restTracks.isNotEmpty) {
          _applyRawCatalog(
            rawTracks: restTracks,
            rawPlaylists: restPlaylists,
          );
          _lastStatusMessage =
              '已通过 Apple Music API 同步 ${_countTracks()} 首曲目 / ${_remotePlaylists.length} 个歌单';
          return _lastStatusMessage!;
        }
        _lastStatusMessage = 'Apple Music 资料库为空，请确认账号下已添加歌曲';
        return _lastStatusMessage!;
      }

      _lastStatusMessage = nativePayload.errorMessage ??
          '请先授权 Apple Music（Android 端还需配置 Developer Token）';
      return _lastStatusMessage!;
    } catch (e) {
      _lastStatusMessage = 'Apple Music 资料库同步失败: $e';
      return _lastStatusMessage!;
    } finally {
      _isSyncing = false;
    }
  }

  /// 合规提取 Apple Music 官方 API `editorialVideo` 字段中的循环视频地址
  /// （按竖屏全幅 -> 方形 -> 宽屏优先级读取 HLS `.m3u8` / MP4 URL）
  static String? extractEditorialMotionUrl(Object? editorialVideo) {
    if (editorialVideo is! Map) return null;
    const keys = [
      'motionDetailTall',
      'motionDetailSquare',
      'motionSquareVideo1x1',
      'motionDetailWide',
    ];
    for (final key in keys) {
      final slot = editorialVideo[key];
      if (slot is Map) {
        final rawVideo = slot['video'];
        if (rawVideo is String && rawVideo.trim().isNotEmpty) {
          return rawVideo.trim();
        }
      } else if (slot is String && slot.trim().isNotEmpty) {
        return slot.trim();
      }
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> _fetchRestLibrarySongs({
    required int limit,
  }) async {
    final uri = Uri.https(
      'api.music.apple.com',
      '/v1/me/library/songs',
      {
        'limit': '$limit',
        'include': 'albums',
      },
    );
    final resp = await _client.get(uri, headers: _restHeaders()).timeout(timeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Apple Music API HTTP ${resp.statusCode}');
    }
    final decoded =
        jsonDecode(utf8.decode(resp.bodyBytes, allowMalformed: true))
            as Map<String, dynamic>;
    final albumMotionMap = <String, String>{};
    final included = (decoded['included'] as List?) ?? const [];
    for (final inc in included) {
      if (inc is! Map || inc['type'] != 'albums') continue;
      final incAttrs = inc['attributes'];
      if (incAttrs is! Map) continue;
      final motion = extractEditorialMotionUrl(incAttrs['editorialVideo']);
      final albId = inc['id']?.toString();
      final albName = (incAttrs['name'] as String?)?.trim();
      if (motion != null) {
        if (albId != null && albId.isNotEmpty) albumMotionMap[albId] = motion;
        if (albName != null && albName.isNotEmpty) {
          albumMotionMap[albName] = motion;
        }
      }
    }

    final data = (decoded['data'] as List?) ?? const [];
    final results = <Map<String, dynamic>>[];
    for (var i = 0; i < data.length; i++) {
      final item = data[i];
      if (item is! Map) continue;
      final attrs = item['attributes'];
      if (attrs is! Map) continue;
      final playParams = attrs['playParams'];
      final catalogId = (playParams is Map)
          ? (playParams['catalogId'] as String?) ??
              (playParams['id'] as String?)
          : null;
      final rawArt = attrs['artwork'];
      String? artUrl;
      if (rawArt is Map && rawArt['url'] is String) {
        artUrl = (rawArt['url'] as String)
            .replaceAll('{w}', '500')
            .replaceAll('{h}', '500');
      }
      String? motionUrl = extractEditorialMotionUrl(attrs['editorialVideo']);
      if (motionUrl == null) {
        final rels = item['relationships'];
        final relAlbums = rels is Map ? rels['albums'] : null;
        final relData = relAlbums is Map ? relAlbums['data'] : null;
        if (relData is List && relData.isNotEmpty && relData.first is Map) {
          final relId = (relData.first as Map)['id']?.toString();
          if (relId != null) motionUrl = albumMotionMap[relId];
        }
      }
      final albumName = (attrs['albumName'] as String?) ?? 'Apple Music Library';
      motionUrl ??= albumMotionMap[albumName];

      final trackId = catalogId ?? '${item['id'] ?? 'am-$i'}';
      results.add({
        'id': trackId,
        'catalogId': catalogId ?? trackId,
        'title': (attrs['name'] as String?) ?? 'Apple Music Track',
        'artist': (attrs['artistName'] as String?) ?? 'Apple Music',
        'album': albumName,
        'albumId': 'am-alb:${(attrs['albumName'] as String? ?? 'lib').hashCode}',
        'trackNumber': (attrs['trackNumber'] as num?)?.toInt() ?? (i + 1),
        'durationMs': (attrs['durationInMillis'] as num?)?.toInt() ?? 210000,
        'artworkUrl': artUrl,
        'motionArtworkUrl': motionUrl,
        'format': 'ALAC',
      });
    }
    return results;
  }

  Future<List<Map<String, dynamic>>> _fetchRestLibraryPlaylists({
    required int limit,
  }) async {
    final uri = Uri.https(
      'api.music.apple.com',
      '/v1/me/library/playlists',
      {'limit': '$limit'},
    );
    final resp = await _client.get(uri, headers: _restHeaders()).timeout(timeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return const [];
    }
    final decoded =
        jsonDecode(utf8.decode(resp.bodyBytes, allowMalformed: true))
            as Map<String, dynamic>;
    final data = (decoded['data'] as List?) ?? const [];
    return data.whereType<Map>().map((item) {
      final attrs = (item['attributes'] as Map?) ?? const {};
      final desc = attrs['description'];
      return <String, dynamic>{
        'id': '${item['id'] ?? ''}',
        'name': (attrs['name'] as String?) ?? 'Apple Music 歌单',
        'description':
            desc is Map ? (desc['standard'] as String?) : null,
        'trackIds': const <String>[],
      };
    }).toList(growable: false);
  }

  Map<String, String> _restHeaders() => {
        'Authorization': 'Bearer $_developerToken',
        'Music-User-Token': _musicUserToken,
        'Accept': 'application/json',
      };

  void _applyRawCatalog({
    required List<Map<String, dynamic>> rawTracks,
    required List<Map<String, dynamic>> rawPlaylists,
  }) {
    final tracks = <TrackModel>[];
    for (var i = 0; i < rawTracks.length; i++) {
      final item = rawTracks[i];
      final rawId = '${item['catalogId'] ?? item['id'] ?? 'am-${i + 1}'}';
      final id = rawId.startsWith('am:') ? rawId : 'am:$rawId';
      final durMs = (item['durationMs'] as num?)?.toInt() ?? 210000;
      final albumTitle =
          (item['album'] as String?)?.trim().isNotEmpty == true
              ? (item['album'] as String).trim()
              : 'Apple Music Library';
      final albumId = (item['albumId'] as String?)?.trim().isNotEmpty == true
          ? (item['albumId'] as String).trim()
          : 'am-alb:${albumTitle.hashCode}';
      tracks.add(
        TrackModel(
          id: id,
          sourceType: AudioSourceType.appleMusic,
          title: (item['title'] as String?)?.trim() ?? 'Apple Music Track',
          artist: (item['artist'] as String?)?.trim() ?? 'Apple Music',
          album: albumTitle,
          albumId: albumId,
          trackNumber: (item['trackNumber'] as num?)?.toInt() ?? (i + 1),
          duration: Duration(milliseconds: durMs > 0 ? durMs : 210000),
          uri: 'musickit://$rawId',
          artworkPath: (item['artworkUrl'] as String?)?.trim(),
          motionArtworkUrl: (item['motionArtworkUrl'] as String?)?.trim(),
          coverPrimary: const Color(0xFF881337),
          coverSecondary: const Color(0xFFFB7185),
          format: (item['format'] as String?) ?? 'ALAC',
        ),
      );
    }

    _remoteAlbums
      ..clear()
      ..addAll(groupTracksIntoAlbums(AudioSourceType.appleMusic, tracks));

    final allTrackIds = tracks.map((t) => t.id).toList(growable: false);
    _remotePlaylists
      ..clear()
      ..addAll(
        rawPlaylists.map((p) {
          final rawIds = (p['trackIds'] as List?)
                  ?.map((e) {
                    final s = '$e';
                    return s.startsWith('am:') ? s : 'am:$s';
                  })
                  .toList(growable: false) ??
              const <String>[];
          return PlaylistModel(
            id: 'am-pl:${p['id'] ?? p['name']}',
            sourceType: AudioSourceType.appleMusic,
            name: (p['name'] as String?) ?? 'Apple Music 歌单',
            description: p['description'] as String?,
            trackIds: rawIds.isNotEmpty ? rawIds : allTrackIds,
          );
        }),
      );
  }

  int _countTracks() =>
      _remoteAlbums.fold<int>(0, (sum, a) => sum + a.tracks.length);

  /// 清除本地保存的 Apple Music 授权令牌与已同步缓存
  Future<void> clearSession() async {
    _musicUserToken = '';
    _remoteAlbums.clear();
    _remotePlaylists.clear();
    _platformStatus = AppleMusicPlatformStatus(
      platform: _platformStatus.platform,
      authStatus: AppleMusicAuthStatus.notDetermined,
      isOfficialAppInstalled: _platformStatus.isOfficialAppInstalled,
      isSdkBundled: _platformStatus.isSdkBundled,
      message: '已清除 Apple Music 本地会话',
    );
    _lastStatusMessage = '已退出 Apple Music 会话';
    try {
      await store.saveSetting(musicUserTokenSettingKey, null);
    } catch (_) {}
  }

  /// 提取传给原生 MusicKit 播放器的标准 ID（去除 `am:` 前缀）
  static String stripCatalogId(TrackModel track) {
    final uri = track.uri ?? '';
    if (uri.startsWith('musickit://')) {
      return uri.substring('musickit://'.length);
    }
    if (track.id.startsWith('am:')) {
      return track.id.substring(3);
    }
    return track.id;
  }

  @override
  Future<void> playQueue(List<TrackModel> queue, {int startIndex = 0}) async {
    if (queue.isEmpty) return;
    final ids = queue.map(stripCatalogId).toList(growable: false);
    final err = await bridge.playTrackIds(
      ids,
      startIndex: startIndex.clamp(0, ids.length - 1),
      developerToken: _developerToken,
      musicUserToken: _musicUserToken,
    );
    if (err != null && err.isNotEmpty) {
      _lastStatusMessage = err;
    }
  }

  @override
  Future<void> play() => bridge.play();

  @override
  Future<void> pause() => bridge.pause();

  @override
  Future<void> stop() => bridge.stop();

  @override
  Future<void> seek(Duration position) => bridge.seek(position);

  @override
  Future<void> skipToNext() => bridge.skipToNext();

  @override
  Future<void> skipToPrevious() => bridge.skipToPrevious();

  @override
  Future<void> dispose() => bridge.dispose();

  List<AlbumModel> _activeAlbums() =>
      _remoteAlbums.isNotEmpty ? List.unmodifiable(_remoteAlbums) : _demoAlbums;

  @override
  Future<List<AlbumModel>> fetchAlbums() async => _activeAlbums();

  @override
  Future<List<TrackModel>> fetchTracks() async =>
      _activeAlbums().expand((a) => a.tracks).toList(growable: false);

  @override
  Future<List<ArtistModel>> fetchArtists() async =>
      groupAlbumsIntoArtists(sourceType, _activeAlbums());

  @override
  Future<List<PlaylistModel>> fetchPlaylists() async {
    if (_remotePlaylists.isNotEmpty) {
      return List.unmodifiable(_remotePlaylists);
    }
    final tracks = await fetchTracks();
    return [
      PlaylistModel(
        id: 'appleMusic-featured',
        sourceType: sourceType,
        name: _remoteAlbums.isNotEmpty
            ? 'Apple Music 资料库精选'
            : 'Apple Music 演示歌单',
        description: 'MusicKit 独立音源歌单',
        trackIds: tracks.map((t) => t.id).toList(),
      ),
    ];
  }

  static final List<AlbumModel> _demoAlbums = groupTracksIntoAlbums(
    AudioSourceType.appleMusic,
    const [
      TrackModel(
        id: 'am1-t1',
        sourceType: AudioSourceType.appleMusic,
        title: 'Lossless ALAC',
        artist: 'Apple Music Library',
        album: 'Spatial Classics',
        albumId: 'am1',
        trackNumber: 1,
        duration: Duration(seconds: 185),
        coverPrimary: Color(0xFF881337),
        coverSecondary: Color(0xFFFB7185),
        format: 'ALAC',
      ),
      TrackModel(
        id: 'am1-t2',
        sourceType: AudioSourceType.appleMusic,
        title: 'AirPlay 2 Ready',
        artist: 'Apple Music Library',
        album: 'Spatial Classics',
        albumId: 'am1',
        trackNumber: 2,
        duration: Duration(seconds: 209),
        coverPrimary: Color(0xFF881337),
        coverSecondary: Color(0xFFFB7185),
        format: 'ALAC',
      ),
      TrackModel(
        id: 'am1-t3',
        sourceType: AudioSourceType.appleMusic,
        title: 'MusicKit Track',
        artist: 'Apple Music Library',
        album: 'Spatial Classics',
        albumId: 'am1',
        trackNumber: 3,
        duration: Duration(seconds: 233),
        coverPrimary: Color(0xFF881337),
        coverSecondary: Color(0xFFFB7185),
        format: 'ALAC',
      ),
    ],
  );
}
