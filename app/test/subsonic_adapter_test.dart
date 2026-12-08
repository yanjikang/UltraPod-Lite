import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:ultrapod_lite/core/audio/audio_contracts.dart';
import 'package:ultrapod_lite/core/input/pod_input_bus.dart';
import 'package:ultrapod_lite/core/navigation/pod_state.dart';
import 'package:ultrapod_lite/core/skin/skin_model.dart';
import 'package:ultrapod_lite/sources/local/local_library_store.dart';
import 'package:ultrapod_lite/sources/subsonic/subsonic_auth.dart';
import 'package:ultrapod_lite/sources/subsonic/subsonic_client.dart';
import 'package:ultrapod_lite/sources/subsonic/subsonic_offline_cache.dart';
import 'package:ultrapod_lite/sources/subsonic/subsonic_source_adapter.dart';
import 'package:ultrapod_lite/widgets/pod_screen.dart';

class _MockSubsonicHttpClient extends http.BaseClient {
  final List<Uri> requestedUris = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final uri = request.url;
    requestedUris.add(uri);
    final path = uri.path;

    if (path.endsWith('/rest/ping.view')) {
      return _jsonResp({
        'status': 'ok',
        'version': '1.16.1',
        'type': 'navidrome',
        'serverVersion': '0.53.3',
        'openSubsonic': true,
      });
    }

    if (path.endsWith('/rest/getOpenSubsonicExtensions.view')) {
      return _jsonResp({
        'status': 'ok',
        'openSubsonicExtensions': [
          {
            'name': 'songLyrics',
            'versions': [1],
          },
        ],
      });
    }

    if (path.endsWith('/rest/search3.view')) {
      final songOffset = int.tryParse(uri.queryParameters['songOffset'] ?? '0') ?? 0;
      if (songOffset == 0) {
        return _jsonResp({
          'status': 'ok',
          'searchResult3': {
            'album': [
              {
                'id': 'alb-1',
                'name': 'Navidrome HiRes Vol.1',
                'artist': 'NAS Ensemble',
                'year': 2025,
                'coverArt': 'cov-1',
              },
            ],
            'song': [
              {
                'id': 'song-101',
                'albumId': 'alb-1',
                'album': 'Navidrome HiRes Vol.1',
                'title': 'Lossless Morning',
                'artist': 'NAS Ensemble',
                'track': 1,
                'duration': 240,
                'suffix': 'flac',
                'coverArt': 'cov-1',
              },
              {
                'id': 'song-102',
                'albumId': 'alb-1',
                'album': 'Navidrome HiRes Vol.1',
                'title': 'Optical Fiber',
                'artist': 'NAS Ensemble',
                'track': 2,
                'duration': 195,
                'suffix': 'flac',
                'coverArt': 'cov-1',
              },
            ],
          },
        });
      } else {
        return _jsonResp({
          'status': 'ok',
          'searchResult3': {
            'album': [
              {
                'id': 'alb-2',
                'name': 'Navidrome HiRes Vol.2',
                'artist': 'Subsonic Quartet',
                'year': 2026,
                'coverArt': 'cov-2',
              },
            ],
            'song': [
              {
                'id': 'song-201',
                'albumId': 'alb-2',
                'album': 'Navidrome HiRes Vol.2',
                'title': 'Page Two Encore',
                'artist': 'Subsonic Quartet',
                'track': 1,
                'duration': 210,
                'suffix': 'flac',
                'coverArt': 'cov-2',
              },
            ],
          },
        });
      }
    }

    if (path.endsWith('/rest/getPlaylists.view')) {
      return _jsonResp({
        'status': 'ok',
        'playlists': {
          'playlist': [
            {
              'id': 'pl-1',
              'name': 'NAS 深夜爵士',
              'comment': '自建服务器同步歌单',
            },
          ],
        },
      });
    }

    if (path.endsWith('/rest/getPlaylist.view')) {
      return _jsonResp({
        'status': 'ok',
        'playlist': {
          'id': 'pl-1',
          'name': 'NAS 深夜爵士',
          'entry': [
            {
              'id': 'song-101',
              'albumId': 'alb-1',
              'album': 'Navidrome HiRes Vol.1',
              'title': 'Lossless Morning',
              'artist': 'NAS Ensemble',
              'track': 1,
              'duration': 240,
              'suffix': 'flac',
            },
          ],
        },
      });
    }

    if (path.endsWith('/rest/getLyricsBySongId.view')) {
      return _jsonResp({
        'status': 'ok',
        'lyricsList': {
          'structuredLyrics': [
            {
              'lang': 'zho',
              'synced': true,
              'line': [
                {'start': 0, 'value': 'Lossless Morning — OpenSubsonic'},
                {'start': 12500, 'value': '穿过光纤的无损清晨'},
              ],
            },
          ],
        },
      });
    }

