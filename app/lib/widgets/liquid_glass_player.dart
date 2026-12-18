import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show FontFeature, ImageFilter;
import 'package:flutter/material.dart';
import '../core/artwork/artwork_cache_manager.dart';
import '../core/models/audio_models.dart';
import '../core/skin/skin_model.dart';

/// UltraPod-Lite 原创「声学光学舱（Acoustic Glass Capsule）」播放器：
/// - 克制工业圆角（Squircle 22px）+ 烟熏/冰瓷磨砂玻璃（无彩虹色散泡泡）
/// - 左：播放时右侧微露旋转黑胶边缘的圆角封面（点按进专辑页）
/// - 中：左对齐利落排印 + 跟随 SkinModel accent 的刻度细线进度条（点按进播放页/退出全屏）
/// - 右：原创 `AcousticPulseDial`（外圈实时进度环 + 内核极简律动/播放符号，点按播停）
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
    this.height = 72,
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
    final cornerRadius = height >= 78 ? 24.0 : 20.0;
    final radius = BorderRadius.circular(cornerRadius);
    final artSize = height - 20;
    final dialSize = height - 22;
    final clampedProg = progress.clamp(0.0, 1.0);

    final fgPrimary = isLight ? skin.primaryText : const Color(0xFFF6F7FA);
    final fgSecondary = isLight
        ? skin.secondaryText
        : const Color(0xFFD0D5DF).withValues(alpha: 0.72);
    final glassTop = isLight
        ? Colors.white.withValues(alpha: 0.76)
        : skin.statusBarBg.withValues(alpha: 0.62);
    final glassBottom = isLight
        ? skin.statusBarBg.withValues(alpha: 0.62)
        : skin.screenBezel.withValues(alpha: 0.68);
    final borderColor = isLight
        ? skin.primaryText.withValues(alpha: 0.10)
        : Colors.white.withValues(alpha: 0.16);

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
                color: Colors.black.withValues(alpha: isLight ? 0.10 : 0.42),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11),
                decoration: BoxDecoration(
                  borderRadius: radius,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [glassTop, glassBottom],
                  ),
                  border: Border.all(color: borderColor, width: 0.9),
                ),
                child: Row(
                  children: [
                    // 左侧：带复古黑胶微露签名的动态小封面（点按进专辑页）
                    MouseRegion(
                      cursor: onTapArtwork != null
                          ? SystemMouseCursors.click
                          : MouseCursor.defer,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onTapArtwork,
                        child: _MiniVinylSleeve(
                          album: album,
                          size: artSize,
                          isPlaying: isPlaying,
                          accent: skin.accent,
                          cacheManager:
                              cacheManager ?? ArtworkCacheManager.instance,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    // 中间：左对齐现代工业排印 + 皮肤强调色刻度进度条
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title.isEmpty ? '无曲目' : title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: fgPrimary,
                              fontSize: height >= 78 ? 13.5 : 12.2,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.1,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 1.5),
                          Text(
                            subtitle.isEmpty
                                ? (isPlaying ? '正在播放' : '点击右侧拨盘播放')
                                : subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: fgSecondary,
                              fontSize: height >= 78 ? 10.2 : 9.5,
                              fontWeight: FontWeight.w500,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 7),
                          // 细线刻度进度轨 + 定位圆点光标
                          SizedBox(
                            height: 6,
                            width: double.infinity,
                            child: CustomPaint(
                              painter: _AcousticTrackPainter(
                                progress: clampedProg,
                                activeColor: skin.accent,
                                inactiveColor: fgPrimary.withValues(
                                  alpha: isLight ? 0.16 : 0.22,
                                ),
                                thumbColor: fgPrimary,
                              ),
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
                                  fontSize: 8.6,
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
                                  fontSize: 8.6,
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
                    // 右侧：UltraPod 原创声学进度拨盘（外环实时进度弧 + 内核极简律动/播放符）
                    MouseRegion(
                      cursor: onTapOrb != null
                          ? SystemMouseCursors.click
                          : MouseCursor.defer,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onTapOrb,
                        child: AcousticPulseDial(
                          size: dialSize,
                          progress: clampedProg,
                          isPlaying: isPlaying,
                          skin: skin,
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
    );
  }
}

/// 兼容旧引用别名
typedef FluidWaveOrb = AcousticPulseDial;

/// UltraPod-Lite 原创左侧封面组件：播放时从封面右侧微露一弯精致黑胶边缘
class _MiniVinylSleeve extends StatelessWidget {
  final AlbumModel? album;
  final double size;
  final bool isPlaying;
  final Color accent;
  final ArtworkCacheManager cacheManager;

  const _MiniVinylSleeve({
    required this.album,
    required this.size,
    required this.isPlaying,
    required this.accent,
    required this.cacheManager,
  });

  @override
  Widget build(BuildContext context) {
    final extraW = size * 0.14;
    return SizedBox(
      width: size + extraW,
      height: size,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          // 播放时优雅微露的黑胶边缘
          AnimatedPositioned(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            left: isPlaying ? extraW : 2,
            child: Container(
              width: size * 0.92,
              height: size * 0.92,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF14151A),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.18),
                  width: 0.7,
                ),
              ),
              child: Center(
                child: Container(
                  width: size * 0.24,
                  height: size * 0.24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ),
          ),
          // 前景正方形封套
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: const Color(0xFF12141A),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.18),
                width: 0.7,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: album != null
                ? _GlassThumbnailArtwork(
                    album: album!,
                    size: size,
                    cacheManager: cacheManager,
                  )
                : _EmptyNoteBadge(accent: accent),
          ),
        ],
      ),
    );
  }
}

