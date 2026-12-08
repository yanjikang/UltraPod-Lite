import 'package:flutter_test/flutter_test.dart';
import 'package:ultrapod_lite/core/audio/audio_contracts.dart';
import 'package:ultrapod_lite/core/input/pod_input_bus.dart';
import 'package:ultrapod_lite/core/navigation/pod_state.dart';
import 'package:ultrapod_lite/core/skin/skin_model.dart';
import 'package:ultrapod_lite/features/voice_memos/voice_recorder_service.dart';
import 'package:ultrapod_lite/sources/local/local_library_store.dart';

void main() {
  test('Voice Memos records WAV/M4A with live waveform, plays back without polluting music queue, and deletes from SQLite', () async {
    final bus = PodInputBus();
    final skin = SkinController();
    final engine = SimulatedPlayerEngine(enableTicker: false);
    final recorder = SimulatedVoiceRecorderEngine();
    final store = LocalLibraryStore(overrideDbPath: ':memory:');

    final pod = PodController(
      inputBus: bus,
      skinController: skin,
      playerEngine: engine,
      voiceRecorder: recorder,
      libraryStore: store,
    );
    await pod.ready;

    // 先在音乐音源设置独立队列与断点进度
    final musicQueue = pod.currentTracks.take(3).toList();
    await pod.playQueue(musicQueue, startIndex: 1);
    await pod.seekToPosition(const Duration(seconds: 75));
    final savedMusicTrackId = pod.playingTrack!.id;
    final savedMusicPos = pod.position;
    final initialMemoCount = pod.memos.length;

    // 1. 切换为 WAV 格式并开始录音
    pod.toggleMemoFormat();
    expect(pod.memoRecordingFormat, 'WAV');

    await pod.toggleMemoRecording();
    expect(pod.isRecordingMemo, isTrue);
    expect(pod.isPlaying, isFalse); // 音乐已自动暂停防串音

    // 注入实时麦克风波形振幅
    recorder.emitTestAmplitude(0.35);
    recorder.emitTestAmplitude(0.88);
    recorder.emitTestAmplitude(0.62);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(pod.liveRecordingPeaks, isNotEmpty);

    // 停止录音并保存
    await pod.toggleMemoRecording();
    expect(pod.isRecordingMemo, isFalse);
    expect(pod.memos.length, initialMemoCount + 1);

    final createdMemo = pod.memos.first;
    expect(createdMemo.format, 'WAV');
    expect(createdMemo.filePath, endsWith('.wav'));
    expect(createdMemo.waveformPeaks, isNotEmpty);

    // 验证已持久化到 SQLite
    final persisted = await store.loadVoiceMemos();
    expect(persisted.any((m) => m.id == createdMemo.id), isTrue);

    // 2. 回放该条录音，确认音乐队列与断点丝毫未被污染
    await pod.playVoiceMemo(createdMemo);
    expect(pod.playingMemoId, createdMemo.id);
    expect(pod.playbackState.queue.length, 3);
    expect(pod.playingTrack!.id, savedMusicTrackId);
    expect(pod.position, savedMusicPos);

    await pod.stopVoiceMemoPlayback();
    expect(pod.playingMemoId, isNull);
    expect(pod.position, savedMusicPos);

    // 3. 删除该条录音，验证内存列表与 SQLite 同步移除
    await pod.deleteVoiceMemo(createdMemo.id);
    expect(pod.memos.any((m) => m.id == createdMemo.id), isFalse);
    final persistedAfterDelete = await store.loadVoiceMemos();
    expect(persistedAfterDelete.any((m) => m.id == createdMemo.id), isFalse);

    pod.dispose();
    skin.dispose();
    bus.dispose();
  });
}
