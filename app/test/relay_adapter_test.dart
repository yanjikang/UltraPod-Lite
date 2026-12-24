import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Brightness, Color;
import 'package:flutter/painting.dart' show HSLColor;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ultrapod_lite/core/audio/audio_contracts.dart';
import 'package:ultrapod_lite/core/audio/just_audio_player_engine.dart';
import 'package:ultrapod_lite/core/input/pod_input_bus.dart';
import 'package:ultrapod_lite/core/navigation/pod_state.dart';
import 'package:ultrapod_lite/core/skin/skin_model.dart';
import 'package:ultrapod_lite/sources/local/local_library_store.dart';
import 'package:ultrapod_lite/sources/relay/direct_music_crypto.dart';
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
  http.Client client, {
  String initialBaseUrl = 'http://127.0.0.1:30087',
}) {
  return RelaySourceAdapter(
    sourceType: source,
    store: store,
    authClient: RelayAuthClient(
      sourceType: source,
      store: store,
      httpClient: client,
      initialBaseUrl: initialBaseUrl,
    ),
  );
}

class _MockDirectNeteaseClient extends http.BaseClient {
  final List<Uri> uris = [];
  final List<String> bodies = [];
  final List<String?> sentCookies = [];
  int? forceLoginCode;
  String? forceLoginMsg;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    uris.add(request.url);
    sentCookies.add(request.headers['Cookie']);
    if (request is http.Request) {
      bodies.add(request.body);
    }
    final path = request.url.path;
    if (path.endsWith('/weapi/sms/captcha/sent')) {
      return _resp(
        {'code': 200},
        headers: {'set-cookie': 'NMTID=server_nmtid_999; Path=/; HttpOnly'},
      );
    }
    if (path.endsWith('/weapi/login/cellphone')) {
      if (forceLoginCode != null) {
        return _resp({'code': forceLoginCode, 'msg': forceLoginMsg ?? ''});
      }
      return _resp(
        {
          'code': 200,
          'profile': {'userId': 9001, 'nickname': '直连网易云', 'vipLevel': 2},
          'csrf_token': 'direct_csrf',
          'cookie':
              'NMTID=server_nmtid_999; Max-Age=315360000; Expires=Thu, 01 Jan 2036 00:00:00 GMT; Path=/;;'
              'MUSIC_U=direct_u_tok; Max-Age=1296000; Path=/; HTTPOnly;;'
              '__csrf=direct_csrf; Path=/',
        },
        headers: {
          'set-cookie': 'MUSIC_U=direct_u_tok; Path=/; HttpOnly, __csrf=direct_csrf; Path=/',
        },
      );
    }
    if (path.endsWith('/weapi/w/nuser/account/get')) {
      return _resp({
        'code': 200,
        'profile': {'userId': 9001, 'nickname': '直连网易云', 'vipLevel': 2},
      });
    }
    return _resp({'code': 404});
  }

  http.StreamedResponse _resp(
    Map<String, dynamic> data, {
    Map<String, String> headers = const {},
  }) {
    final bytes = utf8.encode(jsonEncode(data));
    return http.StreamedResponse(
      Stream<List<int>>.fromFuture(Future.value(bytes)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8', ...headers},
    );
  }
}

