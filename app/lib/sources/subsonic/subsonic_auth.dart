import 'dart:convert';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';

/// OpenSubsonic / Subsonic 服务器认证与连接配置（严格不落盘明文密码）
class SubsonicConfig {
  final String serverUrl;
  final String username;
  final String salt;
  final String token;
  final String apiVersion;
  final String clientName;

  const SubsonicConfig({
    this.serverUrl = '',
    this.username = '',
    this.salt = '',
    this.token = '',
    this.apiVersion = '1.16.1',
    this.clientName = 'UltraPodLite',
  });

  bool get isConfigured =>
      serverUrl.trim().isNotEmpty &&
      username.trim().isNotEmpty &&
      salt.trim().isNotEmpty &&
      token.trim().isNotEmpty;

  String get normalizedBaseUrl {
    var raw = serverUrl.trim();
    if (raw.isEmpty) return '';
    if (!raw.startsWith('http://') && !raw.startsWith('https://')) {
      raw = 'http://$raw';
    }
    while (raw.endsWith('/')) {
      raw = raw.substring(0, raw.length - 1);
    }
    if (raw.toLowerCase().endsWith('/rest')) {
      raw = raw.substring(0, raw.length - 5);
    }
    return raw;
  }

  String get maskedTokenSummary {
    if (token.isEmpty) return '未设置';
    if (token.length <= 8) return '已加盐 (MD5)';
    return '${token.substring(0, 6)}… (salt:$salt)';
  }

  /// 输入明文密码后立即生成随机盐并预计算 MD5(password + salt)，不保留明文密码
  factory SubsonicConfig.fromPassword({
    required String serverUrl,
    required String username,
    required String password,
    String? customSalt,
    String apiVersion = '1.16.1',
    String clientName = 'UltraPodLite',
  }) {
    final resolvedSalt = (customSalt != null && customSalt.trim().isNotEmpty)
        ? customSalt.trim()
        : generateRandomSalt();
    final computedToken = computeSaltedToken(password, resolvedSalt);
    return SubsonicConfig(
      serverUrl: serverUrl.trim(),
      username: username.trim(),
      salt: resolvedSalt,
      token: computedToken,
      apiVersion: apiVersion,
      clientName: clientName,
    );
  }

  static String computeSaltedToken(String password, String salt) {
    final bytes = utf8.encode('$password$salt');
    return md5.convert(bytes).toString();
  }

  static String generateRandomSalt({int length = 12}) {
    const alphabet = '0123456789abcdef';
    math.Random rng;
    try {
      rng = math.Random.secure();
    } catch (_) {
      rng = math.Random();
    }
    final buf = StringBuffer();
    for (var i = 0; i < length; i++) {
      buf.write(alphabet[rng.nextInt(alphabet.length)]);
    }
    return buf.toString();
  }

  SubsonicConfig copyWith({
    String? serverUrl,
    String? username,
    String? salt,
    String? token,
    String? apiVersion,
    String? clientName,
  }) {
    return SubsonicConfig(
      serverUrl: serverUrl ?? this.serverUrl,
      username: username ?? this.username,
      salt: salt ?? this.salt,
      token: token ?? this.token,
      apiVersion: apiVersion ?? this.apiVersion,
      clientName: clientName ?? this.clientName,
    );
  }

  /// 构建标准 Subsonic REST API 请求 URI（例如 ping.view / stream.view / getCoverArt.view）
  Uri buildEndpointUri(
    String endpoint, [
    Map<String, String>? extraQueryParameters,
  ]) {
    final base = normalizedBaseUrl;
    if (base.isEmpty) {
      throw StateError('Subsonic 服务器地址未配置');
    }
    var cleanEndpoint = endpoint.trim();
    if (cleanEndpoint.startsWith('/')) {
      cleanEndpoint = cleanEndpoint.substring(1);
    }
    if (!cleanEndpoint.endsWith('.view') && !cleanEndpoint.contains('/')) {
      cleanEndpoint = '$cleanEndpoint.view';
    }

    final baseUri = Uri.parse('$base/rest/$cleanEndpoint');
    final params = <String, String>{
      'u': username.trim(),
      't': token.trim(),
      's': salt.trim(),
      'v': apiVersion,
      'c': clientName,
      'f': 'json',
      ...?extraQueryParameters,
    };
    return baseUri.replace(queryParameters: params);
  }

  Map<String, Object?> toJson() => {
        'serverUrl': serverUrl,
        'username': username,
        'salt': salt,
        'token': token,
        'apiVersion': apiVersion,
        'clientName': clientName,
      };

  String toJsonString() => jsonEncode(toJson());

  factory SubsonicConfig.fromJson(Map<String, dynamic> map) {
    return SubsonicConfig(
      serverUrl: (map['serverUrl'] as String?) ?? '',
      username: (map['username'] as String?) ?? '',
      salt: (map['salt'] as String?) ?? '',
      token: (map['token'] as String?) ?? '',
      apiVersion: (map['apiVersion'] as String?) ?? '1.16.1',
      clientName: (map['clientName'] as String?) ?? 'UltraPodLite',
    );
  }

  static SubsonicConfig? tryParse(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      return SubsonicConfig.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }
}
