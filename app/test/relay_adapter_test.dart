import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ultrapod_lite/core/input/pod_input_bus.dart';
import 'package:ultrapod_lite/core/navigation/pod_state.dart';
import 'package:ultrapod_lite/core/skin/skin_model.dart';
import 'package:ultrapod_lite/sources/local/local_library_store.dart';
import 'package:ultrapod_lite/sources/relay/relay_auth_client.dart';
import 'package:ultrapod_lite/sources/relay/relay_source_adapter.dart';

class _MockRelayHttpClient extends http.BaseClient {
  final List<String> paths = [];
  final List<String?> cookies = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final uri = request.url;
    final path = uri.path;
    final body = request is http.Request ? request.body : '';
    paths.add(path);
    cookies.add(request.headers['X-Relay-Cookie']);
    final source = path.contains('/qqMusic/') ? 'qqMusic' : 'netease';
    final isNetease = source == 'netease';

    if (path.endsWith('/auth/sms/send')) {
      return _json({'ok': true, 'sent': true});
    }
    if (path.endsWith('/auth/sms/login')) {
      return _json({
        'ok': true,
        'cookie': 'MUSIC_U=nc-token; __csrf=nc',
        'profile': {'userId': '1001', 'nickname': '皇上网易云'},
      });
    }
    if (path.endsWith('/auth/cookie')) {
      final data = jsonDecode(body) as Map<String, dynamic>;
      final cookie = (data['cookie'] as String?) ?? '';
      if (isNetease && !cookie.contains('MUSIC_U=')) {
        return _json({'ok': false, 'error': 'Cookie 缺少 MUSIC_U'}, status: 502);
      }
      if (!isNetease && !cookie.contains('qm_keyst=')) {
        return _json({'ok': false, 'error': 'Cookie 缺少登录票据'}, status: 502);
      }
      return _json({
        'ok': true,
        'cookie': cookie,
        'profile': {
          'userId': isNetease ? '1001' : '123456',
          'nickname': isNetease ? '皇上网易云' : '皇上QQ音乐',
          'vipLevel': 3,
        },
      });
    }
    if (path.endsWith('/auth/status')) {
      return _json({
        'ok': true,
        'loggedIn': true,
        'profile': {'nickname': '已刷新昵称', 'userId': isNetease ? '1001' : '123456'},
      });
    }
    if (path.endsWith('/playlists')) {
      return _json({
        'ok': true,
        'playlists': [
          {'id': 'pl-1', 'name': isNetease ? '我喜欢的音乐' : '我的收藏'},
        ],
      });
    }
    if (path.contains('/playlist/')) {
      return _json({
        'ok': true,
        'playlist': {'id': 'pl-1', 'name': isNetease ? '我喜欢的音乐' : '我的收藏'},
        'tracks': isNetease
            ? [
                {
                  'id': 'nc-1',
                  'title': '夜曲',
                  'artist': '周杰伦',
                  'album': '十一月的萧邦',
                  'albumId': 'alb-nc',
                  'durationMs': 226000,
                  'artworkUrl': 'https://example.invalid/nc1.jpg',
                },
                {
                  'id': 'nc-2',
                  'title': '晴天',
                  'artist': '周杰伦',
                  'album': '叶惠美',
                  'albumId': 'alb-nc-2',
                  'durationMs': 269000,
                },
              ]
            : [
                {
                  'id': 'qq-1',
                  'title': '晴天',
                  'artist': '周杰伦',
                  'album': '叶惠美',
                  'albumId': 'alb-qq',
                  'durationMs': 269000,
                  'artworkUrl': 'https://example.invalid/qq1.jpg',
                },
              ],
      });
    }
    if (path.endsWith('/url')) {
      final available = !path.contains('nc-2');
      return _json({
        'ok': true,
        'available': available,
        'url': available ? 'https://cdn.example.invalid/${isNetease ? 'nc' : 'qq'}.m4a' : '',
        'reason': available ? null : '当前账号/网络环境无法获取播放地址',
      });
    }
    if (path.endsWith('/lyric')) {
      return _json({'ok': true, 'lrc': '[00:00.00]测试歌词'});
    }
    return _json({'ok': false, 'error': '未知接口'}, status: 404);
  }

  http.StreamedResponse _json(Map<String, dynamic> data, {int status = 200}) {
    final bytes = utf8.encode(jsonEncode(data));
    return http.StreamedResponse(
      Stream<List<int>>.fromFuture(Future.value(bytes)),
      status,
      headers: {'Content-Type': 'application/json; charset=utf-8'},
    );
  }
}

RelaySourceAdapter _adapter(
  AudioSourceType source,
  LocalLibraryStore store,
  http.Client client,
) {
  return RelaySourceAdapter(
    sourceType: source,
    store: store,
    authClient: RelayAuthClient(
      sourceType: source,
      store: store,
      httpClient: client,
    ),
  );
}

