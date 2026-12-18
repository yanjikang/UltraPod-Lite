import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/skin/skin_model.dart';

/// 主页五枚极简几何线条图标类型
enum HomeAppIconKind {
  music,
  albumFlow,
  voiceMemos,
  nowPlaying,
  settings,
}

/// 极简现代 Hi-Fi 随身听图标组件：
/// - 统一 2.0px 等粗圆头几何线条，随 SkinModel 明暗自动适配
/// - 零多余渐变、零塑料反光、零厚重贴图
/// - `nowPlaying` 在播放态下支持轻盈的 60fps 声波律动
class HomeAppIconArtwork extends StatefulWidget {
  final HomeAppIconKind kind;
  final double size;
  final SkinModel skin;
  final bool isFocused;
  final bool isPlaying;

  const HomeAppIconArtwork({
    super.key,
    required this.kind,
    required this.size,
    required this.skin,
    required this.isFocused,
    this.isPlaying = false,
  });

  @override
  State<HomeAppIconArtwork> createState() => _HomeAppIconArtworkState();
}

class _HomeAppIconArtworkState extends State<HomeAppIconArtwork>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl;

  bool get _shouldAnimate =>
      widget.kind == HomeAppIconKind.nowPlaying && widget.isPlaying;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (_shouldAnimate) {
      _waveCtrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant HomeAppIconArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_shouldAnimate && !_waveCtrl.isAnimating) {
      _waveCtrl.repeat();
    } else if (!_shouldAnimate && _waveCtrl.isAnimating) {
      _waveCtrl.stop();
    }
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.skin;
    final strokeColor = widget.isFocused
        ? skin.primaryText
        : skin.secondaryText.withValues(alpha: 0.78);
    final accentColor = widget.isFocused
        ? skin.accent
        : skin.secondaryText.withValues(alpha: 0.55);

    return AnimatedBuilder(
      animation: _waveCtrl,
      builder: (context, _) {
        return CustomPaint(
          size: Size.square(widget.size),
          painter: _MinimalHomeIconPainter(
            kind: widget.kind,
            strokeColor: strokeColor,
            accentColor: accentColor,
            phase: _shouldAnimate ? _waveCtrl.value * 2 * math.pi : 0.0,
            isPlaying: widget.isPlaying,
          ),
        );
      },
    );
  }
}

class _MinimalHomeIconPainter extends CustomPainter {
  final HomeAppIconKind kind;
  final Color strokeColor;
  final Color accentColor;
  final double phase;
  final bool isPlaying;

  const _MinimalHomeIconPainter({
    required this.kind,
    required this.strokeColor,
    required this.accentColor,
    required this.phase,
    required this.isPlaying,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final strokeW = (s * 0.046).clamp(1.8, 3.0);
    final line = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillAccent = Paint()
      ..color = accentColor
      ..style = PaintingStyle.fill;

    switch (kind) {
      case HomeAppIconKind.music:
        _drawMusic(canvas, s, line, fillAccent);
        break;
      case HomeAppIconKind.albumFlow:
        _drawAlbumFlow(canvas, s, line, fillAccent);
        break;
      case HomeAppIconKind.voiceMemos:
        _drawVoiceMemos(canvas, s, line, fillAccent);
        break;
      case HomeAppIconKind.nowPlaying:
        _drawNowPlaying(canvas, s, line, fillAccent);
        break;
      case HomeAppIconKind.settings:
        _drawSettings(canvas, s, line, fillAccent);
        break;
    }
  }

  /// 极简唱片与唱针（仅 3 笔几何线条 + 1 颗强调圆心）
  void _drawMusic(Canvas canvas, double s, Paint line, Paint accent) {
    final c = Offset(s * 0.48, s * 0.52);
    final r = s * 0.25;
    canvas.drawCircle(c, r, line);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.62),
      -math.pi * 0.15,
      math.pi * 0.55,
      false,
      Paint()
        ..color = strokeColor.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = line.strokeWidth * 0.72
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(c, s * 0.042, accent);

    // 右侧利落极简唱针臂
    final arm = Path()
      ..moveTo(s * 0.76, s * 0.26)
      ..lineTo(s * 0.76, s * 0.48)
      ..lineTo(s * 0.67, s * 0.57);
    canvas.drawPath(arm, line);
  }

