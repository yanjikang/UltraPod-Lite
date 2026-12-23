import 'dart:convert';
import 'package:http/http.dart' as http;

import '../../core/models/audio_models.dart';
import '../local/local_library_store.dart';
import 'direct_music_backend.dart';

/// 自托管中继登录会话（凭据仅持久化在本机 SQLite，不上传第三方）
class RelaySession {
  final String cookie;
  final String? nickname;
  final String? userId;
  final String? avatarUrl;
  final int vipLevel;

  const RelaySession({
    required this.cookie,
    this.nickname,
    this.userId,
    this.avatarUrl,
    this.vipLevel = 0,
  });

  bool get isLoggedIn => cookie.trim().isNotEmpty;

  String get displayName {
    final name = (nickname ?? '').trim();
    return name.isEmpty ? '已登录账号' : name;
  }

  Map<String, dynamic> toJson() => {
        'cookie': cookie,
        'nickname': nickname,
        'userId': userId,
        'avatarUrl': avatarUrl,
        'vipLevel': vipLevel,
      };

  factory RelaySession.fromJson(Map<String, dynamic> json) {
    return RelaySession(
      cookie: (json['cookie'] as String?)?.trim() ?? '',
      nickname: json['nickname'] as String?,
      userId: json['userId']?.toString(),
      avatarUrl: json['avatarUrl'] as String?,
      vipLevel: (json['vipLevel'] as num?)?.toInt() ?? 0,
    );
  }
}

class RelayException implements Exception {
  final String message;
  const RelayException(this.message);
  @override
  String toString() => message;
}

/// 网易云 / QQ 音乐统一认证与接口客户端：默认手机端直连（免电脑中继），也支持切换至自托管 relay/ 服务
class RelayAuthClient {
  static const String directModeUrl = 'direct';
  static const String defaultBaseUrl = directModeUrl;

  final AudioSourceType sourceType;
  final LocalLibraryStore store;
  final http.Client httpClient;
  late final DirectMusicBackend _directBackend;

  String _baseUrl;
  RelaySession _session = const RelaySession(cookie: '');
  String _lastError = '';

  RelayAuthClient({
    required this.sourceType,
    required this.store,
    http.Client? httpClient,
    String initialBaseUrl = defaultBaseUrl,
  })  : httpClient = httpClient ?? http.Client(),
        _baseUrl = normalizeBaseUrl(initialBaseUrl) {
    _directBackend = DirectMusicBackend(this.httpClient);
  }

  static String sourceSegment(AudioSourceType source) {
    switch (source) {
      case AudioSourceType.netease:
        return 'netease';
      case AudioSourceType.qqMusic:
        return 'qqMusic';
      default:
        return 'netease';
    }
  }

  String get baseUrl => _baseUrl;
  bool get isDirectMode => _baseUrl == directModeUrl;
  String get connectionLabel => isDirectMode ? '手机直连（免电脑）' : _baseUrl;
  RelaySession get session => _session;
  bool get isLoggedIn => _session.isLoggedIn;
  String? get lastError => _lastError.isEmpty ? null : _lastError;
  String get maskedCookie {
    final c = _session.cookie;
    if (c.isEmpty) return '未登录';
    return c.length <= 12 ? '****' : '${c.substring(0, 6)}…****';
  }

  String _urlKey(String suffix) => 'relay_${sourceType.name}_$suffix';

