import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../core/audio/audio_contracts.dart';

/// Apple Music MusicKit 授权状态
enum AppleMusicAuthStatus {
  notDetermined('未授权'),
  authorized('已授权'),
  denied('已拒绝'),
  restricted('系统受限'),
  sdkNotBundled('未集成 SDK'),
  appNotInstalled('未装官方 App'),
  unsupported('当前平台不支持');

  final String label;
  const AppleMusicAuthStatus(this.label);

  static AppleMusicAuthStatus fromWire(String? raw) {
    switch (raw) {
      case 'authorized':
        return AppleMusicAuthStatus.authorized;
      case 'denied':
        return AppleMusicAuthStatus.denied;
      case 'restricted':
        return AppleMusicAuthStatus.restricted;
      case 'sdkNotBundled':
      case 'sdk_not_bundled':
        return AppleMusicAuthStatus.sdkNotBundled;
      case 'appNotInstalled':
      case 'app_not_installed':
        return AppleMusicAuthStatus.appNotInstalled;
      case 'unsupported':
        return AppleMusicAuthStatus.unsupported;
      default:
        return AppleMusicAuthStatus.notDetermined;
    }
  }
}

/// Apple Music 原生通道返回的环境与授权状态快照
class AppleMusicPlatformStatus {
  final String platform;
  final AppleMusicAuthStatus authStatus;
  final bool hasActiveSubscription;
  final bool nativePlaybackReady;
  final bool isOfficialAppInstalled;
  final bool isSdkBundled;
  final String? musicUserToken;
  final String? message;

  const AppleMusicPlatformStatus({
    required this.platform,
    required this.authStatus,
    this.hasActiveSubscription = false,
    this.nativePlaybackReady = false,
    this.isOfficialAppInstalled = false,
    this.isSdkBundled = false,
    this.musicUserToken,
    this.message,
  });

  bool get isAuthorized => authStatus == AppleMusicAuthStatus.authorized;

  factory AppleMusicPlatformStatus.fromMap(Map<Object?, Object?> raw) {
    return AppleMusicPlatformStatus(
      platform: (raw['platform'] as String?) ?? 'unknown',
      authStatus: AppleMusicAuthStatus.fromWire(raw['authStatus'] as String?),
      hasActiveSubscription: raw['hasActiveSubscription'] == true,
      nativePlaybackReady: raw['nativePlaybackReady'] == true,
      isOfficialAppInstalled: raw['isOfficialAppInstalled'] == true,
      isSdkBundled: raw['isSdkBundled'] == true,
      musicUserToken: (raw['musicUserToken'] as String?)?.trim(),
      message: (raw['message'] as String?)?.trim(),
    );
  }
}

/// 原生 MusicKit 拉取的原始资料库负载
class AppleMusicNativeCatalogPayload {
  final List<Map<String, dynamic>> tracks;
  final List<Map<String, dynamic>> playlists;
  final String? errorMessage;

  const AppleMusicNativeCatalogPayload({
    this.tracks = const [],
    this.playlists = const [],
    this.errorMessage,
  });
}

/// Apple Music 原生平台桥接抽象（便于 iOS Swift / Android Kotlin 实现与单元测试 Mock 注入）
abstract class AppleMusicPlatformBridge {
  Stream<RemotePlaybackSnapshot> get playbackEvents;

  Future<AppleMusicPlatformStatus> getStatus();

  Future<AppleMusicPlatformStatus> authorize({String? developerToken});

  Future<AppleMusicNativeCatalogPayload> fetchLibraryCatalog({
    int limit = 60,
  });

  Future<String?> playTrackIds(
    List<String> trackIds, {
    int startIndex = 0,
    String? developerToken,
    String? musicUserToken,
  });

  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> skipToNext();
  Future<void> skipToPrevious();
  Future<void> dispose();
}

/// 基于 Flutter MethodChannel + EventChannel 的 Apple Music 原生桥接实现
class MethodChannelAppleMusicBridge implements AppleMusicPlatformBridge {
  static const String methodChannelName =
      'com.ultrapod.ultrapod_lite/apple_music';
  static const String eventChannelName =
      'com.ultrapod.ultrapod_lite/apple_music/events';

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final StreamController<RemotePlaybackSnapshot> _eventsCtrl =
      StreamController<RemotePlaybackSnapshot>.broadcast();
  StreamSubscription<dynamic>? _nativeEventSub;

