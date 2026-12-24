import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show FontFeature, ImageFilter;
import 'package:flutter/material.dart';
import '../core/artwork/artwork_cache_manager.dart';
import '../core/artwork/motion_artwork_manager.dart';
import '../core/models/audio_models.dart';
import '../core/skin/skin_model.dart';
import 'motion_image_file_stub.dart'
    if (dart.library.io) 'motion_image_file_io.dart' as local_img;
import 'motion_video_cover.dart';

/// UltraPod-Lite 原创「光学染色玻璃舱（Chromatic Optical Glass Capsule）」播放器：
/// - 精密厚玻璃曲面边缘折射与镜面高光（纯净冷暖白 + 专辑主色微染，零彩虹色散抄袭）
/// - 玻璃腔体随当前专辑主/副色情绪染色透光，呼应底部环境光晕
/// - 左：纯净镶嵌式 Squircle 封面（点按进专辑页）
/// - 中：宽松利落的现代排印 + 丝滑渐变发光进度槽（点按进播放页/退出全屏）
/// - 右：`AcousticPulseDial` 玻璃圆形拨钮 + 单色/专辑色发光声波丝带（暂停态优雅收束并浮现播放三角，点按播停）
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
    final isLarge = height >= 80;
    final cornerRadius = height * 0.44;
    final radius = BorderRadius.circular(cornerRadius);
    final artSize = height - (isLarge ? 24.0 : 22.0);
    final dialSize = height - (isLarge ? 22.0 : 20.0);
    final clampedProg = progress.clamp(0.0, 1.0);

    final effectivePalette = album != null
        ? (cacheManager ?? ArtworkCacheManager.instance)
            .peekPaletteForAlbum(album!)
        : null;
    final tintPrimary = effectivePalette?.primary ?? skin.accent;
    final tintSecondary = effectivePalette?.secondary ?? skin.highlightBg;
    final glowAccent =
        Color.lerp(tintPrimary, skin.accent, 0.42) ?? skin.accent;
    final fgPrimary = isLight ? skin.primaryText : const Color(0xFFF8F9FC);
    final fgSecondary = isLight
        ? skin.secondaryText.withValues(alpha: 0.90)
        : const Color(0xFFE4E8F2).withValues(alpha: 0.72);

    // 情绪染色透光内底：通透玻璃质感 + 柔和专辑色彩晕染
    final glassFillColors = isLight
        ? [
            Color.lerp(Colors.white, tintPrimary, 0.14)!
                .withValues(alpha: 0.62),
            Colors.white.withValues(alpha: 0.50),
            Color.lerp(Colors.white, tintSecondary, 0.16)!
                .withValues(alpha: 0.58),
          ]
        : [
            Color.lerp(skin.statusBarBg, tintPrimary, 0.34)!
                .withValues(alpha: 0.46),
            Color.lerp(skin.screenBg, tintPrimary, 0.16)!
                .withValues(alpha: 0.30),
            Color.lerp(skin.screenBezel, tintSecondary, 0.32)!
                .withValues(alpha: 0.48),
          ];

    final progressStart =
        Color.lerp(glowAccent, Colors.white, isLight ? 0.0 : 0.10) ?? glowAccent;
    final progressEnd =
        Color.lerp(tintPrimary, Colors.white, isLight ? 0.18 : 0.58) ??
            Colors.white;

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
              // 宽柔悬浮主投影
              BoxShadow(
                color: Colors.black.withValues(alpha: isLight ? 0.10 : 0.46),
                blurRadius: 28,
                offset: const Offset(0, 12),
                spreadRadius: -2,
              ),
              // 情绪染色底面辉光
              BoxShadow(
                color: tintPrimary.withValues(alpha: isLight ? 0.14 : 0.24),
                blurRadius: 24,
                offset: const Offset(0, 6),
                spreadRadius: -6,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: CustomPaint(
                foregroundPainter: _OpticalGlassRimPainter(
                  cornerRadius: cornerRadius,
                  tintPrimary: tintPrimary,
                  tintSecondary: tintSecondary,
                  isLight: isLight,
                ),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: isLarge ? 13 : 11,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: glassFillColors,
                    ),
                  ),
                  child: Row(
                    children: [
                      // 左侧：纯净圆角 Squircle 封面（点按进专辑页）
                      MouseRegion(
                        cursor: onTapArtwork != null
                            ? SystemMouseCursors.click
                            : MouseCursor.defer,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onTapArtwork,
                          child: _GlassFramedArtwork(
                            album: album,
                            size: artSize,
                            cornerRadius: isLarge ? 17 : 14,
                            accent: glowAccent,
                            isLight: isLight,
                            cacheManager:
                                cacheManager ?? ArtworkCacheManager.instance,
                          ),
                        ),
                      ),
                      SizedBox(width: isLarge ? 14 : 12),
                      // 中间：宽松舒展的现代排印 + 纯净发光渐变进度槽
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Expanded(
                                  child: Text(
                                    title.isEmpty ? '无曲目' : title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: fgPrimary,
                                      fontSize: isLarge ? 15.0 : 13.4,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.15,
                                      height: 1.15,
                                    ),
                                  ),
                                ),
                                if (!isLarge) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    _fmtShort(position),
                                    style: TextStyle(
                                      color: fgSecondary,
                                      fontSize: 9.8,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            SizedBox(height: isLarge ? 2.5 : 2.0),
                            Text(
                              subtitle.isEmpty
                                  ? (isPlaying ? '正在播放' : '开始播放')
                                  : subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: fgSecondary,
                                fontSize: isLarge ? 11.2 : 10.2,
                                fontWeight: FontWeight.w500,
                                height: 1.15,
                              ),
                            ),
                            SizedBox(height: isLarge ? 9.0 : 8.0),
                            // 无毛刺纯净发光渐变进度槽
                            SizedBox(
                              height: isLarge ? 7.0 : 6.0,
                              width: double.infinity,
                              child: CustomPaint(
                                painter: _LuminousTrackPainter(
                                  progress: clampedProg,
                                  trackColor: fgPrimary.withValues(
                                    alpha: isLight ? 0.14 : 0.18,
                                  ),
                                  startColor: progressStart,
                                  endColor: progressEnd,
                                  dotColor: isLight
                                      ? glowAccent
                                      : Colors.white,
                                ),
                              ),
                            ),
                            if (isLarge) ...[
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    _fmtShort(position),
                                    style: TextStyle(
                                      color: fgSecondary,
                                      fontSize: 9.4,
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
                                      fontSize: 9.4,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      SizedBox(width: isLarge ? 14 : 12),
                      // 右侧：原创玻璃圆形拨钮 + 单色/专辑色发光声波丝带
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
                            tintPrimary: tintPrimary,
                            tintSecondary: tintSecondary,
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

/// 兼容旧引用别名
typedef FluidWaveOrb = AcousticPulseDial;

/// 光学厚玻璃外沿菲涅尔折射描边画笔：
/// 在圆角曲面两端模拟真实玻璃壁厚度、顶部柔和镜面高光与底部专辑色内反射（无彩虹色散）
class _OpticalGlassRimPainter extends CustomPainter {
  final double cornerRadius;
  final Color tintPrimary;
  final Color tintSecondary;
  final bool isLight;

  const _OpticalGlassRimPainter({
    required this.cornerRadius,
    required this.tintPrimary,
    required this.tintSecondary,
    required this.isLight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular(cornerRadius),
    );

    canvas.save();
    canvas.clipRRect(rrect);

    // 1. 顶部柔和镜面透光层（赋予饱满拱面厚度）
    final topGlossRect = Rect.fromLTWH(0, 0, size.width, size.height * 0.46);
    canvas.drawRect(
      topGlossRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: isLight ? 0.42 : 0.19),
            Colors.white.withValues(alpha: isLight ? 0.08 : 0.03),
            Colors.transparent,
          ],
          stops: const [0.0, 0.42, 1.0],
        ).createShader(topGlossRect),
    );

    // 2. 底部内折射专辑色反光弧（微弱温润）
    final bottomRefractRect = Rect.fromLTWH(
      0,
      size.height * 0.62,
      size.width,
      size.height * 0.38,
    );
    canvas.drawRect(
      bottomRefractRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            Color.lerp(tintSecondary, Colors.white, isLight ? 0.55 : 0.25)!
                .withValues(alpha: isLight ? 0.20 : 0.16),
            Colors.transparent,
          ],
        ).createShader(bottomRefractRect),
    );

    // 3. 左右曲面玻璃壁内厚折射柔晕（仅纯净冷暖白 + 极淡专辑色）
    final leftArcRect = Rect.fromLTWH(
      0,
      0,
      cornerRadius * 1.45,
      size.height,
    );
    canvas.drawRect(
      leftArcRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-1.05, 0.0),
          radius: 1.0,
          colors: [
            Colors.white.withValues(alpha: isLight ? 0.48 : 0.22),
            tintPrimary.withValues(alpha: isLight ? 0.10 : 0.08),
            Colors.transparent,
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(leftArcRect),
    );

    final rightArcRect = Rect.fromLTWH(
      size.width - cornerRadius * 1.45,
      0,
      cornerRadius * 1.45,
      size.height,
    );
    canvas.drawRect(
      rightArcRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(1.05, 0.0),
          radius: 1.0,
          colors: [
            Colors.white.withValues(alpha: isLight ? 0.44 : 0.20),
            tintSecondary.withValues(alpha: isLight ? 0.10 : 0.08),
            Colors.transparent,
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(rightArcRect),
    );

    // 4. 柔焦厚玻璃内壁环
    canvas.drawRRect(
      rrect.deflate(1.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0)
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: isLight ? 0.65 : 0.34),
            Colors.white.withValues(alpha: isLight ? 0.12 : 0.04),
            Color.lerp(tintPrimary, Colors.white, 0.45)!
                .withValues(alpha: isLight ? 0.34 : 0.26),
          ],
          stops: const [0.0, 0.50, 1.0],
        ).createShader(rect),
    );

    canvas.restore();

    // 5. 最外层锐利光学切边
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.05
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: isLight ? 0.85 : 0.50),
            Color.lerp(tintPrimary, Colors.white, 0.65)!
                .withValues(alpha: isLight ? 0.28 : 0.18),
            Color.lerp(tintSecondary, Colors.white, 0.55)!
                .withValues(alpha: isLight ? 0.48 : 0.34),
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _OpticalGlassRimPainter oldDelegate) {
    return oldDelegate.cornerRadius != cornerRadius ||
        oldDelegate.tintPrimary != tintPrimary ||
        oldDelegate.tintSecondary != tintSecondary ||
        oldDelegate.isLight != isLight;
  }
}