/// 纤细声学刻度进度条（带微刻度底线、强调色填充条与清晰定位圆点）
class _AcousticTrackPainter extends CustomPainter {
  final double progress;
  final Color activeColor;
  final Color inactiveColor;
  final Color thumbColor;

  const _AcousticTrackPainter({
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
    required this.thumbColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final trackW = size.width;
    const strokeH = 2.4;

    // 底层静音轨
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, cy - strokeH / 2, trackW, strokeH),
        const Radius.circular(2),
      ),
      Paint()..color = inactiveColor,
    );

    // 极克制的等分刻度点（赋予仪器精密感）
    final tickPaint = Paint()
      ..color = inactiveColor.withValues(alpha: (inactiveColor.a * 1.4).clamp(0.0, 0.5))
      ..strokeWidth = 0.8;
    for (var i = 1; i < 4; i++) {
      final tx = trackW * (i / 4);
      canvas.drawLine(Offset(tx, cy - 2.6), Offset(tx, cy + 2.6), tickPaint);
    }

    // 进度填充
    final fillX = (trackW * progress).clamp(0.0, trackW);
    if (fillX > 0.5) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, cy - strokeH / 2, fillX, strokeH),
          const Radius.circular(2),
        ),
        Paint()..color = activeColor,
      );
    }

    // 定位小圆点光标
    canvas.drawCircle(
      Offset(fillX.clamp(2.8, trackW - 2.8), cy),
      2.8,
      Paint()..color = thumbColor,
    );
  }

  @override
  bool shouldRepaint(covariant _AcousticTrackPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.inactiveColor != inactiveColor ||
        oldDelegate.thumbColor != thumbColor;
  }
}

/// UltraPod-Lite 原创声学脉冲拨盘（外环实时进度弧 + 极简 3 柱微律动 / 播放三角）
/// 融合了实体 Click Wheel 几何比例与现代极简音频仪表语义，告别通用发光球
class AcousticPulseDial extends StatefulWidget {
  final double size;
  final double progress;
  final bool isPlaying;
  final SkinModel skin;

