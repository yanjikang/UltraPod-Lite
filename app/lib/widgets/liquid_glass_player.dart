import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show FontFeature, ImageFilter;
import 'package:flutter/material.dart';
import '../core/artwork/artwork_cache_manager.dart';
import '../core/models/audio_models.dart';
import '../core/skin/skin_model.dart';

/// Liquid Glass 液态玻璃胶囊播放器（1:1 复刻厚玻璃曲面折射、彩虹色散边缘、渐变进度条与 Siri 流体声波球）
/// - 点击左侧封面：触发 [onTapArtwork]（进入所属专辑页）
/// - 点击中间文字/玻璃主体：触发 [onTapBody]（进入正在播放或切换全屏）
/// - 点击右侧声波球：触发 [onTapOrb]（直接播放/暂停）
class LiquidGlassMiniPlayer extends StatelessWidget {
  final SkinModel skin;
  final AlbumModel? album;
  final String title;
  final String subtitle;
  final double progress;
  final Duration position;
  final Duration duration;
  final bool isPlaying;
  final ArtworkCacheManager? cacheManager;
  final double height;
  final VoidCallback? onTapArtwork;
  final VoidCallback? onTapBody;
  final VoidCallback? onTapOrb;

  const LiquidGlassMiniPlayer({
    super.key,
    required this.skin,
    required this.album,
    required this.title,
    required this.subtitle,
    required this.progress,
    required this.position,
    required this.duration,
    required this.isPlaying,
    this.cacheManager,
    this.height = 74,
    this.onTapArtwork,
    this.onTapBody,
    this.onTapOrb,
  });