  static String normalizeBaseUrl(String raw) {
    var value = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (value.isEmpty || value.toLowerCase() == directModeUrl) {
      return directModeUrl;
    }
    final uri = Uri.tryParse(value);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      throw const RelayException('请输入 direct（手机直连）或合法的 http:// / https:// 中继地址');
    }
    return value;
  }

  Future<void> restorePersistedState() async {
    try {
      final savedUrl = await store.loadSetting(_urlKey('base_url'));
      if (savedUrl != null && savedUrl.trim().isNotEmpty) {
        _baseUrl = normalizeBaseUrl(savedUrl);
      }
      final raw = await store.loadSetting(_urlKey('session'));
      if (raw != null && raw.trim().isNotEmpty) {
        _session = RelaySession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {
      // 无权限或数据损坏时回退默认配置
    }
  }

  Future<void> configureBaseUrl(String raw) async {
    _baseUrl = normalizeBaseUrl(raw);
    await store.saveSetting(_urlKey('base_url'), _baseUrl);
    _lastError = '';
  }

  Future<void> saveSession(RelaySession next) async {
    _session = next;
    _lastError = '';
    await store.saveSetting(_urlKey('session'), jsonEncode(next.toJson()));
  }

  Future<void> clearSession() async {
    _session = const RelaySession(cookie: '');
    _lastError = '';
    await store.saveSetting(_urlKey('session'), '');
  }

  Map<String, String> _headers({String? cookie}) => {
        'Content-Type': 'application/json',
        'X-Relay-Cookie': cookie ?? _session.cookie,
      };

  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? cookie,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (isDirectMode) {
      try {
        final decoded = await _directBackend.dispatch(
          sourceType: sourceType,
          method: method,
          path: path,
          body: body,
          cookie: cookie ?? _session.cookie,
          timeout: timeout,
        );
        _lastError = '';
        return decoded;
      } on RelayException catch (e) {
        _lastError = e.message;
        rethrow;
      } catch (e) {
        final msg = e.toString().replaceFirst('Exception: ', '');
        _lastError = msg;
        throw RelayException(msg);
      }
    }

    final uri = Uri.parse('$_baseUrl/api/${sourceSegment(sourceType)}$path');
    try {
      final response = await httpClient
          .send(
            http.Request(method, uri)
              ..headers.addAll(_headers(cookie: cookie))
              ..body = body == null ? '' : jsonEncode(body),
          )
          .timeout(timeout);
      final text = await response.stream.bytesToString();
      Map<String, dynamic> decoded;
      try {
        decoded = jsonDecode(text) as Map<String, dynamic>;
      } catch (_) {
        throw RelayException('中继返回非 JSON 响应（HTTP ${response.statusCode}）');
      }
      if (decoded['ok'] != true) {
        throw RelayException(
          (decoded['error'] as String?) ?? '中继请求失败（HTTP ${response.statusCode}）',
        );
      }
      _lastError = '';
      return decoded;
    } on RelayException catch (e) {
      _lastError = e.message;
      rethrow;
    } catch (e) {
      final msg = '无法连接中继 $_baseUrl：${e.toString().replaceFirst('Exception: ', '')}';
      _lastError = msg;
      throw RelayException(msg);
    }
  }

  Future<void> _applyAuthResponse(Map<String, dynamic> data) async {
    final cookie = (data['cookie'] as String?)?.trim() ?? '';
    final profile = data['profile'] as Map<String, dynamic>?;
    await saveSession(
      RelaySession(
        cookie: cookie.isEmpty ? _session.cookie : cookie,
        nickname: profile?['nickname'] as String?,
        userId: profile?['userId']?.toString(),
        avatarUrl: profile?['avatarUrl'] as String?,
        vipLevel: (profile?['vipLevel'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  /// 发送短信验证码（仅网易云支持）
  Future<void> sendSmsCaptcha(String phone) async {
    final data = await request('POST', '/auth/sms/send', body: {'phone': phone.trim()});
    if (data['sent'] != true) throw const RelayException('验证码发送失败');
  }

  /// 手机号 + 验证码登录并保存会话（仅网易云支持）
  Future<void> loginBySms(String phone, String captcha) async {
    final data = await request('POST', '/auth/sms/login', body: {
      'phone': phone.trim(),
      'captcha': captcha.trim(),
    });
    await _applyAuthResponse(data);
  }

  /// 手机号 + 密码登录并保存会话（仅网易云手机直连支持）
  Future<void> loginByPassword(String phone, String password) async {
    final data = await request('POST', '/auth/password/login', body: {
      'phone': phone.trim(),
      'password': password,
    });
    await _applyAuthResponse(data);
  }

  /// 导入浏览器登录后的 Cookie 并校验登录态
  Future<void> loginByCookie(String cookie) async {
    final trimmed = cookie.trim();
    if (trimmed.isEmpty) throw const RelayException('Cookie 不能为空');
    final data = await request('POST', '/auth/cookie', body: {'cookie': trimmed});
    await _applyAuthResponse(data);
  }

  /// 校验当前登录态并刷新昵称等资料
  Future<bool> checkStatus() async {
    if (!isLoggedIn) return false;
    try {
      final data = await request('GET', '/auth/status');
      final profile = data['profile'] as Map<String, dynamic>?;
      await saveSession(
        RelaySession(
          cookie: _session.cookie,
          nickname: profile?['nickname'] as String? ?? _session.nickname,
          userId: profile?['userId']?.toString() ?? _session.userId,
          avatarUrl: profile?['avatarUrl'] as String? ?? _session.avatarUrl,
          vipLevel: (profile?['vipLevel'] as num?)?.toInt() ?? _session.vipLevel,
        ),
      );
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> fetchPlaylists() async {
    final data = await request('GET', '/playlists');
    return (data['playlists'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  Future<Map<String, dynamic>> fetchPlaylistDetail(String playlistId) async {
    return request('GET', '/playlist/${Uri.encodeComponent(playlistId)}');
  }

  Future<Map<String, dynamic>> fetchTrackUrl(String trackId) async {
    return request('GET', '/track/${Uri.encodeComponent(trackId)}/url');
  }

  Future<String> fetchLyric(String trackId) async {
    final data = await request('GET', '/track/${Uri.encodeComponent(trackId)}/lyric');
    return (data['lrc'] as String?) ?? '';
  }
}