    if (path.endsWith('/rest/stream.view')) {
      final fakeFlacBytes = Uint8List.fromList([
        0x66, 0x4C, 0x61, 0x43, 0x00, 0x00, 0x00, 0x22, 0x10, 0x20,
      ]);
      return http.StreamedResponse(
        Stream.value(fakeFlacBytes),
        200,
        headers: {'content-type': 'audio/flac'},
      );
    }

    return _jsonResp({'status': 'ok'});
  }

  static http.StreamedResponse _jsonResp(Map<String, dynamic> subsonicBody) {
    final encoded = utf8.encode(
      jsonEncode({'subsonic-response': subsonicBody}),
    );
    return http.StreamedResponse(
      Stream.value(encoded),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

void main() {
  test('SubsonicConfig computes standard MD5(password+salt) and omits plaintext password', () {
    // Subsonic 官方 API 标准测试向量: password="sesame", salt="c19b2d"
    final cfg = SubsonicConfig.fromPassword(
      serverUrl: 'https://nas.local:4533/rest/',
      username: 'admin',
      password: 'sesame',
      customSalt: 'c19b2d',
    );

    expect(cfg.isConfigured, isTrue);
    expect(cfg.normalizedBaseUrl, 'https://nas.local:4533');
    expect(cfg.token, '26719a1196d2a940705a59634eb18eab');

    // 验证持久化 JSON 不包含任何明文密码字段或明文内容
    final serialized = cfg.toJsonString();
    expect(serialized.contains('sesame'), isFalse);
    expect(serialized.contains('password'), isFalse);

    final pingUri = cfg.buildEndpointUri('ping');
    expect(pingUri.path, '/rest/ping.view');
    expect(pingUri.queryParameters['u'], 'admin');
    expect(pingUri.queryParameters['s'], 'c19b2d');
    expect(pingUri.queryParameters['t'], '26719a1196d2a940705a59634eb18eab');
    expect(pingUri.queryParameters['f'], 'json');
  });

  test('SubsonicSourceAdapter syncs catalog, paginates, fetches OpenSubsonic LRC & caches offline audio', () async {
    final tempDir = await Directory.systemTemp.createTemp('ultrapod_subsonic_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final store = LocalLibraryStore(
      overrideDbPath: p.join(tempDir.path, 'subsonic_test.db'),
    );
    await store.init();
    final mockHttp = _MockSubsonicHttpClient();
    final client = SubsonicClient(httpClient: mockHttp);
    final cacheMgr = SubsonicOfflineCacheManager(
      store: store,
      customRootDir: tempDir.path,
    );
    final adapter = SubsonicSourceAdapter(
      client: client,
      store: store,
      offlineCache: cacheMgr,
      albumPageSize: 1,
      songPageSize: 2,
    );

    await adapter.updateConfig(
      SubsonicConfig.fromPassword(
        serverUrl: 'http://192.168.1.20:4533',
        username: 'audiophile',
        password: 'mySecretPassword',
        customSalt: 'a1b2c3d4',
      ),
    );

    // 1. 首屏同步 + OpenSubsonic 探测 + 歌单解析
    final syncRes = await adapter.syncRemoteCatalog();
    expect(syncRes.ok, isTrue);
    expect(syncRes.isOpenSubsonic, isTrue);
    expect(syncRes.supportsStructuredLyrics, isTrue);
    expect(adapter.hasMorePages, isTrue);

    final page1Albums = await adapter.fetchAlbums();
    expect(page1Albums.length, 1);
    expect(page1Albums.first.title, 'Navidrome HiRes Vol.1');
    expect(page1Albums.first.tracks.length, 2);

    final playlists = await adapter.fetchPlaylists();
    expect(playlists.any((pl) => pl.name == 'NAS 深夜爵士'), isTrue);

    // 2. 分页拉取第 2 页
    final added = await adapter.loadNextPage();
    expect(added, 1);
    final allAlbums = await adapter.fetchAlbums();
    expect(allAlbums.length, 2);
    expect(allAlbums.last.title, 'Navidrome HiRes Vol.2');

    // 3. OpenSubsonic 结构化毫秒歌词转标准 LRC
    final firstTrack = allAlbums.first.tracks.first;
    final lrc = await adapter.fetchAndCacheLyrics(firstTrack);
    expect(lrc, isNotNull);
    expect(lrc, contains('[00:00.00]Lossless Morning — OpenSubsonic'));
    expect(lrc, contains('[00:12.50]穿过光纤的无损清晨'));

    // 4. 离线音频下载落盘与路径自动替换
    final cachedTrack = await adapter.downloadTrackOffline(firstTrack);
    expect(cacheMgr.isTrackCached(firstTrack.id), isTrue);
    expect(cacheMgr.cachedTrackCount, 1);
    expect(cachedTrack.uri, isNotNull);
    expect(await File(cachedTrack.uri!).exists(), isTrue);

    final refreshedTracks = await adapter.fetchTracks();
    expect(refreshedTracks.first.uri, cachedTrack.uri);

    // 5. 清空离线缓存
    await adapter.clearOfflineCache();
    expect(cacheMgr.cachedTrackCount, 0);
    await store.close();
  });

  test('Per-source playback sessions persist across PodController restarts', () async {
    final tempDir = await Directory.systemTemp.createTemp('ultrapod_session_iso_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });
    final dbPath = p.join(tempDir.path, 'sessions.db');

    // 第 1 次会话：分别在 Local 与 Subsonic 播放到不同曲目与断点
    final store1 = LocalLibraryStore(overrideDbPath: dbPath);
    final bus1 = PodInputBus();
    final skin1 = SkinController();
    final pod1 = PodController(
      inputBus: bus1,
      skinController: skin1,
      playerEngine: SimulatedPlayerEngine(enableTicker: false),
      libraryStore: store1,
    );
    await pod1.ready;

    await pod1.playQueue(pod1.currentTracks, startIndex: 2);
    await pod1.seekToPosition(const Duration(seconds: 77));
    final savedLocalTrackId = pod1.playingTrack!.id;

    await pod1.switchSource(AudioSourceType.subsonic);
    await pod1.playQueue(pod1.currentTracks, startIndex: 1);
    await pod1.seekToPosition(const Duration(seconds: 123));
    final savedSubTrackId = pod1.playingTrack!.id;

    await pod1.persistSourceSession(AudioSourceType.local);
    await pod1.persistSourceSession(AudioSourceType.subsonic);
    pod1.dispose();
    skin1.dispose();
    bus1.dispose();
    await store1.close();

    // 第 2 次冷启动会话：挂载同一 SQLite 库，验证双音源各自恢复独立曲目与进度
    final store2 = LocalLibraryStore(overrideDbPath: dbPath);
    final bus2 = PodInputBus();
    final skin2 = SkinController();
    final pod2 = PodController(
      inputBus: bus2,
      skinController: skin2,
      playerEngine: SimulatedPlayerEngine(enableTicker: false),
      libraryStore: store2,
    );
    await pod2.ready;

    expect(pod2.activeSource, AudioSourceType.local);
    expect(pod2.playingTrack!.id, savedLocalTrackId);
    expect(pod2.position.inSeconds, 77);

    await pod2.switchSource(AudioSourceType.subsonic);
    expect(pod2.playingTrack!.id, savedSubTrackId);
    expect(pod2.position.inSeconds, 123);

    pod2.dispose();
    skin2.dispose();
    bus2.dispose();
    await store2.close();
  });

  testWidgets('Dual-mode WheelTextInput supports Click Wheel blind entry and native keyboard dialog', (
    WidgetTester tester,
  ) async {
    final bus = PodInputBus();
    final skin = SkinController();
    final pod = PodController(
      inputBus: bus,
      skinController: skin,
      playerEngine: SimulatedPlayerEngine(enableTicker: false),
      libraryStore: LocalLibraryStore.inMemory(),
    );
    await pod.ready;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: pod,
            builder: (_, _) => SizedBox(
              width: 344,
              height: 340,
              child: PodScreen(
                skin: skin.current,
                controller: pod,
                showNotch: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 打开 URL 模式的双模输入器
    pod.openWheelTextInput(
      title: 'Navidrome 地址',
      hint: '输入服务器地址',
      initialValue: '',
      isUrlField: true,
      onSubmitted: (val) => pod.configureSubsonicCredentials(serverUrl: val),
    );
    await tester.pumpAndSettle();
    expect(pod.currentPage, PodPageType.wheelTextInput);

    // URL 模式下 index 4 是 'https://' 快捷词条，滚动 4 次并按 select 输入
    for (var i = 0; i < 4; i++) {
      bus.emit(PodInputAction.scrollNext);
    }
    bus.emit(PodInputAction.select);
    await tester.pump();
    expect(pod.wheelInputSession!.text, 'https://');

    // 再滚动 2 次到达 ':4533' (index 6) 输入，然后验证点击顶部输入栏可唤起原生键盘弹窗覆盖提交
    bus.emit(PodInputAction.scrollNext);
    bus.emit(PodInputAction.scrollNext);
    bus.emit(PodInputAction.select);
    await tester.pump();
    expect(pod.wheelInputSession!.text, 'https://:4533');

    // 触发原生键盘弹窗 (index 1: 键盘 ⌨)
    pod.triggerNativeKeyboardForActiveInput();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'https://music.myhome.lan:4533');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    expect(pod.subsonicSourceAdapter.config.normalizedBaseUrl, 'https://music.myhome.lan:4533');

    pod.dispose();
    skin.dispose();
    bus.dispose();
  });
}
