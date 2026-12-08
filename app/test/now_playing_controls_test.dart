import 'package:flutter_test/flutter_test.dart';
import 'package:ultrapod_lite/core/audio/audio_contracts.dart';
import 'package:ultrapod_lite/core/audio/lrc_parser.dart';
import 'package:ultrapod_lite/core/input/pod_input_bus.dart';
import 'package:ultrapod_lite/core/navigation/pod_state.dart';
import 'package:ultrapod_lite/core/skin/skin_model.dart';
import 'package:ultrapod_lite/sources/local/local_library_store.dart';

void main() {
  test('LrcDocument parses timestamps and locates active lyric line', () {
    const rawLrc = '''
[ti:Click Wheel]
[00:05.00]First line in monochrome
[00:14.50]Second line spinning
[00:28.20]Chorus under neon
''';
    final doc = LrcDocument.parse(rawLrc);
    expect(doc.isSynced, isTrue);
    expect(doc.lines.length, 3);
    expect(doc.activeIndexAt(const Duration(seconds: 2)), 0);
    expect(doc.activeIndexAt(const Duration(seconds: 15)), 1);
    expect(doc.activeIndexAt(const Duration(seconds: 30)), 2);
  });

  test('Queue editing, 0.1x..2.0x speed control, repeat modes & NowPlaying HUD work', () async {
    final bus = PodInputBus();
    final skin = SkinController();
    final engine = SimulatedPlayerEngine(enableTicker: false);
    final store = LocalLibraryStore(overrideDbPath: ':memory:');
    final pod = PodController(
      inputBus: bus,
      skinController: skin,
      playerEngine: engine,
      libraryStore: store,
    );
    await pod.ready;

    final sampleQueue = pod.currentTracks.take(4).toList();
    await pod.playQueue(sampleQueue, startIndex: 0, openNowPlaying: true);
    expect(pod.currentPage, PodPageType.nowPlaying);
    expect(pod.playbackState.queue.length, 4);

    // 1. 中心键三态切换：封面 -> 歌词 -> 控制浮层 HUD
    bus.emit(PodInputAction.select);
    await Future<void>.delayed(Duration.zero);
    expect(pod.showLyrics, isTrue);

    bus.emit(PodInputAction.select);
    await Future<void>.delayed(Duration.zero);
    expect(pod.showNowPlayingControls, isTrue);

    // 滚动到第 2 项「播放倍速」并中心键锁定转盘 0.1x 精调
    bus.emit(PodInputAction.scrollNext);
    await Future<void>.delayed(Duration.zero);
    expect(pod.nowPlayingControlIndex, 1);
    bus.emit(PodInputAction.select);
    await Future<void>.delayed(Duration.zero);
    expect(pod.isNowPlayingSpeedScrubLocked, isTrue);

    // 向下转 12 格 -> 夹取至 0.1x
    for (var i = 0; i < 12; i++) {
      bus.emit(PodInputAction.scrollPrev);
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(pod.speed, closeTo(0.1, 0.01));

    // 向上转 20 格 -> 夹取至 2.0x
    for (var i = 0; i < 20; i++) {
      bus.emit(PodInputAction.scrollNext);
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(pod.speed, closeTo(2.0, 0.01));

    // 按 MENU 解锁调速，再按 MENU 关闭 HUD 回到封面
    bus.emit(PodInputAction.menu);
    await Future<void>.delayed(Duration.zero);
    expect(pod.isNowPlayingSpeedScrubLocked, isFalse);
    bus.emit(PodInputAction.menu);
    await Future<void>.delayed(Duration.zero);
    expect(pod.nowPlayingOverlay, NowPlayingOverlayMode.none);

    // 2. 队列编辑：将第 4 首移到下一首播放，并移除第 3 首
    final fourthId = sampleQueue[3].id;
    pod.moveTrackToPlayNext(3);
    expect(pod.playbackState.queue[1].id, fourthId);

    await pod.removeQueueTrackAt(2);
    expect(pod.playbackState.queue.length, 3);

    // 3. 顺序播放模式到队列末尾自动停止
    // 当前默认为 repeatAll，切换至 sequential
    while (pod.repeatMode != RepeatMode.sequential) {
      pod.cycleRepeatMode();
    }
    await pod.playQueue(pod.playbackState.queue, startIndex: 2);
    await pod.nextTrack(fromAutoComplete: true);
    expect(pod.isPlaying, isFalse);

    pod.dispose();
    skin.dispose();
    bus.dispose();
  });

  test('Sleep timer countdown automatically pauses playback upon expiration', () async {
    final bus = PodInputBus();
    final skin = SkinController();
    final engine = SimulatedPlayerEngine(enableTicker: false);
    final store = LocalLibraryStore(overrideDbPath: ':memory:');
    final pod = PodController(
      inputBus: bus,
      skinController: skin,
      playerEngine: engine,
      libraryStore: store,
    );
    await pod.ready;

    await pod.playQueue(pod.currentTracks.take(2).toList(), startIndex: 0);
    expect(pod.isPlaying, isTrue);

    pod.setSleepTimer(const Duration(seconds: 1));
    expect(pod.sleepTimerLabel, isNot('关闭'));

    await Future<void>.delayed(const Duration(milliseconds: 1250));
    expect(pod.isPlaying, isFalse);
    expect(pod.sleepTimerLabel, '关闭');

    pod.dispose();
    skin.dispose();
    bus.dispose();
  });
}
