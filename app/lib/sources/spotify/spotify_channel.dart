import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../core/audio/audio_contracts.dart';

/// Spotify App Remote 原生连接状态枚举
enum SpotifyRemoteConnectionState {
  disconnected('未连接'),
  connecting('连接中'),
  connected('已连接'),
  appNotInstalled('未装官方 App'),
  sdkNotBundled('未集成 SDK'),
  notPremium('需 Premium'),
  authFailed('认证失败'),
  unsupported('当前平台不支持');

  final String label;
  const SpotifyRemoteConnectionState(this.label);

  static SpotifyRemoteConnectionState fromWire(String? raw) {
    switch (raw) {
      case 'connected':
        return SpotifyRemoteConnectionState.connected;
      case 'connecting':
        return SpotifyRemoteConnectionState.connecting;
      case 'appNotInstalled':
      case 'app_not_installed':
        return SpotifyRemoteConnectionState.appNotInstalled;
      case 'sdkNotBundled':
      case 'sdk_not_bundled':
        return SpotifyRemoteConnectionState.sdkNotBundled;
      case 'notPremium':
      case 'not_premium':
        return SpotifyRemoteConnectionState.notPremium;
      case 'authFailed':
      case 'auth_failed':
        return SpotifyRemoteConnectionState.authFailed;
      case 'unsupported':
        return SpotifyRemoteConnectionState.unsupported;
      default:
        return SpotifyRemoteConnectionState.disconnected;
    }
  }
}

/// Spotify 原生端环境与 SpotifyAppRemote 连接快照
class SpotifyAppRemoteStatus {
  final String platform;
  final SpotifyRemoteConnectionState connectionState;
  final bool isSpotifyAppInstalled;
  final bool isSdkBundled;
  final bool isConnected;
  final String? message;

  const SpotifyAppRemoteStatus({
    required this.platform,
    required this.connectionState,
    this.isSpotifyAppInstalled = false,
    this.isSdkBundled = false,
    this.isConnected = false,
    this.message,
  });

  factory SpotifyAppRemoteStatus.fromMap(Map<Object?, Object?> raw) {
    final state =
        SpotifyRemoteConnectionState.fromWire(raw['connectionState'] as String?);
    return SpotifyAppRemoteStatus(
      platform: (raw['platform'] as String?) ?? 'unknown',
      connectionState: state,
      isSpotifyAppInstalled: raw['isSpotifyAppInstalled'] == true,
      isSdkBundled: raw['isSdkBundled'] == true,
      isConnected: raw['isConnected'] == true ||
          state == SpotifyRemoteConnectionState.connected,
      message: (raw['message'] as String?)?.trim(),
    );
  }
}

/// Spotify 原生平台桥接抽象（涵盖 OAuth 系统浏览器深链回调与 SpotifyAppRemote 控制）
abstract class SpotifyPlatformBridge {
  Stream<RemotePlaybackSnapshot> get playbackEvents;

  Future<SpotifyAppRemoteStatus> getStatus();

  /// 调起系统 OAuth 浏览器（iOS ASWebAuthenticationSession / Android Browser+DeepLink），返回回调 URI
  Future<String?> launchOAuthSession({
    required String authorizeUrl,
    required String callbackScheme,
  });

  /// 连接本机 SpotifyAppRemote SDK
  Future<SpotifyAppRemoteStatus> connectAppRemote({
    required String clientId,
    required String redirectUri,
    String? accessToken,
  });

  Future<void> disconnectAppRemote();

  Future<String?> playUri(String spotifyUri);
  Future<String?> queueUri(String spotifyUri);
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> skipToNext();
  Future<void> skipToPrevious();
  Future<void> dispose();
}

/// 基于 MethodChannel + EventChannel 的 Spotify 原生桥接实现
class MethodChannelSpotifyBridge implements SpotifyPlatformBridge {
  static const String methodChannelName =
      'com.ultrapod.ultrapod_lite/spotify';
  static const String eventChannelName =
      'com.ultrapod.ultrapod_lite/spotify/events';

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final StreamController<RemotePlaybackSnapshot> _eventsCtrl =
      StreamController<RemotePlaybackSnapshot>.broadcast();
  StreamSubscription<dynamic>? _nativeEventSub;

