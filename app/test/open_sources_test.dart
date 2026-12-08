import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ultrapod_lite/core/audio/audio_contracts.dart';
import 'package:ultrapod_lite/core/input/pod_input_bus.dart';
import 'package:ultrapod_lite/core/navigation/pod_state.dart';
import 'package:ultrapod_lite/core/skin/skin_model.dart';
import 'package:ultrapod_lite/sources/local/local_library_store.dart';
import 'package:ultrapod_lite/sources/open/internet_archive_adapter.dart';
import 'package:ultrapod_lite/sources/open/jamendo_source_adapter.dart';
import 'package:ultrapod_lite/sources/open/soundcloud_source_adapter.dart';

class _MockOpenCatalogHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final uri = request.url;

    // 1. Internet Archive advancedsearch & metadata
    if (uri.host == 'archive.org' && uri.path == '/advancedsearch.php') {
      return _json({
        'response': {
          'docs': [
            {
              'identifier': 'jazz_live_1959',
              'title': 'Live Jazz Archive 1959',
              'creator': 'Public Domain Quartet',
              'year': '1959',
            },
          ],
        },
      });
    }
    if (uri.host == 'archive.org' && uri.path == '/metadata/jazz_live_1959') {
      return _json({
        'metadata': {
          'title': 'Live Jazz Archive 1959',
          'creator': 'Public Domain Quartet',
          'year': '1959',
        },
        'files': [
          {
            'name': '01_blue_train.flac',
            'title': 'Blue Train (Archive Transfer)',
            'track': '1/2',
            'length': '245.4',
          },
          {
            // 同名衍生 MP3（验证去重并优先选取流式兼容 MP3）
            'name': '01_blue_train.mp3',
            'title': 'Blue Train (Archive Transfer)',
            'track': '1/2',
            'length': '04:05',
          },
          {
            'name': '02_night_sax.ogg',
            'title': 'Night Saxophone',
            'track': '2',
            'length': '03:20',
          },
          {
            'name': 'jazz_live_1959_meta.xml',
            'format': 'Metadata',
          },
        ],
      });
    }

    // 2. Jamendo REST v3.0 tracks & radios
    if (uri.host == 'api.jamendo.com' && uri.path == '/v3.0/tracks/') {
      return _json({
        'headers': {'status': 'success', 'code': 0},
        'results': [
          {
            'id': '9901',
            'name': 'Solar Synthwave',
            'artist_name': 'Neon Commons',
            'album_name': 'Open Horizon EP',
            'album_id': '501',
            'duration': 214,
            'position': 1,
            'audio': 'https://prod-1.storage.jamendo.com/track/9901.mp3',
            'album_image': 'https://usercontent.jamendo.com/album/501.jpg',
          },
        ],
      });
    }
    if (uri.host == 'api.jamendo.com' && uri.path == '/v3.0/radios/') {
      return _json({
        'headers': {'status': 'success', 'code': 0},
        'results': [
          {
            'id': 1,
            'name': 'lounge',
            'dispname': 'Lounge Chill',
            'image': 'https://usercontent.jamendo.com/radio/lounge.jpg',
          },
        ],
      });
    }
    if (uri.host == 'api.jamendo.com' && uri.path == '/v3.0/radios/stream/') {
      return _json({
        'headers': {'status': 'success', 'code': 0},
        'results': [
          {
            'stream': 'https://streaming.jamendo.com/JamLounge',
          },
        ],
      });
    }

    // 3. SoundCloud search & progressive transcoding locator
    if (uri.host == 'api-v2.soundcloud.com' && uri.path == '/search/tracks') {
      return _json({
        'collection': [
          {
            'id': 778899,
            'title': 'Midnight Tape Loop',
            'genre': 'Lo-Fi Beats',
            'duration': 188000,
            'artwork_url': 'https://i1.sndcdn.com/artworks-0001-large.jpg',
            'user': {'username': 'TapeSmith'},
            'media': {
              'transcodings': [
                {
                  'url':
                      'https://api-v2.soundcloud.com/media/soundcloud:tracks:778899/stream/progressive',
                  'format': {'protocol': 'progressive', 'mime_type': 'audio/mpeg'},
                },
              ],
            },
          },
        ],
      });
    }
    if (uri.host == 'api-v2.soundcloud.com' &&
        uri.path.endsWith('/stream/progressive')) {
      return _json({
        'url': 'https://cf-media.sndcdn.com/midnight_tape_loop.128.mp3',
      });
    }

    return _json({});
  }

  static http.StreamedResponse _json(Map<String, dynamic> body) {
    final bytes = utf8.encode(jsonEncode(body));
    return http.StreamedResponse(
      Stream.value(bytes),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

void main() {
  test('InternetArchiveSourceAdapter searches public archives, deduplicates stems & builds stream URLs', () async {
    final mockHttp = _MockOpenCatalogHttpClient();
    final adapter = InternetArchiveSourceAdapter(httpClient: mockHttp);

    final msg = await adapter.searchAndSync(query: 'jazz');
    expect(msg, contains('1 个档案'));
    expect(adapter.hasRemoteCatalog, isTrue);

    final albums = await adapter.fetchAlbums();
    expect(albums.length, 1);
    expect(albums.first.title, 'Live Jazz Archive 1959');
    expect(albums.first.artworkPath, 'https://archive.org/services/img/jazz_live_1959');
    expect(albums.first.tracks.length, 2); // .flac 与 .mp3 同名已去重，且忽略 .xml

    final firstTrack = albums.first.tracks.first;
    expect(firstTrack.title, 'Blue Train (Archive Transfer)');
    expect(firstTrack.format, 'MP3');
    expect(firstTrack.duration.inSeconds, 245);
    expect(
      firstTrack.uri,
      'https://archive.org/download/jazz_live_1959/01_blue_train.mp3',
    );
  });

  test('JamendoSourceAdapter persists Client ID, loads indie tracks and resolves radio live streams', () async {
    final store = LocalLibraryStore.inMemory();
    final mockHttp = _MockOpenCatalogHttpClient();
    final adapter = JamendoSourceAdapter(store: store, httpClient: mockHttp);

    // 未设置 Client ID 时安全拦截提示
    final unconfiguredMsg = await adapter.syncCatalogAndRadios();
    expect(unconfiguredMsg, contains('Client ID'));

    await adapter.updateClientId('jam-public-client-01');
    expect(await store.loadSetting(JamendoSourceAdapter.clientIdSettingKey), 'jam-public-client-01');

    final syncMsg = await adapter.syncCatalogAndRadios(query: 'synth');
    expect(syncMsg, contains('1 首单曲'));
    expect(syncMsg, contains('1 个电台流'));

    final albums = await adapter.fetchAlbums();
    expect(albums.length, 2); // 1 张独立音乐专辑 + 1 张在线电台专辑
    final playlists = await adapter.fetchPlaylists();
    expect(playlists.any((p) => p.id == 'jamendo-radios'), isTrue);

    final radioAlbum = albums.firstWhere((a) => a.id == 'jm:radios');
    expect(radioAlbum.tracks.first.uri, 'https://streaming.jamendo.com/JamLounge');
  });

  test('SoundCloudSourceAdapter configures Client ID, resolves progressive stream & isolates in PodController', () async {
    final store = LocalLibraryStore.inMemory();
    final mockHttp = _MockOpenCatalogHttpClient();
    final scAdapter = SoundCloudSourceAdapter(store: store, httpClient: mockHttp);
    final iaAdapter = InternetArchiveSourceAdapter(httpClient: mockHttp);
    final jmAdapter = JamendoSourceAdapter(
      store: store,
      httpClient: mockHttp,
      initialClientId: 'jm-client',
    );

    final bus = PodInputBus();
    final skin = SkinController();
    final pod = PodController(
      inputBus: bus,
      skinController: skin,
      libraryStore: store,
      internetArchiveAdapter: iaAdapter,
      jamendoAdapter: jmAdapter,
      soundCloudAdapter: scAdapter,
      playerEngine: SimulatedPlayerEngine(enableTicker: false),
    );
    await pod.ready;

    // 配置 SoundCloud Client ID 并同步公开音频流
    await pod.configureSoundCloudClientId('sc-client-xyz');
    await pod.syncSoundCloudCatalog(query: 'lofi');
    await pod.switchSource(AudioSourceType.soundcloud);

    expect(pod.currentTracks.length, 1);
    final scTrack = pod.currentTracks.first;
    expect(scTrack.title, 'Midnight Tape Loop');
    expect(scTrack.uri, 'https://cf-media.sndcdn.com/midnight_tape_loop.128.mp3');
    // 验证封面自动替换为高清 500x500
    expect(scTrack.artworkPath, 'https://i1.sndcdn.com/artworks-0001-t500x500.jpg');

    await pod.playQueue(pod.currentTracks, startIndex: 0);
    await pod.seekToPosition(const Duration(seconds: 64));

    // 同步并切换到 Internet Archive，验证各自曲库、Album Flow 与播放断点互不污染
    await pod.syncInternetArchiveCatalog(query: 'jazz');
    await pod.switchSource(AudioSourceType.internetArchive);
    expect(pod.currentAlbums.first.title, 'Live Jazz Archive 1959');
    expect(pod.position, Duration.zero);

    // 切回 SoundCloud，原 64s 断点完整保留
    await pod.switchSource(AudioSourceType.soundcloud);
    expect(pod.playingTrack!.id, scTrack.id);
    expect(pod.position.inSeconds, 64);

    pod.dispose();
    skin.dispose();
    bus.dispose();
  });
}
