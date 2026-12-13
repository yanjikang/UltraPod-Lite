import 'dart:async';
import '../models/audio_models.dart';

/// 外部/商业流媒体原生播放器上报的实时状态快照（MusicKit / SpotifyAppRemote / Linux Daemon）
class RemotePlaybackSnapshot {
  final bool isPlaying;
  final Duration position;
  final Duration? duration;
  final String? trackId;
  final String? errorMessage;

  const RemotePlaybackSnapshot({
    required this.isPlaying,
    required this.position,
    this.duration,
    this.trackId,
    this.errorMessage,
  });
}

/// 商业流媒体原生播放控制后端契约（用于 DRM 音频无法交由 just_audio 裸流解码的场景）
abstract class ExternalPlaybackBackend {
  /// 当前原生通道是否已完成授权/连接并可直接接管播放
  bool get isExternalPlaybackReady;

  /// 原生播放器实时播放状态与进度事件流
  Stream<RemotePlaybackSnapshot> get playbackStateStream;

  Future<void> playQueue(List<TrackModel> queue, {int startIndex = 0});
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> skipToNext();
  Future<void> skipToPrevious();
  Future<void> dispose();
}

/// 统一音源适配器契约（所有本地/流媒体/开放曲库音源均须实现）
abstract class AudioSourceAdapter {
  AudioSourceType get sourceType;

  /// 声明当前音源支持的能力边界
  SourceCapabilities getCapabilities();

  /// 若当前音源由原生 DRM 播放器或外部设备接管播放，则返回对应的外部播放控制后端
  ExternalPlaybackBackend? get externalPlayback => null;

  /// 能力边界与降级提示文案（供设置页与播放控制浮层展示）
  List<String> get capabilityNotices => const [];

  /// 获取当前音源下的歌单列表
  Future<List<PlaylistModel>> fetchPlaylists();

  /// 获取当前音源下的艺术家列表
  Future<List<ArtistModel>> fetchArtists();

  /// 获取当前音源下的专辑列表
  Future<List<AlbumModel>> fetchAlbums();

  /// 获取当前音源下的全部单曲列表
  Future<List<TrackModel>> fetchTracks();

  /// 获取按文件夹分组的曲目（仅本地或支持目录浏览的音源返回）
  Future<Map<String, List<TrackModel>>> fetchFolders() async => const {};
}

/// 统一底层播放引擎契约（移动端/桌面端对接 just_audio + audio_service，Linux 开发板对接 Rust IPC）
abstract class PlayerEngine {
  Stream<Duration> get positionStream;
  Stream<Duration?> get durationStream;
  Stream<bool> get playingStream;
  Stream<void> get completedStream;

  Future<void> loadTrack(
    TrackModel track, {
    Duration initialPosition = Duration.zero,
    bool autoPlay = true,
  });

  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);
  Future<void> dispose();
}

/// 纯 Dart 计时模拟播放引擎（用于无物理音频 URI 的演示曲目、单元测试与无原生后端回退）
class SimulatedPlayerEngine implements PlayerEngine {
  final StreamController<Duration> _positionCtrl =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _durationCtrl =
      StreamController<Duration?>.broadcast();
  final StreamController<bool> _playingCtrl =
      StreamController<bool>.broadcast();
  final StreamController<void> _completedCtrl =
      StreamController<void>.broadcast();

  Duration _position = Duration.zero;
  Duration _duration = const Duration(seconds: 228);
  bool _isPlaying = false;
  double _speed = 1.0;
  final bool enableTicker;
  Timer? _ticker;
  bool _disposed = false;

  SimulatedPlayerEngine({this.enableTicker = true});

  void _syncTicker() {
    if (!enableTicker || !_isPlaying || _disposed) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    _ticker ??= Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!_isPlaying || _disposed) return;
      final deltaMs = (250 * _speed).round();
      final nextPos = _position + Duration(milliseconds: deltaMs);
      if (nextPos >= _duration) {
        _position = _duration;
        _positionCtrl.add(_position);
        _completedCtrl.add(null);
      } else {
        _position = nextPos;
        _positionCtrl.add(_position);
      }
    });
  }

  @override
  Stream<Duration> get positionStream => _positionCtrl.stream;

  @override
  Stream<Duration?> get durationStream => _durationCtrl.stream;

  @override
  Stream<bool> get playingStream => _playingCtrl.stream;

  @override
  Stream<void> get completedStream => _completedCtrl.stream;

  @override
  Future<void> loadTrack(
    TrackModel track, {
    Duration initialPosition = Duration.zero,
    bool autoPlay = true,
  }) async {
    if (_disposed) return;
    _duration = track.duration.inMilliseconds > 0
        ? track.duration
        : const Duration(seconds: 228);
    _position = initialPosition <= _duration ? initialPosition : Duration.zero;
    _isPlaying = autoPlay;
    _syncTicker();
    _durationCtrl.add(_duration);
    _positionCtrl.add(_position);
    _playingCtrl.add(_isPlaying);
  }

  @override
  Future<void> play() async {
    if (_disposed) return;
    _isPlaying = true;
    _syncTicker();
    _playingCtrl.add(true);
  }

  @override
  Future<void> pause() async {
    if (_disposed) return;
    _isPlaying = false;
    _syncTicker();
    _playingCtrl.add(false);
  }

  @override
  Future<void> stop() async {
    if (_disposed) return;
    _isPlaying = false;
    _position = Duration.zero;
    _syncTicker();
    _playingCtrl.add(false);
    _positionCtrl.add(_position);
  }

  @override
  Future<void> seek(Duration position) async {
    if (position < Duration.zero) {
      _position = Duration.zero;
    } else if (position > _duration) {
      _position = _duration;
    } else {
      _position = position;
    }
    _positionCtrl.add(_position);
  }

  @override
  Future<void> setSpeed(double speed) async {
    _speed = speed.clamp(0.1, 2.0);
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _ticker?.cancel();
    _ticker = null;
    await _positionCtrl.close();
    await _durationCtrl.close();
    await _playingCtrl.close();
    await _completedCtrl.close();
  }
}

/// 统一录音引擎契约（对接 record 插件与开发板 ALSA/PipeWire）
abstract class VoiceRecorderEngine {
  /// 归一化振幅流 (0.0 ~ 1.0)，用于绘制实时录音动态波形
  Stream<double> get amplitudeStream;

  bool get isRecording;

  /// 开始录音，返回实际写入的目标路径
  Future<String?> startRecording({bool preferWav = false});

  /// 停止录音，返回保存的文件路径（若取消或模拟环境可为空）
  Future<String?> stopRecording();

  Future<void> dispose();
}
