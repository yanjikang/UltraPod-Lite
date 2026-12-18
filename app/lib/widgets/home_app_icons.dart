import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/skin/skin_model.dart';

/// 全应用统一极简几何线条图标库（1.8–2.4px 等粗圆头几何线条 + 单点强调色，零圆圈套娃与默认 Material 杂乱感）
enum PodGlyphKind {
  // 一级主页（5）
  music,
  albumFlow,
  voiceMemos,
  nowPlaying,
  settings,

  // 音乐二三级菜单（6）
  playlists,
  artists,
  songs,
  folders,
  sources,
  libraryManage,

  // 设置二三级菜单（6）
  palette,
  cloud,
  hardwareMode,
  repeatMode,
  speed,
  sleepTimer,

  // 音源与状态预览（5）
  server,
  appleMusic,
  spotify,
  openArchive,
  memoIdle,
}

/// 主页图标类型别名（保持调用兼容）
enum HomeAppIconKind {
  music,
  albumFlow,
  voiceMemos,
  nowPlaying,
  settings,
}

extension HomeAppIconKindMapper on HomeAppIconKind {
  PodGlyphKind toGlyphKind() {
    switch (this) {
      case HomeAppIconKind.music:
        return PodGlyphKind.music;
      case HomeAppIconKind.albumFlow:
        return PodGlyphKind.albumFlow;
      case HomeAppIconKind.voiceMemos:
        return PodGlyphKind.voiceMemos;
      case HomeAppIconKind.nowPlaying:
        return PodGlyphKind.nowPlaying;
      case HomeAppIconKind.settings:
        return PodGlyphKind.settings;
    }
  }
}

/// 通用极简几何线条图标组件：随 `SkinModel` 自动切换明暗配色
class PodGlyph extends StatefulWidget {
  final PodGlyphKind kind;
  final double size;
  final SkinModel skin;
  final bool emphasized;
  final bool isPlaying;

  /// 倍速表盘专用（0.1–2.0）
  final double speedValue;

  /// 循环模式专用（0=顺序, 1=列表循环, 2=单曲循环, 3=随机）
  final int repeatVariant;

  const PodGlyph({
    super.key,
    required this.kind,
    required this.size,
    required this.skin,
    this.emphasized = true,
    this.isPlaying = false,
    this.speedValue = 1.0,
    this.repeatVariant = 0,
  });

  @override
  State<PodGlyph> createState() => _PodGlyphState();
}

class _PodGlyphState extends State<PodGlyph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl;

  bool get _shouldAnimate =>
      widget.kind == PodGlyphKind.nowPlaying && widget.isPlaying;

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
  void didUpdateWidget(covariant PodGlyph oldWidget) {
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
    final strokeColor = widget.emphasized
        ? skin.primaryText
        : skin.secondaryText.withValues(alpha: 0.78);
    final accentColor = widget.emphasized
        ? skin.accent
        : skin.secondaryText.withValues(alpha: 0.55);

    return AnimatedBuilder(
      animation: _waveCtrl,
      builder: (context, _) {
        return CustomPaint(
          size: Size.square(widget.size),
          painter: _PodGlyphPainter(
            kind: widget.kind,
            strokeColor: strokeColor,
            accentColor: accentColor,
            phase: _shouldAnimate ? _waveCtrl.value * 2 * math.pi : 0.0,
            isPlaying: widget.isPlaying,
            speedValue: widget.speedValue,
            repeatVariant: widget.repeatVariant,
          ),
        );
      },
    );
  }
}

/// 主页专用入口（透传给统一的 `PodGlyph`）
class HomeAppIconArtwork extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return PodGlyph(
      kind: kind.toGlyphKind(),
      size: size,
      skin: skin,
      emphasized: isFocused,
      isPlaying: isPlaying,
    );
  }
}

class _PodGlyphPainter extends CustomPainter {
  final PodGlyphKind kind;
  final Color strokeColor;
  final Color accentColor;
  final double phase;
  final bool isPlaying;
  final double speedValue;
  final int repeatVariant;