/// 左侧纯净镶嵌式 Squircle 封面（取消拥挤黑胶外露，释放呼吸空间）
class _GlassFramedArtwork extends StatelessWidget {
  final AlbumModel? album;
  final double size;
  final double cornerRadius;
  final Color accent;
  final bool isLight;
  final ArtworkCacheManager cacheManager;

  const _GlassFramedArtwork({
    required this.album,
    required this.size,
    required this.cornerRadius,
    required this.accent,
    required this.isLight,
    required this.cacheManager,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(cornerRadius);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: (album?.coverPrimary ?? Colors.black)
                .withValues(alpha: isLight ? 0.20 : 0.36),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: radius,
            child: album != null
                ? _GlassThumbnailArtwork(
                    album: album!,
                    size: size,
                    cacheManager: cacheManager,
                  )
                : _EmptyNoteBadge(accent: accent, isLight: isLight),
          ),
          // 轻微镜面封套边缘亮框
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: Colors.white.withValues(alpha: isLight ? 0.55 : 0.24),
                  width: 0.9,
                ),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: 0.16),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.14),
                  ],
                  stops: const [0.0, 0.45, 1.0],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 纯净无毛刺的圆角发光渐变进度槽
class _LuminousTrackPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color startColor;
  final Color endColor;
  final Color dotColor;

  const _LuminousTrackPainter({
    required this.progress,
    required this.trackColor,
    required this.startColor,
    required this.endColor,
    required this.dotColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final w = size.width;
    const h = 3.0;

    // 柔和半透明玻璃底轨
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, cy - h / 2, w, h),
        const Radius.circular(2),
      ),
      Paint()..color = trackColor,
    );

    final fillW = (w * progress).clamp(0.0, w);
    if (fillW > 0.5) {
      final fillRect = Rect.fromLTWH(0, cy - h / 2, fillW, h);
      // 柔和辉光垫底
      canvas.drawRRect(
        RRect.fromRectAndRadius(fillRect, const Radius.circular(2)),
        Paint()
          ..shader = LinearGradient(
            colors: [
              startColor.withValues(alpha: 0.45),
              endColor.withValues(alpha: 0.55),
            ],
          ).createShader(fillRect)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
      );
      // 清晰渐变前景条
      canvas.drawRRect(
        RRect.fromRectAndRadius(fillRect, const Radius.circular(2)),
        Paint()
          ..shader = LinearGradient(
            colors: [startColor, endColor],
          ).createShader(fillRect),
      );
    }

    // 纤巧微光光标点
    final dotX = fillW.clamp(2.8, w - 2.8);
    canvas.drawCircle(
      Offset(dotX, cy),
      4.4,
      Paint()
        ..color = endColor.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    canvas.drawCircle(
      Offset(dotX, cy),
      2.6,
      Paint()..color = dotColor,
    );
  }

  @override
  bool shouldRepaint(covariant _LuminousTrackPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.startColor != startColor ||
        oldDelegate.endColor != endColor ||
        oldDelegate.dotColor != dotColor;
  }
}