  static String _fmtShort(Duration d) {
    final total = d.inSeconds.clamp(0, 359999);
    final m = total ~/ 60;
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isLight = skin.screenBg.computeLuminance() > 0.5;
    final radius = BorderRadius.circular(height / 2);
    final artSize = height - 18;
    final orbSize = height - 18;
    final clampedProg = progress.clamp(0.0, 1.0);

    final fgPrimary = isLight ? const Color(0xFF101318) : const Color(0xFFF7F9FC);
    final fgSecondary = isLight
        ? const Color(0xFF3E4552).withValues(alpha: 0.85)
        : const Color(0xFFD5DBE6).withValues(alpha: 0.78);
    final glassTop = isLight
        ? Colors.white.withValues(alpha: 0.52)
        : Colors.white.withValues(alpha: 0.16);
    final glassBottom = isLight
        ? const Color(0xFFE6ECF5).withValues(alpha: 0.36)
        : const Color(0xFF131720).withValues(alpha: 0.44);

    return MouseRegion(
      cursor: onTapBody != null ? SystemMouseCursors.click : MouseCursor.defer,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTapBody,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isLight ? 0.14 : 0.46),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: CustomPaint(
                foregroundPainter: _LiquidGlassRimPainter(
                  radius: height / 2,
                  isLight: isLight,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [glassTop, glassBottom],
                    ),
                  ),
                  child: Row(
                    children: [
                      // 左侧：圆角方形动态封面缩略图（点按进专辑页）
                      MouseRegion(
                        cursor: onTapArtwork != null
                            ? SystemMouseCursors.click
                            : MouseCursor.defer,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onTapArtwork,
                          child: AnimatedScale(
                            scale: isPlaying ? 1.03 : 0.98,
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOutCubic,
                            child: Container(
                              width: artSize,
                              height: artSize,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                color: const Color(0xFF0E1015),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.32),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: album != null
                                  ? _GlassThumbnailArtwork(
                                      album: album!,
                                      size: artSize,
                                      cacheManager: cacheManager ??
                                          ArtworkCacheManager.instance,
                                    )
                                  : const _EmptyNoteBadge(),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // 中间：居中歌名 / 副标题 / 青碧渐变细线进度条 / 左右等宽时间
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              title.isEmpty ? '无曲目' : title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: fgPrimary,
                                fontSize: height >= 70 ? 13.5 : 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.1,
                                height: 1.12,
                              ),
                            ),
                            const SizedBox(height: 1.5),
                            Text(
                              subtitle.isEmpty
                                  ? (isPlaying ? '正在播放' : '开始播放')
                                  : subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: fgSecondary,
                                fontSize: height >= 70 ? 10.5 : 9.6,
                                fontWeight: FontWeight.w500,
                                height: 1.12,
                              ),
                            ),
                            SizedBox(height: height >= 70 ? 6.5 : 4.5),
                            // 细线青碧渐变圆头进度条
                            SizedBox(
                              height: 4,
                              width: double.infinity,
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final trackW = constraints.maxWidth;
                                  final fillW = math.max(
                                    clampedProg > 0 ? 5.0 : 4.0,
                                    trackW * clampedProg,
                                  );
                                  return Stack(
                                    alignment: Alignment.centerLeft,
                                    children: [
                                      Container(
                                        height: 3.2,
                                        width: double.infinity,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(2),
                                          color: fgPrimary.withValues(
                                            alpha: isLight ? 0.16 : 0.22,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        height: 3.2,
                                        width: fillW.clamp(4.0, trackW),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(2),
                                          gradient: const LinearGradient(
                                            colors: [
                                              Color(0xFF1CE8B5),
                                              Color(0xFF39D8FF),
                                            ],
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: const Color(0xFF1CE8B5)
                                                  .withValues(alpha: 0.45),
                                              blurRadius: 6,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 2.5),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _fmtShort(position),
                                  style: TextStyle(
                                    color: fgSecondary,
                                    fontSize: 8.8,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                Text(
                                  _fmtShort(duration),
                                  style: TextStyle(
                                    color: fgSecondary,
                                    fontSize: 8.8,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      // 右侧：深空 Siri 发光流体声波圆球（点按播放/暂停）
                      MouseRegion(
                        cursor: onTapOrb != null
                            ? SystemMouseCursors.click
                            : MouseCursor.defer,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onTapOrb,
                          child: FluidWaveOrb(
                            size: orbSize,
                            isPlaying: isPlaying,
                            accentColor: skin.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 液态玻璃边缘折射与双端微妙彩虹色散画笔（还原参考图两侧厚玻璃高光弯折感）
class _LiquidGlassRimPainter extends CustomPainter {
  final double radius;
  final bool isLight;

  const _LiquidGlassRimPainter({
    required this.radius,
    required this.isLight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));

    // 左右圆弧内侧的厚玻璃透镜亮边 + 微妙色散感
    canvas.save();
    canvas.clipRRect(rrect);

    // 左侧冷蓝→白→琥珀折射光弧
    final leftArcRect = Rect.fromLTWH(-radius * 0.16, 0, radius * 1.1, size.height);
    canvas.drawArc(
      leftArcRect,
      math.pi * 0.52,
      math.pi * 0.96,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5)
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x99FFFFFF),
            Color(0x886CE5FF),
            Color(0x66FFC088),
            Color(0x99FFFFFF),
          ],
        ).createShader(leftArcRect),
    );

    // 右侧白→冷青→浅紫折射光弧
    final rightArcRect = Rect.fromLTWH(
      size.width - radius * 0.94,
      0,
      radius * 1.1,
      size.height,
    );
    canvas.drawArc(
      rightArcRect,
      -math.pi * 0.48,
      math.pi * 0.96,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5)
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x99FFFFFF),
            Color(0x7793C5FD),
            Color(0x66F5A8D8),
            Color(0x88FFFFFF),
          ],
        ).createShader(rightArcRect),
    );

    // 顶部极细腻曲面镜面高光带
    final topGlossRect = Rect.fromLTWH(radius * 0.55, 0.5, size.width - radius * 1.1, 12);
    canvas.drawRect(
      topGlossRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: isLight ? 0.52 : 0.28),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(topGlossRect),
    );

    canvas.restore();

    // 最外层锐利 1.1px 玻璃切边高光框
    canvas.drawRRect(
      rrect.deflate(0.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: isLight ? 0.88 : 0.58),
            Colors.white.withValues(alpha: isLight ? 0.34 : 0.14),
            Colors.white.withValues(alpha: isLight ? 0.72 : 0.42),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassRimPainter oldDelegate) {
    return oldDelegate.radius != radius || oldDelegate.isLight != isLight;
  }
}

/// 深空圆形发光流体声波球（播放时 60fps 三层青/紫/白光波流动，暂停时收拢为水平发光微弦）
class FluidWaveOrb extends StatefulWidget {
  final double size;
  final bool isPlaying;
  final Color accentColor;

  const FluidWaveOrb({
    super.key,
    required this.size,
    required this.isPlaying,
    required this.accentColor,
  });

  @override
  State<FluidWaveOrb> createState() => _FluidWaveOrbState();
}

class _FluidWaveOrbState extends State<FluidWaveOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    if (widget.isPlaying) {
      _ctrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant FluidWaveOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!widget.isPlaying && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          center: Alignment(0.0, 0.0),
          radius: 0.95,
          colors: [
            Color(0xFF1A1E3A),
            Color(0xFF0A0C16),
            Color(0xFF05060B),
          ],
          stops: [0.0, 0.65, 1.0],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.22),
          width: 0.85,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF000000).withValues(alpha: 0.42),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          return CustomPaint(
            painter: _FluidWaveOrbPainter(
              phase: widget.isPlaying ? _ctrl.value * 2 * math.pi : 0.0,
              isPlaying: widget.isPlaying,
            ),
          );
        },
      ),
    );
  }
}

