import 'dart:convert';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// OAuth 2.0 PKCE 密钥对（RFC 7636，适用于无 Client Secret 的移动端原生应用）
class SpotifyPkcePair {
  final String codeVerifier;
  final String codeChallenge;
  final String state;

  const SpotifyPkcePair({
    required this.codeVerifier,
    required this.codeChallenge,
    required this.state,
  });

  /// 生成安全随机的 code_verifier、S256 code_challenge 与防 CSRF state
  factory SpotifyPkcePair.generate({math.Random? random}) {
    final rng = random ?? math.Random.secure();
    final verifier = _randomUrlSafeString(rng, 64);
    final state = _randomUrlSafeString(rng, 24);
    final challenge = computeChallenge(verifier);
    return SpotifyPkcePair(
      codeVerifier: verifier,
      codeChallenge: challenge,
      state: state,
    );
  }

  /// 按 RFC 7636 计算 BASE64URL-ENCODE(SHA256(ASCII(code_verifier)))
  static String computeChallenge(String codeVerifier) {
    final digest = sha256.convert(ascii.encode(codeVerifier));
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  static String _randomUrlSafeString(math.Random rng, int byteLength) {
    final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }
}

/// Spotify OAuth Token 会话持久化模型
class SpotifyTokenBundle {
  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final String scope;
  final String? displayName;
  final String? product; // 'premium' | 'free' | 'open'

  const SpotifyTokenBundle({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    this.scope = '',
    this.displayName,
    this.product,
  });

  bool get hasAccessToken => accessToken.trim().isNotEmpty;
  bool get hasRefreshToken => refreshToken.trim().isNotEmpty;

  /// 是否已过期或即将在 90 秒内过期
  bool isExpiredAt(DateTime now) =>
      now.isAfter(expiresAt.subtract(const Duration(seconds: 90)));

  bool get isExpired => isExpiredAt(DateTime.now());

  bool get isPremium => (product ?? '').toLowerCase() == 'premium';

  bool get isKnownNonPremium {
    final p = (product ?? '').trim().toLowerCase();
    return p.isNotEmpty && p != 'premium';
  }

  SpotifyTokenBundle copyWith({
    String? accessToken,
    String? refreshToken,
    DateTime? expiresAt,
    String? scope,
    String? displayName,
    String? product,
  }) {
    return SpotifyTokenBundle(
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      expiresAt: expiresAt ?? this.expiresAt,
      scope: scope ?? this.scope,
      displayName: displayName ?? this.displayName,
      product: product ?? this.product,
    );
  }

  Map<String, dynamic> toJson() => {
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'expiresAtMs': expiresAt.millisecondsSinceEpoch,
        'scope': scope,
        'displayName': displayName,
        'product': product,
      };

  static SpotifyTokenBundle? fromJson(Map<String, dynamic> json) {
    final access = (json['accessToken'] as String?)?.trim() ?? '';
    final refresh = (json['refreshToken'] as String?)?.trim() ?? '';
    final expMs = (json['expiresAtMs'] as num?)?.toInt();
    if (access.isEmpty && refresh.isEmpty) return null;
    return SpotifyTokenBundle(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: expMs != null
          ? DateTime.fromMillisecondsSinceEpoch(expMs)
          : DateTime.fromMillisecondsSinceEpoch(0),
      scope: (json['scope'] as String?) ?? '',
      displayName: json['displayName'] as String?,
      product: json['product'] as String?,
    );
  }
}

/// 解析 OAuth 回调 URI 的结果
class SpotifyCallbackResult {
  final String? code;
  final String? error;

  const SpotifyCallbackResult({this.code, this.error});

  bool get ok => code != null && code!.isNotEmpty && error == null;
}

/// Spotify OAuth 2.0 (PKCE) 授权与 Token 刷新客户端
class SpotifyAuthClient {
  static const List<String> defaultScopes = [
    'user-read-private',
    'user-library-read',
    'playlist-read-private',
    'playlist-read-collaborative',
    'user-read-playback-state',
    'user-modify-playback-state',
    'app-remote-control',
  ];

  final Duration timeout;
  http.Client? _httpClient;

  SpotifyAuthClient({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 15),
  }) {
    _httpClient = httpClient;
  }

  http.Client get _client => _httpClient ??= http.Client();

