import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ultrapod_lite/core/audio/audio_contracts.dart';
import 'package:ultrapod_lite/core/input/pod_input_bus.dart';
import 'package:ultrapod_lite/core/navigation/pod_state.dart';
import 'package:ultrapod_lite/core/skin/skin_model.dart';
import 'package:ultrapod_lite/sources/apple_music/apple_music_channel.dart';
import 'package:ultrapod_lite/sources/apple_music/apple_music_source_adapter.dart';
import 'package:ultrapod_lite/sources/local/local_library_store.dart';
import 'package:ultrapod_lite/widgets/pod_screen.dart';

class _FakeAppleMusicBridge implements AppleMusicPlatformBridge {
  final StreamController<RemotePlaybackSnapshot> _events =
      StreamController<RemotePlaybackSnapshot>.broadcast();

  AppleMusicPlatformStatus statusToReturn;
  AppleMusicNativeCatalogPayload catalogToReturn;

  final List<String> calls = [];
  List<String> lastPlayedIds = const [];
  int lastStartIndex = 0;
  Duration? lastSeek;

  _FakeAppleMusicBridge({
    required this.statusToReturn,
    this.catalogToReturn = const AppleMusicNativeCatalogPayload(),
  });

  void emitSnapshot(RemotePlaybackSnapshot snapshot) {
    _events.add(snapshot);
  }

  @override
  Stream<RemotePlaybackSnapshot> get playbackEvents => _events.stream;

  @override
  Future<AppleMusicPlatformStatus> getStatus() async {
    calls.add('getStatus');
    return statusToReturn;
  }

  @override
  Future<AppleMusicPlatformStatus> authorize({String? developerToken}) async {
    calls.add('authorize');
    return statusToReturn;
  }

  @override
  Future<AppleMusicNativeCatalogPayload> fetchLibraryCatalog({
    int limit = 60,
  }) async {
    calls.add('fetchLibraryCatalog');
    return catalogToReturn;
  }

