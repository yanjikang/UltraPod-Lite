import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Color;
import 'package:http/http.dart' as http;
import '../../core/audio/audio_contracts.dart';
import '../../core/models/audio_models.dart';
import '../catalog_source_adapters.dart';
import '../local/local_library_store.dart';
import 'spotify_auth.dart';
import 'spotify_channel.dart';

/// Spotify 官方适配器：OAuth 2.0 (PKCE) + 自动登录态刷新 + Web API 曲库浏览 + SpotifyAppRemote 控制
class SpotifySourceAdapter extends AudioSourceAdapter
    implements ExternalPlaybackBackend {
  static const String clientIdSettingKey = 'spotify_client_id_v1';
  static const String redirectUriSettingKey = 'spotify_redirect_uri_v1';
  static const String tokenBundleSettingKey = 'spotify_token_bundle_v1';
  static const String defaultRedirectUri = 'ultrapod://spotify-callback';

  final LocalLibraryStore store;
  final SpotifyPlatformBridge bridge;
  final SpotifyAuthClient authClient;
  final Duration timeout;
  http.Client? _httpClient;

  String _clientId;
  String _redirectUri;
  SpotifyTokenBundle? _tokens;
  SpotifyPkcePair? _pendingPkce;
  SpotifyAppRemoteStatus _remoteStatus = const SpotifyAppRemoteStatus(
    platform: 'unknown',
    connectionState: SpotifyRemoteConnectionState.disconnected,
  );
  bool _isSyncing = false;
  String? _lastStatusMessage;
  final List<AlbumModel> _remoteAlbums = [];
  final List<PlaylistModel> _remotePlaylists = [];

  SpotifySourceAdapter({
    LocalLibraryStore? store,
    SpotifyPlatformBridge? bridge,
    SpotifyAuthClient? authClient,
    http.Client? httpClient,
    String initialClientId = '',
    String initialRedirectUri = defaultRedirectUri,
    this.timeout = const Duration(seconds: 15),
  })  : store = store ?? LocalLibraryStore(),
        bridge = bridge ?? MethodChannelSpotifyBridge(),
        authClient = authClient ?? SpotifyAuthClient(httpClient: httpClient),
        _clientId = initialClientId.trim(),
        _redirectUri = initialRedirectUri.trim().isEmpty
            ? defaultRedirectUri
            : initialRedirectUri.trim() {
    _httpClient = httpClient;
  }

  http.Client get _client => _httpClient ??= http.Client();

  @override
  AudioSourceType get sourceType => AudioSourceType.spotify;

  @override
  ExternalPlaybackBackend? get externalPlayback => this;

  @override
  SourceCapabilities getCapabilities() {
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
  List<String> get capabilityNotices => const [
        'Spotify 受 DRM 保护，不支持离线文件导出与 0.1x–2.0x 倍速播放',
        '移动端回放需安装 Spotify 官方客户端并登录 Spotify Premium 账号',
        '非 Premium 账号仍可通过 OAuth 浏览个人歌单、收藏与专辑',
      ];

  String degradedFeatureHint(String featureKey) {
    switch (featureKey) {
      case 'speed':
        return 'SpotifyAppRemote 不支持 0.1x–2.0x 倍速播放';
      case 'offline':
        return 'Spotify 受 DRM 保护，不支持导出或离线缓存音频文件';
      case 'queue':
        return 'Spotify 队列由本机官方客户端托管，不支持自由重排';
      case 'not_premium':
        return '当前为 Spotify 免费账号，完整点播/切歌控制需要 Spotify Premium';
      case 'not_installed':
        return '未检测到本机 Spotify 官方客户端，请先安装并登录 Spotify App';
      default:
        return 'Spotify 当前不支持此项操作';
    }
  }

  String get clientId => _clientId;
  String get redirectUri => _redirectUri;
  bool get isConfigured => _clientId.isNotEmpty;
  SpotifyTokenBundle? get tokens => _tokens;
  bool get isLoggedIn =>
      _tokens != null && (_tokens!.hasAccessToken || _tokens!.hasRefreshToken);
  bool get isNonPremiumAccount => _tokens?.isKnownNonPremium == true;
  String get accountDisplayName => _tokens?.displayName ?? '';
  String get accountTierLabel {
    final product = (_tokens?.product ?? '').trim().toLowerCase();
    if (product.isEmpty) return isLoggedIn ? '已登录' : '未登录';
    if (product == 'premium') return 'Premium';
    return '免费版 ($product)';
  }

  SpotifyAppRemoteStatus get remoteStatus => _remoteStatus;
  bool get isSyncing => _isSyncing;
  bool get hasRemoteCatalog => _remoteAlbums.isNotEmpty;
  String? get lastStatusMessage => _lastStatusMessage;

  @override
  bool get isExternalPlaybackReady =>
      _remoteStatus.isConnected && !isNonPremiumAccount;

  @override
  Stream<RemotePlaybackSnapshot> get playbackStateStream =>
      bridge.playbackEvents;

  String get maskedClientId {
    if (_clientId.isEmpty) return '点击设置';
    if (_clientId.length <= 10) return _clientId;
    return '${_clientId.substring(0, 6)}…${_clientId.substring(_clientId.length - 4)}';
  }

  Future<void> restorePersistedState() async {
    try {
      final savedClient = await store.loadSetting(clientIdSettingKey);
      if (savedClient != null && savedClient.trim().isNotEmpty) {
        _clientId = savedClient.trim();
      }
      final savedRedirect = await store.loadSetting(redirectUriSettingKey);
      if (savedRedirect != null && savedRedirect.trim().isNotEmpty) {
        _redirectUri = savedRedirect.trim();
      }
      final savedTokenRaw = await store.loadSetting(tokenBundleSettingKey);
      if (savedTokenRaw != null && savedTokenRaw.trim().isNotEmpty) {
        final decoded = jsonDecode(savedTokenRaw);
        if (decoded is Map<String, dynamic>) {
          _tokens = SpotifyTokenBundle.fromJson(decoded);
        }
      }
    } catch (_) {}
  }

  Future<void> updateCredentials({
    String? clientId,
    String? redirectUri,
    bool persist = true,
  }) async {
    if (clientId != null) {
      _clientId = clientId.trim();
    }
    if (redirectUri != null) {
      final cleaned = redirectUri.trim();
      _redirectUri = cleaned.isEmpty ? defaultRedirectUri : cleaned;
    }
    if (persist) {
      try {
        await store.saveSetting(
          clientIdSettingKey,
          _clientId.isEmpty ? null : _clientId,
        );
        await store.saveSetting(redirectUriSettingKey, _redirectUri);
      } catch (_) {}
    }
  }

  Future<void> _persistTokens() async {
    try {
      await store.saveSetting(
        tokenBundleSettingKey,
        _tokens == null ? null : jsonEncode(_tokens!.toJson()),
      );
    } catch (_) {}
  }

  /// 生成 OAuth 2.0 PKCE 授权链接（支持系统浏览器自动拉起或桌面端手动复制粘贴回调 URL）
  Uri createPkceAuthorizationUri({SpotifyPkcePair? overridePkce}) {
    final pkce = overridePkce ?? SpotifyPkcePair.generate();
    _pendingPkce = pkce;
    return authClient.buildAuthorizationUri(
      clientId: _clientId,
      redirectUri: _redirectUri,
      pkce: pkce,
    );
  }

  /// 一键执行 Spotify OAuth 2.0 (PKCE) 授权登录
  Future<String> authorizeWithPkce() async {
    if (!isConfigured) {
      _lastStatusMessage = '请先配置 Spotify Developer Client ID';
      return _lastStatusMessage!;
    }
    final authUri = createPkceAuthorizationUri();
    final scheme = Uri.tryParse(_redirectUri)?.scheme ?? 'ultrapod';
    final callbackUrl = await bridge.launchOAuthSession(
      authorizeUrl: authUri.toString(),
      callbackScheme: scheme,
    );
    if (callbackUrl == null || callbackUrl.trim().isEmpty) {
      _lastStatusMessage =
          '未收到 OAuth 回调（请确认在移动端真机授权，或在菜单中手动粘贴回调链接）';
      return _lastStatusMessage!;
    }
    return completePkceCallback(callbackUrl);
  }

  /// 使用 OAuth 回调 URL 完成 PKCE 授权码换取与账号订阅检测
  Future<String> completePkceCallback(String callbackUrl) async {
    final pkce = _pendingPkce;
    if (!isConfigured) {
      _lastStatusMessage = '请先配置 Spotify Client ID';
      return _lastStatusMessage!;
    }
    if (pkce == null) {
      _lastStatusMessage = '尚未发起 OAuth 授权会话，请先点击开始授权';
      return _lastStatusMessage!;
    }

    final parsedUri = Uri.tryParse(callbackUrl.trim());
    if (parsedUri == null) {
      _lastStatusMessage = '无效的 OAuth 回调链接';
      return _lastStatusMessage!;
    }

    final cbResult = SpotifyAuthClient.parseCallbackUri(
      parsedUri,
      expectedState: pkce.state,
    );
    if (!cbResult.ok) {
      _lastStatusMessage = cbResult.error ?? 'Spotify 授权失败';
      return _lastStatusMessage!;
    }

    try {
      final tokenBundle = await authClient.exchangeAuthorizationCode(
        clientId: _clientId,
        redirectUri: _redirectUri,
        code: cbResult.code!,
        codeVerifier: pkce.codeVerifier,
      );
      _pendingPkce = null;
      _tokens = tokenBundle;
      await _persistTokens();

      await _refreshUserProfile();
      if (isNonPremiumAccount) {
        _lastStatusMessage =
            'Spotify 已登录 (${accountDisplayName.isEmpty ? "免费账号" : accountDisplayName})，非 Premium 账号仅支持浏览歌单/曲库，完整控制需 Premium';
      } else {
        _lastStatusMessage =
            'Spotify PKCE 授权成功 (${accountDisplayName.isEmpty ? accountTierLabel : "$accountDisplayName · $accountTierLabel"})';
      }
      return _lastStatusMessage!;
    } catch (e) {
      _lastStatusMessage = 'Spotify 换取登录令牌失败: $e';
      return _lastStatusMessage!;
    }
  }

  /// 确保持有未过期的 Access Token（过期时自动通过 Refresh Token 无感刷新）
  Future<String?> ensureValidAccessToken({
    bool forceRefresh = false,
    DateTime? now,
  }) async {
    final current = _tokens;
    if (current == null) return null;

    final checkNow = now ?? DateTime.now();
    if (!forceRefresh &&
        current.hasAccessToken &&
        !current.isExpiredAt(checkNow)) {
      return current.accessToken;
    }

    if (!current.hasRefreshToken || !isConfigured) {
      _lastStatusMessage = 'Spotify 登录态已过期，请重新执行 OAuth PKCE 授权';
      return null;
    }

    try {
      final refreshed = await authClient.refreshAccessToken(
        clientId: _clientId,
        refreshToken: current.refreshToken,
        previous: current,
        now: checkNow,
      );
      _tokens = refreshed;
      await _persistTokens();
      return refreshed.accessToken;
    } catch (e) {
      _lastStatusMessage = 'Spotify 登录态自动刷新失败，请重新授权: $e';
      return null;
    }
  }

  /// 连接本机 SpotifyAppRemote SDK（处理未安装官方 App / 未集成 SDK / 非 Premium 友好提示）
  Future<String> connectAppRemote() async {
    if (!isConfigured) {
      _lastStatusMessage = '请先配置 Spotify Client ID';
      return _lastStatusMessage!;
    }
    if (isNonPremiumAccount) {
      _remoteStatus = const SpotifyAppRemoteStatus(
        platform: 'mobile',
        connectionState: SpotifyRemoteConnectionState.notPremium,
        isSpotifyAppInstalled: true,
        isSdkBundled: true,
        isConnected: false,
        message: '当前账号为 Spotify 免费版，App Remote 播放控制需要 Premium 订阅',
      );
      _lastStatusMessage = degradedFeatureHint('not_premium');
      return _lastStatusMessage!;
    }

    final token = await ensureValidAccessToken();
    final status = await bridge.connectAppRemote(
      clientId: _clientId,
      redirectUri: _redirectUri,
      accessToken: token,
    );
    _remoteStatus = status;

    switch (status.connectionState) {
      case SpotifyRemoteConnectionState.connected:
        _lastStatusMessage =
            status.message ?? '已连接本机 SpotifyAppRemote，可直接控制播放';
        break;
      case SpotifyRemoteConnectionState.appNotInstalled:
        _lastStatusMessage =
            status.message ?? degradedFeatureHint('not_installed');
        break;
      case SpotifyRemoteConnectionState.notPremium:
        _lastStatusMessage =
            status.message ?? degradedFeatureHint('not_premium');
        break;
      case SpotifyRemoteConnectionState.sdkNotBundled:
        _lastStatusMessage = status.message ??
            '未集成 SpotifyAppRemote SDK（仍可正常使用 Web API 浏览个人歌单与收藏）';
        break;
      default:
        _lastStatusMessage =
            status.message ?? 'SpotifyAppRemote 状态：${status.connectionState.label}';
        break;
    }
    return _lastStatusMessage!;
  }

  /// 同步 Spotify 个人歌单、红心收藏曲目与收藏专辑（自动处理 401 刷新重试）
  Future<String> syncLibrary({int limit = 25}) async {
    if (_isSyncing) return '正在同步 Spotify 个人曲库...';
    if (!isLoggedIn) {
      _lastStatusMessage = '请先完成 Spotify OAuth 2.0 (PKCE) 授权登录';
      return _lastStatusMessage!;
    }

    _isSyncing = true;
    try {
      await _refreshUserProfile();
      final tracksById = <String, TrackModel>{};
      final playlists = <PlaylistModel>[];

      // 1. 拉取个人收藏曲目 (/v1/me/tracks)
      final savedTracksResp =
          await _authorizedGet('/v1/me/tracks', {'limit': '$limit'});
      if (savedTracksResp != null && savedTracksResp.statusCode == 200) {
        final decoded = _decodeJsonMap(savedTracksResp.bodyBytes);
        final items = (decoded['items'] as List?) ?? const [];
        final savedIds = <String>[];
        for (var i = 0; i < items.length; i++) {
          final row = items[i];
          if (row is! Map) continue;
          final trackObj = row['track'];
          if (trackObj is! Map<String, dynamic>) continue;
          final track = _parseTrackJson(trackObj, fallbackNumber: i + 1);
          if (track != null) {
            tracksById[track.id] = track;
            savedIds.add(track.id);
          }
        }
        if (savedIds.isNotEmpty) {
          playlists.add(
            PlaylistModel(
              id: 'sp-pl:saved-tracks',
              sourceType: AudioSourceType.spotify,
              name: 'Spotify 已点赞歌曲',
              description: '来自 /v1/me/tracks',
              trackIds: savedIds,
            ),
          );
        }
      }

      // 2. 拉取个人收藏专辑 (/v1/me/albums)
      final savedAlbumsResp =
          await _authorizedGet('/v1/me/albums', {'limit': '12'});
      if (savedAlbumsResp != null && savedAlbumsResp.statusCode == 200) {
        final decoded = _decodeJsonMap(savedAlbumsResp.bodyBytes);
        final items = (decoded['items'] as List?) ?? const [];
        for (final row in items) {
          if (row is! Map) continue;
          final alb = row['album'];
          if (alb is! Map<String, dynamic>) continue;
          final albId = 'sp-alb:${alb['id'] ?? alb['name']}';
          final albName = (alb['name'] as String?) ?? 'Spotify Album';
          final artUrl = _extractFirstImageUrl(alb['images']);
          final tracksNode = alb['tracks'];
          final trackItems = (tracksNode is Map)
              ? ((tracksNode['items'] as List?) ?? const [])
              : const [];
          for (var i = 0; i < trackItems.length; i++) {
            final t = trackItems[i];
            if (t is! Map<String, dynamic>) continue;
            final enriched = Map<String, dynamic>.from(t)
              ..putIfAbsent(
                'album',
                () => {
                  'id': alb['id'],
                  'name': albName,
                  'images': alb['images'],
                },
              );
            final parsed = _parseTrackJson(
              enriched,
              fallbackNumber: i + 1,
              overrideAlbumId: albId,
              overrideArtworkUrl: artUrl,
            );
            if (parsed != null) {
              tracksById.putIfAbsent(parsed.id, () => parsed);
            }
          }
        }
      }

      // 3. 拉取个人歌单 (/v1/me/playlists)
      final playlistsResp =
          await _authorizedGet('/v1/me/playlists', {'limit': '20'});
      if (playlistsResp != null && playlistsResp.statusCode == 200) {
        final decoded = _decodeJsonMap(playlistsResp.bodyBytes);
        final items = (decoded['items'] as List?) ?? const [];
        final allKnownIds = tracksById.keys.toList(growable: false);
        for (final row in items) {
          if (row is! Map) continue;
          final pid = '${row['id'] ?? ''}';
          final name = (row['name'] as String?)?.trim() ?? 'Spotify 歌单';
          if (pid.isEmpty) continue;
          playlists.add(
            PlaylistModel(
              id: 'sp-pl:$pid',
              sourceType: AudioSourceType.spotify,
              name: name,
              description: (row['description'] as String?)?.trim(),
              trackIds: allKnownIds,
            ),
          );
        }
      }

      final allTracks = tracksById.values.toList(growable: false);
      if (allTracks.isEmpty) {
        _lastStatusMessage =
            'Spotify 曲库为空或权限不足（请检查已点赞歌曲/收藏专辑）';
        return _lastStatusMessage!;
      }

      _remoteAlbums
        ..clear()
        ..addAll(groupTracksIntoAlbums(AudioSourceType.spotify, allTracks));
      _remotePlaylists
        ..clear()
        ..addAll(playlists);

      final tierTip = isNonPremiumAccount ? '（免费账号仅浏览）' : '';
      _lastStatusMessage =
          'Spotify 已同步 ${allTracks.length} 首曲目 / ${playlists.length} 个歌单$tierTip';
      return _lastStatusMessage!;
    } catch (e) {
      _lastStatusMessage = 'Spotify 曲库同步失败: $e';
      return _lastStatusMessage!;
    } finally {
      _isSyncing = false;
    }
  }

  Future<void> _refreshUserProfile() async {
    final resp = await _authorizedGet('/v1/me');
    if (resp == null || resp.statusCode != 200 || _tokens == null) return;
    final map = _decodeJsonMap(resp.bodyBytes);
    final name = (map['display_name'] as String?)?.trim();
    final product = (map['product'] as String?)?.trim();
    _tokens = _tokens!.copyWith(
      displayName: (name != null && name.isNotEmpty) ? name : _tokens!.displayName,
      product: (product != null && product.isNotEmpty) ? product : _tokens!.product,
    );
    await _persistTokens();
  }

  Future<http.Response?> _authorizedGet(
    String path, [
    Map<String, String>? query,
  ]) async {
    var access = await ensureValidAccessToken();
    if (access == null) return null;

    final uri = Uri.https('api.spotify.com', path, query);
    var resp = await _client
        .get(
          uri,
          headers: {
            'Authorization': 'Bearer $access',
            'Accept': 'application/json',
          },
        )
        .timeout(timeout);

    // 401 时强制触发一次 Refresh Token 无感续期并重试
    if (resp.statusCode == 401 && _tokens?.hasRefreshToken == true) {
      access = await ensureValidAccessToken(forceRefresh: true);
      if (access == null) return resp;
      resp = await _client
          .get(
            uri,
            headers: {
              'Authorization': 'Bearer $access',
              'Accept': 'application/json',
            },
          )
          .timeout(timeout);
    }
    return resp;
  }

  static TrackModel? _parseTrackJson(
    Map<String, dynamic> json, {
    required int fallbackNumber,
    String? overrideAlbumId,
    String? overrideArtworkUrl,
  }) {
    final rawId = (json['id'] as String?)?.trim();
    if (rawId == null || rawId.isEmpty) return null;
    final title = (json['name'] as String?)?.trim() ?? 'Spotify Track';
    final artistsNode = json['artists'];
    var artist = 'Spotify Artist';
    if (artistsNode is List && artistsNode.isNotEmpty) {
      final names = artistsNode
          .whereType<Map>()
          .map((a) => (a['name'] as String?)?.trim())
          .whereType<String>()
          .where((n) => n.isNotEmpty)
          .toList();
      if (names.isNotEmpty) {
        artist = names.join(', ');
      }
    }
    final albumNode = json['album'];
    final albumName = (albumNode is Map && albumNode['name'] is String)
        ? (albumNode['name'] as String).trim()
        : 'Spotify Library';
    final albumId = overrideAlbumId ??
        'sp-alb:${(albumNode is Map ? albumNode['id'] : null) ?? albumName.hashCode}';
    final artUrl = overrideArtworkUrl ??
        (albumNode is Map ? _extractFirstImageUrl(albumNode['images']) : null);
    final durMs = (json['duration_ms'] as num?)?.toInt() ?? 200000;
    final uri = (json['uri'] as String?)?.trim() ?? 'spotify:track:$rawId';
    return TrackModel(
      id: 'sp:$rawId',
      sourceType: AudioSourceType.spotify,
      title: title,
      artist: artist,
      album: albumName,
      albumId: albumId,
      trackNumber: (json['track_number'] as num?)?.toInt() ?? fallbackNumber,
      duration: Duration(milliseconds: durMs > 0 ? durMs : 200000),
      uri: uri,
      artworkPath: artUrl,
      coverPrimary: const Color(0xFF14532D),
      coverSecondary: const Color(0xFF1DB954),
      format: 'OGG',
    );
  }

  static String? _extractFirstImageUrl(Object? imagesNode) {
    if (imagesNode is List && imagesNode.isNotEmpty) {
      final first = imagesNode.first;
      if (first is Map && first['url'] is String) {
        return (first['url'] as String).trim();
      }
    }
    return null;
  }

  static Map<String, dynamic> _decodeJsonMap(List<int> bytes) {
    final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
    return decoded is Map<String, dynamic> ? decoded : const {};
  }

  /// 退出登录并清除本地持久化 Token 与同步缓存
  Future<void> logout() async {
    await bridge.disconnectAppRemote();
    _tokens = null;
    _pendingPkce = null;
    _remoteAlbums.clear();
    _remotePlaylists.clear();
    _remoteStatus = SpotifyAppRemoteStatus(
      platform: _remoteStatus.platform,
      connectionState: SpotifyRemoteConnectionState.disconnected,
      isSpotifyAppInstalled: _remoteStatus.isSpotifyAppInstalled,
      isSdkBundled: _remoteStatus.isSdkBundled,
      isConnected: false,
      message: '已退出 Spotify 账号',
    );
    _lastStatusMessage = '已退出 Spotify 登录并清除本地令牌';
    await _persistTokens();
  }

  static String resolveSpotifyUri(TrackModel track) {
    final uri = (track.uri ?? '').trim();
    if (uri.startsWith('spotify:')) return uri;
    final rawId = track.id.startsWith('sp:') ? track.id.substring(3) : track.id;
    return 'spotify:track:$rawId';
  }

  @override
  Future<void> playQueue(List<TrackModel> queue, {int startIndex = 0}) async {
    if (queue.isEmpty) return;
    if (isNonPremiumAccount) {
      _lastStatusMessage = degradedFeatureHint('not_premium');
      return;
    }
    final idx = startIndex.clamp(0, queue.length - 1);
    final firstUri = resolveSpotifyUri(queue[idx]);
    final err = await bridge.playUri(firstUri);
    if (err != null && err.isNotEmpty) {
      _lastStatusMessage = err;
      return;
    }
    // 将紧随其后的最多 5 首曲目入队到本机 Spotify App Remote 播放队列
    final end = (idx + 6).clamp(0, queue.length);
    for (var i = idx + 1; i < end; i++) {
      await bridge.queueUri(resolveSpotifyUri(queue[i]));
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
        id: 'spotify-featured',
        sourceType: sourceType,
        name: _remoteAlbums.isNotEmpty ? 'Spotify 个人精选' : 'Spotify 演示歌单',
        description: 'Spotify 独立音源歌单',
        trackIds: tracks.map((t) => t.id).toList(),
      ),
    ];
  }

  static final List<AlbumModel> _demoAlbums = groupTracksIntoAlbums(
    AudioSourceType.spotify,
    const [
      TrackModel(
        id: 'sp1-t1',
        sourceType: AudioSourceType.spotify,
        title: 'Green Pulse',
        artist: 'Discover Weekly',
        album: 'Spotify Connect Mix',
        albumId: 'sp1',
        trackNumber: 1,
        duration: Duration(seconds: 185),
        uri: 'spotify:track:demo1',
        coverPrimary: Color(0xFF14532D),
        coverSecondary: Color(0xFF1DB954),
        format: 'OGG',
      ),
      TrackModel(
        id: 'sp1-t2',
        sourceType: AudioSourceType.spotify,
        title: 'Algorithm Free',
        artist: 'Discover Weekly',
        album: 'Spotify Connect Mix',
        albumId: 'sp1',
        trackNumber: 2,
        duration: Duration(seconds: 209),
        uri: 'spotify:track:demo2',
        coverPrimary: Color(0xFF14532D),
        coverSecondary: Color(0xFF1DB954),
        format: 'OGG',
      ),
      TrackModel(
        id: 'sp1-t3',
        sourceType: AudioSourceType.spotify,
        title: 'Daily Mix 01',
        artist: 'Discover Weekly',
        album: 'Spotify Connect Mix',
        albumId: 'sp1',
        trackNumber: 3,
        duration: Duration(seconds: 233),
        uri: 'spotify:track:demo3',
        coverPrimary: Color(0xFF14532D),
        coverSecondary: Color(0xFF1DB954),
        format: 'OGG',
      ),
    ],
  );
}