/// UltraPod-Lite 原创玻璃声波丝带拨停核：
/// - 微凸通透光学玻璃圆盘 + 贴边极细实时进度光弧
/// - 播放态：盘内水平流淌双层「专辑色 → 柔白」发光声波丝带（告别 Siri 紫粉）
/// - 暂停态：丝带静谧收束为地平微光丝线，居中浮现极简圆角玻璃播放三角
class AcousticPulseDial extends StatefulWidget {
  final double size;
  final double progress;
  final bool isPlaying;
  final SkinModel skin;
  final Color? tintPrimary;
  final Color? tintSecondary;

  const AcousticPulseDial({
    super.key,
    required this.size,
    required this.progress,
    required this.isPlaying,
    required this.skin,
    this.tintPrimary,
    this.tintSecondary,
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
      duration: const Duration(milliseconds: 2200),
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
    final primary = widget.tintPrimary ?? widget.skin.accent;
    final secondary = widget.tintSecondary ?? widget.skin.highlightBg;
    final ribbonColor =
        Color.lerp(primary, widget.skin.accent, 0.36) ?? widget.skin.accent;
    final coreBgTop = isLight
        ? Color.lerp(Colors.white, primary, 0.16)!
        : Color.lerp(const Color(0xFF141620), primary, 0.28)!;
    final coreBgBottom = isLight
        ? Color.lerp(widget.skin.statusBarBg, secondary, 0.18)!
        : Color.lerp(const Color(0xFF0A0C12), secondary, 0.24)!;

    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isLight ? 0.12 : 0.44),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
          if (widget.isPlaying)
            BoxShadow(
              color: ribbonColor.withValues(alpha: isLight ? 0.24 : 0.34),
              blurRadius: 14,
              spreadRadius: -2,
            ),
        ],
      ),
      child: ClipOval(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-0.25, -0.35),
              radius: 1.05,
              colors: [coreBgTop, coreBgBottom],
            ),
          ),
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              return CustomPaint(
                painter: _GlassRibbonDialPainter(
                  progress: widget.progress.clamp(0.0, 1.0),
                  phase: widget.isPlaying ? _ctrl.value * 2 * math.pi : 0.0,
                  isPlaying: widget.isPlaying,
                  isLight: isLight,
                  ribbonColor: ribbonColor,
                  secondaryColor: secondary,
                  foreground: isLight
                      ? widget.skin.primaryText
                      : const Color(0xFFF8F9FC),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _GlassRibbonDialPainter extends CustomPainter {
  final double progress;
  final double phase;
  final bool isPlaying;
  final bool isLight;
  final Color ribbonColor;
  final Color secondaryColor;
  final Color foreground;

  const _GlassRibbonDialPainter({
    required this.progress,
    required this.phase,
    required this.isPlaying,
    required this.isLight,
    required this.ribbonColor,
    required this.secondaryColor,
    required this.foreground,
  });

  Path _wavePath(Size size, double ampFactor, double freq, double offset) {
    final path = Path();
    final cy = size.height / 2;
    const steps = 40;
    for (var i = 0; i <= steps; i++) {
      final nx = i / steps;
      final x = nx * size.width;
      // 柔和汉宁窗使丝带两端自然收拢融进玻璃球内壁
      final env = math.sin(nx * math.pi);
      final wave = math.sin(nx * math.pi * freq + phase + offset) * 0.68 +
          math.cos(nx * math.pi * (freq * 1.65) - phase * 1.3 + offset) * 0.32;
      final y = cy + wave * (size.height * ampFactor) * env * env;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    final rect = Offset.zero & size;

    // 1. 内腔微弱发光底晕
    canvas.drawCircle(
      c,
      r * 0.72,
      Paint()
        ..shader = RadialGradient(
          colors: [
            ribbonColor.withValues(
              alpha: isPlaying ? (isLight ? 0.24 : 0.34) : 0.12,
            ),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r * 0.72)),
    );

    // 2. 单色/专辑色发光声波丝带（播放态灵动流淌，暂停态静谧收束为地平微光丝）
    if (isPlaying) {
      final glowPath = _wavePath(size, 0.22, 2.3, 0.0);
      final midPath = _wavePath(size, 0.16, 2.8, 1.4);
      final corePath = _wavePath(size, 0.12, 2.5, 0.4);

      final ribbonShader = LinearGradient(
        colors: [
          ribbonColor.withValues(alpha: 0.0),
          ribbonColor,
          Color.lerp(secondaryColor, Colors.white, 0.55)!,
          Colors.white,
          ribbonColor,
          ribbonColor.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.18, 0.38, 0.56, 0.82, 1.0],
      ).createShader(rect);

      // 宽柔光晕底层
      canvas.drawPath(
        glowPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6.5
          ..strokeCap = StrokeCap.round
          ..shader = ribbonShader
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5),
      );
      // 副层半透呼吸丝
      canvas.drawPath(
        midPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..color = Color.lerp(ribbonColor, Colors.white, isLight ? 0.1 : 0.45)!
              .withValues(alpha: isLight ? 0.55 : 0.72),
      );
      // 核心高亮光学波丝
      canvas.drawPath(
        corePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(
            colors: [
              Colors.white.withValues(alpha: 0.0),
              isLight ? ribbonColor : Colors.white.withValues(alpha: 0.96),
              isLight
                  ? Color.lerp(ribbonColor, foreground, 0.25)!
                  : Colors.white,
              Colors.white.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.24, 0.65, 1.0],
          ).createShader(rect),
      );
    } else {
      // 暂停态：极淡水平微光地平线 + 克制清晰的圆角播放三角
      final linePaint = Paint()
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: [
            ribbonColor.withValues(alpha: 0.0),
            ribbonColor.withValues(alpha: isLight ? 0.42 : 0.55),
            Colors.white.withValues(alpha: isLight ? 0.65 : 0.70),
            ribbonColor.withValues(alpha: isLight ? 0.42 : 0.55),
            ribbonColor.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.25, 0.5, 0.75, 1.0],
        ).createShader(rect);
      canvas.drawLine(
        Offset(size.width * 0.12, c.dy),
        Offset(size.width * 0.88, c.dy),
        linePaint,
      );

      // 中央极简圆角播放三角
      final triR = size.width * 0.175;
      final dx = triR * 0.18;
      final path = Path()
        ..moveTo(c.dx - triR * 0.66 + dx, c.dy - triR * 0.84)
        ..lineTo(c.dx + triR * 0.94 + dx, c.dy)
        ..lineTo(c.dx - triR * 0.66 + dx, c.dy + triR * 0.84)
        ..close();

      canvas.drawPath(
        path,
        Paint()
          ..color = ribbonColor.withValues(alpha: isLight ? 0.20 : 0.35)
          ..style = PaintingStyle.fill
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = foreground.withValues(alpha: 0.96)
          ..style = PaintingStyle.fill
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // 3. 球面顶部柔和玻璃镜面高光
    final glossRect = Rect.fromCenter(
      center: Offset(c.dx, c.dy * 0.52),
      width: size.width * 0.66,
      height: size.height * 0.36,
    );
    canvas.drawOval(
      glossRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: isLight ? 0.60 : 0.26),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(glossRect),
    );

    // 4. 贴边极细光学描边环 + 实时进度光弧
    canvas.drawCircle(
      c,
      r - 1.1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: isLight ? 0.85 : 0.44),
            Colors.white.withValues(alpha: 0.08),
            ribbonColor.withValues(alpha: isLight ? 0.32 : 0.28),
          ],
        ).createShader(rect),
    );

    if (progress > 0.005) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r - 2.0),
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..shader = SweepGradient(
            startAngle: -math.pi / 2,
            endAngle: 1.5 * math.pi,
            colors: [
              ribbonColor,
              Color.lerp(ribbonColor, Colors.white, isLight ? 0.15 : 0.55)!,
            ],
            transform: const GradientRotation(-math.pi / 2),
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GlassRibbonDialPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.phase != phase ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.isLight != isLight ||
        oldDelegate.ribbonColor != ribbonColor ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.foreground != foreground;
  }
}