  const AcousticPulseDial({
    super.key,
    required this.size,
    required this.progress,
    required this.isPlaying,
    required this.skin,
  });

  @override
  State<AcousticPulseDial> createState() => _AcousticPulseDialState();
}

class _AcousticPulseDialState extends State<AcousticPulseDial>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (widget.isPlaying) {
      _ctrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant AcousticPulseDial oldWidget) {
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
    final isLight = widget.skin.screenBg.computeLuminance() > 0.5;
    final dialBg = isLight
        ? Colors.white.withValues(alpha: 0.85)
        : widget.skin.wheelCenter;
    final fg = isLight ? widget.skin.primaryText : const Color(0xFFF6F7FA);

    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: dialBg,
        border: Border.all(
          color: isLight
              ? widget.skin.divider
              : Colors.white.withValues(alpha: 0.14),
          width: 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isLight ? 0.08 : 0.34),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          return CustomPaint(
            painter: _AcousticPulseDialPainter(
              progress: widget.progress,
              phase: widget.isPlaying ? _ctrl.value * 2 * math.pi : 0.0,
              isPlaying: widget.isPlaying,
              accent: widget.skin.accent,
              foreground: fg,
              trackColor: fg.withValues(alpha: isLight ? 0.14 : 0.16),
            ),
          );
        },
      ),
    );
  }
}

class _AcousticPulseDialPainter extends CustomPainter {
  final double progress;
  final double phase;
  final bool isPlaying;
  final Color accent;
  final Color foreground;
  final Color trackColor;

  const _AcousticPulseDialPainter({
    required this.progress,
    required this.phase,
    required this.isPlaying,
    required this.accent,
    required this.foreground,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 4.0;

    // 外圈极细底轨环
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = trackColor,
    );

    // 外圈实时播放进度弧（以 12 点方向起始顺时针展开）
    if (progress > 0.005) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        -math.pi / 2,
        2 * math.pi * progress.clamp(0.0, 1.0),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..color = accent,
      );
    }

    if (isPlaying) {
      // 播放态：极简 3 柱强调色声波律动
      const baseH = [0.19, 0.30, 0.21];
      const shifts = [0.0, 1.9, 3.7];
      final gap = size.width * 0.115;
      final sw = (size.width * 0.052).clamp(2.0, 2.8);
      for (var i = 0; i < 3; i++) {
        final amp = 0.55 + 0.45 * (0.5 + 0.5 * math.sin(phase * 1.5 + shifts[i]));
        final h = size.height * baseH[i] * amp;
        final x = c.dx + (i - 1) * gap;
        canvas.drawLine(
          Offset(x, c.dy - h / 2),
          Offset(x, c.dy + h / 2),
          Paint()
            ..color = i == 1 ? accent : foreground
            ..strokeWidth = sw
            ..strokeCap = StrokeCap.round,
        );
      }
    } else {
      // 暂停态：利落居中的极简圆角播放三角符
      final triR = size.width * 0.155;
      final dx = triR * 0.18;
      final path = Path()
        ..moveTo(c.dx - triR * 0.65 + dx, c.dy - triR * 0.85)
        ..lineTo(c.dx + triR * 0.95 + dx, c.dy)
        ..lineTo(c.dx - triR * 0.65 + dx, c.dy + triR * 0.85)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..color = foreground
          ..style = PaintingStyle.fill
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AcousticPulseDialPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.phase != phase ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.accent != accent ||
        oldDelegate.foreground != foreground;
  }
}

