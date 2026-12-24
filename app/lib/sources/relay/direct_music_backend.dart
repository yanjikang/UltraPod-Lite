import 'dart:convert';
import 'package:http/http.dart' as http;

import '../../core/models/audio_models.dart';
import 'direct_music_crypto.dart';

/// 手机端直连网易云 / QQ 音乐的纯 Dart 后端（无需电脑启动 relay/ 服务，外出流量也可直接使用）。
class DirectMusicBackend {
  final http.Client httpClient;

  static const Map<String, String> _neteaseBaseHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Referer': 'https://music.163.com/',
    'Origin': 'https://music.163.com',
    'Accept': 'application/json, text/plain, */*',
  };

  static const String _neteaseDeviceCookie =
      'os=pc; osver=Windows-10; appver=8.9.70; channel=netease; WEVNSM=1.0.0; __remember_me=true';

  /// 保存发短信验证码等前置步骤返回的临时 Cookie（如 NMTID），供后续登录接口连续携带
  String _neteaseTransientCookie = '';

  static const Map<String, String> _qqBaseHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Referer': 'https://y.qq.com/',
    'Accept': 'application/json, text/plain, */*',
  };

  static const Map<String, dynamic> _qqComm = {
    'cv': 4747474,
    'ct': 24,
    'format': 'json',
    'inCharset': 'utf-8',
    'outCharset': 'utf-8',
    'notice': 0,
    'platform': 'yqq.json',
    'needNewCode': 1,
    'g_tk_new_20200303': 5381,
    'g_tk': 5381,
  };

  DirectMusicBackend(this.httpClient);

  Future<Map<String, dynamic>> dispatch({
    required AudioSourceType sourceType,
    required String method,
    required String path,
    Map<String, dynamic>? body,
    required String cookie,
    Duration timeout = const Duration(seconds: 15),
  }) {
    if (sourceType == AudioSourceType.netease) {
      return _dispatchNetease(
        method: method,
        path: path,
        body: body,
        cookie: cookie,
        timeout: timeout,
      );
    }
    return _dispatchQq(
      method: method,
      path: path,
      body: body,
      cookie: cookie,
      timeout: timeout,
    );
  }

  // ==================== 网易云音乐直连 ====================

  Future<({Map<String, dynamic> json, String setCookie})> _neteaseRequestJson(
    Uri uri, {
    required String method,
    required Map<String, String> headers,
    String? formBody,
    required Duration timeout,
  }) async {
    final req = http.Request(method, uri)..headers.addAll(headers);
    if (formBody != null) {
      req.body = formBody;
    }
    final streamed = await httpClient.send(req).timeout(timeout);
    final text = await streamed.stream.bytesToString();
    Map<String, dynamic> json;
    try {
      final parsed = jsonDecode(text);
      if (parsed is! Map<String, dynamic>) {
        throw const FormatException('not map');
      }
      json = parsed;
    } catch (_) {
      throw Exception('网易云返回非 JSON 响应（HTTP ${streamed.statusCode}）');
    }
    final setCookieRaw = streamed.headers['set-cookie'];
    final collected = setCookieRaw == null
        ? ''
        : DirectMusicCrypto.collectSetCookies([setCookieRaw]);
    return (json: json, setCookie: collected);
  }

  Future<({Map<String, dynamic> json, String setCookie})> _neteaseWeapi(
    String path,
    Map<String, dynamic> payload,
    String cookie,
    Duration timeout,
  ) {
    final csrf = DirectMusicCrypto.neteaseCsrf(cookie);
    final enc = DirectMusicCrypto.weapiEncrypt({...payload, 'csrf_token': csrf});
    final form =
        'params=${Uri.encodeQueryComponent(enc['params']!)}&encSecKey=${Uri.encodeQueryComponent(enc['encSecKey']!)}';
    final uri = Uri.parse(
      'https://music.163.com/weapi/$path?csrf_token=${Uri.encodeQueryComponent(csrf)}',
    );
    return _neteaseRequestJson(
      uri,
      method: 'POST',
      headers: {
        ..._neteaseBaseHeaders,
        'Content-Type': 'application/x-www-form-urlencoded',
        'Cookie': DirectMusicCrypto.mergeCookies([_neteaseDeviceCookie, cookie]),
      },
      formBody: form,
      timeout: timeout,
    );
  }

  Future<({Map<String, dynamic> json, String setCookie})> _neteaseApiGet(
    String path,
    String cookie,
    Duration timeout,
  ) {
    final uri = Uri.parse('https://music.163.com$path');
    return _neteaseRequestJson(
      uri,
      method: 'GET',
      headers: {
        ..._neteaseBaseHeaders,
        'Cookie': DirectMusicCrypto.mergeCookies([_neteaseDeviceCookie, cookie]),
      },
      timeout: timeout,
    );
  }

  void _assertNeteaseOk(Map<String, dynamic> json, String context) {
    final code = (json['code'] as num?)?.toInt() ?? -1;
    if (code != 200 && code != 201) {
      final rawMsg =
          (json['msg'] as String?) ?? (json['message'] as String?) ?? '';
      if (code == -462) {
        throw Exception(
          '网易云 $context 触发安全风控（-462${rawMsg.isNotEmpty ? '：$rawMsg' : ''}），请改用「导入 Cookie 登录」',
        );
      }
      if (code == 8821) {
        throw Exception(
          '网易云要求切换登录方式（8821${rawMsg.isNotEmpty ? '：$rawMsg' : ''}），请改用「导入 Cookie 登录」',
        );
      }
      if (code == 503) {
        throw Exception(
          '网易云 $context 失败（503）：${rawMsg.isNotEmpty ? rawMsg : '验证码错误或已过期'}',
        );
      }
      final detail = rawMsg.isNotEmpty ? '$rawMsg (code=$code)' : 'code=$code';
      throw Exception('网易云 $context 失败：$detail');
    }
  }

  String _ensureTransientNeteaseCookie() {
    if (!_neteaseTransientCookie.contains('NMTID=')) {
      _neteaseTransientCookie = DirectMusicCrypto.mergeCookies([
        _neteaseTransientCookie,
        'NMTID=${DirectMusicCrypto.randomHex(32)}',
      ]);
    }
    return _neteaseTransientCookie;
  }

  Map<String, dynamic> _extractNeteaseLoginResult(
    ({Map<String, dynamic> json, String setCookie}) res,
  ) {
    final parts = <String>[
      _neteaseDeviceCookie,
      _neteaseTransientCookie,
      res.setCookie,
    ];
    final rawCookie = res.json['cookie'];
    if (rawCookie is String && rawCookie.trim().isNotEmpty) {
      parts.add(DirectMusicCrypto.collectSetCookies([rawCookie]));
    } else if (rawCookie is Map && rawCookie['MUSIC_U'] != null) {
      parts.add('MUSIC_U=${rawCookie['MUSIC_U']}');
    }
    if (res.json['csrf_token'] != null) {
      parts.add('__csrf=${res.json['csrf_token']}');
    }
    final merged = DirectMusicCrypto.mergeCookies(parts);
    if (!merged.contains('MUSIC_U=')) {
      throw Exception(
        '网易云未返回有效登录票据（MUSIC_U），可能被安全风控拦截，请改用「导入 Cookie 登录」',
      );
    }
    return {
      'ok': true,
      'cookie': merged,
      'profile': _mapNeteaseProfile(res.json['profile'] ?? res.json['account']),
    };
  }

  Map<String, dynamic>? _mapNeteaseProfile(dynamic raw) {
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    return {
      'userId': (m['userId'] ?? m['id'] ?? '').toString(),
      'nickname': (m['nickname'] as String?) ?? '',
      'avatarUrl': (m['avatarUrl'] as String?) ?? '',
      'vipLevel': (m['vipLevel'] as num?)?.toInt() ?? 0,
    };
  }

  Future<Map<String, dynamic>?> _fetchNeteaseAccount(
    String cookie,
    Duration timeout,
  ) async {
    final res = await _neteaseWeapi('w/nuser/account/get', {}, cookie, timeout);
    _assertNeteaseOk(res.json, '获取账号信息');
    return _mapNeteaseProfile(res.json['profile'] ?? res.json['account']);
  }

  Future<Map<String, dynamic>> _dispatchNetease({
    required String method,
    required String path,
    Map<String, dynamic>? body,
    required String cookie,
    required Duration timeout,
  }) async {
    if (path == '/auth/sms/send') {
      final phone = ((body?['phone'] as String?) ?? '').replaceAll(RegExp(r'\D'), '');
      if (!RegExp(r'^\d{11}$').hasMatch(phone)) {
        throw Exception('请输入 11 位中国大陆手机号');
      }
      final preCookie = _ensureTransientNeteaseCookie();
      final res = await _neteaseWeapi(
        'sms/captcha/sent',
        {'cellphone': phone, 'ctcode': '86'},
        preCookie,
        timeout,
      );
      if (res.setCookie.isNotEmpty) {
        _neteaseTransientCookie = DirectMusicCrypto.mergeCookies([
          _neteaseTransientCookie,
          res.setCookie,
        ]);
      }
      _assertNeteaseOk(res.json, '发送验证码');
      return {'ok': true, 'sent': true};
    }

    if (path == '/auth/sms/login') {
      final phone = ((body?['phone'] as String?) ?? '').replaceAll(RegExp(r'\D'), '');
      final captcha =
          ((body?['captcha'] as String?) ?? '').replaceAll(RegExp(r'\D'), '');
      if (!RegExp(r'^\d{11}$').hasMatch(phone)) {
        throw Exception('请输入 11 位中国大陆手机号');
      }
      if (!RegExp(r'^\d{4,8}$').hasMatch(captcha)) {
        throw Exception('请输入短信收到的数字验证码');
      }
      final preCookie = _ensureTransientNeteaseCookie();
      final res = await _neteaseWeapi(
        'login/cellphone',
        {
          'phone': phone,
          'countrycode': '86',
          'captcha': captcha,
          'rememberLogin': 'true',
        },
        preCookie,
        timeout,
      );
      _assertNeteaseOk(res.json, '验证码登录');
      return _extractNeteaseLoginResult(res);
    }

    if (path == '/auth/password/login') {
      final phone = ((body?['phone'] as String?) ?? '').replaceAll(RegExp(r'\D'), '');
      final password = (body?['password'] as String?) ?? '';
      if (!RegExp(r'^\d{11}$').hasMatch(phone)) {
        throw Exception('请输入 11 位中国大陆手机号');
      }
      if (password.isEmpty) {
        throw Exception('请输入网易云账号密码');
      }
      final preCookie = _ensureTransientNeteaseCookie();
      final res = await _neteaseWeapi(
        'login/cellphone',
        {
          'phone': phone,
          'countrycode': '86',
          'password': DirectMusicCrypto.md5Hex(password),
          'rememberLogin': 'true',
        },
        preCookie,
        timeout,
      );
      _assertNeteaseOk(res.json, '密码登录');
      return _extractNeteaseLoginResult(res);
    }

    if (path == '/auth/cookie') {
      var raw = ((body?['cookie'] as String?) ?? cookie)
          .trim()
          .replaceAll(RegExp(r'[\r\n]+'), '');
      if ((raw.startsWith('"') && raw.endsWith('"')) ||
          (raw.startsWith("'") && raw.endsWith("'"))) {
        raw = raw.substring(1, raw.length - 1).trim();
      }
      if (!raw.contains('MUSIC_U=') &&
          !raw.contains('=') &&
          !raw.contains(';') &&
          raw.length >= 32) {
        raw = 'MUSIC_U=$raw';
      }
      if (!raw.contains('MUSIC_U=')) {
        throw Exception('请输入完整的 MUSIC_U 值或包含 MUSIC_U= 的 Cookie');
      }
      final profile = await _fetchNeteaseAccount(raw, timeout);
      return {'ok': true, 'cookie': raw, 'profile': profile};
    }

    if (path == '/auth/status') {
      final profile = await _fetchNeteaseAccount(cookie, timeout);
      return {'ok': true, 'loggedIn': profile != null, 'profile': profile};
    }

    if (path == '/playlists') {
      final info = await _fetchNeteaseAccount(cookie, timeout);
      final uid = (info?['userId'] as String?) ?? '';
      if (uid.isEmpty) {
        throw Exception('无法获取当前登录用户 ID，请重新登录');
      }
      final res = await _neteaseWeapi(
        'user/playlist',
        {
          'uid': uid,
          'offset': 0,
          'limit': 100,
          'includeMusicList': false,
        },
        cookie,
        timeout,
      );
      _assertNeteaseOk(res.json, '获取用户歌单');
      final rawList = (res.json['playlist'] as List<dynamic>? ?? []);
      final list = rawList.whereType<Map>().map((raw) {
        final item = Map<String, dynamic>.from(raw);
        return {
          'id': (item['id'] ?? '').toString(),
          'name': (item['name'] as String?) ?? '',
          'description': (item['description'] as String?) ?? '',
          'coverUrl': (item['coverImgUrl'] as String?) ?? '',
          'trackCount': (item['trackCount'] as num?)?.toInt() ?? 0,
        };
      }).toList();
      return {'ok': true, 'profile': info, 'playlists': list};
    }

    if (path.startsWith('/playlist/')) {
      final playlistId = Uri.decodeComponent(path.substring('/playlist/'.length));
      if (!RegExp(r'^\d+$').hasMatch(playlistId)) {
        throw Exception('无效歌单 ID');
      }
      final res = await _neteaseApiGet(
        '/api/v6/playlist/detail?id=${Uri.encodeQueryComponent(playlistId)}&n=100',
        cookie,
        timeout,
      );
      _assertNeteaseOk(res.json, '获取歌单详情');
      final rawPl = res.json['playlist'] ?? res.json['result'];
      final result = rawPl is Map ? Map<String, dynamic>.from(rawPl) : <String, dynamic>{};
      final rawTracks = (result['tracks'] as List<dynamic>? ?? []);
      final tracks = <Map<String, dynamic>>[];
      for (var i = 0; i < rawTracks.length; i++) {
        final raw = rawTracks[i];
        if (raw is! Map) continue;
        final t = Map<String, dynamic>.from(raw);
        final artistList = (t['ar'] ?? t['artists']) as List<dynamic>? ?? [];
        final artists = artistList
            .whereType<Map>()
            .map((a) => (a['name'] as String?) ?? '')
            .where((n) => n.isNotEmpty)
            .join(' / ');
        final albumRaw = t['al'] ?? t['album'];
        final album =
            albumRaw is Map ? Map<String, dynamic>.from(albumRaw) : <String, dynamic>{};
        tracks.add({
          'id': (t['id'] ?? '').toString(),
          'title': (t['name'] as String?) ?? '',
          'artist': artists.isEmpty ? '未知歌手' : artists,
          'album': (album['name'] as String?) ?? '',
          'albumId': (album['id'] ?? '').toString(),
          'durationMs': ((t['dt'] ?? t['duration']) as num?)?.toInt() ?? 0,
          'artworkUrl': (album['picUrl'] as String?) ?? '',
          'trackNumber': i + 1,
        });
      }
      return {
        'ok': true,
        'playlist': {
          'id': playlistId,
          'name': (result['name'] as String?) ?? '',
          'description': (result['description'] as String?) ?? '',
          'coverUrl': (result['coverImgUrl'] as String?) ?? '',
          'trackCount': tracks.length,
        },
        'tracks': tracks,
      };
    }

    if (path.startsWith('/track/') && path.endsWith('/url')) {
      final trackId = Uri.decodeComponent(
        path.substring('/track/'.length, path.length - '/url'.length),
      );
      if (!RegExp(r'^\d+$').hasMatch(trackId)) {
        throw Exception('无效歌曲 ID');
      }
      final res = await _neteaseWeapi(
        'song/enhance/player/url/v1',
        {
          'ids': jsonEncode([int.parse(trackId)]),
          'level': 'exhigh',
          'encodeType': 'aac',
          'imme': true,
        },
        cookie,
        timeout,
      );
      _assertNeteaseOk(res.json, '获取播放地址');
      final list = res.json['data'] as List<dynamic>? ?? [];
      final item = list.isNotEmpty && list.first is Map
          ? Map<String, dynamic>.from(list.first as Map)
          : <String, dynamic>{};
      final url = (item['url'] as String?) ?? '';
      if (url.isEmpty) {
        final code = (item['code'] as num?)?.toInt();
        return {
          'ok': true,
          'url': '',
          'available': false,
          'reason': code == -404
              ? '歌曲下架或无版权'
              : '当前账号/网络环境无法获取播放地址（可能受会员或风控限制）',
        };
      }
      return {
        'ok': true,
        'url': url,
        'available': true,
        'level': (item['level'] as String?) ?? 'exhigh',
      };
    }

    if (path.startsWith('/track/') && path.endsWith('/lyric')) {
      final trackId = Uri.decodeComponent(
        path.substring('/track/'.length, path.length - '/lyric'.length),
      );
      if (!RegExp(r'^\d+$').hasMatch(trackId)) {
        throw Exception('无效歌曲 ID');
      }
      final res = await _neteaseApiGet(
        '/api/song/lyric?id=${Uri.encodeQueryComponent(trackId)}&lv=1&kv=1&tv=-1',
        cookie,
        timeout,
      );
      _assertNeteaseOk(res.json, '获取歌词');
      final lrcObj = res.json['lrc'];
      final lrc = lrcObj is Map ? (lrcObj['lyric'] as String?) ?? '' : '';
      return {'ok': true, 'lrc': lrc};
    }

    throw Exception('未知网易云直连接口：$path');
  }

  // ==================== QQ 音乐直连 ====================

  ({String uin, String cookie}) _requireQqSession(String cookie) {
    final uin = DirectMusicCrypto.qqUin(cookie);
    if (uin.isEmpty) {
      throw Exception('QQ 音乐 Cookie 缺少 uin 字段，请导入完整登录 Cookie');
    }
    final parsed = DirectMusicCrypto.parseCookie(cookie);
    if (!parsed.containsKey('qm_keyst') &&
        !parsed.containsKey('skey') &&
        !parsed.containsKey('p_uin')) {
      throw Exception('QQ 音乐 Cookie 缺少登录票据（qm_keyst / skey），请重新导入');
    }
    return (uin: uin, cookie: cookie);
  }

  Future<Map<String, dynamic>> _qqRequestJson(
    Uri uri,
    String cookie,
    Duration timeout,
  ) async {
    final req = http.Request('GET', uri)
      ..headers.addAll({..._qqBaseHeaders, 'Cookie': cookie});
    final streamed = await httpClient.send(req).timeout(timeout);
    final text = await streamed.stream.bytesToString();
    try {
      final parsed = jsonDecode(text);
      if (parsed is Map<String, dynamic>) return parsed;
    } catch (_) {
      final start = text.indexOf('{');
      final end = text.lastIndexOf('}');
      if (start >= 0 && end > start) {
        final parsed = jsonDecode(text.substring(start, end + 1));
        if (parsed is Map<String, dynamic>) return parsed;
      }
    }
    throw Exception('QQ 音乐返回非 JSON 响应（HTTP ${streamed.statusCode}）');
  }

  Future<Map<String, dynamic>> _qqCgi(
    Map<String, dynamic> payload,
    String cookie,
    String uin,
    Duration timeout,
  ) {
    final data = jsonEncode(payload);
    final sign = DirectMusicCrypto.qqSign(data);
    final uri = Uri.https('u.y.qq.com', '/cgi-bin/musics.fcg', {
      'g_tk': '5381',
      'sign': sign,
      'loginUin': uin,
      'hostUin': '0',
      'format': 'json',
      'inCharset': 'utf8',
      'outCharset': 'utf-8',
      'notice': '0',
      'platform': 'yqq.json',
      'needNewCode': '0',
      'data': data,
    });
    return _qqRequestJson(uri, cookie, timeout);
  }

  Future<Map<String, dynamic>> _qqPlaylists(String cookie, Duration timeout) async {
    final sess = _requireQqSession(cookie);
    final uri = Uri.https('c6.y.qq.com', '/rsc/fcgi-bin/fcg_user_created_diss', {
      'cv': '4747474',
      'ct': '24',
      'format': 'json',
      'inCharset': 'utf-8',
      'outCharset': 'utf-8',
      'notice': '0',
      'platform': 'yqq.json',
      'needNewCode': '1',
      'uin': sess.uin,
      'g_tk': '5381',
      'hostuin': sess.uin,
      'sin': '0',
      'size': '50',
    });
    final json = await _qqRequestJson(uri, sess.cookie, timeout);
    final dataMap = json['data'] is Map
        ? Map<String, dynamic>.from(json['data'] as Map)
        : <String, dynamic>{};
    if ((json['code'] as num?)?.toInt() != 0 &&
        (dataMap['code'] as num?)?.toInt() != 0) {
      throw Exception(
        'QQ 音乐获取用户歌单失败：${json['msg'] ?? json['message'] ?? '登录态可能已过期'}',
      );
    }
    final rawList = (dataMap['disslist'] ?? json['disslist']) as List<dynamic>? ?? [];
    final list = rawList.whereType<Map>().map((raw) {
      final item = Map<String, dynamic>.from(raw);
      return {
        'id': (item['tid'] ?? item['dissid'] ?? '').toString(),
        'name': (item['dissname'] as String?) ?? '',
        'description': (item['desc'] as String?) ?? '',
        'coverUrl': (item['imgurl'] as String?) ?? '',
        'trackCount': ((item['songnum'] ?? item['song_count']) as num?)?.toInt() ?? 0,
      };
    }).toList();
    final creatorRaw = dataMap['creator'] ??
        (rawList.isNotEmpty && rawList.first is Map
            ? (rawList.first as Map)['creator']
            : null);
    Map<String, dynamic> profile;
    if (creatorRaw is Map) {
      final c = Map<String, dynamic>.from(creatorRaw);
      profile = {
        'userId': (c['uin'] ?? sess.uin).toString(),
        'nickname': (c['nick'] as String?) ?? '',
        'avatarUrl': (c['imgurl'] as String?) ?? '',
        'vipLevel': 0,
      };
    } else {
      profile = {'userId': sess.uin, 'nickname': '', 'avatarUrl': '', 'vipLevel': 0};
    }
    return {'ok': true, 'profile': profile, 'playlists': list};
  }

  Future<Map<String, dynamic>> _dispatchQq({
    required String method,
    required String path,
    Map<String, dynamic>? body,
    required String cookie,
    required Duration timeout,
  }) async {
    if (path == '/auth/cookie') {
      final raw = ((body?['cookie'] as String?) ?? cookie).trim();
      final res = await _qqPlaylists(raw, timeout);
      return {'ok': true, 'cookie': raw, 'profile': res['profile']};
    }

    if (path == '/auth/status') {
      final res = await _qqPlaylists(cookie, timeout);
      return {'ok': true, 'loggedIn': true, 'profile': res['profile']};
    }

    if (path == '/playlists') {
      return _qqPlaylists(cookie, timeout);
    }

    if (path.startsWith('/playlist/')) {
      final sess = _requireQqSession(cookie);
      final playlistId = Uri.decodeComponent(path.substring('/playlist/'.length));
      final json = await _qqCgi(
        {
          'comm': _qqComm,
          'req_1': {
            'module': 'music.srfDissInfo.aiDissInfo',
            'method': 'uniform_get_Dissinfo',
            'param': {
              'song_begin': 0,
              'song_num': 100,
              'disstid': playlistId,
              'ctx': 1,
            },
          },
        },
        sess.cookie,
        sess.uin,
        timeout,
      );
      final req1 = json['req_1'] is Map
          ? Map<String, dynamic>.from(json['req_1'] as Map)
          : <String, dynamic>{};
      if ((req1['code'] as num?)?.toInt() != 0) {
        throw Exception('QQ 音乐获取歌单详情失败：${req1['msg'] ?? 'code=${req1['code']}'}');
      }
      final data = req1['data'] is Map
          ? Map<String, dynamic>.from(req1['data'] as Map)
          : <String, dynamic>{};
      final rawSongs = data['songlist'] as List<dynamic>? ?? [];
      final tracks = <Map<String, dynamic>>[];
      for (var i = 0; i < rawSongs.length; i++) {
        final raw = rawSongs[i];
        if (raw is! Map) continue;
        final t = Map<String, dynamic>.from(raw);
        final singers = (t['singer'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((s) => (s['name'] as String?) ?? '')
            .where((n) => n.isNotEmpty)
            .join(' / ');
        final albumMid = (t['albummid'] as String?) ?? '';
        tracks.add({
          'id': (t['songmid'] ?? t['mid'] ?? '').toString(),
          'title': (t['songname'] ?? t['title'] ?? '').toString(),
          'artist': singers.isEmpty ? '未知歌手' : singers,
          'album': (t['albumname'] as String?) ?? '',
          'albumId': albumMid,
          'durationMs': ((t['interval'] as num?)?.toInt() ?? 0) * 1000,
          'artworkUrl': albumMid.isEmpty
              ? ''
              : 'https://y.qq.com/music/photo_new/T002R300x300M000$albumMid.jpg?max_age=2592000',
          'trackNumber': i + 1,
        });
      }
      return {
        'ok': true,
        'playlist': {
          'id': playlistId,
          'name': (data['dissname'] ?? data['title'] ?? '').toString(),
          'description': (data['desc'] as String?) ?? '',
          'coverUrl': (data['imgurl'] as String?) ?? '',
          'trackCount': tracks.length,
        },
        'tracks': tracks,
      };
    }

    if (path.startsWith('/track/') && path.endsWith('/url')) {
      final sess = _requireQqSession(cookie);
      final mid = Uri.decodeComponent(
        path.substring('/track/'.length, path.length - '/url'.length),
      );
      final json = await _qqCgi(
        {
          'comm': _qqComm,
          'req_1': {
            'module': 'music.vkey.GetVkeyServer',
            'method': 'CgiGetVkey',
            'param': {
              'guid': '10000',
              'songmid': [mid],
              'songtype': [1],
              'uin': sess.uin,
              'loginflag': 1,
              'platform': 'h5',
            },
          },
        },
        sess.cookie,
        sess.uin,
        timeout,
      );
      final req1 = json['req_1'] is Map
          ? Map<String, dynamic>.from(json['req_1'] as Map)
          : <String, dynamic>{};
      final data = req1['data'] is Map
          ? Map<String, dynamic>.from(req1['data'] as Map)
          : <String, dynamic>{};
      final list = data['midurlinfo'] as List<dynamic>? ?? [];
      final info = list.isNotEmpty && list.first is Map
          ? Map<String, dynamic>.from(list.first as Map)
          : <String, dynamic>{};
      final sip = data['sip'] as List<dynamic>? ?? [];
      final host = sip.isNotEmpty ? (sip.first as String? ?? '') : '';
      final purl = (info['purl'] as String?) ?? '';
      if (purl.isEmpty) {
        return {
          'ok': true,
          'url': '',
          'available': false,
          'reason': '当前账号/音源无法获取播放地址（可能受会员或版权限制）',
        };
      }
      return {'ok': true, 'url': '$host$purl', 'available': true, 'level': 'standard'};
    }

    if (path.startsWith('/track/') && path.endsWith('/lyric')) {
      final sess = _requireQqSession(cookie);
      final mid = Uri.decodeComponent(
        path.substring('/track/'.length, path.length - '/lyric'.length),
      );
      final uri = Uri.https('c.y.qq.com', '/lyric/fcgi-bin/fcg_query_lyric_new.fcg', {
        'songmid': mid,
        'format': 'json',
        'platform': 'yqq.json',
        'nobase64': '0',
      });
      final json = await _qqRequestJson(uri, sess.cookie, timeout);
      final raw = (json['lyric'] as String?) ?? '';
      var lrc = '';
      if (raw.isNotEmpty) {
        try {
          lrc = utf8.decode(base64.decode(raw));
        } catch (_) {
          lrc = raw;
        }
      }
      return {'ok': true, 'lrc': lrc};
    }

    throw Exception('未知 QQ 音乐直连接口：$path');
  }
}