class _FluidWaveOrbPainter extends CustomPainter {
  final double phase;
  final bool isPlaying;

  const _FluidWaveOrbPainter({
    required this.phase,
    required this.isPlaying,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final w = size.width;

    void drawWave({
      required Color color,
      required double amp,
      required double freq,
      required double shift,
      required double strokeW,
      required double blur,
    }) {
      final path = Path();
      const steps = 40;
      for (var i = 0; i <= steps; i++) {
        final t = i / steps;
        final x = t * w;
        final envelope = math.sin(t * math.pi);
        final y = cy +
            math.sin(t * math.pi * 2 * freq + phase + shift) *
                amp *
                envelope;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.round
        ..color = color;
      if (blur > 0) {
        paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
      }
      canvas.drawPath(path, paint);
    }

    final baseAmp = isPlaying ? size.height * 0.19 : size.height * 0.03;

    // 底层宽晕紫蓝光带
    drawWave(
      color: const Color(0xFFB56CFF).withValues(alpha: 0.72),
      amp: baseAmp * 0.85,
      freq: 1.35,
      shift: 1.4,
      strokeW: 4.4,
      blur: 4.0,
    );
    // 中层青蓝光波
    drawWave(
      color: const Color(0xFF42E8FF).withValues(alpha: 0.86),
      amp: baseAmp * 1.15,
      freq: 1.75,
      shift: 0.2,
      strokeW: 3.0,
      blur: 2.2,
    );
    // 中心粉紫光弦
    drawWave(
      color: const Color(0xFFFF7CE5).withValues(alpha: 0.70),
      amp: baseAmp * 0.92,
      freq: 1.5,
      shift: 2.8,
      strokeW: 2.2,
      blur: 1.4,
    );
    // 最表层锋利纯白高光主弦
    drawWave(
      color: Colors.white.withValues(alpha: 0.96),
      amp: baseAmp * 0.60,
      freq: 1.2,
      shift: 0.0,
      strokeW: 1.55,
      blur: 0.0,
    );
  }

  @override
  bool shouldRepaint(covariant _FluidWaveOrbPainter oldDelegate) {
    return oldDelegate.phase != phase || oldDelegate.isPlaying != isPlaying;
  }
}

/// 动态封面渲染引擎（Dynamic Motion Artwork）：
/// - 支持动图 bytes（GIF/APNG/WebP 原生循环播放）
/// - 对静态高清封面施加播放态缓慢 Ken Burns 呼吸微推拉与极光雾纱漂移
/// - 对无实图渐变封面渲染 Apple Music 风格 4 球液态色晕流动融合
class DynamicMotionArtwork extends StatefulWidget {
  final AlbumModel album;
  final bool isPlaying;
  final ArtworkCacheManager? cacheManager;

  const DynamicMotionArtwork({
    super.key,
    required this.album,
    required this.isPlaying,
    this.cacheManager,
  });

  @override
  State<DynamicMotionArtwork> createState() => _DynamicMotionArtworkState();
}

class _DynamicMotionArtworkState extends State<DynamicMotionArtwork>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motionCtrl;
  Uint8List? _resolvedBytes;
  String? _activeKey;

  @override
  void initState() {
    super.initState();
    _motionCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    if (widget.isPlaying) {
      _motionCtrl.repeat();
    }
    _syncOrLoadArtwork();
  }

  @override
  void didUpdateWidget(covariant DynamicMotionArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_motionCtrl.isAnimating) {
      _motionCtrl.repeat();
    } else if (!widget.isPlaying && _motionCtrl.isAnimating) {
      _motionCtrl.stop();
    }
    final newKey = ArtworkCacheManager.cacheKeyForAlbum(widget.album);
    if (newKey != _activeKey ||
        !identical(oldWidget.album.artworkBytes, widget.album.artworkBytes)) {
      _syncOrLoadArtwork();
    }
  }