/// 三层全覆盖动态封面渲染引擎（确保 100% 全部音乐都有呼吸流动的沉浸封面）：
/// - Tier 1 / Tier 2：官方 `editorialVideo` / 本地伴生 / 用户绑定循环视频（`MotionVideoCover`）或动图（GIF/APNG/WebP）
/// - Tier 3（Apple Music 经典构图兜底）：
///   * 有静态实图：大幅模糊流动同图环境底 + 清晰微景深主封面卡片与柔光扫掠
///   * 无实图：流动融合极光底 + 质感立体专辑封套海报（带专辑名/艺术家排印、微光扫掠与唱片弧纹）
class DynamicMotionArtwork extends StatefulWidget {
  final AlbumModel album;
  final bool isPlaying;
  final ArtworkCacheManager? cacheManager;
  final MotionArtworkManager? motionManager;
  final bool isFullScreen;

  const DynamicMotionArtwork({
    super.key,
    required this.album,
    required this.isPlaying,
    this.cacheManager,
    this.motionManager,
    this.isFullScreen = false,
  });

  @override
  State<DynamicMotionArtwork> createState() => _DynamicMotionArtworkState();
}

class _DynamicMotionArtworkState extends State<DynamicMotionArtwork>
    with SingleTickerProviderStateMixin {
  static final MotionArtworkManager _defaultManager = MotionArtworkManager();
  late final AnimationController _motionCtrl;
  Uint8List? _resolvedBytes;
  CoverFluidPalette? _resolvedPalette;
  String? _activeKey;

  @override
  void initState() {
    super.initState();
    _motionCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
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
    _resolvedPalette = manager.peekPaletteForAlbum(widget.album);
    final immediate = manager.peekMemoryForAlbum(widget.album);
    if (immediate != null && immediate.isNotEmpty) {
      _resolvedBytes = immediate;
    } else {
      _resolvedBytes = null;
    }
    final expectedKey = _activeKey;
    if (expectedKey == null) return;
    if (_resolvedBytes == null) {
      manager.resolveAlbumArtwork(widget.album).then((loaded) {
        if (!mounted || _activeKey != expectedKey) return;
        if (loaded != null && loaded.isNotEmpty) {
          setState(() => _resolvedBytes = loaded);
        }
      });
    }
    manager.resolvePaletteForAlbum(widget.album).then((palette) {
      if (!mounted || _activeKey != expectedKey) return;
      if (palette != _resolvedPalette) {
        setState(() => _resolvedPalette = palette);
      }
    });
  }

  @override
  void dispose() {
    _motionCtrl.dispose();
    super.dispose();
  }

  Widget _buildTier3Fallback(double t) {
    final album = widget.album;
    final bytes = _resolvedBytes;
    final palette = _resolvedPalette ?? CoverFluidPalette.fromAlbum(album);
    final kbScale = widget.isPlaying ? (1.02 + 0.04 * math.sin(t)) : 1.0;
    final kbX = widget.isPlaying ? 0.018 * math.sin(t * 0.7) : 0.0;
    final kbY = widget.isPlaying ? 0.016 * math.cos(t * 0.9) : 0.0;

    if (bytes != null && bytes.isNotEmpty) {
      // Apple Music 级全屏构图：大幅丝绒流体模糊背景 + 随封面真实色板流动的三色液态光场 + 播停呼吸缩放
      final deepTint = Color.lerp(palette.primary, const Color(0xFF0A0D14), 0.56) ??
          const Color(0xFF0A0D14);
      return Stack(
        fit: StackFit.expand,
        children: [
          // 底层：超高半径模糊的同图色场，完全化开原图边缘与杂乱细节
          ColoredBox(color: deepTint),
          Transform.scale(
            scale: 1.48 + (widget.isPlaying ? 0.08 * math.sin(t) : 0.0),
            alignment: Alignment(kbX * 6, kbY * 6),
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 56, sigmaY: 56),
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              ),
            ),
          ),
          // 随真实封面色板流动的液态三色弥散光
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(
                    0.48 * math.sin(t * 0.8),
                    -0.38 + 0.28 * math.cos(t * 0.7),
                  ),
                  radius: 1.15,
                  colors: [
                    palette.secondary.withValues(alpha: 0.34),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(
                    -0.44 * math.cos(t * 0.9),
                    0.52 + 0.22 * math.sin(t * 0.6),
                  ),
                  radius: 1.2,
                  colors: [
                    palette.primary.withValues(alpha: 0.40),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(
                    0.32 * math.cos(t * 0.65 + 1.4),
                    0.06 + 0.30 * math.sin(t * 0.85),
                  ),
                  radius: 0.95,
                  colors: [
                    palette.accent.withValues(alpha: 0.24),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          if (widget.isFullScreen)
            Align(
              alignment: const Alignment(0, -0.36),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final cardSize =
                      (constraints.maxWidth * 0.80).clamp(220.0, 326.0);
                  return AnimatedScale(
                    scale: widget.isPlaying ? 1.0 : 0.86,
                    duration: const Duration(milliseconds: 340),
                    curve: Curves.easeOutCubic,
                    child: Container(
                      width: cardSize,
                      height: cardSize,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: widget.isPlaying ? 0.38 : 0.28,
                            ),
                            blurRadius: widget.isPlaying ? 46 : 30,
                            offset: Offset(0, widget.isPlaying ? 24 : 16),
                            spreadRadius: -4,
                          ),
                          BoxShadow(
                            color: palette.primary.withValues(alpha: 0.34),
                            blurRadius: 34,
                            offset: const Offset(0, 12),
                            spreadRadius: -8,
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.memory(
                        bytes,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      ),
                    ),
                  );
                },
              ),
            )
          else
            Transform.scale(
              scale: kbScale,
              alignment: Alignment(kbX * 10, kbY * 10),
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              ),
            ),
        ],
      );
    }

    // 无实图时：流动极光背景 + Apple Music 风格质感专辑封套海报卡片（告别纯空渐变）
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(
          painter: _FlowingAuroraArtworkPainter(
            primary: album.coverPrimary,
            secondary: album.coverSecondary,
            phase: t,
            isPlaying: widget.isPlaying,
          ),
        ),
        if (widget.isFullScreen)
          Align(
            alignment: const Alignment(0, -0.26),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cardSize = (constraints.maxWidth * 0.72).clamp(180.0, 290.0);
                return Transform.scale(
                  scale: widget.isPlaying ? (1.0 + 0.025 * math.sin(t)) : 1.0,
                  child: _EditorialPosterCard(
                    album: album,
                    size: cardSize,
                    phase: t,
                    isPlaying: widget.isPlaying,
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildResolvedLayer(ResolvedMotionArtwork spec, Widget tier3) {
    if (spec.isVideo) {
      return MotionVideoCover(
        sourceUrl: spec.sourceUrl,
        sourcePath: spec.sourcePath,
        isPlaying: widget.isPlaying,
        fallback: tier3,
      );
    }
    if (spec.isAnimatedImage) {
      if (spec.memoryBytes != null && spec.memoryBytes!.isNotEmpty) {
        return Image.memory(
          spec.memoryBytes!,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) => tier3,
        );
      }
      if (spec.sourceUrl != null && spec.sourceUrl!.isNotEmpty) {
        return Image.network(
          spec.sourceUrl!,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) => tier3,
        );
      }
      if (spec.sourcePath != null && spec.sourcePath!.isNotEmpty) {
        return local_img.buildLocalMotionImage(spec.sourcePath!, tier3);
      }
    }
    return tier3;
  }

  @override
  Widget build(BuildContext context) {
    final manager = widget.motionManager;
    Widget content() {
      final spec = (manager ?? _defaultManager).resolve(widget.album);
      return AnimatedBuilder(
        animation: _motionCtrl,
        builder: (context, _) {
          final t = _motionCtrl.value * 2 * math.pi;
          final tier3 = _buildTier3Fallback(t);
          return _buildResolvedLayer(spec, tier3);
        },
      );
    }

    if (manager != null) {
      return ListenableBuilder(
        listenable: manager,
        builder: (context, _) => content(),
      );
    }
    return content();
  }
}