  MethodChannelAppleMusicBridge({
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
        onError: (_) {
          // 未实现原生通道平台静默忽略事件流错误
        },
      );
    } catch (_) {
      // 无平台绑定或纯 Dart 测试环境安全降级
    }
  }

  @override
  Stream<RemotePlaybackSnapshot> get playbackEvents => _eventsCtrl.stream;

  @override
  Future<AppleMusicPlatformStatus> getStatus() async {
    if (!_isMobileNativePlatform) return _unsupportedStatus();
    try {
      final res =
          await _methodChannel.invokeMethod<Map<Object?, Object?>>('getStatus');
      if (res != null) {
        _ensureEventStreamBound();
        return AppleMusicPlatformStatus.fromMap(res);
      }
    } on MissingPluginException {
      return _unsupportedStatus();
    } on PlatformException catch (e) {
      return AppleMusicPlatformStatus(
        platform: defaultTargetPlatform.name,
        authStatus: AppleMusicAuthStatus.unsupported,
        message: e.message ?? 'Apple Music 原生通道不可用',
      );
    } catch (_) {
      return _unsupportedStatus();
    }
    return _unsupportedStatus();
  }

  @override
  Future<AppleMusicPlatformStatus> authorize({String? developerToken}) async {
    if (!_isMobileNativePlatform) return _unsupportedStatus();
    try {
      final res = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'authorize',
        <String, Object?>{
          if (developerToken != null && developerToken.trim().isNotEmpty)
            'developerToken': developerToken.trim(),
        },
      );
      if (res != null) {
        _ensureEventStreamBound();
        return AppleMusicPlatformStatus.fromMap(res);
      }
    } on MissingPluginException {
      return _unsupportedStatus();
    } on PlatformException catch (e) {
      return AppleMusicPlatformStatus(
        platform: defaultTargetPlatform.name,
        authStatus: AppleMusicAuthStatus.fromWire(e.code),
        message: e.message ?? 'Apple Music 授权失败',
      );
    } catch (e) {
      return AppleMusicPlatformStatus(
        platform: defaultTargetPlatform.name,
        authStatus: AppleMusicAuthStatus.notDetermined,
        message: 'Apple Music 授权异常: $e',
      );
    }
    return _unsupportedStatus();
  }

  @override
  Future<AppleMusicNativeCatalogPayload> fetchLibraryCatalog({
    int limit = 60,
  }) async {
    try {
      final res = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'fetchLibraryCatalog',
        <String, Object?>{'limit': limit},
      );
      if (res == null) {
        return const AppleMusicNativeCatalogPayload();
      }
      final rawTracks = (res['tracks'] as List?) ?? const [];
      final rawPlaylists = (res['playlists'] as List?) ?? const [];
      return AppleMusicNativeCatalogPayload(
        tracks: rawTracks
            .whereType<Map>()
            .map((m) => m.map((k, v) => MapEntry('$k', v)))
            .toList(growable: false),
        playlists: rawPlaylists
            .whereType<Map>()
            .map((m) => m.map((k, v) => MapEntry('$k', v)))
            .toList(growable: false),
        errorMessage: res['errorMessage'] as String?,
      );
    } on MissingPluginException {
      return const AppleMusicNativeCatalogPayload(
        errorMessage: '当前平台未启用原生 MusicKit 资料库接口',
      );
    } on PlatformException catch (e) {
      return AppleMusicNativeCatalogPayload(
        errorMessage: e.message ?? '读取 Apple Music 资料库失败',
      );
    } catch (e) {
      return AppleMusicNativeCatalogPayload(
        errorMessage: '读取 Apple Music 资料库异常: $e',
      );
    }
  }

  @override
  Future<String?> playTrackIds(
    List<String> trackIds, {
    int startIndex = 0,
    String? developerToken,
    String? musicUserToken,
  }) async {
    try {
      final res = await _methodChannel.invokeMethod<Object?>(
        'playTrackIds',
        <String, Object?>{
          'trackIds': trackIds,
          'startIndex': startIndex,
          if (developerToken != null && developerToken.trim().isNotEmpty)
            'developerToken': developerToken.trim(),
          if (musicUserToken != null && musicUserToken.trim().isNotEmpty)
            'musicUserToken': musicUserToken.trim(),
        },
      );
      if (res is Map && res['ok'] == false) {
        return (res['message'] as String?) ?? 'Apple Music 播放启动失败';
      }
      return null;
    } on MissingPluginException {
      return '当前平台未启用原生 MusicKit 播放器';
    } on PlatformException catch (e) {
      return e.message ?? 'Apple Music 播放失败';
    } catch (e) {
      return 'Apple Music 播放异常: $e';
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

  AppleMusicPlatformStatus _unsupportedStatus() {
    final isLinux = !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;
    return AppleMusicPlatformStatus(
      platform: kIsWeb ? 'web' : defaultTargetPlatform.name,
      authStatus: AppleMusicAuthStatus.unsupported,
      message: isLinux
          ? 'Linux 开发板模式下 Apple Music 仅作为 AirPlay 2 投屏接收端'
          : '请在 iOS 或 Android 真机上使用 MusicKit 授权与播放',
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
