import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultrapod_lite/core/audio/audio_contracts.dart';
import 'package:ultrapod_lite/core/input/pod_input_bus.dart';
import 'package:ultrapod_lite/core/navigation/pod_state.dart';
import 'package:ultrapod_lite/core/skin/skin_model.dart';

void main() {
  test('TrackModel SQL map round-trip preserves fields and artwork bytes', () {
    final original = TrackModel(
      id: 'local-track-01',
      sourceType: AudioSourceType.local,
      title: 'Click Wheel Dreams',
      artist: 'City Tape',
      album: 'Midnight Analog',
      albumId: 'album-01',
      trackNumber: 2,
      duration: const Duration(minutes: 3, seconds: 45),
      uri: '/music/click_wheel.flac',
      folderPath: '/music',
      artworkBytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
      format: 'FLAC',
      isFavorite: true,
    );

    final map = original.toSqlMap();
    final restored = TrackModel.fromSqlMap(map);

    expect(restored.id, original.id);
    expect(restored.sourceType, AudioSourceType.local);
    expect(restored.title, 'Click Wheel Dreams');
    expect(restored.artist, 'City Tape');
    expect(restored.album, 'Midnight Analog');
    expect(restored.trackNumber, 2);
    expect(restored.duration, const Duration(minutes: 3, seconds: 45));
    expect(restored.artworkBytes, equals([0x89, 0x50, 0x4E, 0x47]));
    expect(restored.isFavorite, isTrue);
  });

  test('PlaybackState clamps speed to 0.1x..2.0x and computes progress', () {
    const base = PlaybackState(
      sourceType: AudioSourceType.local,
      position: Duration(seconds: 50),
      duration: Duration(seconds: 200),
    );
    expect(base.progress, closeTo(0.25, 0.001));

    final fast = base.copyWith(speed: 3.5);
    expect(fast.speed, 2.0);

    final slow = base.copyWith(speed: 0.02);
    expect(slow.speed, 0.1);
  });

  test('PodController isolates queue, resume position and favorites per source', () async {
    final bus = PodInputBus();
    final skin = SkinController();
    final engine = SimulatedPlayerEngine(enableTicker: false);
    final pod = PodController(
      inputBus: bus,
      skinController: skin,
      playerEngine: engine,
    );

    // 等待初始异步目录加载完成
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final localTracks = pod.currentTracks;
    expect(localTracks, isNotEmpty);

    await pod.playQueue(localTracks, startIndex: 1);
    await pod.seekByFractionDelta(0.5);
    final localSavedTrackId = pod.playingTrack!.id;
    final localSavedPos = pod.position;
    expect(localSavedPos.inSeconds, greaterThan(50));

    // 切换至 Navidrome (Subsonic) 音源，验证拥有独立曲库且进度从 0 开始
    await pod.switchSource(AudioSourceType.subsonic);
    expect(pod.activeSource, AudioSourceType.subsonic);
    expect(pod.playingTrack!.sourceType, AudioSourceType.subsonic);
    expect(pod.position, Duration.zero);

    final subTracks = pod.currentTracks;
    await pod.playQueue(subTracks, startIndex: 2);
    await pod.seekByFractionDelta(0.25);
    final subSavedTrackId = pod.playingTrack!.id;
    final subSavedPos = pod.position;

    // 切回本地音源，验证原队列曲目与断点进度丝毫无损
    await pod.switchSource(AudioSourceType.local);
    expect(pod.activeSource, AudioSourceType.local);
    expect(pod.playingTrack!.id, localSavedTrackId);
    expect(pod.position, localSavedPos);

    // 再次切回 Subsonic，验证 Subsonic 断点同样保留
    await pod.switchSource(AudioSourceType.subsonic);
    expect(pod.playingTrack!.id, subSavedTrackId);
    expect(pod.position, subSavedPos);

    pod.dispose();
    skin.dispose();
    bus.dispose();
  });
}
