import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultrapod_lite/core/artwork/motion_artwork_manager.dart';
import 'package:ultrapod_lite/core/models/audio_models.dart';
import 'package:ultrapod_lite/sources/apple_music/apple_music_source_adapter.dart';
import 'package:ultrapod_lite/sources/local/local_library_store.dart';
import 'package:ultrapod_lite/widgets/liquid_glass_player.dart';

void main() {
  test('AppleMusicSourceAdapter parses editorialVideo motion URLs safely', () {
    expect(
      AppleMusicSourceAdapter.extractEditorialMotionUrl({
        'motionDetailTall': {'video': 'https://example.com/tall.m3u8'},
        'motionDetailSquare': {'video': 'https://example.com/sq.m3u8'},
      }),
      'https://example.com/tall.m3u8',
    );
    expect(
      AppleMusicSourceAdapter.extractEditorialMotionUrl({
        'motionSquareVideo1x1': {'video': 'https://example.com/1x1.mp4'},
      }),
      'https://example.com/1x1.mp4',
    );
    expect(
      AppleMusicSourceAdapter.extractEditorialMotionUrl({'motionDetailWide': {}}),
      isNull,
    );
    expect(AppleMusicSourceAdapter.extractEditorialMotionUrl(null), isNull);
  });

  test('TrackModel SQLite map roundtrips motion artwork fields', () {
    const track = TrackModel(
      id: 't-motion-1',
      sourceType: AudioSourceType.local,
      title: 'Midnight Loop',
      artist: 'UltraPod',
      album: 'Glass Waves',
      albumId: 'alb-motion-1',
      motionArtworkUrl: 'https://example.com/loop.m3u8',
      motionArtworkPath: '/music/glass/cover.mp4',
    );
    final restored = TrackModel.fromSqlMap(track.toSqlMap());
    expect(restored.motionArtworkUrl, 'https://example.com/loop.m3u8');
    expect(restored.motionArtworkPath, '/music/glass/cover.mp4');
  });

  test('MotionArtworkManager resolves Tier 2 > Tier 1 > Tier 3 and persists bindings', () async {
    final store = LocalLibraryStore.inMemory();
    await store.init();
    final manager = MotionArtworkManager();
    await manager.restoreFromStore(store);

    const albumWithOfficial = AlbumModel(
      id: 'am-1',
      sourceType: AudioSourceType.appleMusic,
      title: 'Official Motion',
      artist: 'Artist A',
      motionArtworkUrl: 'https://example.com/official.m3u8',
      tracks: [],
    );
    const albumPlain = AlbumModel(
      id: 'loc-1',
      sourceType: AudioSourceType.local,
      title: 'Plain Album',
      artist: 'Artist B',
      tracks: [],
    );

    // Tier 1 生效
    final t1 = manager.resolve(albumWithOfficial);
    expect(t1.isVideo, isTrue);
    expect(t1.sourceUrl, 'https://example.com/official.m3u8');

    // Tier 3 全自动活封面兜底
    final t3 = manager.resolve(albumPlain);
    expect(t3.kind, MotionArtworkMediaKind.proceduralFallback);

    // Tier 2 自定义绑定覆盖 Tier 1 并持久化
    await manager.bindAlbum(
      sourceType: albumWithOfficial.sourceType,
      albumId: albumWithOfficial.id,
      path: '/custom/override.gif',
    );
    final reloaded = MotionArtworkManager();
    await reloaded.restoreFromStore(store);
    final t2 = reloaded.resolve(albumWithOfficial);
    expect(t2.isAnimatedImage, isTrue);
    expect(t2.sourcePath, '/custom/override.gif');

    // 清除后回退到 Tier 1
    await reloaded.clearAlbum(
      sourceType: albumWithOfficial.sourceType,
      albumId: albumWithOfficial.id,
    );
    final backToT1 = reloaded.resolve(albumWithOfficial);
    expect(backToT1.isVideo, isTrue);
    expect(backToT1.sourceUrl, 'https://example.com/official.m3u8');

    manager.dispose();
    reloaded.dispose();
  });

  testWidgets('DynamicMotionArtwork renders editorial poster card in fullscreen fallback', (
    WidgetTester tester,
  ) async {
    const album = AlbumModel(
      id: 'demo-no-art',
      sourceType: AudioSourceType.local,
      title: 'City Tape',
      artist: 'Neon Walkman',
      tracks: [],
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 390,
            height: 844,
            child: DynamicMotionArtwork(
              album: album,
              isPlaying: false,
              isFullScreen: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('City Tape'), findsOneWidget);
    expect(find.text('Neon Walkman'), findsOneWidget);
  });
}