void main() {
  test('RelayAuthClient normalizes URL, persists session and sends X-Relay-Cookie', () async {
    final store = LocalLibraryStore.inMemory();
    final mock = _MockRelayHttpClient();
    final client = RelayAuthClient(
      sourceType: AudioSourceType.netease,
      store: store,
      httpClient: mock,
    );

    expect(RelayAuthClient.normalizeBaseUrl('http://127.0.0.1:30087///'),
        'http://127.0.0.1:30087');
    expect(() => RelayAuthClient.normalizeBaseUrl('ftp://bad'),
        throwsA(isA<RelayException>()));

    await client.configureBaseUrl('http://192.168.1.8:30087/');
    expect(client.baseUrl, 'http://192.168.1.8:30087');
    expect(await store.loadSetting('relay_netease_base_url'),
        'http://192.168.1.8:30087');

    await client.sendSmsCaptcha('13800138000');
    await client.loginBySms('13800138000', '1234');
    expect(client.isLoggedIn, isTrue);
    expect(client.session.displayName, '皇上网易云');
    expect(client.session.cookie, contains('MUSIC_U=nc-token'));

    final restored = RelayAuthClient(
      sourceType: AudioSourceType.netease,
      store: store,
      httpClient: mock,
    );
    await restored.restorePersistedState();
    expect(restored.isLoggedIn, isTrue);
    expect(restored.baseUrl, 'http://192.168.1.8:30087');

    expect(await restored.checkStatus(), isTrue);
    expect(restored.session.nickname, '已刷新昵称');
    expect(mock.cookies.last, contains('MUSIC_U=nc-token'));

    await restored.clearSession();
    expect(restored.isLoggedIn, isFalse);
  });

  test('RelaySourceAdapter maps catalog, capabilities, playback URL and lyrics', () async {
    final store = LocalLibraryStore.inMemory();
    final mock = _MockRelayHttpClient();
    final adapter = _adapter(AudioSourceType.netease, store, mock);

    expect(adapter.getCapabilities().supportsLyrics, isTrue);
    expect(adapter.capabilityNotices.join(' '), contains('自托管中继'));
    expect(await adapter.syncLibrary(), isFalse); // 未登录先拦截

    await adapter.authClient.loginByCookie('MUSIC_U=abc; __csrf=c');
    expect(await adapter.syncLibrary(), isTrue);
    expect(adapter.hasRemoteCatalog, isTrue);

    final tracks = await adapter.fetchTracks();
    expect(tracks.length, 2);
    expect(tracks.first.title, '夜曲');
    expect(tracks.first.sourceType, AudioSourceType.netease);
    expect(tracks.first.uri, isNull); // 签名播放地址不落盘
    expect((await adapter.fetchAlbums()).length, 2);
    expect((await adapter.fetchArtists()).first.name, '周杰伦');
    expect((await adapter.fetchPlaylists()).single.trackIds, ['nc-1', 'nc-2']);

    final playable = await adapter.resolvePlayableTrack(tracks.first);
    expect(playable?.uri, 'https://cdn.example.invalid/nc.m4a');
    expect(await adapter.fetchLyrics(tracks.first), contains('测试歌词'));

    expect(await adapter.resolvePlayableTrack(tracks.last), isNull);
    expect(adapter.lastPlaybackError, contains('无法获取播放地址'));
  });

  test('PodController isolates Netease and QQ Music queues, favorites and resume positions', () async {
    final store = LocalLibraryStore.inMemory();
    final mock = _MockRelayHttpClient();
    final nc = _adapter(AudioSourceType.netease, store, mock);
    final qq = _adapter(AudioSourceType.qqMusic, store, mock);
    final bus = PodInputBus();
    final skin = SkinController();
    final pod = PodController(
      inputBus: bus,
      skinController: skin,
      libraryStore: store,
      neteaseAdapter: nc,
      qqMusicAdapter: qq,
      playerEngine: SimulatedPlayerEngine(enableTicker: false),
    );
    await pod.ready;

    await pod.relayLoginByCookie(AudioSourceType.netease, 'MUSIC_U=abc; __csrf=c');
    await pod.relayLoginByCookie(AudioSourceType.qqMusic, 'uin=o012345; qm_keyst=K');
    await pod.switchSource(AudioSourceType.netease);
    expect(pod.currentTracks.length, 2);

    await pod.playQueue(pod.currentTracks, startIndex: 0);
    await pod.seekToPosition(const Duration(seconds: 77));
    pod.toggleFavorite(pod.currentTracks.first);

    await pod.switchSource(AudioSourceType.qqMusic);
    expect(pod.currentTracks.length, 1);
    expect(pod.playingTrack?.id, 'qq-1');
    expect(pod.currentTracks.first.isFavorite, isFalse);
    expect(pod.position, Duration.zero);

    await pod.switchSource(AudioSourceType.netease);
    expect(pod.playingTrack?.id, 'nc-1');
    expect(pod.position.inSeconds, 77);
    expect(pod.currentTracks.first.isFavorite, isTrue);

    await pod.clearRelaySession(AudioSourceType.netease);
    expect(nc.isLoggedIn, isFalse);
    expect(pod.currentTracks, isEmpty);
    // QQ 音乐登录态与曲库不受影响
    expect(qq.isLoggedIn, isTrue);
    expect(await qq.fetchTracks(), isNotEmpty);

    pod.dispose();
    skin.dispose();
    bus.dispose();
  });
}
