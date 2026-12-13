import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ultrapod_lite/core/audio/audio_contracts.dart';
import 'package:ultrapod_lite/core/input/pod_input_bus.dart';
import 'package:ultrapod_lite/core/navigation/pod_state.dart';
import 'package:ultrapod_lite/core/skin/skin_model.dart';
import 'package:ultrapod_lite/sources/local/local_library_store.dart';
import 'package:ultrapod_lite/sources/spotify/spotify_auth.dart';
import 'package:ultrapod_lite/sources/spotify/spotify_channel.dart';
import 'package:ultrapod_lite/sources/spotify/spotify_source_adapter.dart';

class _FakeSpotifyBridge implements SpotifyPlatformBridge {
  final StreamController<RemotePlaybackSnapshot> _events =
      StreamController<RemotePlaybackSnapshot>.broadcast();

  SpotifyAppRemoteStatus statusToReturn;
  String? Function(String authorizeUrl)? onLaunchOAuth;

  final List<String> calls = [];
  final List<String> playedUris = [];
  final List<String> queuedUris = [];
  Duration? lastSeek;

  _FakeSpotifyBridge({
    required this.statusToReturn,
    this.onLaunchOAuth,
  });

  void emitSnapshot(RemotePlaybackSnapshot snapshot) {
    _events.add(snapshot);
  }

  @override
  Stream<RemotePlaybackSnapshot> get playbackEvents => _events.stream;

  @override
  Future<SpotifyAppRemoteStatus> getStatus() async {
    calls.add('getStatus');
    return statusToReturn;
  }

  @override
  Future<String?> launchOAuthSession({
    required String authorizeUrl,
    required String callbackScheme,
  }) async {
    calls.add('launchOAuthSession');
    return onLaunchOAuth?.call(authorizeUrl);
  }

  @override
  Future<SpotifyAppRemoteStatus> connectAppRemote({
    required String clientId,
    required String redirectUri,
    String? accessToken,
  }) async {
    calls.add('connectAppRemote');
    return statusToReturn;
  }

  @override
  Future<void> disconnectAppRemote() async {
    calls.add('disconnectAppRemote');
  }

  @override
  Future<String?> playUri(String spotifyUri) async {
    calls.add('playUri');
    playedUris.add(spotifyUri);
    return null;
  }

  @override
  Future<String?> queueUri(String spotifyUri) async {
    calls.add('queueUri');
    queuedUris.add(spotifyUri);
    return null;
  }

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek');
    lastSeek = position;
  }

  @override
  Future<void> skipToNext() async => calls.add('skipToNext');

  @override
  Future<void> skipToPrevious() async => calls.add('skipToPrevious');

  @override
  Future<void> dispose() async {
    await _events.close();
  }
}

http.Response _utf8Json(Map<String, dynamic> data, {int statusCode = 200}) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    statusCode,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

