import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ultrapod_lite/core/audio/audio_contracts.dart';
import 'package:ultrapod_lite/core/input/pod_input_bus.dart';
import 'package:ultrapod_lite/core/navigation/pod_state.dart';
import 'package:ultrapod_lite/core/skin/skin_model.dart';
import 'package:ultrapod_lite/sources/catalog_source_adapters.dart';
import 'package:ultrapod_lite/sources/local/local_library_store.dart';
import 'package:ultrapod_lite/widgets/pod_screen.dart';

class _MockArtworkHttpClient extends http.BaseClient {
  int requestCount = 0;
  final Uint8List pngPayload;

  _MockArtworkHttpClient(this.pngPayload);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requestCount++;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return http.StreamedResponse(
      Stream.value(pngPayload),
      200,
      headers: {'content-type': 'image/png'},
    );
  }
}

// 1x1 合法透明 PNG 二进制（确保 Image.memory 解码渲染零报错）
final Uint8List _valid1x1Png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  test('ArtworkCacheManager serves 3-tier cache (L1 memory LRU -> L2 disk -> L3 network)', () async {
    final tempDir = await Directory.systemTemp.createTemp('ultrapod_art_cache_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final mockHttp = _MockArtworkHttpClient(_valid1x1Png);
    final cache = ArtworkCacheManager(
      maxMemoryEntries: 2,
      maxConcurrentLoads: 2,
      customDiskDir: tempDir.path,
      httpClient: mockHttp,
    );

    const urlA = 'https://cover.local/a.png';
    const urlB = 'https://cover.local/b.png';
    const urlC = 'https://cover.local/c.png';

    // 1. 并发请求同一 URL 只触发 1 次 L3 网络请求
    final results = await Future.wait([
      cache.resolveByPath(urlA),
      cache.resolveByPath(urlA),
    ]);
    expect(results[0], equals(_valid1x1Png));
    expect(results[1], equals(_valid1x1Png));
    expect(mockHttp.requestCount, 1);
    expect(cache.networkFetches, 1);

    // 2. 再次读取命中 L1 内存，不发网络也不读盘
    final hitMem = await cache.resolveByPath(urlA);
    expect(hitMem, isNotNull);
    expect(cache.memoryHits, greaterThanOrEqualTo(1));
    expect(mockHttp.requestCount, 1);

    // 等待异步写盘落定后清空 L1 内存，验证 L2 本地磁盘缓存命中
    await Future<void>.delayed(const Duration(milliseconds: 30));
    cache.clearMemoryCache();
    expect(cache.memoryEntryCount, 0);

    final hitDisk = await cache.resolveByPath(urlA);
    expect(hitDisk, equals(_valid1x1Png));
    expect(cache.diskHits, 1);
    expect(mockHttp.requestCount, 1); // 0 新增网络请求

    // 3. 验证 L1 LRU 容量淘汰：上限为 2，依次加载 B、刷新 A、再加载 C，应淘汰最久未访问的 B
    await cache.resolveByPath(urlB);
    expect(cache.getFromMemory(urlA), isNotNull); // 刷新 A 为最近访问
    await cache.resolveByPath(urlC); // 触发淘汰 B
    expect(cache.memoryEntryCount, 2);
    expect(cache.getFromMemory(urlA), isNotNull);
    expect(cache.getFromMemory(urlC), isNotNull);
    expect(cache.getFromMemory(urlB), isNull);
  });

  testWidgets('Album Flow culls 1200 albums to <=7 nodes, flips to back tracks to play & filters', (
    WidgetTester tester,
  ) async {
    // 构造 1,200 张专辑的大规模本地曲库，验证 O(1) 视口裁剪
    final bigTracks = List<TrackModel>.generate(1200 * 2, (i) {
      final albIdx = i ~/ 2;
      final trackNo = (i % 2) + 1;
      final padded = albIdx.toString().padLeft(4, '0');
      return TrackModel(
        id: 'big-t-$i',
        sourceType: AudioSourceType.local,
        title: 'Album $padded Song $trackNo',
        artist: albIdx == 888 ? 'Special Synth Artist' : 'Artist $padded',
        album: 'Mega Album #$padded',
        albumId: 'mega-alb-$padded',
        trackNumber: trackNo,
        duration: const Duration(seconds: 180),
      );
    });

    final localAdapter = LocalAudioSourceAdapter()..setScannedTracks(bigTracks);
    final bus = PodInputBus();
    final skin = SkinController();
    final pod = PodController(
      inputBus: bus,
      skinController: skin,
      localAdapter: localAdapter,
      libraryStore: LocalLibraryStore.inMemory(),
      playerEngine: SimulatedPlayerEngine(enableTicker: false),
    );
    await pod.ready;
    expect(pod.currentAlbums.length, 1200);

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

    // 从主页 (index 0: 音乐) 滚动 1 次到 index 1: Album Flow 并按 Enter 进入
    bus.emit(PodInputAction.scrollNext);
    bus.emit(PodInputAction.select);
    await tester.pumpAndSettle();
    expect(pod.currentPage, PodPageType.albumFlow);

    // 向右连滑 10 张专辑到达焦点 index 10，验证两侧 [-3, +3] 最多只挂载 7 张卡片 Widget
    for (var i = 0; i < 10; i++) {
      bus.emit(PodInputAction.scrollNext);
    }
    await tester.pumpAndSettle();
    expect(pod.albumFlowIndex, 10);

    final mountedFlowCards = tester.widgetList(
      find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('cf-card-'),
      ),
    );
    expect(mountedFlowCards.length, 7);

    // 测试快捷检索过滤：过滤出第 888 张专辑
    pod.setAlbumFlowFilter('Special Synth');
    await tester.pumpAndSettle();
    expect(pod.filteredAlbumFlowAlbums.length, 1);
    expect(find.text('Mega Album #0888'), findsOneWidget);

    // 按中心键 (select) 翻转专辑卡片至背面曲目列表
    bus.emit(PodInputAction.select);
    await tester.pumpAndSettle();
    expect(pod.isAlbumFlowFlipped, isTrue);
    expect(find.text('01. Album 0888 Song 1'), findsOneWidget);
    expect(find.text('02. Album 0888 Song 2'), findsOneWidget);

    // 按 MENU 键先翻转回正面（不退出 Album Flow）
    bus.emit(PodInputAction.menu);
    await tester.pumpAndSettle();
    expect(pod.currentPage, PodPageType.albumFlow);
    expect(pod.isAlbumFlowFlipped, isFalse);

    // 再次翻转至背面，向下滚动 1 格选中第 2 首曲目并按中心键直接点播跳转 Now Playing
    bus.emit(PodInputAction.select);
    await tester.pumpAndSettle();
    bus.emit(PodInputAction.scrollNext);
    bus.emit(PodInputAction.select);
    // NowPlaying 播放态包含无限呼吸波形动画 (_animController.repeat)，使用定时 pump 验证转场完成
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(pod.currentPage, PodPageType.nowPlaying);
    expect(pod.playingTrackTitle, 'Album 0888 Song 2');

    pod.dispose();
    skin.dispose();
    bus.dispose();
  });
}