  /// 构建标准 Spotify OAuth 2.0 PKCE 授权 URL
  Uri buildAuthorizationUri({
    required String clientId,
    required String redirectUri,
    required SpotifyPkcePair pkce,
    List<String> scopes = defaultScopes,
  }) {
    return Uri.https('accounts.spotify.com', '/authorize', {
      'client_id': clientId.trim(),
      'response_type': 'code',
      'redirect_uri': redirectUri.trim(),
      'code_challenge_method': 'S256',
      'code_challenge': pkce.codeChallenge,
      'state': pkce.state,
      'scope': scopes.join(' '),
      'show_dialog': 'false',
    });
  }

  /// 解析回调 URL，校验 state 防 CSRF 并提取授权码或错误信息
  static SpotifyCallbackResult parseCallbackUri(
    Uri callbackUri, {
    String? expectedState,
  }) {
    final err = callbackUri.queryParameters['error'];
    if (err != null && err.isNotEmpty) {
      if (err == 'access_denied') {
        return const SpotifyCallbackResult(error: '您已取消 Spotify 授权');
      }
      return SpotifyCallbackResult(error: 'Spotify 授权返回错误: $err');
    }

    final returnedState = callbackUri.queryParameters['state'];
    if (expectedState != null &&
        expectedState.isNotEmpty &&
        returnedState != expectedState) {
      return const SpotifyCallbackResult(error: 'OAuth state 校验不匹配，已拒绝本次回调');
    }

    final code = callbackUri.queryParameters['code']?.trim();
    if (code == null || code.isEmpty) {
      return const SpotifyCallbackResult(error: '回调链接中未包含授权码 (code)');
    }
    return SpotifyCallbackResult(code: code);
  }

  /// 使用 PKCE 授权码换取 Access Token + Refresh Token
  Future<SpotifyTokenBundle> exchangeAuthorizationCode({
    required String clientId,
    required String redirectUri,
    required String code,
    required String codeVerifier,
    DateTime? now,
  }) async {
    final resp = await _client
        .post(
          Uri.https('accounts.spotify.com', '/api/token'),
          headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {
            'grant_type': 'authorization_code',
            'code': code.trim(),
            'redirect_uri': redirectUri.trim(),
            'client_id': clientId.trim(),
            'code_verifier': codeVerifier,
          },
        )
        .timeout(timeout);

    return _parseTokenResponse(resp, now: now);
  }

  /// 使用 Refresh Token 无感刷新登录态
  Future<SpotifyTokenBundle> refreshAccessToken({
    required String clientId,
    required String refreshToken,
    SpotifyTokenBundle? previous,
    DateTime? now,
  }) async {
    final resp = await _client
        .post(
          Uri.https('accounts.spotify.com', '/api/token'),
          headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {
            'grant_type': 'refresh_token',
            'refresh_token': refreshToken.trim(),
            'client_id': clientId.trim(),
          },
        )
        .timeout(timeout);

    return _parseTokenResponse(
      resp,
      fallbackRefreshToken: refreshToken.trim(),
      previous: previous,
      now: now,
    );
  }

  SpotifyTokenBundle _parseTokenResponse(
    http.Response resp, {
    String fallbackRefreshToken = '',
    SpotifyTokenBundle? previous,
    DateTime? now,
  }) {
    final bodyStr = utf8.decode(resp.bodyBytes, allowMalformed: true);
    Map<String, dynamic> map = const {};
    try {
      final decoded = jsonDecode(bodyStr);
      if (decoded is Map<String, dynamic>) {
        map = decoded;
      }
    } catch (_) {}

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      final desc = (map['error_description'] as String?) ??
          (map['error'] as String?) ??
          'HTTP ${resp.statusCode}';
      throw SpotifyAuthException('Spotify 认证失败: $desc');
    }

    final access = (map['access_token'] as String?)?.trim() ?? '';
    if (access.isEmpty) {
      throw const SpotifyAuthException('Spotify 未返回有效 access_token');
    }
    final refresh =
        (map['refresh_token'] as String?)?.trim().isNotEmpty == true
            ? (map['refresh_token'] as String).trim()
            : fallbackRefreshToken;
    final expiresInSec = (map['expires_in'] as num?)?.toInt() ?? 3600;
    final baseTime = now ?? DateTime.now();
    return SpotifyTokenBundle(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: baseTime.add(Duration(seconds: expiresInSec)),
      scope: (map['scope'] as String?) ?? previous?.scope ?? '',
      displayName: previous?.displayName,
      product: previous?.product,
    );
  }
}

class SpotifyAuthException implements Exception {
  final String message;
  const SpotifyAuthException(this.message);

  @override
  String toString() => message;
}