  @override
  Future<String?> playTrackIds(
    List<String> trackIds, {
    int startIndex = 0,
    String? developerToken,
    String? musicUserToken,
  }) async {
    calls.add('playTrackIds');
    lastPlayedIds = List<String>.from(trackIds);
    lastStartIndex = startIndex;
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

void main() {
  test('iOS MusicKit 授权、资料库同步与外部原生播放路由完全贯通且多音源隔离', () async {
    final bridge = _FakeAppleMusicBridge(
      statusToReturn: const AppleMusicPlatformStatus(
        platform: 'ios',
        authStatus: AppleMusicAuthStatus.authorized,
        hasActiveSubscription: true,
        nativePlaybackReady: true,
        isOfficialAppInstalled: true,
        isSdkBundled: true,
        message: 'iOS MusicKit 已授权',
      ),
      catalogToReturn: const AppleMusicNativeCatalogPayload(
        tracks: [
          {
            'id': '1440857781',
            'catalogId': '1440857781',
            'title': 'Midnight City (ALAC)',
            'artist': 'M83',
            'album': 'Hurry Up, We\'re Dreaming',
            'albumId': 'am-alb-m83',
            'trackNumber': 1,
            'durationMs': 243000,
            'artworkUrl': 'https://example.com/m83.jpg',
            'format': 'ALAC',
          },
          {
            'id': '1440857782',
            'catalogId': '1440857782',
            'title': 'Wait',
            'artist': 'M83',
            'album': 'Hurry Up, We\'re Dreaming',
            'albumId': 'am-alb-m83',
            'trackNumber': 2,
            'durationMs': 343000,
            'format': 'ALAC',
          },
        ],
        playlists: [
          {
            'id': 'p.abc123',
            'name': '夜行无损精选',
            'description': 'Apple Music 个人歌单',
            'trackIds': ['1440857781', '1440857782'],
          },
        ],
      ),
    );

    final store = LocalLibraryStore.inMemory();
    final adapter = AppleMusicSourceAdapter(
      store: store,
      bridge: bridge,
      forceLinuxReceiverMode: false,
    );
    final bus = PodInputBus();
    final skin = SkinController();
    final pod = PodController(
      inputBus: bus,
      skinController: skin,
      playerEngine: SimulatedPlayerEngine(enableTicker: false),
      appleMusicAdapter: adapter,
      libraryStore: store,
    );
    await pod.ready;

    // 确认本地音源初始断点独立保留
    final localTrackBefore = pod.playbackStateFor(AudioSourceType.local).currentTrack;

    final authMsg = await pod.authorizeAppleMusic();
    expect(authMsg, contains('已授权'));
    expect(adapter.isAuthorized, isTrue);
    expect(adapter.isExternalPlaybackReady, isTrue);

    final syncMsg = await pod.syncAppleMusicLibrary();
    expect(syncMsg, contains('2 首曲目'));

    await pod.switchSource(AudioSourceType.appleMusic);
    expect(pod.currentTracks.length, 2);
    expect(pod.currentTracks.first.title, 'Midnight City (ALAC)');
    expect(pod.currentPlaylists.any((p) => p.name == '夜行无损精选'), isTrue);

    // 播放队列应路由至 MusicKit 原生通道而非本地 just_audio
    await pod.playQueue(pod.currentTracks, startIndex: 0);
    expect(bridge.calls, contains('playTrackIds'));
    expect(bridge.lastPlayedIds, ['1440857781', '1440857782']);
    expect(bridge.lastStartIndex, 0);

    // Seek 与原生播放事件流同步进度
    await pod.seekToPosition(const Duration(seconds: 42));
    expect(bridge.lastSeek, const Duration(seconds: 42));

    bridge.emitSnapshot(
      const RemotePlaybackSnapshot(
        isPlaying: true,
        position: Duration(seconds: 65),
        duration: Duration(seconds: 243),
        trackId: 'am:1440857781',
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(pod.position, const Duration(seconds: 65));
    expect(pod.isPlaying, isTrue);

    // 切回本地音源时自动暂停 Apple Music 且本地状态未被污染
    await pod.switchSource(AudioSourceType.local);
    expect(bridge.calls, contains('pause'));
    expect(pod.playbackStateFor(AudioSourceType.local).currentTrack?.id,
        localTrackBefore?.id);

    pod.dispose();
    bus.dispose();
  });

  test('Android 端凭 Developer Token + Music User Token 经 REST API 同步资料库', () async {
    final mockHttp = MockClient((req) async {
      expect(req.headers['Authorization'], 'Bearer dev-jwt-token');
      expect(req.headers['Music-User-Token'], 'user-music-token-99');
      if (req.url.path == '/v1/me/library/songs') {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'data': [
                {
                  'id': 'i.song1',
                  'attributes': {
                    'name': 'Android ALAC Track',
                    'artistName': 'Studio Artist',
                    'albumName': 'Android Master',
                    'trackNumber': 1,
                    'durationInMillis': 204000,
                    'playParams': {'catalogId': '998877'},
                    'artwork': {'url': 'https://img.example.com/{w}x{h}.jpg'},
                  },
                },
              ],
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (req.url.path == '/v1/me/library/playlists') {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'data': [
                {
                  'id': 'p.and1',
                  'attributes': {'name': 'Android 收藏歌单'},
                },
              ],
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('Not Found', 404);
    });

    final bridge = _FakeAppleMusicBridge(
      statusToReturn: const AppleMusicPlatformStatus(
        platform: 'android',
        authStatus: AppleMusicAuthStatus.authorized,
        nativePlaybackReady: false,
        isOfficialAppInstalled: true,
        isSdkBundled: false,
        musicUserToken: 'user-music-token-99',
      ),
    );

    final adapter = AppleMusicSourceAdapter(
      store: LocalLibraryStore.inMemory(),
      bridge: bridge,
      httpClient: mockHttp,
      initialDeveloperToken: 'dev-jwt-token',
      forceLinuxReceiverMode: false,
    );

    await adapter.authorize();
    final msg = await adapter.syncLibrary();
    expect(msg, contains('1 首曲目'));

    final tracks = await adapter.fetchTracks();
    expect(tracks.single.id, 'am:998877');
    expect(tracks.single.artworkPath, 'https://img.example.com/500x500.jpg');
    final playlists = await adapter.fetchPlaylists();
    expect(playlists.single.name, 'Android 收藏歌单');

    await adapter.dispose();
  });

  testWidgets('Apple Music 能力边界降级提示与 Linux AirPlay 2 接收模式校验', (
    WidgetTester tester,
  ) async {
    final store = LocalLibraryStore.inMemory();
    final adapter = AppleMusicSourceAdapter(
      store: store,
      bridge: _FakeAppleMusicBridge(
        statusToReturn: const AppleMusicPlatformStatus(
          platform: 'ios',
          authStatus: AppleMusicAuthStatus.notDetermined,
        ),
      ),
      forceLinuxReceiverMode: false,
    );

    final bus = PodInputBus();
    final skin = SkinController();
    final pod = PodController(
      inputBus: bus,
      skinController: skin,
      playerEngine: SimulatedPlayerEngine(enableTicker: false),
      appleMusicAdapter: adapter,
      libraryStore: store,
    );
    await pod.ready;

    await pod.switchSource(AudioSourceType.appleMusic);
    final caps = pod.activeCapabilities;
    expect(caps.supportsOfflineCache, isFalse);
    expect(caps.supportsPlaybackSpeed, isFalse);
    expect(caps.supportsQueueEdit, isFalse);

    // 尝试调整倍速应触发明确降级提示且倍速保持 1.0x
    await pod.setPlaybackSpeed(1.5);
    expect(pod.speed, 1.0);
    expect(pod.capabilityNotice, contains('倍速'));

    // 打开 Now Playing 控制浮层，验证 DRM 离线导出与倍速降级文案可见
    await pod.playQueue(pod.currentTracks, startIndex: 0, openNowPlaying: true);
    bus.emit(PodInputAction.select); // -> lyrics
    bus.emit(PodInputAction.select); // -> controls
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 340,
            height: 300,
            child: AnimatedBuilder(
              animation: pod,
              builder: (_, _) => PodScreen(
                skin: skin.current,
                controller: pod,
                showNotch: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('不支持(DRM)'), findsOneWidget);
    expect(find.text('受 DRM 限制'), findsOneWidget);

    // 选中「播放倍速」应展示底部能力降级提示条
    bus.emit(PodInputAction.scrollNext);
    bus.emit(PodInputAction.select);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('capability-degraded-notice')), findsOneWidget);

    // 校验 Linux 开发板模式下的 AirPlay 2 接收端声明
    final linuxAdapter = AppleMusicSourceAdapter(
      store: LocalLibraryStore.inMemory(),
      bridge: _FakeAppleMusicBridge(
        statusToReturn: const AppleMusicPlatformStatus(
          platform: 'linux',
          authStatus: AppleMusicAuthStatus.unsupported,
        ),
      ),
      forceLinuxReceiverMode: true,
    );
    expect(linuxAdapter.getCapabilities().isReceiverOnly, isTrue);
    expect(linuxAdapter.getCapabilities().supportsDirectControl, isFalse);

    await linuxAdapter.dispose();
    pod.dispose();
    bus.dispose();
  });
}