  /// 极简 3 层透视卡片（清晰对称、线条匀称）
  void _drawAlbumFlow(Canvas canvas, double s, Paint line, Paint accent) {
    final sidePaint = Paint()
      ..color = strokeColor.withValues(alpha: 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = line.strokeWidth * 0.88
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // 左侧卡片边
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.18, s * 0.34, s * 0.14, s * 0.32),
        Radius.circular(s * 0.03),
      ),
      sidePaint,
    );
    // 右侧卡片边
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.68, s * 0.34, s * 0.14, s * 0.32),
        Radius.circular(s * 0.03),
      ),
      sidePaint,
    );
    // 中央主专辑方框（略微填充淡底强调层级）
    final centerRect = Rect.fromCenter(
      center: Offset(s * 0.5, s * 0.5),
      width: s * 0.34,
      height: s * 0.38,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(centerRect, Radius.circular(s * 0.05)),
      line,
    );
    // 中央极简圆点点缀
    canvas.drawCircle(Offset(s * 0.5, s * 0.5), s * 0.048, accent);
  }

  /// 极简胶囊麦克风（干净利落的 Braun 比例）
  void _drawVoiceMemos(Canvas canvas, double s, Paint line, Paint accent) {
    final capsule = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(s * 0.5, s * 0.41),
        width: s * 0.21,
        height: s * 0.31,
      ),
      Radius.circular(s * 0.105),
    );
    canvas.drawRRect(capsule, line);
    canvas.drawCircle(Offset(s * 0.5, s * 0.36), s * 0.028, accent);

    // U 形拾音弧
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(s * 0.5, s * 0.45),
        width: s * 0.38,
        height: s * 0.34,
      ),
      0.15,
      math.pi - 0.30,
      false,
      line,
    );
    // 竖杆与横底座
    canvas.drawLine(Offset(s * 0.5, s * 0.62), Offset(s * 0.5, s * 0.75), line);
    canvas.drawLine(Offset(s * 0.37, s * 0.75), Offset(s * 0.63, s * 0.75), line);
  }

  /// 极简 5 柱声波均衡器（播放中 60fps 真实律动，暂停时静谧舒展）
  void _drawNowPlaying(Canvas canvas, double s, Paint line, Paint accent) {
    const baseHeights = [0.16, 0.32, 0.46, 0.28, 0.18];
    const phases = [0.0, 1.3, 2.4, 3.6, 4.9];
    final step = s * 0.115;
    final startX = s * 0.5 - step * 2;
    final midY = s * 0.5;

    for (var i = 0; i < 5; i++) {
      final amp = isPlaying
          ? (0.62 + 0.38 * (0.5 + 0.5 * math.sin(phase * 1.4 + phases[i])))
          : 1.0;
      final h = s * baseHeights[i] * amp;
      final x = startX + i * step;
      final barPaint = Paint()
        ..color = i == 2 ? accentColor : strokeColor
        ..strokeWidth = line.strokeWidth * 1.08
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(x, midY - h / 2), Offset(x, midY + h / 2), barPaint);
    }
  }

  /// 极简精密刻度旋钮（圆环 + 8 刻度点 + 强调指针）
  void _drawSettings(Canvas canvas, double s, Paint line, Paint accent) {
    final c = Offset(s * 0.5, s * 0.5);
    final r = s * 0.19;
    canvas.drawCircle(c, r, line);

    // 极简外圈 8 颗刻度圆点
    final dotPaint = Paint()..color = strokeColor.withValues(alpha: 0.46);
    for (var i = 0; i < 8; i++) {
      final a = i * (math.pi / 4);
      final p = Offset(
        c.dx + math.cos(a) * s * 0.31,
        c.dy + math.sin(a) * s * 0.31,
      );
      canvas.drawCircle(p, s * 0.018, i == 6 ? accent : dotPaint);
    }

    // 简洁指向刻度
    const pointerAngle = -math.pi * 0.72;
    canvas.drawLine(
      Offset(
        c.dx + math.cos(pointerAngle) * (r * 0.35),
        c.dy + math.sin(pointerAngle) * (r * 0.35),
      ),
      Offset(
        c.dx + math.cos(pointerAngle) * (r * 0.76),
        c.dy + math.sin(pointerAngle) * (r * 0.76),
      ),
      Paint()
        ..color = accentColor
        ..strokeWidth = line.strokeWidth
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _MinimalHomeIconPainter oldDelegate) {
    return oldDelegate.kind != kind ||
        oldDelegate.strokeColor != strokeColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.phase != phase ||
        oldDelegate.isPlaying != isPlaying;
  }
}
