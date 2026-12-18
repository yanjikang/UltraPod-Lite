import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'motion_video_factory_stub.dart'
    if (dart.library.io) 'motion_video_factory_io.dart' as video_factory;

/// 静音循环视频动态封面组件（基于官方 `video_player` 插件）
/// - 支持远程 HLS `.m3u8` / MP4 URL（如 Apple Music `editorialVideo`）及本地 `.mp4` / `.webm` / `.mov`
/// - 自动静音、循环播放，随 `isPlaying` 联动播停
/// - 平台不支持（如无解码后端的 RK3566 Linux）或加载失败时静默回退至 `fallback`（Tier 3 智能活封面）
class MotionVideoCover extends StatefulWidget {
  final String? sourceUrl;
  final String? sourcePath;
  final bool isPlaying;
  final Widget fallback;

  const MotionVideoCover({
    super.key,
    this.sourceUrl,
    this.sourcePath,
    required this.isPlaying,
    required this.fallback,
  });

  @override
  State<MotionVideoCover> createState() => _MotionVideoCoverState();
}

class _MotionVideoCoverState extends State<MotionVideoCover> {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _failed = false;
  String? _activeSourceKey;

  String? get _sourceKey {
    if (widget.sourceUrl != null && widget.sourceUrl!.trim().isNotEmpty) {
      return 'url:${widget.sourceUrl!.trim()}';
    }
    if (widget.sourcePath != null && widget.sourcePath!.trim().isNotEmpty) {
      return 'file:${widget.sourcePath!.trim()}';
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _initController();
  }

  @override
  void didUpdateWidget(covariant MotionVideoCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_sourceKey != _activeSourceKey) {
      _disposeController();
      _initController();
      return;
    }
    _syncPlaybackState();
  }

  void _initController() {
    final key = _sourceKey;
    _activeSourceKey = key;
    _ready = false;
    _failed = false;
    if (key == null) return;

    // Linux / RK3566 在未接入 video_player_elinux 时直接平滑降级为 Tier 3
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) {
      _failed = true;
      return;
    }

    VideoPlayerController? ctrl;
    try {
      if (widget.sourceUrl != null && widget.sourceUrl!.trim().isNotEmpty) {
        final uri = Uri.tryParse(widget.sourceUrl!.trim());
        if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
          ctrl = VideoPlayerController.networkUrl(uri);
        }
      } else if (widget.sourcePath != null &&
          widget.sourcePath!.trim().isNotEmpty) {
        ctrl = video_factory.createLocalVideoController(
          widget.sourcePath!.trim(),
        );
      }
    } catch (_) {
      ctrl = null;
    }

    if (ctrl == null) {
      _failed = true;
      return;
    }

    final activeCtrl = ctrl;
    _controller = activeCtrl;
    activeCtrl.initialize().then((_) {
      if (!mounted || !identical(_controller, activeCtrl)) return;
      activeCtrl.setVolume(0);
      activeCtrl.setLooping(true);
      setState(() => _ready = true);
      _syncPlaybackState();
    }).catchError((_) {
      if (!mounted || !identical(_controller, activeCtrl)) return;
      setState(() {
        _failed = true;
        _ready = false;
      });
    });
  }

  void _syncPlaybackState() {
    final ctrl = _controller;
    if (ctrl == null || !_ready || _failed) return;
    try {
      if (widget.isPlaying && !ctrl.value.isPlaying) {
        ctrl.play();
      } else if (!widget.isPlaying && ctrl.value.isPlaying) {
        ctrl.pause();
      }
    } catch (_) {}
  }

  void _disposeController() {
    final ctrl = _controller;
    _controller = null;
    _ready = false;
    ctrl?.dispose();
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    if (_failed || !_ready || ctrl == null || !ctrl.value.isInitialized) {
      return widget.fallback;
    }
    final size = ctrl.value.size;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.fallback,
        FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: size.width > 0 ? size.width : 1,
            height: size.height > 0 ? size.height : 1,
            child: VideoPlayer(ctrl),
          ),
        ),
      ],
    );
  }
}