  void _syncOrLoadArtwork() {
    final manager = widget.cacheManager ?? ArtworkCacheManager.instance;
    _activeKey = ArtworkCacheManager.cacheKeyForAlbum(widget.album);
    final immediate = manager.peekMemoryForAlbum(widget.album);
    if (immediate != null && immediate.isNotEmpty) {
      _resolvedBytes = immediate;
      return;
    }
    _resolvedBytes = null;
    final expectedKey = _activeKey;
    if (expectedKey == null) return;
    manager.resolveAlbumArtwork(widget.album).then((loaded) {
      if (!mounted || _activeKey != expectedKey) return;
      if (loaded != null && loaded.isNotEmpty) {
        setState(() => _resolvedBytes = loaded);
      }
    });
  }

  @override
  void dispose() {
    _motionCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final album = widget.album;
    final bytes = _resolvedBytes;

    return AnimatedBuilder(
      animation: _motionCtrl,
      builder: (context, _) {
        final t = _motionCtrl.value * 2 * math.pi;
        final kbScale = widget.isPlaying ? (1.04 + 0.045 * math.sin(t)) : 1.0;
        final kbX = widget.isPlaying ? 0.025 * math.sin(t * 0.7) : 0.0;
        final kbY = widget.isPlaying ? 0.020 * math.cos(t * 0.9) : 0.0;

        if (bytes != null && bytes.isNotEmpty) {
          return Stack(
            fit: StackFit.expand,
            children: [
              Transform.scale(
                scale: kbScale,
                alignment: Alignment(kbX * 10, kbY * 10),
                child: Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
              // 极克制的流动极光氛围薄纱，增强动态景深
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(
                        0.4 * math.sin(t),
                        -0.3 + 0.3 * math.cos(t * 0.8),
                      ),
                      radius: 0.95,
                      colors: [
                        album.coverPrimary.withValues(alpha: 0.22),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        // 无实图时：4 球液态极光动态封面（Apple Music Living Artwork 质感）
        return CustomPaint(
          painter: _LivingMeshArtworkPainter(
            primary: album.coverPrimary,
            secondary: album.coverSecondary,
            phase: t,
          ),
        );
      },
    );
  }
}

class _LivingMeshArtworkPainter extends CustomPainter {
  final Color primary;
  final Color secondary;
  final double phase;

  const _LivingMeshArtworkPainter({
    required this.primary,
    required this.secondary,
    required this.phase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final darkBase = Color.lerp(primary, const Color(0xFF06070B), 0.72) ??
        const Color(0xFF06070B);
    canvas.drawRect(rect, Paint()..color = darkBase);

    final hslP = HSLColor.fromColor(primary);
    final orb3 = hslP.withHue((hslP.hue + 48) % 360).withLightness(0.56).toColor();
    final orb4 = hslP.withHue((hslP.hue + 210) % 360).withLightness(0.48).toColor();

    void drawOrb(Offset center, double r, Color color, double alpha) {
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }

    final w = size.width;
    final h = size.height;
    final maxR = math.max(w, h) * 0.68;

    drawOrb(
      Offset(
        w * (0.28 + 0.18 * math.sin(phase)),
        h * (0.30 + 0.16 * math.cos(phase * 0.9)),
      ),
      maxR,
      primary,
      0.82,
    );
    drawOrb(
      Offset(
        w * (0.74 + 0.15 * math.cos(phase * 1.1)),
        h * (0.64 + 0.18 * math.sin(phase * 0.8)),
      ),
      maxR * 0.92,
      secondary,
      0.78,
    );
    drawOrb(
      Offset(
        w * (0.68 + 0.20 * math.sin(phase * 0.7 + 1.8)),
        h * (0.24 + 0.14 * math.cos(phase + 1.1)),
      ),
      maxR * 0.78,
      orb3,
      0.56,
    );
    drawOrb(
      Offset(
        w * (0.32 + 0.16 * math.cos(phase * 0.6 + 2.4)),
        h * (0.76 + 0.14 * math.sin(phase * 1.2 + 0.5)),
      ),
      maxR * 0.72,
      orb4,
      0.46,
    );

    // 中央轻柔唱片微光环（极克制）
    final c = Offset(w / 2, h * 0.44);
    canvas.drawCircle(
      c,
      math.min(w, h) * 0.28,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: 0.12),
    );
  }

  @override
  bool shouldRepaint(covariant _LivingMeshArtworkPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.primary != primary ||
        oldDelegate.secondary != secondary;
  }
}

class _GlassThumbnailArtwork extends StatefulWidget {
  final AlbumModel album;
  final double size;
  final ArtworkCacheManager cacheManager;

  const _GlassThumbnailArtwork({
    required this.album,
    required this.size,
    required this.cacheManager,
  });

  @override
  State<_GlassThumbnailArtwork> createState() => _GlassThumbnailArtworkState();
}

class _GlassThumbnailArtworkState extends State<_GlassThumbnailArtwork> {
  Uint8List? _bytes;
  String? _key;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _GlassThumbnailArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (ArtworkCacheManager.cacheKeyForAlbum(widget.album) != _key) {
      _load();
    }
  }

  void _load() {
    _key = ArtworkCacheManager.cacheKeyForAlbum(widget.album);
    final mem = widget.cacheManager.peekMemoryForAlbum(widget.album);
    if (mem != null && mem.isNotEmpty) {
      _bytes = mem;
      return;
    }
    _bytes = null;
    final expected = _key;
    if (expected == null) return;
    widget.cacheManager.resolveAlbumArtwork(widget.album).then((loaded) {
      if (!mounted || _key != expected) return;
      if (loaded != null && loaded.isNotEmpty) {
        setState(() => _bytes = loaded);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_bytes != null && _bytes!.isNotEmpty) {
      return Image.memory(
        _bytes!,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [widget.album.coverPrimary, widget.album.coverSecondary],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          size: widget.size * 0.48,
          color: Colors.white.withValues(alpha: 0.92),
        ),
      ),
    );
  }
}

class _EmptyNoteBadge extends StatelessWidget {
  const _EmptyNoteBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFF8AA1), Color(0xFFFF5C7C)],
        ),
      ),
      child: const Center(
        child: Icon(Icons.music_note_rounded, color: Colors.white, size: 26),
      ),
    );
  }
}
