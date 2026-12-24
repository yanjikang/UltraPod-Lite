import 'dart:async';
import 'package:audio_service/audio_service.dart' as audio_svc;
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import '../models/audio_models.dart';
import 'artwork_uri_helper_stub.dart'
    if (dart.library.io) 'artwork_uri_helper_io.dart' as art_uri_helper;
import 'audio_contracts.dart';
import 'demo_tone_wav.dart';

/// 系统锁屏 / 蓝牙媒体按键回调桥接
class SystemMediaCallbacks {
  Future<void> Function()? onPlay;
  Future<void> Function()? onPause;
  Future<void> Function()? onSkipToNext;
  Future<void> Function()? onSkipToPrevious;
  Future<void> Function(Duration position)? onSeek;
  Future<void> Function(double speed)? onSetSpeed;
}

/// 对接 audio_service 的后台媒体通知与锁屏控制器
class PodAudioHandler extends audio_svc.BaseAudioHandler
    with audio_svc.SeekHandler {
  final SystemMediaCallbacks callbacks;

  PodAudioHandler({required this.callbacks});

  void syncTrack(
    TrackModel track, {
    Duration? resolvedDuration,
    Uri? artUri,
  }) {
    final quickArtUri = artUri ?? _quickNetworkArtUri(track.artworkPath);
    mediaItem.add(
      audio_svc.MediaItem(
        id: track.id,
        album: track.album,
        title: track.title,
        artist: track.artist,
        duration: resolvedDuration ?? track.duration,
        artUri: quickArtUri,
        extras: <String, dynamic>{
          'source': track.sourceType.name,
          'format': track.format,
        },
      ),
    );
  }

  static Uri? _quickNetworkArtUri(String? artworkPath) {
    final raw = artworkPath?.trim();
    if (raw == null || raw.isEmpty) return null;
    if (raw.startsWith('https://')) return Uri.tryParse(raw);
    if (raw.startsWith('http://')) {
      return Uri.tryParse('https://${raw.substring('http://'.length)}');
    }
    if (raw.startsWith('file://')) return Uri.tryParse(raw);
    return null;
  }

  void syncPlayback({
    required bool playing,
    required Duration position,
    required Duration bufferedPosition,
    required double speed,
    audio_svc.AudioProcessingState processingState =
        audio_svc.AudioProcessingState.ready,
  }) {
    playbackState.add(
      audio_svc.PlaybackState(
        controls: [
          audio_svc.MediaControl.skipToPrevious,
          if (playing)
            audio_svc.MediaControl.pause
          else
            audio_svc.MediaControl.play,
          audio_svc.MediaControl.skipToNext,
        ],
        systemActions: const {
          audio_svc.MediaAction.seek,
          audio_svc.MediaAction.seekForward,
          audio_svc.MediaAction.seekBackward,
          audio_svc.MediaAction.setSpeed,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: processingState,
        playing: playing,
        updatePosition: position,
        bufferedPosition: bufferedPosition,
        speed: speed,
      ),
    );
  }

  @override
  Future<void> play() async => await callbacks.onPlay?.call();

  @override
  Future<void> pause() async => await callbacks.onPause?.call();

  @override
  Future<void> skipToNext() async => await callbacks.onSkipToNext?.call();

  @override
  Future<void> skipToPrevious() async =>
      await callbacks.onSkipToPrevious?.call();

  @override
  Future<void> seek(Duration position) async =>
      await callbacks.onSeek?.call(position);

  @override
  Future<void> setSpeed(double speed) async =>
      await callbacks.onSetSpeed?.call(speed);
}

/// 基于 just_audio + audio_service 的跨平台真实音频播放引擎
/// 支持 MP3 / FLAC / M4A / WAV / OGG 解码、0.1x–2.0x 倍速与锁屏控制，
/// 在无原生音频插件环境或纯演示曲目下平滑回退至内置计时引擎。
class JustAudioPlayerEngine implements PlayerEngine {
  final SimulatedPlayerEngine _fallback = SimulatedPlayerEngine();
  final SystemMediaCallbacks mediaCallbacks = SystemMediaCallbacks();

  final StreamController<Duration> _positionCtrl =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _durationCtrl =
      StreamController<Duration?>.broadcast();
  final StreamController<bool> _playingCtrl =
      StreamController<bool>.broadcast();
  final StreamController<void> _completedCtrl =
      StreamController<void>.broadcast();

  AudioPlayer? _player;
  PodAudioHandler? _audioHandler;
  bool _nativeAvailable = true;
  bool _usingNativeForCurrentTrack = false;
  bool _audioServiceInitAttempted = false;
  final bool synthesizeDemoAudio;

  double _currentSpeed = 1.0;
  Duration _lastKnownPosition = Duration.zero;
  bool _lastKnownPlaying = false;
  int _artSyncSeq = 0;

  final List<StreamSubscription<dynamic>> _subs = [];

  JustAudioPlayerEngine({this.synthesizeDemoAudio = true}) {
    _subs.add(
      _fallback.positionStream.listen((pos) {
        if (!_usingNativeForCurrentTrack) {
          _lastKnownPosition = pos;
          _positionCtrl.add(pos);
          _pushHandlerState();
        }
      }),
    );
    _subs.add(
      _fallback.durationStream.listen((dur) {
        if (!_usingNativeForCurrentTrack) {
          _durationCtrl.add(dur);
        }
      }),
    );
    _subs.add(
      _fallback.playingStream.listen((playing) {
        if (!_usingNativeForCurrentTrack) {
          _lastKnownPlaying = playing;
          _playingCtrl.add(playing);
          _pushHandlerState();
        }
      }),
    );
    _subs.add(
      _fallback.completedStream.listen((_) {
        if (!_usingNativeForCurrentTrack) {
          _completedCtrl.add(null);
        }
      }),
    );
  }

  /// 初始化 audio_service 后台通知与锁屏通道（移动端生效，桌面/测试环境安全降级）
  Future<void> initAudioService() async {
    if (_audioServiceInitAttempted) return;
    _audioServiceInitAttempted = true;
    try {
      _audioHandler = await audio_svc.AudioService.init(
        builder: () => PodAudioHandler(callbacks: mediaCallbacks),
        config: const audio_svc.AudioServiceConfig(
          androidNotificationChannelId: 'com.ultrapod.ultrapod_lite.playback',
          androidNotificationChannelName: 'UltraPod-Lite 音乐播放',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
        ),
      );
    } catch (_) {
      // Windows / Linux / 单元测试无 Android MediaBrowserService 时仅使用本地会话 Handler
      _audioHandler = PodAudioHandler(callbacks: mediaCallbacks);
    }
  }

  AudioPlayer? _ensureNativePlayer() {
    if (!_nativeAvailable) return null;
    if (_player != null) return _player;
    try {
      final p = AudioPlayer();
      _subs.add(
        p.positionStream.listen((pos) {
          if (_usingNativeForCurrentTrack) {
            _lastKnownPosition = pos;
            _positionCtrl.add(pos);
            _pushHandlerState();
          }
        }),
      );
      _subs.add(
        p.durationStream.listen((dur) {
          if (_usingNativeForCurrentTrack && dur != null) {
            _durationCtrl.add(dur);
          }
        }),
      );
      _subs.add(
        p.playingStream.listen((playing) {
          if (_usingNativeForCurrentTrack) {
            _lastKnownPlaying = playing;
            _playingCtrl.add(playing);
            _pushHandlerState();
          }
        }),
      );
      _subs.add(
        p.playerStateStream.listen((state) {
          if (_usingNativeForCurrentTrack &&
              state.processingState == ProcessingState.completed) {
            _completedCtrl.add(null);
          }
        }),
      );
      _player = p;
      return p;
    } catch (_) {
      _nativeAvailable = false;
      return null;
    }
  }

  void _pushHandlerState() {
    final handler = _audioHandler;
    if (handler == null) return;
    final buffered = _usingNativeForCurrentTrack
        ? (_player?.bufferedPosition ?? _lastKnownPosition)
        : _lastKnownPosition;
    handler.syncPlayback(
      playing: _lastKnownPlaying,
      position: _lastKnownPosition,
      bufferedPosition: buffered,
      speed: _currentSpeed,
    );
  }

  @override
  Stream<Duration> get positionStream => _positionCtrl.stream;

  @override
  Stream<Duration?> get durationStream => _durationCtrl.stream;

  @override
  Stream<bool> get playingStream => _playingCtrl.stream;

  @override
  Stream<void> get completedStream => _completedCtrl.stream;

  void _syncTrackWithArtwork(TrackModel track, {Duration? resolvedDuration}) {
    final handler = _audioHandler;
    if (handler == null) return;
    handler.syncTrack(track, resolvedDuration: resolvedDuration);
    final seq = ++_artSyncSeq;
    unawaited(
      art_uri_helper
          .resolveSystemArtworkUri(
            artworkPath: track.artworkPath,
            artworkBytes: track.artworkBytes,
            trackId: track.id,
          )
          .then((resolvedUri) {
        if (resolvedUri == null || seq != _artSyncSeq) return;
        handler.syncTrack(
          track,
          resolvedDuration: resolvedDuration,
          artUri: resolvedUri,
        );
      }),
    );
  }

  @override
  Future<void> loadTrack(
    TrackModel track, {
    Duration initialPosition = Duration.zero,
    bool autoPlay = true,
  }) async {
    _syncTrackWithArtwork(track);
    final player = _ensureNativePlayer();
    final uri = track.uri?.trim();

    if (player != null && uri != null && uri.isNotEmpty) {
      try {
        _usingNativeForCurrentTrack = false;
        await _fallback.stop();
        Duration? loadedDur;
        if (_isNetworkOrUriScheme(uri)) {
          loadedDur = await player.setUrl(
            uri,
            initialPosition: initialPosition,
          );
        } else {
          loadedDur = await player.setFilePath(
            uri,
            initialPosition: initialPosition,
          );
        }
        // iOS AVPlayer 对部分网络流在 setUrl 阶段可能忽略 initialPosition，显式补一次精准 seek
        if (initialPosition > Duration.zero &&
            (player.position - initialPosition).abs() >
                const Duration(seconds: 1)) {
          try {
            await player.seek(initialPosition);
          } catch (_) {}
        }
        _usingNativeForCurrentTrack = true;
        _lastKnownPosition = initialPosition;
        if (loadedDur != null && loadedDur.inMilliseconds > 0) {
          _durationCtrl.add(loadedDur);
          _syncTrackWithArtwork(track, resolvedDuration: loadedDur);
        } else {
          _durationCtrl.add(track.duration);
        }
        await _applyNativeSpeed(player, _currentSpeed);
        if (autoPlay) {
          unawaited(player.play());
        } else {
          await player.pause();
        }
        return;
      } catch (_) {
        // 文件不可访问或解码插件缺失时平滑降级到模拟计时器
      }
    }

    // 针对无本地物理文件的预置曲目：在 Web / 移动端可尝试合成轻柔和弦 WAV Data URI
    if (player != null &&
        (uri == null || uri.isEmpty) &&
        synthesizeDemoAudio &&
        kIsWeb) {
      try {
        await _fallback.stop();
        final wav = DemoToneWavGenerator.generateChordWav(
          seed: track.id.hashCode,
          durationSeconds: 16,
        );
        final dataUri = Uri.dataFromBytes(wav, mimeType: 'audio/wav');
        final dur = await player.setAudioSource(
          AudioSource.uri(dataUri),
          initialPosition: Duration.zero,
        );
        _usingNativeForCurrentTrack = true;
        _durationCtrl.add(dur ?? const Duration(seconds: 16));
        await _applyNativeSpeed(player, _currentSpeed);
        if (autoPlay) {
          unawaited(player.play());
        } else {
          await player.pause();
        }
        return;
      } catch (_) {}
    }

    // 回退至纯 Dart 计时器
    _usingNativeForCurrentTrack = false;
    try {
      await _player?.pause();
    } catch (_) {}
    await _fallback.setSpeed(_currentSpeed);
    await _fallback.loadTrack(
      track,
      initialPosition: initialPosition,
      autoPlay: autoPlay,
    );
  }

  static bool _isNetworkOrUriScheme(String uri) {
    final lower = uri.toLowerCase();
    return lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('blob:') ||
        lower.startsWith('data:') ||
        lower.startsWith('file://') ||
        lower.startsWith('content://');
  }

  @override
  Future<void> play() async {
    if (_usingNativeForCurrentTrack && _player != null) {
      try {
        unawaited(_player!.play());
        _lastKnownPlaying = true;
        _playingCtrl.add(true);
        _pushHandlerState();
        return;
      } catch (_) {}
    }
    await _fallback.play();
  }

  @override
  Future<void> pause() async {
    if (_usingNativeForCurrentTrack && _player != null) {
      try {
        await _player!.pause();
        _lastKnownPlaying = false;
        _playingCtrl.add(false);
        _pushHandlerState();
        return;
      } catch (_) {}
    }
    await _fallback.pause();
  }

  @override
  Future<void> stop() async {
    if (_usingNativeForCurrentTrack && _player != null) {
      try {
        await _player!.stop();
      } catch (_) {}
    }
    await _fallback.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_usingNativeForCurrentTrack && _player != null) {
      try {
        await _player!.seek(position);
        _lastKnownPosition = position;
        _positionCtrl.add(position);
        _pushHandlerState();
        return;
      } catch (_) {}
    }
    await _fallback.seek(position);
  }

  @override
  Future<void> setSpeed(double speed) async {
    _currentSpeed = speed.clamp(0.1, 2.0);
    await _fallback.setSpeed(_currentSpeed);
    if (_usingNativeForCurrentTrack && _player != null) {
      await _applyNativeSpeed(_player!, _currentSpeed);
    }
    _pushHandlerState();
  }

  Future<void> _applyNativeSpeed(AudioPlayer player, double targetSpeed) async {
    try {
      await player.setSpeed(targetSpeed);
    } catch (_) {
      // 部分平台解码器不支持低于 0.25x 或 0.5x，自动夹取安全区间
      try {
        await player.setSpeed(targetSpeed.clamp(0.5, 2.0));
      } catch (_) {}
    }
  }

  @override
  Future<void> dispose() async {
    // 第一时间同步终止备用计时器，避免组件销毁时遗留挂起 Timer
    final fallbackDispose = _fallback.dispose();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    try {
      await _player?.dispose();
    } catch (_) {}
    await fallbackDispose;
    await _positionCtrl.close();
    await _durationCtrl.close();
    await _playingCtrl.close();
    await _completedCtrl.close();
  }
}