  MethodChannelSpotifyBridge({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methodChannel =
            methodChannel ?? const MethodChannel(methodChannelName),
        _eventChannel = eventChannel ?? const EventChannel(eventChannelName);

  bool get _isMobileNativePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  void _ensureEventStreamBound() {
    if (!_isMobileNativePlatform || _nativeEventSub != null) return;
    try {
      _nativeEventSub = _eventChannel.receiveBroadcastStream().listen(
        (raw) {
          if (raw is Map) {
            final posMs = (raw['positionMs'] as num?)?.toInt() ?? 0;
            final durMs = (raw['durationMs'] as num?)?.toInt();
            _eventsCtrl.add(
              RemotePlaybackSnapshot(
                isPlaying: raw['isPlaying'] == true,
                position: Duration(milliseconds: posMs < 0 ? 0 : posMs),
                duration: (durMs != null && durMs > 0)
                    ? Duration(milliseconds: durMs)
                    : null,
                trackId: raw['trackId'] as String?,
                errorMessage: raw['errorMessage'] as String?,
              ),
            );
          }
        },
        onError: (_) {},
      );
    } catch (_) {}
  }

  @override
  Stream<RemotePlaybackSnapshot> get playbackEvents => _eventsCtrl.stream;

  @override
  Future<SpotifyAppRemoteStatus> getStatus() async {
    if (!_isMobileNativePlatform) return _unsupportedStatus();
    try {
      final res =
          await _methodChannel.invokeMethod<Map<Object?, Object?>>('getStatus');
      if (res != null) {
        _ensureEventStreamBound();
        return SpotifyAppRemoteStatus.fromMap(res);
      }
    } on MissingPluginException {
      return _unsupportedStatus();
    } on PlatformException catch (e) {
      return SpotifyAppRemoteStatus(
        platform: defaultTargetPlatform.name,
        connectionState: SpotifyRemoteConnectionState.fromWire(e.code),
        message: e.message ?? 'Spotify 原生通道不可用',
      );
    } catch (_) {
      return _unsupportedStatus();
    }
    return _unsupportedStatus();
  }

  @override
  Future<String?> launchOAuthSession({
    required String authorizeUrl,
    required String callbackScheme,
  }) async {
    if (!_isMobileNativePlatform) return null;
    try {
      return await _methodChannel.invokeMethod<String>(
        'launchOAuthSession',
        <String, Object?>{
          'authorizeUrl': authorizeUrl,
          'callbackScheme': callbackScheme,
        },
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<SpotifyAppRemoteStatus> connectAppRemote({
    required String clientId,
    required String redirectUri,
    String? accessToken,
  }) async {
    if (!_isMobileNativePlatform) return _unsupportedStatus();
    try {
      final res = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'connectAppRemote',
        <String, Object?>{
          'clientId': clientId.trim(),
          'redirectUri': redirectUri.trim(),
          if (accessToken != null && accessToken.trim().isNotEmpty)
            'accessToken': accessToken.trim(),
        },
      );
      if (res != null) {
        _ensureEventStreamBound();
        return SpotifyAppRemoteStatus.fromMap(res);
      }
    } on MissingPluginException {
      return _unsupportedStatus();
    } on PlatformException catch (e) {
      return SpotifyAppRemoteStatus(
        platform: defaultTargetPlatform.name,
        connectionState: SpotifyRemoteConnectionState.fromWire(e.code),
        message: e.message ?? 'SpotifyAppRemote 连接失败',
      );
    } catch (e) {
      return SpotifyAppRemoteStatus(
        platform: defaultTargetPlatform.name,
        connectionState: SpotifyRemoteConnectionState.disconnected,
        message: 'SpotifyAppRemote 连接异常: $e',
      );
    }
    return _unsupportedStatus();
  }

  @override
  Future<void> disconnectAppRemote() async {
    if (!_isMobileNativePlatform) return;
    try {
      await _methodChannel.invokeMethod<void>('disconnectAppRemote');
    } catch (_) {}
  }

  @override
  Future<String?> playUri(String spotifyUri) async {
    if (!_isMobileNativePlatform) return '当前平台不支持原生 SpotifyAppRemote 播放';
    try {
      final res = await _methodChannel.invokeMethod<Object?>(
        'playUri',
        <String, Object?>{'uri': spotifyUri},
      );
      if (res is Map && res['ok'] == false) {
        return (res['message'] as String?) ?? 'Spotify 播放启动失败';
      }
      return null;
    } on PlatformException catch (e) {
      return e.message ?? 'Spotify 播放失败';
    } catch (e) {
      return 'Spotify 播放异常: $e';
    }
  }

  @override
  Future<String?> queueUri(String spotifyUri) async {
    if (!_isMobileNativePlatform) return '当前平台不支持原生 SpotifyAppRemote 入队';
    try {
      final res = await _methodChannel.invokeMethod<Object?>(
        'queueUri',
        <String, Object?>{'uri': spotifyUri},
      );
      if (res is Map && res['ok'] == false) {
        return (res['message'] as String?) ?? 'Spotify 入队失败';
      }
      return null;
    } catch (e) {
      return 'Spotify 入队异常: $e';
    }
  }

  @override
  Future<void> play() async {
    try {
      await _methodChannel.invokeMethod<void>('play');
    } catch (_) {}
  }

  @override
  Future<void> pause() async {
    try {
      await _methodChannel.invokeMethod<void>('pause');
    } catch (_) {}
  }

  @override
  Future<void> stop() async {
    try {
      await _methodChannel.invokeMethod<void>('stop');
    } catch (_) {}
  }

  @override
  Future<void> seek(Duration position) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'seek',
        <String, Object?>{'positionMs': position.inMilliseconds},
      );
    } catch (_) {}
  }

  @override
  Future<void> skipToNext() async {
    try {
      await _methodChannel.invokeMethod<void>('skipToNext');
    } catch (_) {}
  }

  @override
  Future<void> skipToPrevious() async {
    try {
      await _methodChannel.invokeMethod<void>('skipToPrevious');
    } catch (_) {}
  }

  SpotifyAppRemoteStatus _unsupportedStatus() {
    final isLinux = !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;
    return SpotifyAppRemoteStatus(
      platform: kIsWeb ? 'web' : defaultTargetPlatform.name,
      connectionState: SpotifyRemoteConnectionState.unsupported,
      message: isLinux
          ? 'Linux 开发板模式请通过 librespot Spotify Connect 接收播放'
          : '请在 iOS / Android 真机上连接 SpotifyAppRemote（桌面端可用 Web API 浏览曲库）',
    );
  }

  @override
  Future<void> dispose() async {
    try {
      await _nativeEventSub?.cancel();
    } catch (_) {}
    _nativeEventSub = null;
    if (!_eventsCtrl.isClosed) {
      await _eventsCtrl.close();
    }
  }
}