/// 动态封面渲染引擎（UltraPod-Lite 原创「极光黑胶声纹光场」）：
/// - 支持动图 bytes（GIF/APNG/WebP 原生循环播放）
/// - 静态高清封面在播放态施加慢速 Ken Burns 呼吸微推拉 + 柔光黑胶同心细纹
/// - 无实图渐变封面呈现融合专辑主色的极光光场 + 旋转黑胶沟槽反光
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
      duration: const Duration(seconds: 16),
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
        final kbScale = widget.isPlaying ? (1.03 + 0.045 * math.sin(t)) : 1.0;
        final kbX = widget.isPlaying ? 0.02 * math.sin(t * 0.7) : 0.0;
        final kbY = widget.isPlaying ? 0.018 * math.cos(t * 0.9) : 0.0;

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
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(
                        0.3 * math.sin(t),
                        -0.25 + 0.2 * math.cos(t * 0.8),
                      ),
                      radius: 0.9,
                      colors: [
                        album.coverPrimary.withValues(alpha: 0.16),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        return CustomPaint(
          painter: _VinylAuroraArtworkPainter(
            primary: album.coverPrimary,
            secondary: album.coverSecondary,
            phase: t,
            isPlaying: widget.isPlaying,
          ),
        );
      },
    );
  }
}

/// UltraPod-Lite 原创动态背景：极光渐变 + 柔和旋转黑胶同心细纹与扫光扇区
class _VinylAuroraArtworkPainter extends CustomPainter {
  final Color primary;
  final Color secondary;
  final double phase;
  final bool isPlaying;

  const _VinylAuroraArtworkPainter({
    required this.primary,
    required this.secondary,
    required this.phase,
    required this.isPlaying,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final darkBase = Color.lerp(primary, const Color(0xFF07080D), 0.76) ??
        const Color(0xFF07080D);
    canvas.drawRect(rect, Paint()..color = darkBase);

    final w = size.width;
    final h = size.height;
    final maxR = math.max(w, h) * 0.72;

    void glow(Offset c, double r, Color col, double a) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [col.withValues(alpha: a), col.withValues(alpha: 0.0)],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    // 随专辑主色缓慢呼吸漂移的双层极光光晕
    glow(
      Offset(w * (0.28 + 0.14 * math.sin(phase)), h * (0.28 + 0.12 * math.cos(phase * 0.9))),
      maxR,
      primary,
      0.72,
    );
    glow(
      Offset(w * (0.74 + 0.12 * math.cos(phase * 1.1)), h * (0.66 + 0.14 * math.sin(phase * 0.8))),
      maxR * 0.9,
      secondary,
      0.66,
    );

    // 专属签名：极淡优雅的黑胶同心沟槽与慢速扫光扇区
    final center = Offset(w / 2, h * 0.44);
    final baseR = math.min(w, h) * 0.44;
    final groovePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75;
    for (var frac = 0.28; frac <= 1.18; frac += 0.11) {
      groovePaint.color = Colors.white.withValues(alpha: frac <= 0.84 ? 0.08 : 0.04);
      canvas.drawCircle(center, baseR * frac, groovePaint);
    }

    // 随播放缓慢旋转的细腻反光扇区
    if (isPlaying) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(phase);
      final discRect = Rect.fromCircle(center: Offset.zero, radius: baseR * 0.96);
      canvas.drawCircle(
        Offset.zero,
        baseR * 0.96,
        Paint()
          ..shader = SweepGradient(
            colors: [
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: 0.10),
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: 0.07),
              Colors.white.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.14, 0.28, 0.62, 1.0],
          ).createShader(discRect),
      );
      canvas.restore();
    }

    // 极简唱片中心圆心环
    canvas.drawCircle(
      center,
      baseR * 0.11,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.26),
    );
  }

  @override
  bool shouldRepaint(covariant _VinylAuroraArtworkPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.primary != primary ||
        oldDelegate.secondary != secondary ||
        oldDelegate.isPlaying != isPlaying;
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
        child: Container(
          width: widget.size * 0.28,
          height: widget.size * 0.28,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.78),
              width: 1.8,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyNoteBadge extends StatelessWidget {
  final Color accent;
  const _EmptyNoteBadge({required this.accent});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.16),
      ),
      child: Center(
        child: Icon(Icons.music_note_rounded, color: accent, size: 22),
      ),
    );
  }
}