/// 无实图时的 Apple Music 风格质感专辑封套海报卡片（确保 100% 全部曲目具备立体主视觉）
class _EditorialPosterCard extends StatelessWidget {
  final AlbumModel album;
  final double size;
  final double phase;
  final bool isPlaying;

  const _EditorialPosterCard({
    required this.album,
    required this.size,
    required this.phase,
    required this.isPlaying,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(26);
    final warmTint =
        Color.lerp(album.coverPrimary, const Color(0xFFFFEFE3), 0.36) ??
            album.coverPrimary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.44),
            blurRadius: 36,
            offset: const Offset(0, 18),
            spreadRadius: -4,
          ),
          BoxShadow(
            color: album.coverPrimary.withValues(alpha: 0.36),
            blurRadius: 28,
            offset: const Offset(0, 8),
            spreadRadius: -8,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: _FlowingAuroraArtworkPainter(
                primary: warmTint,
                secondary: album.coverSecondary,
                phase: phase * 1.15 + 0.6,
                isPlaying: isPlaying,
              ),
            ),
            // 柔和玻璃斜向高光与边缘倒角
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.28),
                  width: 1.0,
                ),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: 0.20),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.26),
                  ],
                  stops: const [0.0, 0.48, 1.0],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    album.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      height: 1.12,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    album.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 电影级液态极光动态封面（去机械靶心环，保留极淡的唱片光晕弧与慢速柔焦扫光）