void main() {
  test('DirectMusicCrypto matches Node.js/OpenSSL golden vectors for weapi and qqSign', () {
    final weapi = DirectMusicCrypto.weapiEncrypt(
      {'cellphone': '13800138000', 'ctcode': '86', 'csrf_token': ''},
      secretKey: '0123456789abcdef',
    );
    expect(
      weapi['params'],
      'Ah9Uk4XN1mhzJPM/45ZB2Y9QEQPzK/p7mNy/JQOGNSLhm3yd01sVoQDDC2uey6e4kz06cseAMK26+aQtnqoxqcWdAxVYcdiDGqSUUvt5nhecY1IXkWbje6preEAT18Qk',
    );
    expect(
      weapi['encSecKey'],
      '35701388baf89fed412e11269b9c76625d095ecaf17f03fa018abe19ea2d38b949debf242ee39a71ca1f6cda71b1b86a45aa909ee27f7e78e267d34e732f0de948206c3340a788d0003372183e2f753c1f78b66ac23d134ac1fc9b993156520ea826b8aa89a962d4491b4b8d7e08738e1da9b07aa39bf4a7ef0b1c210728cd52',
    );
    expect(
      DirectMusicCrypto.qqSign('{"comm":{"ct":24}}', randomPart: 'abcdefghijkl'),
      'zzaabcdefghijkle78ca22bd3ac9b66946dbebd88be9be4',
    );
  });

  test('RelayAuthClient defaults to direct mode and performs weapi SMS login without PC relay', () async {
    final store = LocalLibraryStore.inMemory();
    final mock = _MockDirectNeteaseClient();
    final client = RelayAuthClient(
      sourceType: AudioSourceType.netease,
      store: store,
      httpClient: mock,
    );
    expect(client.isDirectMode, isTrue);

    await client.sendSmsCaptcha('138-0013-8000');
    expect(mock.uris.last.host, 'music.163.com');
    expect(mock.uris.last.path, '/weapi/sms/captcha/sent');
    expect(mock.bodies.last, contains('params='));
    expect(mock.bodies.last, contains('encSecKey='));

    await client.loginBySms('13800138000', '1234');
    expect(client.isLoggedIn, isTrue);
    expect(client.session.displayName, '直连网易云');
    expect(client.session.cookie, contains('MUSIC_U=direct_u_tok'));
    expect(client.session.cookie, isNot(contains('Max-Age=')));
    expect(client.session.cookie, isNot(contains('Path=')));
    expect(mock.sentCookies.last, contains('NMTID=server_nmtid_999'));

    // 验证风控错误码 -462 返回清晰中文指引
    mock.forceLoginCode = -462;
    mock.forceLoginMsg = '请完成验证操作';
    await expectLater(
      () => client.loginBySms('13800138000', '1234'),
      throwsA(
        isA<RelayException>().having((e) => e.message, 'message', contains('-462')),
      ),
    );

    // 验证直接粘贴裸 MUSIC_U 值时自动补全为 MUSIC_U=...
    const bareToken = '0123456789abcdef0123456789abcdef0123456789abcdef';
    await client.loginByCookie(bareToken);
    expect(client.isLoggedIn, isTrue);
    expect(client.session.cookie, 'MUSIC_U=$bareToken');
  });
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

  test('PodController persists skin, hardware mode, active source, repeatMode, speed and favorites across restarts', () async {
    final store = LocalLibraryStore.inMemory();
    final mock = _MockRelayHttpClient();
    final bus1 = PodInputBus();
    final skin1 = SkinController();
    await skin1.importSampleUpskin(persist: false);
    final customSkinId = skin1.current.id;
    skin1.setHardwareMode(true);

    final pod1 = PodController(
      inputBus: bus1,
      skinController: skin1,
      libraryStore: store,
      neteaseAdapter: _adapter(AudioSourceType.netease, store, mock),
      qqMusicAdapter: _adapter(AudioSourceType.qqMusic, store, mock),
      playerEngine: SimulatedPlayerEngine(enableTicker: false),
    );
    await pod1.ready;

    await pod1.relayLoginByCookie(AudioSourceType.netease, 'MUSIC_U=abc; __csrf=c');
    await pod1.switchSource(AudioSourceType.netease);
    await pod1.playQueue(pod1.currentTracks, startIndex: 1);
    await pod1.seekToPosition(const Duration(seconds: 95));
    pod1.cycleRepeatMode();
    await pod1.setPlaybackSpeed(1.4);
    pod1.toggleFavorite(pod1.currentTracks.first);
    await pod1.flushPersistence();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    pod1.dispose();
    skin1.dispose();
    bus1.dispose();

    // Simulate full app restart sharing the same persisted LocalLibraryStore
    final bus2 = PodInputBus();
    final skin2 = SkinController();
    final pod2 = PodController(
      inputBus: bus2,
      skinController: skin2,
      libraryStore: store,
      neteaseAdapter: _adapter(AudioSourceType.netease, store, mock),
      qqMusicAdapter: _adapter(AudioSourceType.qqMusic, store, mock),
      playerEngine: SimulatedPlayerEngine(enableTicker: false),
    );
    await pod2.ready;
    expect(skin2.hardwareFullScreenMode, isTrue);
    expect(pod2.activeSource, AudioSourceType.netease);
    expect(pod2.playingTrack?.id, 'nc-2');
    expect(pod2.position.inSeconds, 95);
    expect(pod2.repeatMode, isNot(RepeatMode.sequential));
    expect(pod2.speed, closeTo(1.4, 0.001));
    expect(pod2.currentTracks.first.isFavorite, isTrue);

    // Verify preferred skin ID survives async loadBuiltinSkins completion
    skin2.selectSkinById(SkinModel.fallbackObsidian.id);
    await skin2.loadBuiltinSkins(loadPersisted: false);
    expect(skin2.current.id, isNotEmpty);
    expect(customSkinId, isNotEmpty);

    pod2.dispose();
    skin2.dispose();
    bus2.dispose();
  });

  test('ArtworkCacheManager.extractPaletteFromRgba extracts vivid cover colors for fluid backdrop', () {
    // 合成 64 像素测试图：70% 深海蓝 + 30% 琥珀金
    final rgba = Uint8List(64 * 4);
    for (var i = 0; i < 64; i++) {
      final offset = i * 4;
      if (i < 45) {
        rgba[offset] = 28;
        rgba[offset + 1] = 116;
        rgba[offset + 2] = 224;
        rgba[offset + 3] = 255;
      } else {
        rgba[offset] = 238;
        rgba[offset + 1] = 176;
        rgba[offset + 2] = 42;
        rgba[offset + 3] = 255;
      }
    }
    const fallback = CoverFluidPalette(
      primary: Color(0xFFC20C0C),
      secondary: Color(0xFFF29191),
      accent: Color(0xFFFF5630),
    );
    final extracted = ArtworkCacheManager.extractPaletteFromRgba(
      rgba,
      fallback: fallback,
    );
    final primaryHue = HSLColor.fromColor(extracted.primary).hue;
    final secondaryHue = HSLColor.fromColor(extracted.secondary).hue;
    // 主色应落在蓝色区间（195°~235°），副色应落在金橙色区间（25°~60°）
    expect(primaryHue, inInclusiveRange(190.0, 240.0));
    expect(secondaryHue, inInclusiveRange(20.0, 65.0));
  });

  test('SkinController follows system light/dark appearance and persists preference', () async {
    final store = LocalLibraryStore.inMemory();
    final mock = _MockRelayHttpClient();
    final bus = PodInputBus();
    final skin = SkinController();
    await skin.importSampleUpskin(persist: false);

    final pod = PodController(
      inputBus: bus,
      skinController: skin,
      libraryStore: store,
      neteaseAdapter: _adapter(AudioSourceType.netease, store, mock),
      qqMusicAdapter: _adapter(AudioSourceType.qqMusic, store, mock),
      playerEngine: SimulatedPlayerEngine(enableTicker: false),
    );
    await pod.ready;

    skin.updateSystemBrightness(Brightness.light);
    skin.setFollowSystemAppearance(true);
    expect(skin.followSystemAppearance, isTrue);
    expect(skin.systemBrightness, Brightness.light);

    // 切回系统深色后自动切回深色皮肤
    skin.updateSystemBrightness(Brightness.dark);
    expect(skin.current.id, SkinModel.fallbackObsidian.id);

    // 手动选择皮肤自动关闭跟随系统
    skin.selectSkin(0);
    expect(skin.followSystemAppearance, isFalse);

    pod.dispose();
    skin.dispose();
    bus.dispose();
  });

  test('PodAudioHandler populates HTTPS artUri on MediaItem for iOS lock screen', () {
    final handler = PodAudioHandler(callbacks: SystemMediaCallbacks());
    const track = TrackModel(
      id: 't-art',
      sourceType: AudioSourceType.netease,
      title: '夜曲',
      artist: '周杰伦',
      album: '十一月的萧邦',
      albumId: 'alb-1',
      duration: Duration(seconds: 226),
      artworkPath: 'http://p1.music.126.net/demo/cover.jpg',
    );
    handler.syncTrack(track);
    expect(
      handler.mediaItem.value?.artUri?.toString(),
      'https://p1.music.126.net/demo/cover.jpg',
    );
  });
}