void main() {
  test('Spotify PKCE 挑战码生成、防 CSRF 校验、自动 Token 刷新、Web API 浏览与 App Remote 播放全链路', () async {
    // 1. 校验 RFC 7636 PKCE S256 计算规范
    final pkce = SpotifyPkcePair.generate();
    expect(pkce.codeVerifier.length, greaterThanOrEqualTo(43));
    expect(pkce.codeChallenge, SpotifyPkcePair.computeChallenge(pkce.codeVerifier));
    expect(pkce.codeChallenge.contains('='), isFalse);

    // 校验错误 state 被拦截
    final badState = SpotifyAuthClient.parseCallbackUri(
      Uri.parse('ultrapod://spotify-callback?code=abc&state=wrong'),
      expectedState: 'expected-state',
    );
    expect(badState.ok, isFalse);
    expect(badState.error, contains('state'));

    // 2. 构造带自动 401 刷新验证的 Mock Spotify Accounts + Web API
    var refreshCount = 0;
    var activeAccessToken = 'token-initial-v1';
    var forceFirstMeTracks401 = true;

    final mockHttp = MockClient((req) async {
      if (req.url.host == 'accounts.spotify.com' &&
          req.url.path == '/api/token') {
        final body = req.bodyFields;
        if (body['grant_type'] == 'authorization_code') {
          expect(body['client_id'], 'sp-client-001');
          expect(body['code'], 'auth-code-999');
          expect((body['code_verifier'] ?? '').length, greaterThanOrEqualTo(43));
          return _utf8Json({
            'access_token': activeAccessToken,
            'refresh_token': 'refresh-token-v1',
            'expires_in': 3600,
            'scope': 'user-read-private user-library-read playlist-read-private',
          });
        }
        if (body['grant_type'] == 'refresh_token') {
          refreshCount++;
          activeAccessToken = 'token-refreshed-v2';
          return _utf8Json({
            'access_token': activeAccessToken,
            'refresh_token': 'refresh-token-v2',
            'expires_in': 3600,
          });
        }
      }

      if (req.url.host == 'api.spotify.com') {
        final authHeader = req.headers['Authorization'];
        if (req.url.path == '/v1/me') {
          return _utf8Json({
            'display_name': 'UltraPod Listener',
            'product': 'premium',
          });
        }
        if (req.url.path == '/v1/me/tracks') {
          // 首次故意返回 401 验证无感 Refresh Token 重试机制
          if (forceFirstMeTracks401 && authHeader == 'Bearer token-initial-v1') {
            forceFirstMeTracks401 = false;
            return _utf8Json({'error': {'status': 401, 'message': 'expired'}},
                statusCode: 401);
          }
          expect(authHeader, 'Bearer token-refreshed-v2');
          return _utf8Json({
            'items': [
              {
                'track': {
                  'id': 'trk101',
                  'name': 'Green Pulse Live',
                  'uri': 'spotify:track:trk101',
                  'duration_ms': 215000,
                  'track_number': 1,
                  'artists': [{'name': 'Nordic Synth'}],
                  'album': {
                    'id': 'alb101',
                    'name': 'Stockholm Night',
                    'images': [{'url': 'https://i.scdn.co/image/alb101'}],
                  },
                },
              },
            ],
          });
        }
        if (req.url.path == '/v1/me/albums') {
          return _utf8Json({
            'items': [
              {
                'album': {
                  'id': 'alb202',
                  'name': 'Analog Green',
                  'images': [{'url': 'https://i.scdn.co/image/alb202'}],
                  'tracks': {
                    'items': [
                      {
                        'id': 'trk202',
                        'name': 'Click Wheel Groove',
                        'uri': 'spotify:track:trk202',
                        'duration_ms': 198000,
                        'track_number': 1,
                        'artists': [{'name': 'Nordic Synth'}],
                      },
                    ],
                  },
                },
              },
            ],
          });
        }
        if (req.url.path == '/v1/me/playlists') {
          return _utf8Json({
            'items': [
              {
                'id': 'pl888',
                'name': '通勤精选歌单',
                'description': 'Spotify 个人歌单',
              },
            ],
          });
        }
      }
      return http.Response('Not Found', 404);
    });

    final bridge = _FakeSpotifyBridge(
      statusToReturn: const SpotifyAppRemoteStatus(
        platform: 'android',
        connectionState: SpotifyRemoteConnectionState.connected,
        isSpotifyAppInstalled: true,
        isSdkBundled: true,
        isConnected: true,
        message: 'Android SpotifyAppRemote 已连接',
      ),
      onLaunchOAuth: (authorizeUrl) {
        final uri = Uri.parse(authorizeUrl);
        final state = uri.queryParameters['state'];
        return 'ultrapod://spotify-callback?code=auth-code-999&state=$state';
      },
    );

    final store = LocalLibraryStore.inMemory();
    final adapter = SpotifySourceAdapter(
      store: store,
      bridge: bridge,
      httpClient: mockHttp,
      initialClientId: 'sp-client-001',
    );
    final bus = PodInputBus();
    final skin = SkinController();
    final pod = PodController(
      inputBus: bus,
      skinController: skin,
      playerEngine: SimulatedPlayerEngine(enableTicker: false),
      spotifyAdapter: adapter,
      libraryStore: store,
    );
    await pod.ready;

    // 执行 PKCE 授权登录
    final authMsg = await pod.authorizeSpotifyWithPkce();
    expect(authMsg, contains('授权成功'));
    expect(adapter.isLoggedIn, isTrue);
    expect(adapter.accountTierLabel, 'Premium');

    // 同步歌单、收藏与专辑（自动触发 401 -> Refresh Token -> 成功）
    final syncMsg = await pod.syncSpotifyLibrary();
    expect(refreshCount, 1);
    expect(adapter.tokens!.accessToken, 'token-refreshed-v2');
    expect(syncMsg, contains('2 首曲目'));

    // 连接 App Remote 并切到 Spotify 音源
    final connMsg = await pod.connectSpotifyAppRemote();
    expect(connMsg, contains('已连接'));
    expect(adapter.isExternalPlaybackReady, isTrue);

    await pod.switchSource(AudioSourceType.spotify);
    expect(pod.currentTracks.length, 2);
    expect(pod.currentPlaylists.any((p) => p.name == '通勤精选歌单'), isTrue);

    // 播放队列应路由到 SpotifyAppRemote（playUri + 后续曲目 queueUri）
    await pod.playQueue(pod.currentTracks, startIndex: 0);
    expect(bridge.playedUris, ['spotify:track:trk101']);
    expect(bridge.queuedUris, ['spotify:track:trk202']);

    // Seek 与实时状态回调
    await pod.seekToPosition(const Duration(seconds: 55));
    expect(bridge.lastSeek, const Duration(seconds: 55));

    bridge.emitSnapshot(
      const RemotePlaybackSnapshot(
        isPlaying: true,
        position: Duration(seconds: 78),
        duration: Duration(seconds: 215),
        trackId: 'sp:trk101',
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(pod.position, const Duration(seconds: 78));
    expect(pod.isPlaying, isTrue);

    pod.dispose();
    bus.dispose();
  });

  test('未安装 Spotify 官方客户端与非 Premium 免费账号时给出友好错误提示', () async {
    // 场景 A：未安装官方客户端
    final notInstalledBridge = _FakeSpotifyBridge(
      statusToReturn: const SpotifyAppRemoteStatus(
        platform: 'ios',
        connectionState: SpotifyRemoteConnectionState.appNotInstalled,
        isSpotifyAppInstalled: false,
        isSdkBundled: false,
        isConnected: false,
        message: '未检测到本机 Spotify 官方客户端，请先在 App Store 安装并登录 Spotify',
      ),
    );
    final adapterA = SpotifySourceAdapter(
      store: LocalLibraryStore.inMemory(),
      bridge: notInstalledBridge,
      initialClientId: 'sp-client-002',
    );
    final msgA = await adapterA.connectAppRemote();
    expect(msgA, contains('未检测到本机 Spotify 官方客户端'));
    expect(adapterA.isExternalPlaybackReady, isFalse);
    await adapterA.dispose();

    // 场景 B：非 Premium 免费账号
    final freeMockHttp = MockClient((req) async {
      if (req.url.host == 'accounts.spotify.com') {
        return _utf8Json({
          'access_token': 'free-access',
          'refresh_token': 'free-refresh',
          'expires_in': 3600,
        });
      }
      if (req.url.path == '/v1/me') {
        return _utf8Json({
          'display_name': 'Free Listener',
          'product': 'free',
        });
      }
      return _utf8Json({});
    });
    final freeBridge = _FakeSpotifyBridge(
      statusToReturn: const SpotifyAppRemoteStatus(
        platform: 'android',
        connectionState: SpotifyRemoteConnectionState.connected,
        isSpotifyAppInstalled: true,
        isSdkBundled: true,
        isConnected: true,
      ),
      onLaunchOAuth: (url) {
        final state = Uri.parse(url).queryParameters['state'];
        return 'ultrapod://spotify-callback?code=free-code&state=$state';
      },
    );
    final adapterB = SpotifySourceAdapter(
      store: LocalLibraryStore.inMemory(),
      bridge: freeBridge,
      httpClient: freeMockHttp,
      initialClientId: 'sp-client-003',
    );
    final loginMsg = await adapterB.authorizeWithPkce();
    expect(adapterB.isNonPremiumAccount, isTrue);
    expect(loginMsg, contains('非 Premium'));

    final connFreeMsg = await adapterB.connectAppRemote();
    expect(connFreeMsg, contains('Spotify Premium'));
    expect(adapterB.isExternalPlaybackReady, isFalse);
    await adapterB.dispose();
  });
}