class _FlowingAuroraArtworkPainter extends CustomPainter {
  final Color primary;
  final Color secondary;
  final double phase;
  final bool isPlaying;

  const _FlowingAuroraArtworkPainter({
    required this.primary,
    required this.secondary,
    required this.phase,
    required this.isPlaying,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final warmLight =
        Color.lerp(primary, const Color(0xFFFFE5CF), 0.42) ?? primary;
    final baseColor = Color.lerp(primary, const Color(0xFF0A0D16), 0.56) ??
        const Color(0xFF0A0D16);
    canvas.drawRect(rect, Paint()..color = baseColor);

    final w = size.width;
    final h = size.height;
    final maxR = math.max(w, h) * 0.78;

    void orb(Offset c, double r, Color col, double a) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              col.withValues(alpha: a),
              col.withValues(alpha: a * 0.35),
              col.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.52, 1.0],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    // 三团通透柔和的流动极光
    orb(
      Offset(
        w * (0.26 + 0.16 * math.sin(phase)),
        h * (0.28 + 0.14 * math.cos(phase * 0.9)),
      ),
      maxR * 0.95,
      primary,
      0.86,
    );
    orb(
      Offset(
        w * (0.76 + 0.15 * math.cos(phase * 1.1)),
        h * (0.64 + 0.14 * math.sin(phase * 0.8)),
      ),
      maxR * 0.92,
      secondary,
      0.80,
    );
    orb(
      Offset(
        w * (0.50 + 0.18 * math.sin(phase * 0.7 + 1.2)),
        h * (0.42 + 0.12 * math.cos(phase * 1.2)),
      ),
      maxR * 0.62,
      warmLight,
      0.34,
    );

    // 柔和暗角斜光增加景深层次
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.07),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.22),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(rect),
    );

    // 仅保留 2 道极淡若有似无的唱片光晕弧（诗意点缀，不抢眼）
    final center = Offset(w / 2, h * 0.43);
    final baseR = math.min(w, h) * 0.38;
    for (final frac in const [0.76, 1.18]) {
      canvas.drawCircle(
        center,
        baseR * frac,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85
          ..color = Colors.white.withValues(alpha: 0.08),
      );
    }

    // 播放态：柔和旋转的光学扫光扇区
    if (isPlaying) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(phase);
      final discRect = Rect.fromCircle(center: Offset.zero, radius: baseR * 1.18);
      canvas.drawCircle(
        Offset.zero,
        baseR * 1.18,
        Paint()
          ..shader = SweepGradient(
            colors: [
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: 0.09),
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: 0.06),
              Colors.white.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.14, 0.30, 0.62, 1.0],
          ).createShader(discRect),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _FlowingAuroraArtworkPainter oldDelegate) {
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
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: widget.size * 0.56,
            height: widget.size * 0.56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.14),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.32),
                width: 0.8,
              ),
            ),
          ),
          Container(
            width: widget.size * 0.22,
            height: widget.size * 0.22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.88),
                width: 1.8,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyNoteBadge extends StatelessWidget {
  final Color accent;
  final bool isLight;
  const _EmptyNoteBadge({required this.accent, required this.isLight});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: isLight ? 0.26 : 0.36),
            accent.withValues(alpha: isLight ? 0.10 : 0.14),
          ],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          color: isLight ? accent : Colors.white.withValues(alpha: 0.92),
          size: 22,
        ),
      ),
    );
  }
}