  const _PodGlyphPainter({
    required this.kind,
    required this.strokeColor,
    required this.accentColor,
    required this.phase,
    required this.isPlaying,
    required this.speedValue,
    required this.repeatVariant,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final sw = (s * 0.044).clamp(1.6, 2.8);
    final line = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final muted = Paint()
      ..color = strokeColor.withValues(alpha: 0.36)
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw * 0.85
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final accentLine = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final accentFill = Paint()
      ..color = accentColor
      ..style = PaintingStyle.fill;

    final strokeFill = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.fill;

    switch (kind) {
      case PodGlyphKind.music:
        _drawMusic(canvas, s, line, muted, accentFill);
        break;
      case PodGlyphKind.albumFlow:
        _drawAlbumFlow(canvas, s, line, muted, accentFill);
        break;
      case PodGlyphKind.voiceMemos:
        _drawVoiceMemos(canvas, s, line, accentFill);
        break;
      case PodGlyphKind.nowPlaying:
        _drawNowPlaying(canvas, s, line, accentLine);
        break;
      case PodGlyphKind.settings:
        _drawSettings(canvas, s, line, accentLine, strokeFill, accentFill);
        break;
      case PodGlyphKind.playlists:
        _drawPlaylists(canvas, s, line, muted, accentFill);
        break;
      case PodGlyphKind.artists:
        _drawArtists(canvas, s, line, muted, accentFill);
        break;
      case PodGlyphKind.songs:
        _drawSongs(canvas, s, line, strokeFill, accentFill);
        break;
      case PodGlyphKind.folders:
        _drawFolders(canvas, s, line, accentLine);
        break;
      case PodGlyphKind.sources:
        _drawSources(canvas, s, line, muted, accentFill);
        break;
      case PodGlyphKind.libraryManage:
        _drawLibraryManage(canvas, s, line, muted, accentFill, strokeFill);
        break;
      case PodGlyphKind.palette:
        _drawPalette(canvas, s, line, muted, accentFill);
        break;
      case PodGlyphKind.cloud:
        _drawCloud(canvas, s, line, accentFill);
        break;
      case PodGlyphKind.hardwareMode:
        _drawHardwareMode(canvas, s, line, muted, accentFill);
        break;
      case PodGlyphKind.repeatMode:
        _drawRepeatMode(canvas, s, line, accentLine, accentFill);
        break;
      case PodGlyphKind.speed:
        _drawSpeed(canvas, s, line, muted, accentLine, accentFill);
        break;
      case PodGlyphKind.sleepTimer:
        _drawSleepTimer(canvas, s, line, accentFill);
        break;
      case PodGlyphKind.server:
        _drawServer(canvas, s, line, muted, accentFill);
        break;
      case PodGlyphKind.appleMusic:
        _drawAppleMusic(canvas, s, line, accentFill);
        break;
      case PodGlyphKind.spotify:
        _drawSpotify(canvas, s, line, muted, accentLine);
        break;
      case PodGlyphKind.openArchive:
        _drawOpenArchive(canvas, s, line, muted, accentLine);
        break;
      case PodGlyphKind.memoIdle:
        _drawVoiceMemos(canvas, s, line, accentFill);
        break;
    }
  }

  /// 极简唱片圆环 + 利落唱针
  void _drawMusic(Canvas canvas, double s, Paint line, Paint muted, Paint accent) {
    final c = Offset(s * 0.47, s * 0.52);
    final r = s * 0.25;
    canvas.drawCircle(c, r, line);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.60),
      -math.pi * 0.15,
      math.pi * 0.55,
      false,
      muted,
    );
    canvas.drawCircle(c, s * 0.042, accent);
    final arm = Path()
      ..moveTo(s * 0.77, s * 0.26)
      ..lineTo(s * 0.77, s * 0.48)
      ..lineTo(s * 0.67, s * 0.58);
    canvas.drawPath(arm, line);
  }

  /// 极简 3 层对称圆角卡片
  void _drawAlbumFlow(Canvas canvas, double s, Paint line, Paint muted, Paint accent) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.16, s * 0.34, s * 0.14, s * 0.32),
        Radius.circular(s * 0.03),
      ),
      muted,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.70, s * 0.34, s * 0.14, s * 0.32),
        Radius.circular(s * 0.03),
      ),
      muted,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(s * 0.5, s * 0.5), width: s * 0.36, height: s * 0.40),
        Radius.circular(s * 0.05),
      ),
      line,
    );
    canvas.drawCircle(Offset(s * 0.5, s * 0.5), s * 0.048, accent);
  }

  /// 极简胶囊麦克风
  void _drawVoiceMemos(Canvas canvas, double s, Paint line, Paint accent) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(s * 0.5, s * 0.41), width: s * 0.21, height: s * 0.31),
        Radius.circular(s * 0.105),
      ),
      line,
    );
    canvas.drawCircle(Offset(s * 0.5, s * 0.36), s * 0.028, accent);
    canvas.drawArc(
      Rect.fromCenter(center: Offset(s * 0.5, s * 0.45), width: s * 0.38, height: s * 0.34),
      0.15,
      math.pi - 0.30,
      false,
      line,
    );
    canvas.drawLine(Offset(s * 0.5, s * 0.62), Offset(s * 0.5, s * 0.75), line);
    canvas.drawLine(Offset(s * 0.37, s * 0.75), Offset(s * 0.63, s * 0.75), line);
  }

  /// 极简 5 柱声波（播放中实时呼吸律动）
  void _drawNowPlaying(Canvas canvas, double s, Paint line, Paint accentLine) {
    const heights = [0.16, 0.32, 0.46, 0.28, 0.18];
    const offsets = [0.0, 1.3, 2.4, 3.6, 4.9];
    final step = s * 0.118;
    final startX = s * 0.5 - step * 2;
    for (var i = 0; i < 5; i++) {
      final amp = isPlaying
          ? (0.60 + 0.40 * (0.5 + 0.5 * math.sin(phase * 1.4 + offsets[i])))
          : 1.0;
      final h = s * heights[i] * amp;
      final x = startX + i * step;
      canvas.drawLine(
        Offset(x, s * 0.5 - h / 2),
        Offset(x, s * 0.5 + h / 2),
        i == 2 ? accentLine : line,
      );
    }
  }

  /// 极简精密刻度旋钮
  void _drawSettings(
    Canvas canvas,
    double s,
    Paint line,
    Paint accentLine,
    Paint strokeFill,
    Paint accentFill,
  ) {
    final c = Offset(s * 0.5, s * 0.5);
    final r = s * 0.19;
    canvas.drawCircle(c, r, line);
    for (var i = 0; i < 8; i++) {
      final a = i * (math.pi / 4);
      final p = Offset(c.dx + math.cos(a) * s * 0.31, c.dy + math.sin(a) * s * 0.31);
      canvas.drawCircle(
        p,
        s * 0.018,
        i == 6 ? accentFill : (Paint()..color = strokeFill.color.withValues(alpha: 0.42)),
      );
    }
    const a = -math.pi * 0.72;
    canvas.drawLine(
      Offset(c.dx + math.cos(a) * r * 0.32, c.dy + math.sin(a) * r * 0.32),
      Offset(c.dx + math.cos(a) * r * 0.78, c.dy + math.sin(a) * r * 0.78),
      accentLine,
    );
  }

  /// 极简播放列表：三条利落横线 + 左侧圆点序列
  void _drawPlaylists(Canvas canvas, double s, Paint line, Paint muted, Paint accent) {
    const ys = [0.33, 0.50, 0.67];
    for (var i = 0; i < 3; i++) {
      final y = s * ys[i];
      canvas.drawCircle(Offset(s * 0.25, y), s * 0.028, i == 0 ? accent : Paint()..color = line.color.withValues(alpha: 0.55));
      canvas.drawLine(Offset(s * 0.35, y), Offset(s * (i == 2 ? 0.62 : 0.77), y), i == 0 ? line : muted);
    }
  }

  /// 极简艺术家：几何圆头 + 优雅弧肩 + 强调微光点
  void _drawArtists(Canvas canvas, double s, Paint line, Paint muted, Paint accent) {
    canvas.drawCircle(Offset(s * 0.5, s * 0.36), s * 0.115, line);
    canvas.drawArc(
      Rect.fromCenter(center: Offset(s * 0.5, s * 0.76), width: s * 0.46, height: s * 0.42),
      math.pi * 1.12,
      math.pi * 0.76,
      false,
      line,
    );
    canvas.drawCircle(Offset(s * 0.69, s * 0.30), s * 0.028, accent);
  }

  /// 极简双音符：几何斜连梁 + 轻盈符头
  void _drawSongs(Canvas canvas, double s, Paint line, Paint strokeFill, Paint accent) {
    final path = Path()
      ..moveTo(s * 0.38, s * 0.64)
      ..lineTo(s * 0.38, s * 0.32)
      ..lineTo(s * 0.69, s * 0.26)
      ..lineTo(s * 0.69, s * 0.58);
    canvas.drawPath(path, line);
    canvas.drawCircle(Offset(s * 0.325, s * 0.65), s * 0.062, accent);
    canvas.drawCircle(Offset(s * 0.635, s * 0.59), s * 0.062, strokeFill);
  }

  /// 极简文件夹：切角轮廓 + 内部强调短线
  void _drawFolders(Canvas canvas, double s, Paint line, Paint accentLine) {
    final p = Path()
      ..moveTo(s * 0.22, s * 0.36)
      ..lineTo(s * 0.22, s * 0.68)
      ..quadraticBezierTo(s * 0.22, s * 0.72, s * 0.26, s * 0.72)
      ..lineTo(s * 0.74, s * 0.72)
      ..quadraticBezierTo(s * 0.78, s * 0.72, s * 0.78, s * 0.68)
      ..lineTo(s * 0.78, s * 0.40)
      ..quadraticBezierTo(s * 0.78, s * 0.36, s * 0.74, s * 0.36)
      ..lineTo(s * 0.49, s * 0.36)
      ..lineTo(s * 0.43, s * 0.28)
      ..lineTo(s * 0.26, s * 0.28)
      ..quadraticBezierTo(s * 0.22, s * 0.28, s * 0.22, s * 0.36)
      ..close();
    canvas.drawPath(p, line);
    canvas.drawLine(Offset(s * 0.34, s * 0.54), Offset(s * 0.58, s * 0.54), accentLine);
  }

  /// 极简切换音源：交叠双环 + 中心强调连接点
  void _drawSources(Canvas canvas, double s, Paint line, Paint muted, Paint accent) {
    canvas.drawCircle(Offset(s * 0.38, s * 0.5), s * 0.17, line);
    canvas.drawCircle(Offset(s * 0.62, s * 0.5), s * 0.17, muted);
    canvas.drawCircle(Offset(s * 0.5, s * 0.5), s * 0.044, accent);
  }

  /// 极简曲库管理：三道精密水平推子滑杆
  void _drawLibraryManage(
    Canvas canvas,
    double s,
    Paint line,
    Paint muted,
    Paint accent,
    Paint strokeFill,
  ) {
    const ys = [0.33, 0.50, 0.67];
    const knobX = [0.64, 0.36, 0.56];
    for (var i = 0; i < 3; i++) {
      final y = s * ys[i];
      canvas.drawLine(Offset(s * 0.24, y), Offset(s * 0.76, y), muted);
      canvas.drawCircle(
        Offset(s * knobX[i], y),
        s * 0.055,
        i == 1 ? accent : strokeFill,
      );
    }
  }

  /// 极简皮肤外观：错叠双圆角卡面
  void _drawPalette(Canvas canvas, double s, Paint line, Paint muted, Paint accent) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.22, s * 0.24, s * 0.38, s * 0.44),
        Radius.circular(s * 0.06),
      ),
      muted,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.36, s * 0.34, s * 0.40, s * 0.44),
        Radius.circular(s * 0.06),
      ),
      line,
    );
    canvas.drawCircle(Offset(s * 0.56, s * 0.56), s * 0.065, accent);
  }

  /// 极简云端账号
  void _drawCloud(Canvas canvas, double s, Paint line, Paint accent) {
    final p = Path()
      ..moveTo(s * 0.29, s * 0.66)
      ..lineTo(s * 0.71, s * 0.66)
      ..arcToPoint(
        Offset(s * 0.68, s * 0.42),
        radius: Radius.circular(s * 0.12),
      )
      ..arcToPoint(
        Offset(s * 0.36, s * 0.40),
        radius: Radius.circular(s * 0.17),
        clockwise: false,
      )
      ..arcToPoint(
        Offset(s * 0.29, s * 0.66),
        radius: Radius.circular(s * 0.13),
        clockwise: false,
      );
    canvas.drawPath(p, line);
    canvas.drawCircle(Offset(s * 0.50, s * 0.55), s * 0.036, accent);
  }

  /// 极简开发板机身模式：竖向随身听线框 + 屏幕线 + 底部转盘圆
  void _drawHardwareMode(
    Canvas canvas,
    double s,
    Paint line,
    Paint muted,
    Paint accent,
  ) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(s * 0.5, s * 0.5), width: s * 0.38, height: s * 0.60),
        Radius.circular(s * 0.07),
      ),
      line,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(s * 0.5, s * 0.36), width: s * 0.26, height: s * 0.20),
        Radius.circular(s * 0.03),
      ),
      muted,
    );
    canvas.drawCircle(Offset(s * 0.5, s * 0.63), s * 0.10, line);
    canvas.drawCircle(Offset(s * 0.5, s * 0.63), s * 0.032, accent);
  }

  /// 极简循环模式（0 顺序 / 1 列表循环 / 2 单曲循环 / 3 随机）
  void _drawRepeatMode(
    Canvas canvas,
    double s,
    Paint line,
    Paint accentLine,
    Paint accentFill,
  ) {
    if (repeatVariant == 0) {
      // 顺序播放：利落直箭 + 强调终点圆点
      canvas.drawLine(Offset(s * 0.24, s * 0.5), Offset(s * 0.72, s * 0.5), line);
      final head = Path()
        ..moveTo(s * 0.60, s * 0.37)
        ..lineTo(s * 0.74, s * 0.5)
        ..lineTo(s * 0.60, s * 0.63);
      canvas.drawPath(head, accentLine);
      canvas.drawCircle(Offset(s * 0.24, s * 0.5), s * 0.035, accentFill);
      return;
    }
    if (repeatVariant == 3) {
      // 随机播放：优雅交叉双弧
      final p1 = Path()
        ..moveTo(s * 0.24, s * 0.36)
        ..cubicTo(s * 0.48, s * 0.36, s * 0.52, s * 0.64, s * 0.76, s * 0.64);
      final p2 = Path()
        ..moveTo(s * 0.24, s * 0.64)
        ..cubicTo(s * 0.48, s * 0.64, s * 0.52, s * 0.36, s * 0.76, s * 0.36);
      canvas.drawPath(p1, line);
      canvas.drawPath(p2, accentLine);
      return;
    }
    // 列表循环 / 单曲循环：简洁圆角闭环 + 双箭头（单曲中间带强调圆点）
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(s * 0.5, s * 0.5), width: s * 0.52, height: s * 0.36),
        Radius.circular(s * 0.16),
      ),
      line,
    );
    final topArr = Path()
      ..moveTo(s * 0.58, s * 0.24)
      ..lineTo(s * 0.66, s * 0.32)
      ..lineTo(s * 0.58, s * 0.40);
    canvas.drawPath(topArr, accentLine);
    if (repeatVariant == 2) {
      canvas.drawCircle(Offset(s * 0.5, s * 0.5), s * 0.052, accentFill);
    }
  }

  /// 极简播放倍速：半圆精密刻度弧 + 随真实倍速偏转的指针
  void _drawSpeed(
    Canvas canvas,
    double s,
    Paint line,
    Paint muted,
    Paint accentLine,
    Paint accentFill,
  ) {
    final c = Offset(s * 0.5, s * 0.60);
    final r = s * 0.27;
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      math.pi,
      math.pi,
      false,
      muted,
    );
    final ratio = ((speedValue - 0.1) / 1.9).clamp(0.0, 1.0);
    final sweep = ratio * math.pi;
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      math.pi,
      sweep,
      false,
      line,
    );
    final angle = math.pi + sweep;
    canvas.drawLine(
      c,
      Offset(c.dx + math.cos(angle) * r * 0.78, c.dy + math.sin(angle) * r * 0.78),
      accentLine,
    );
    canvas.drawCircle(c, s * 0.036, accentFill);
  }

  /// 极简睡眠定时：干净月牙 + 两颗极小星点
  void _drawSleepTimer(Canvas canvas, double s, Paint line, Paint accentFill) {
    final p = Path()
      ..moveTo(s * 0.58, s * 0.26)
      ..arcToPoint(
        Offset(s * 0.74, s * 0.56),
        radius: Radius.circular(s * 0.19),
        clockwise: false,
      )
      ..arcToPoint(
        Offset(s * 0.58, s * 0.26),
        radius: Radius.circular(s * 0.26),
        clockwise: true,
        largeArc: true,
      );
    canvas.drawPath(p, line);
    canvas.drawCircle(Offset(s * 0.64, s * 0.34), s * 0.028, accentFill);
    canvas.drawCircle(Offset(s * 0.73, s * 0.42), s * 0.017, accentFill);
  }

  /// 极简服务器：双层精致机架线框 + 状态微灯
  void _drawServer(Canvas canvas, double s, Paint line, Paint muted, Paint accent) {
    for (var i = 0; i < 2; i++) {
      final y = s * (0.31 + i * 0.22);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(s * 0.24, y, s * 0.52, s * 0.16),
          Radius.circular(s * 0.045),
        ),
        i == 0 ? line : muted,
      );
      canvas.drawCircle(
        Offset(s * 0.33, y + s * 0.08),
        s * 0.022,
        i == 0 ? accent : (Paint()..color = line.color.withValues(alpha: 0.45)),
      );
      canvas.drawLine(
        Offset(s * 0.44, y + s * 0.08),
        Offset(s * 0.68, y + s * 0.08),
        muted,
      );
    }
  }

  /// 极简 Apple Music 双音符连梁
  void _drawAppleMusic(Canvas canvas, double s, Paint line, Paint accent) {
    _drawSongs(canvas, s, line, Paint()..color = line.color, accent);
  }

  /// 极简 Spotify 三道递进声波弧
  void _drawSpotify(Canvas canvas, double s, Paint line, Paint muted, Paint accentLine) {
    final c = Offset(s * 0.5, s * 0.5);
    canvas.drawCircle(c, s * 0.28, muted);
    canvas.drawArc(Rect.fromCircle(center: Offset(s * 0.5, s * 0.68), radius: s * 0.28), -math.pi * 0.72, math.pi * 0.44, false, line);
    canvas.drawArc(Rect.fromCircle(center: Offset(s * 0.5, s * 0.68), radius: s * 0.20), -math.pi * 0.70, math.pi * 0.40, false, accentLine);
    canvas.drawArc(Rect.fromCircle(center: Offset(s * 0.5, s * 0.68), radius: s * 0.12), -math.pi * 0.66, math.pi * 0.32, false, line);
  }

  /// 极简开放曲库 / 档案匣
  void _drawOpenArchive(Canvas canvas, double s, Paint line, Paint muted, Paint accentLine) {
    canvas.drawLine(Offset(s * 0.22, s * 0.32), Offset(s * 0.78, s * 0.32), line);
    canvas.drawLine(Offset(s * 0.24, s * 0.70), Offset(s * 0.76, s * 0.70), line);
    for (final x in [0.34, 0.50, 0.66]) {
      canvas.drawLine(
        Offset(s * x, s * 0.40),
        Offset(s * x, s * 0.62),
        x == 0.50 ? accentLine : muted,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PodGlyphPainter oldDelegate) {
    return oldDelegate.kind != kind ||
        oldDelegate.strokeColor != strokeColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.phase != phase ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.speedValue != speedValue ||
        oldDelegate.repeatVariant != repeatVariant;
  }
}
