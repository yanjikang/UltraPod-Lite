import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature, ImageFilter;
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import '../core/audio/lrc_parser.dart';
import '../core/input/pod_input_bus.dart';
import '../core/navigation/pod_state.dart';
import '../core/skin/skin_model.dart';

/// UltraPod 风格上半屏视图：Edge-to-Edge 贴边屏幕、全幅封面播放页与分屏菜单
class PodScreen extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;
  final bool showNotch;
  final double? safeTopInset;

  const PodScreen({
    super.key,
    required this.skin,
    required this.controller,
    this.showNotch = true,
    this.safeTopInset,
  });

  @override
  Widget build(BuildContext context) {
    final isNowPlaying = controller.currentPage == PodPageType.nowPlaying;
    final resolvedTop = safeTopInset != null
        ? math.max(6.0, safeTopInset! + 4.0)
        : (showNotch ? 26.0 : 4.0);
    final resolvedOverlayTop = safeTopInset != null
        ? math.max(8.0, safeTopInset! + 6.0)
        : (showNotch ? 28.0 : 8.0);

    return Container(
      color: skin.screenBg,
      child: Stack(
        children: [
          Column(
            children: [
              if (!isNowPlaying)
                _StatusBar(
                  skin: skin,
                  controller: controller,
                  topPadding: resolvedTop,
                ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    final isNowPlayingChild =
                        child.key == const ValueKey('page-nowPlaying');
                    if (isNowPlayingChild && controller.lastTransitionIsPush) {
                      return FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.90, end: 1.0)
                              .animate(animation),
                          child: child,
                        ),
                      );
                    }
                    final beginOffset = controller.lastTransitionIsPush
                        ? const Offset(1.0, 0.0)
                        : const Offset(-0.35, 0.0);
                    return SlideTransition(
                      position: Tween<Offset>(
                        begin: beginOffset,
                        end: Offset.zero,
                      ).animate(animation),
                      child: FadeTransition(opacity: animation, child: child),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey('page-${controller.currentPage.name}'),
                    child: _buildBody(),
                  ),
                ),
              ),
            ],
          ),
          // 全幅封面模式下的悬浮极简状态微标
          if (isNowPlaying)
            Positioned(
              top: resolvedOverlayTop,
              left: 14,
              right: 14,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: skin.screenBezel.withValues(alpha: 0.58),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: skin.highlightText.withValues(alpha: 0.14),
                        width: 0.6,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _MorphPlayPauseIcon(
                          isPlaying: controller.isPlaying,
                          size: 13,
                          color: skin.highlightText,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          controller.activeSource.badge,
                          style: TextStyle(
                            color: skin.highlightText,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                        if (controller.playingTrack != null &&
                            controller.playingTrack!.format.isNotEmpty) ...[
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 0.5,
                            ),
                            decoration: BoxDecoration(
                              color: skin.accent.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: skin.accent.withValues(alpha: 0.55),
                                width: 0.6,
                              ),
                            ),
                            child: Text(
                              controller.playingTrack!.format.toUpperCase(),
                              style: TextStyle(
                                color: skin.highlightText,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                        ],
                        if ((controller.speed - 1.0).abs() >= 0.05) ...[
                          const SizedBox(width: 5),
                          Text(
                            '${controller.speed.toStringAsFixed(1)}x',
                            style: TextStyle(
                              color: skin.accent,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                        if (controller.sleepTimerLabel != '关闭') ...[
                          const SizedBox(width: 5),
                          Icon(Icons.bedtime, size: 10, color: skin.accent),
                          const SizedBox(width: 2),
                          Text(
                            controller.sleepTimerLabel,
                            style: TextStyle(
                              color: skin.highlightText,
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(
                      color: skin.screenBezel.withValues(alpha: 0.58),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: skin.highlightText.withValues(alpha: 0.14),
                        width: 0.6,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (controller.playingTrack?.isFavorite == true) ...[
                          Icon(Icons.favorite, size: 11, color: skin.accent),
                          const SizedBox(width: 4),
                        ],
                        Icon(
                          _repeatIcon(controller.repeatMode),
                          size: 12,
                          color: skin.highlightText,
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.battery_charging_full,
                          size: 13,
                          color: skin.highlightText,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          // 克制的嵌入式玻璃视口内边框与顶部微反光层次
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: skin.divider.withValues(alpha: 0.42),
                    width: 0.8,
                  ),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.05, 0.96, 1.0],
                    colors: [
                      skin.highlightText.withValues(alpha: 0.06),
                      skin.screenBg.withValues(alpha: 0.0),
                      skin.screenBg.withValues(alpha: 0.0),
                      skin.screenBezel.withValues(alpha: 0.18),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    switch (controller.currentPage) {
      case PodPageType.mainMenu:
        return _HomeCarouselView(skin: skin, controller: controller);
      case PodPageType.albumFlow:
        return _AlbumFlowView(skin: skin, controller: controller);
      case PodPageType.nowPlaying:
        return _NowPlayingView(skin: skin, controller: controller);
      case PodPageType.wheelTextInput:
        return _WheelTextInputView(skin: skin, controller: controller);
      default:
        return _SplitMenuView(skin: skin, controller: controller);
    }
  }

  static IconData _repeatIcon(RepeatMode mode) {
    switch (mode) {
      case RepeatMode.sequential:
        return Icons.trending_flat;
      case RepeatMode.repeatAll:
        return Icons.repeat;
      case RepeatMode.repeatOne:
        return Icons.repeat_one;
      case RepeatMode.shuffle:
        return Icons.shuffle;
    }
  }
}

class _StatusBar extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;
  final double topPadding;

  const _StatusBar({
    required this.skin,
    required this.controller,
    required this.topPadding,
  });

  @override
  Widget build(BuildContext context) {
    final parent = controller.parentTitle;
    final depth = controller.stackDepth;

    return Container(
      padding: EdgeInsets.fromLTRB(14, topPadding, 14, 7),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(skin.statusBarBg, skin.highlightText, 0.04) ??
                skin.statusBarBg,
            skin.statusBarBg,
          ],
        ),
        border: Border(
          bottom: BorderSide(
            color: skin.divider.withValues(alpha: 0.9),
            width: 0.8,
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: skin.accent.withValues(alpha: controller.isPlaying ? 0.16 : 0.08),
              border: Border.all(
                color: skin.accent.withValues(alpha: controller.isPlaying ? 0.45 : 0.2),
                width: 0.7,
              ),
            ),
            child: _MorphPlayPauseIcon(
              isPlaying: controller.isPlaying,
              size: 12.5,
              color: skin.accent,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Row(
              children: [
                if (parent != null && depth >= 2) ...[
                  Flexible(
                    flex: 0,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 68),
                      child: Text(
                        parent,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: skin.secondaryText.withValues(alpha: 0.8),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 13,
                      color: skin.secondaryText.withValues(alpha: 0.55),
                    ),
                  ),
                ],
                Expanded(
                  child: Text(
                    controller.currentTitle,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: skin.primaryText,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.15,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          // 精密音源状态微灯胶囊徽章
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2),
            decoration: BoxDecoration(
              color: skin.screenBg.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: skin.divider.withValues(alpha: 0.9),
                width: 0.7,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 4.5,
                  height: 4.5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: controller.isPlaying ? skin.accent : skin.secondaryText,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  controller.activeSource.badge,
                  style: TextStyle(
                    color: skin.secondaryText,
                    fontSize: 8.8,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 7),
          // 拟物精密电池电量槽
          _MiniBatteryGlyph(
            primaryColor: skin.primaryText,
            secondaryColor: skin.secondaryText,
            accentColor: skin.accent,
            charging: true,
          ),
        ],
      ),
    );
  }
}

/// 拟物精密电池电量微图标
class _MiniBatteryGlyph extends StatelessWidget {
  final Color primaryColor;
  final Color secondaryColor;
  final Color accentColor;
  final bool charging;

  const _MiniBatteryGlyph({
    required this.primaryColor,
    required this.secondaryColor,
    required this.accentColor,
    required this.charging,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 20,
          height: 10.5,
          padding: const EdgeInsets.all(1.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(3),
            border: Border.all(
              color: secondaryColor.withValues(alpha: 0.75),
              width: 0.9,
            ),
          ),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: 0.82,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: charging ? accentColor : primaryColor,
                borderRadius: BorderRadius.circular(1.2),
              ),
            ),
          ),
        ),
        const SizedBox(width: 1),
        Container(
          width: 1.6,
          height: 4.5,
          decoration: BoxDecoration(
            color: secondaryColor.withValues(alpha: 0.75),
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(1.2),
            ),
          ),
        ),
      ],
    );
  }
}

/// 矢量变形播放/暂停微图标：在播放态（▶）与暂停态（⏸）之间 200ms 顺滑形变
class _MorphPlayPauseIcon extends StatefulWidget {
  final bool isPlaying;
  final double size;
  final Color color;

  const _MorphPlayPauseIcon({
    required this.isPlaying,
    required this.size,
    required this.color,
  });

  @override
  State<_MorphPlayPauseIcon> createState() => _MorphPlayPauseIconState();
}

class _MorphPlayPauseIconState extends State<_MorphPlayPauseIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    // AnimatedIcons.play_pause: 0.0 = ▶（播放中），1.0 = ⏸（已暂停）
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: widget.isPlaying ? 0.0 : 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant _MorphPlayPauseIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      if (widget.isPlaying) {
        _ctrl.reverse();
      } else {
        _ctrl.forward();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedIcon(
      icon: AnimatedIcons.play_pause,
      progress: CurvedAnimation(parent: _ctrl, curve: Curves.easeInOutCubic),
      size: widget.size,
      color: widget.color,
    );
  }
}

/// 3 柱 60fps 呼吸律动小 EQ（仅播放时 repeat，暂停时立刻停止并收拢为低位静止态）
class _MiniEqualizerBars extends StatefulWidget {
  final bool isPlaying;
  final Color color;

  const _MiniEqualizerBars({
    required this.isPlaying,
    required this.color,
  });

  @override
  State<_MiniEqualizerBars> createState() => _MiniEqualizerBarsState();
}

class _MiniEqualizerBarsState extends State<_MiniEqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.isPlaying) {
      _ctrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _MiniEqualizerBars oldWidget) {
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
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = _ctrl.value * 2 * math.pi;
        final heights = widget.isPlaying
            ? <double>[
                4.5 + 7.5 * (0.5 + 0.5 * math.sin(t)),
                4.5 + 7.5 * (0.5 + 0.5 * math.sin(t * 1.45 + 2.1)),
                4.5 + 7.5 * (0.5 + 0.5 * math.sin(t * 1.15 + 4.2)),
              ]
            : const <double>[4.0, 6.5, 4.0];

        return SizedBox(
          width: 14,
          height: 13,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final h in heights)
                Container(
                  width: 3,
                  height: h,
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(1.5),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// UltraPod 精密声学玻璃主页：动态环境弥散光晕 + 3D 弧形水晶图标队列 + 分页指示器 + 悬浮播放舱
class _HomeCarouselView extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _HomeCarouselView({required this.skin, required this.controller});

  static const List<_HomeAppMeta> _apps = [
    _HomeAppMeta(
      title: '音乐',
      subtitle: '曲库与音源',
      icon: Icons.music_note_rounded,
      colorTop: Color(0xFFFF5263),
      colorBottom: Color(0xFFA8122E),
    ),
    _HomeAppMeta(
      title: 'Album Flow',
      subtitle: '3D 专辑封面流',
      icon: Icons.amp_stories_rounded,
      colorTop: Color(0xFF5694FF),
      colorBottom: Color(0xFF1D4ED8),
    ),
    _HomeAppMeta(
      title: '语音备忘录',
      subtitle: 'Voice Memos',
      icon: Icons.mic_rounded,
      colorTop: Color(0xFFFF9F2E),
      colorBottom: Color(0xFFC95A06),
    ),
    _HomeAppMeta(
      title: '正在播放',
      subtitle: 'Now Playing',
      icon: Icons.graphic_eq_rounded,
      colorTop: Color(0xFF2EE6CE),
      colorBottom: Color(0xFF0F766E),
    ),
    _HomeAppMeta(
      title: '设置',
      subtitle: '皮肤与系统',
      icon: Icons.tune_rounded,
      colorTop: Color(0xFF9EA5B5),
      colorBottom: Color(0xFF474E5E),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final items = controller.currentItems();
    final focusIdx = items.isEmpty
        ? 0
        : controller.selectedIndex.clamp(0, _apps.length - 1);
    final focusedApp = _apps[focusIdx];
    final album = controller.playingAlbum;
    final isLight = skin.screenBg.computeLuminance() > 0.5;

    return Stack(
      fit: StackFit.expand,
      children: [
        // 复古精密声学微光栅背景
        CustomPaint(
          painter: _RetroStripeBgPainter(
            baseColor: skin.screenBg,
            stripeColor: skin.divider.withValues(alpha: isLight ? 0.45 : 0.34),
          ),
        ),
        // 随焦点应用动态切换的环境弥散光晕（Ambient Aurora）
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 360),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.0, -0.22),
                  radius: 0.85,
                  colors: [
                    focusedApp.colorTop.withValues(alpha: isLight ? 0.16 : 0.24),
                    focusedApp.colorBottom.withValues(alpha: isLight ? 0.06 : 0.11),
                    skin.screenBg.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.48, 1.0],
                ),
              ),
            ),
          ),
        ),
        Column(
          children: [
            // 中央 3D 弧形景深大图标滚动队列
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return Stack(
                    alignment: Alignment.center,
                    children: List.generate(_apps.length, (i) {
                      final delta = i - focusIdx;
                      final absDelta = delta.abs();
                      if (absDelta > 2) return const SizedBox.shrink();

                      final offsetX = delta == 0
                          ? 0.0
                          : delta.sign * (104.0 + (absDelta - 1) * 72.0);
                      final offsetY = delta == 0
                          ? -8.0
                          : (absDelta == 1 ? 3.0 : 12.0);
                      final scale = delta == 0
                          ? 1.02
                          : (absDelta == 1 ? 0.68 : 0.48);
                      final rotY = delta == 0
                          ? 0.0
                          : (delta > 0 ? -0.34 : 0.34);
                      final opacity = delta == 0
                          ? 1.0
                          : (absDelta == 1 ? 0.68 : 0.26);

                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutBack,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.0022)
                          ..translateByDouble(offsetX, offsetY, -absDelta * 36.0, 1.0)
                          ..rotateY(rotY)
                          ..scaleByDouble(scale, scale, 1.0, 1.0),
                        transformAlignment: Alignment.center,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 210),
                          opacity: opacity,
                          child: _HomeAppTile(
                            meta: _apps[i],
                            isFocused: delta == 0,
                          ),
                        ),
                      );
                    }),
                  );
                },
              ),
            ),
            // 当前焦点应用名称、副标题与精密分页胶囊指示器
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.16),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: Column(
                key: ValueKey('home-label-$focusIdx'),
                children: [
                  Text(
                    focusedApp.title,
                    style: TextStyle(
                      color: skin.primaryText,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.25,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    focusIdx == 0
                        ? '${controller.activeSource.label} · 中心键进入'
                        : focusedApp.subtitle,
                    style: TextStyle(
                      color: skin.secondaryText,
                      fontSize: 10.2,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 7),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_apps.length, (i) {
                final active = i == focusIdx;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  margin: const EdgeInsets.symmetric(horizontal: 2.5),
                  width: active ? 16 : 4.5,
                  height: 4.5,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: active
                        ? focusedApp.colorTop
                        : skin.secondaryText.withValues(alpha: 0.30),
                  ),
                );
              }),
            ),
            const SizedBox(height: 9),
            // 底部悬浮「正在播放」Frosted Hi-Fi 播放舱
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                  child: Container(
                    height: 50,
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          skin.statusBarBg.withValues(alpha: isLight ? 0.84 : 0.82),
                          skin.screenBg.withValues(alpha: isLight ? 0.72 : 0.76),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: skin.highlightText.withValues(alpha: isLight ? 0.55 : 0.12),
                        width: 0.9,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: skin.screenBezel.withValues(alpha: 0.28),
                          blurRadius: 14,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        _AlbumArtBox(
                          album: album,
                          size: 36,
                          cacheManager: controller.artworkCache,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                controller.playingTrackTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: skin.primaryText,
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.1,
                                ),
                              ),
                              const SizedBox(height: 3.5),
                              Row(
                                children: [
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(2.5),
                                      child: LinearProgressIndicator(
                                        value: controller.progress,
                                        minHeight: 3.2,
                                        backgroundColor:
                                            skin.divider.withValues(alpha: 0.9),
                                        valueColor: AlwaysStoppedAnimation<Color>(
                                          skin.accent,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    album.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: skin.secondaryText,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 9),
                        Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: skin.accent.withValues(alpha: 0.14),
                            border: Border.all(
                              color: skin.accent.withValues(alpha: 0.35),
                              width: 0.8,
                            ),
                          ),
                          child: _MiniEqualizerBars(
                            isPlaying: controller.isPlaying,
                            color: skin.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _HomeAppMeta {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color colorTop;
  final Color colorBottom;

  const _HomeAppMeta({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.colorTop,
    required this.colorBottom,
  });
}

class _HomeAppTile extends StatelessWidget {
  final _HomeAppMeta meta;
  final bool isFocused;

  const _HomeAppTile({required this.meta, required this.isFocused});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 94,
          height: 94,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [meta.colorTop, meta.colorBottom],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: isFocused ? 0.45 : 0.16),
              width: isFocused ? 1.6 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: meta.colorBottom.withValues(alpha: isFocused ? 0.55 : 0.22),
                blurRadius: isFocused ? 24 : 10,
                spreadRadius: isFocused ? 1 : 0,
                offset: const Offset(0, 10),
              ),
              BoxShadow(
                color: meta.colorTop.withValues(alpha: isFocused ? 0.26 : 0.0),
                blurRadius: 18,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 顶部拟物玻璃斜切高光反光层
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 46,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(22),
                      bottom: Radius.elliptical(48, 12),
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.white.withValues(alpha: 0.36),
                        Colors.white.withValues(alpha: 0.02),
                      ],
                    ),
                  ),
                ),
              ),
              Icon(
                meta.icon,
                size: 46,
                color: Colors.white,
                shadows: [
                  Shadow(
                    color: Colors.black.withValues(alpha: 0.28),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
            ],
          ),
        ),
        // 底部柔和地面反光倒影条
        const SizedBox(height: 5),
        Container(
          width: 68,
          height: 8,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: RadialGradient(
              colors: [
                meta.colorTop.withValues(alpha: isFocused ? 0.34 : 0.12),
                Colors.transparent,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RetroStripeBgPainter extends CustomPainter {
  final Color baseColor;
  final Color stripeColor;

  const _RetroStripeBgPainter({
    required this.baseColor,
    required this.stripeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = baseColor,
    );
    final paint = Paint()
      ..color = stripeColor
      ..strokeWidth = 0.7;
    for (double x = 0; x < size.width; x += 6) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    // 极克制的精密水平声学微网线
    final hPaint = Paint()
      ..color = stripeColor.withValues(alpha: stripeColor.a * 0.45)
      ..strokeWidth = 0.6;
    for (double y = 0; y < size.height; y += 18) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), hPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RetroStripeBgPainter oldDelegate) {
    return oldDelegate.baseColor != baseColor || oldDelegate.stripeColor != stripeColor;
  }
}

/// 精密 Hi-Fi 二三级分屏控制台：
/// 左列（层级顶条 + 语义微图标 + 圆角悬浮玻璃高亮游标 + 胶囊角标 + 滚动滑轨 + 橡皮筋微弹）
/// 右列（上下文智能预览 OLED 舞台：黑胶微露唱片机 / 皮肤微缩机预览 / 统计仪表盘 / 状态卡片）
class _SplitMenuView extends StatefulWidget {
  final SkinModel skin;
  final PodController controller;

  const _SplitMenuView({required this.skin, required this.controller});

  @override
  State<_SplitMenuView> createState() => _SplitMenuViewState();
}

class _SplitMenuViewState extends State<_SplitMenuView>
    with SingleTickerProviderStateMixin {
  static const double _itemHeight = 34.0;
  static const double _listTopPadding = 4.0;
  static const double _maxBounceOffset = 6.0;

  final ScrollController _scrollController = ScrollController();
  late final AnimationController _bounceCtrl;
  StreamSubscription<PodInputAction>? _inputSub;

  double _scrollOffset = 0.0;
  double _bounceDirection = 0.0;
  int _prevSelectedIndex = 0;
  PodPageType? _boundPage;

  @override
  void initState() {
    super.initState();
    _boundPage = widget.controller.currentPage;
    _prevSelectedIndex = widget.controller.selectedIndex;
    _bounceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    );
    _scrollController.addListener(_onScroll);
    _subscribeInput();
  }

  void _subscribeInput() {
    _inputSub?.cancel();
    _inputSub = widget.controller.inputBus.stream.listen(_onInputAction);
  }

  void _onScroll() {
    if (!mounted || !_scrollController.hasClients) return;
    final next = _scrollController.offset;
    if ((next - _scrollOffset).abs() > 0.25) {
      setState(() => _scrollOffset = next);
    }
  }

  void _onInputAction(PodInputAction action) {
    if (!mounted) return;
    final controller = widget.controller;
    if (controller.currentPage != _boundPage) return;
    if (action != PodInputAction.scrollPrev &&
        action != PodInputAction.scrollNext) {
      return;
    }

    final items = controller.currentItems();
    if (items.isEmpty) return;
    final currentIdx = controller.selectedIndex.clamp(0, items.length - 1);

    // PodController._handleInput 已同步执行完毕：若滚动前后均停在边界，则触发橡皮筋微弹
    if (action == PodInputAction.scrollPrev &&
        _prevSelectedIndex == 0 &&
        currentIdx == 0) {
      _triggerBoundaryBounce(1.0);
    } else if (action == PodInputAction.scrollNext &&
        _prevSelectedIndex == items.length - 1 &&
        currentIdx == items.length - 1) {
      _triggerBoundaryBounce(-1.0);
    }
    _prevSelectedIndex = currentIdx;
  }

  void _triggerBoundaryBounce(double direction) {
    _bounceDirection = direction;
    _bounceCtrl.forward(from: 0.0);
    HapticFeedback.lightImpact();
  }

  @override
  void didUpdateWidget(covariant _SplitMenuView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _subscribeInput();
    }
    _boundPage = widget.controller.currentPage;
    final items = widget.controller.currentItems();
    if (items.isNotEmpty) {
      _prevSelectedIndex =
          widget.controller.selectedIndex.clamp(0, items.length - 1);
    } else {
      _prevSelectedIndex = 0;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureVisible());
  }

  void _ensureVisible() {
    if (!_scrollController.hasClients) return;
    final items = widget.controller.currentItems();
    if (items.isEmpty) return;
    final idx = widget.controller.selectedIndex.clamp(0, items.length - 1);
    final viewport = _scrollController.position.viewportDimension;
    final currentOffset = _scrollController.offset;
    final itemTop = idx * _itemHeight;
    final itemBottom = itemTop + _itemHeight;

    double? target;
    if (itemTop < currentOffset) {
      target = itemTop;
    } else if (itemBottom > currentOffset + viewport - 8) {
      target = itemBottom - viewport + 8;
    }
    if (target != null) {
      final clamped =
          target.clamp(0.0, _scrollController.position.maxScrollExtent);
      _scrollController.jumpTo(clamped);
      if (mounted && (clamped - _scrollOffset).abs() > 0.25) {
        setState(() => _scrollOffset = clamped);
      }
    }
  }

  @override
  void dispose() {
    _inputSub?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _bounceCtrl.dispose();
    super.dispose();
  }

  static IconData _resolveMenuIcon(PodPageType page, String title) {
    if (title.contains('播放列表')) return Icons.queue_music_rounded;
    if (title.contains('艺术家')) return Icons.person_outline_rounded;
    if (title.contains('专辑')) return Icons.album_outlined;
    if (title.contains('歌曲')) return Icons.music_note_rounded;
    if (title.contains('文件夹')) return Icons.folder_open_rounded;
    if (title.contains('切换音源')) return Icons.swap_horiz_rounded;
    if (title.contains('开始新录音')) return Icons.fiber_manual_record_rounded;
    if (title.contains('停止录音')) return Icons.stop_circle_rounded;
    if (title.contains('编码格式')) return Icons.graphic_eq_rounded;
    if (title.contains('导入 .upskin')) return Icons.file_upload_outlined;
    if (title.contains('示例琥珀')) return Icons.auto_awesome_rounded;
    if (title.contains('皮肤与外观')) return Icons.palette_outlined;
    if (title.contains('音源账号')) return Icons.cloud_outlined;
    if (title.contains('播放设置') || title.contains('睡眠')) {
      return Icons.bedtime_outlined;
    }
    if (title.contains('触觉') || title.contains('全屏')) {
      return Icons.vibration_rounded;
    }
    if (title.contains('关于') || title.contains('硬件')) {
      return Icons.memory_rounded;
    }
    if (title.contains('队列')) return Icons.playlist_play_rounded;
    if (title.contains('倍速')) return Icons.speed_rounded;
    if (title.contains('删除') || title.contains('移除')) {
      return Icons.delete_outline_rounded;
    }

    switch (page) {
      case PodPageType.playlists:
        return Icons.queue_music_rounded;
      case PodPageType.artists:
        return Icons.person_outline_rounded;
      case PodPageType.albums:
        return Icons.album_outlined;
      case PodPageType.folders:
        return Icons.folder_open_rounded;
      case PodPageType.switchSource:
        return Icons.hub_outlined;
      case PodPageType.skinPicker:
        return Icons.color_lens_outlined;
      case PodPageType.voiceMemos:
        return Icons.mic_none_rounded;
      case PodPageType.songs:
      case PodPageType.playlistTracks:
      case PodPageType.artistTracks:
      case PodPageType.albumTracks:
      case PodPageType.folderTracks:
      case PodPageType.queue:
        return Icons.audiotrack_rounded;
      default:
        return Icons.tune_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.skin;
    final controller = widget.controller;
    final items = controller.currentItems();
    final selectedIdx =
        items.isEmpty ? 0 : controller.selectedIndex.clamp(0, items.length - 1);
    final highlightTop =
        _listTopPadding + selectedIdx * _itemHeight - _scrollOffset;
    final levelTag = controller.stackDepth >= 3
        ? 'LV.${controller.stackDepth} · 细分'
        : 'LV.2 · 菜单';
    final isLight = skin.screenBg.computeLuminance() > 0.5;
    final idxText = items.isEmpty
        ? '00/00'
        : '${(selectedIdx + 1).toString().padLeft(2, '0')}/${items.length.toString().padLeft(2, '0')}';

    return Row(
      children: [
        // 左侧精密控制台菜单列表
        Expanded(
          flex: 11,
          child: Column(
            children: [
              // 极简层级与序号微仪表条
              Container(
                height: 22,
                padding: const EdgeInsets.symmetric(horizontal: 11),
                decoration: BoxDecoration(
                  color: skin.statusBarBg.withValues(alpha: 0.45),
                  border: Border(
                    bottom: BorderSide(
                      color: skin.divider.withValues(alpha: 0.6),
                      width: 0.6,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: skin.accent.withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      levelTag,
                      style: TextStyle(
                        color: skin.secondaryText,
                        fontSize: 8.8,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      idxText,
                      style: TextStyle(
                        color: skin.secondaryText.withValues(alpha: 0.9),
                        fontSize: 8.8,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ClipRect(
                  child: AnimatedBuilder(
                    animation: _bounceCtrl,
                    builder: (context, child) {
                      final wave = math.sin(_bounceCtrl.value * math.pi);
                      final dy = _bounceDirection * _maxBounceOffset * wave;
                      return Transform.translate(
                        offset: Offset(0, dy),
                        child: child,
                      );
                    },
                    child: Stack(
                      children: [
                        // 悬浮圆角玻璃高亮游标滑块（60fps AnimatedPositioned + 左侧发光灯条 + 镜面顶线）
                        if (items.isNotEmpty)
                          AnimatedPositioned(
                            duration: const Duration(milliseconds: 105),
                            curve: Curves.easeOutCubic,
                            left: 6,
                            right: 9,
                            top: highlightTop + 2,
                            height: _itemHeight - 4,
                            child: IgnorePointer(
                              child: Container(
                                key: const ValueKey('split-menu-highlight-bar'),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(9),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      skin.highlightBg,
                                      skin.highlightBgBottom,
                                    ],
                                  ),
                                  border: Border.all(
                                    color: skin.highlightText
                                        .withValues(alpha: isLight ? 0.35 : 0.24),
                                    width: 0.8,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: skin.highlightBg
                                          .withValues(alpha: isLight ? 0.28 : 0.42),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Container(
                                    width: 2.8,
                                    height: 14,
                                    margin: const EdgeInsets.only(left: 3.5),
                                    decoration: BoxDecoration(
                                      color: skin.highlightText
                                          .withValues(alpha: 0.92),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.symmetric(
                            vertical: _listTopPadding,
                          ),
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            final isSelected = index == selectedIdx;
                            final iconData = _resolveMenuIcon(
                              controller.currentPage,
                              item.title,
                            );
                            final isRecordStart =
                                item.title.contains('开始新录音') ||
                                item.title.contains('停止录音');

                            return SizedBox(
                              height: _itemHeight,
                              child: AnimatedPadding(
                                duration: const Duration(milliseconds: 110),
                                curve: Curves.easeOutCubic,
                                padding: EdgeInsets.only(
                                  left: isSelected ? 17 : 13,
                                  right: 13,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      iconData,
                                      size: 13.5,
                                      color: isSelected
                                          ? skin.highlightText
                                          : (isRecordStart
                                              ? skin.accent
                                              : skin.secondaryText
                                                  .withValues(alpha: 0.85)),
                                    ),
                                    const SizedBox(width: 6.5),
                                    Expanded(
                                      child: Text(
                                        item.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: isSelected
                                              ? skin.highlightText
                                              : skin.primaryText,
                                          fontSize: skin.itemSize - 0.3,
                                          fontWeight: isSelected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          letterSpacing: isSelected ? 0.1 : 0.0,
                                        ),
                                      ),
                                    ),
                                    if (item.trailing != null &&
                                        item.trailing!.isNotEmpty)
                                      Container(
                                        margin: const EdgeInsets.only(right: 3),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5.5,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? skin.highlightText
                                                  .withValues(alpha: 0.20)
                                              : skin.statusBarBg,
                                          borderRadius: BorderRadius.circular(5),
                                          border: Border.all(
                                            color: isSelected
                                                ? skin.highlightText
                                                    .withValues(alpha: 0.25)
                                                : skin.divider
                                                    .withValues(alpha: 0.7),
                                            width: 0.6,
                                          ),
                                        ),
                                        child: Text(
                                          item.trailing!,
                                          style: TextStyle(
                                            color: isSelected
                                                ? skin.highlightText
                                                : skin.secondaryText,
                                            fontSize: 9.2,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    if (item.hasChevron)
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        size: 14.5,
                                        color: isSelected
                                            ? skin.highlightText
                                            : skin.secondaryText
                                                .withValues(alpha: 0.7),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                        // 纤细物理滚轮位置滑轨（Scroll Rail）
                        if (items.length > 5)
                          Positioned(
                            right: 2.5,
                            top: 8,
                            bottom: 8,
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final trackH = constraints.maxHeight;
                                final thumbH =
                                    (trackH * (5 / items.length)).clamp(18.0, trackH);
                                final ratio = items.length <= 1
                                    ? 0.0
                                    : selectedIdx / (items.length - 1);
                                final thumbTop = (trackH - thumbH) * ratio;
                                return Stack(
                                  children: [
                                    Container(
                                      width: 2.2,
                                      decoration: BoxDecoration(
                                        color: skin.divider.withValues(alpha: 0.55),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                    AnimatedPositioned(
                                      duration: const Duration(milliseconds: 120),
                                      curve: Curves.easeOutCubic,
                                      top: thumbTop,
                                      left: 0,
                                      right: 0,
                                      height: thumbH,
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: skin.accent.withValues(alpha: 0.85),
                                          borderRadius: BorderRadius.circular(2),
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        // 精致纵分割线
        Container(
          width: 0.8,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                skin.divider.withValues(alpha: 0.3),
                skin.divider,
                skin.divider.withValues(alpha: 0.3),
              ],
            ),
          ),
        ),
        // 右侧上下文智能预览 OLED 舞台
        Expanded(
          flex: 9,
          child: _RightPreviewPane(skin: skin, controller: controller),
        ),
      ],
    );
  }
}

class _RightPreviewPane extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _RightPreviewPane({required this.skin, required this.controller});

  @override
  Widget build(BuildContext context) {
    final page = controller.currentPage;
    Widget inner;
    Color glowColor = controller.playingAlbum.coverPrimary;
    String stageLabel = 'NOW PLAYING';

    if (page == PodPageType.voiceMemos || page == PodPageType.voiceMemoDetail) {
      glowColor = skin.accent;
      stageLabel = controller.isRecordingMemo ? 'RECORDING' : 'VOICE MEMOS';
      inner = _VoiceMemoPreviewPane(skin: skin, controller: controller);
    } else if (page == PodPageType.sourceAccounts ||
        page == PodPageType.subsonicSettings) {
      glowColor = skin.accent;
      stageLabel = 'SUBSONIC';
      inner = _SubsonicStatusPreviewPane(skin: skin, controller: controller);
    } else if (page == PodPageType.appleMusicSettings) {
      glowColor = skin.accent;
      stageLabel = 'MUSICKIT';
      inner = _AppleMusicPreviewPane(skin: skin, controller: controller);
    } else if (page == PodPageType.spotifySettings) {
      glowColor = skin.accent;
      stageLabel = 'SPOTIFY';
      inner = _SpotifyPreviewPane(skin: skin, controller: controller);
    } else if (page == PodPageType.openSourceSettings) {
      glowColor = skin.accent;
      stageLabel = 'OPEN LIBRARY';
      inner = _OpenSourcePreviewPane(skin: skin, controller: controller);
    } else if (page == PodPageType.skinPicker) {
      final skins = controller.skinController.skins;
      final idx = controller.selectedIndex;
      if (idx >= 0 && idx < skins.length) {
        final previewSkin = skins[idx];
        glowColor = previewSkin.highlightBg;
        stageLabel = 'SKIN STUDIO';
        inner = _SkinMiniDevicePreview(
          hostSkin: skin,
          previewSkin: previewSkin,
          isActive: previewSkin.id == skin.id,
        );
      } else {
        glowColor = skin.accent;
        stageLabel = 'CUSTOM SKIN';
        inner = _ContextMetricPreviewCard(
          skin: skin,
          icon: Icons.palette_rounded,
          value: '.upskin',
          title: '自定义皮肤包',
          subtitle: '支持贴图、字体与配色',
        );
      }
    } else if (page == PodPageType.musicMenu) {
      final items = controller.currentItems();
      final idx = items.isEmpty
          ? 0
          : controller.selectedIndex.clamp(0, items.length - 1);
      final title = items.isEmpty ? '' : items[idx].title;
      stageLabel = 'LIBRARY';
      glowColor = skin.highlightBg;
      inner = _buildMusicContextPreview(title);
    } else if (page == PodPageType.settings) {
      final items = controller.currentItems();
      final idx = items.isEmpty
          ? 0
          : controller.selectedIndex.clamp(0, items.length - 1);
      final title = items.isEmpty ? '' : items[idx].title;
      stageLabel = 'SYSTEM';
      glowColor = skin.accent;
      inner = _buildSettingsContextPreview(title);
    } else {
      inner = _VinylArtworkPreviewStage(skin: skin, controller: controller);
    }

    final isLight = skin.screenBg.computeLuminance() > 0.5;
    return Stack(
      fit: StackFit.expand,
      children: [
        // 柔和环境弥散底光
        AnimatedContainer(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.0, -0.05),
              radius: 0.92,
              colors: [
                glowColor.withValues(alpha: isLight ? 0.14 : 0.22),
                skin.screenBg.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 1.0],
            ),
          ),
        ),
        // 右上角精密 OLED 副屏标签
        Positioned(
          top: 6,
          right: 10,
          child: Text(
            stageLabel,
            style: TextStyle(
              color: skin.secondaryText.withValues(alpha: 0.58),
              fontSize: 8.0,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 190),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.94, end: 1.0).animate(anim),
                child: child,
              ),
            ),
            child: KeyedSubtree(
              key: ValueKey('preview-${page.name}-${controller.selectedIndex}-${controller.activeSource.name}-${controller.playingAlbum.id}'),
              child: inner,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMusicContextPreview(String title) {
    final adapter = controller.activeAdapter;
    if (title.contains('播放列表')) {
      return _ContextMetricPreviewCard(
        skin: skin,
        icon: Icons.queue_music_rounded,
        value: 'LIST',
        title: '播放列表',
        subtitle: '${controller.activeSource.label} 独立维护',
      );
    }
    if (title.contains('艺术家')) {
      return _ContextMetricPreviewCard(
        skin: skin,
        icon: Icons.person_rounded,
        value: 'ARTIST',
        title: '艺术家索引',
        subtitle: '按创作者浏览作品',
      );
    }
    if (title.contains('专辑')) {
      return _VinylArtworkPreviewStage(skin: skin, controller: controller);
    }
    if (title.contains('歌曲')) {
      return _ContextMetricPreviewCard(
        skin: skin,
        icon: Icons.music_note_rounded,
        value: 'HI-FI',
        title: '全部歌曲',
        subtitle: controller.playingTrack?.format.toUpperCase() ?? 'LOSSLESS',
      );
    }
    if (title.contains('文件夹')) {
      return _ContextMetricPreviewCard(
        skin: skin,
        icon: Icons.folder_rounded,
        value: adapter.getCapabilities().supportsFolderBrowse ? 'DIR' : 'N/A',
        title: '本地目录',
        subtitle: '直读无损目录层级',
      );
    }
    if (title.contains('切换音源')) {
      return _ContextMetricPreviewCard(
        skin: skin,
        icon: controller.activeSource.icon,
        value: controller.activeSource.badge,
        title: controller.activeSource.label,
        subtitle: '曲库/队列/进度完全隔离',
      );
    }
    return _VinylArtworkPreviewStage(skin: skin, controller: controller);
  }

  Widget _buildSettingsContextPreview(String title) {
    if (title.contains('皮肤')) {
      return _SkinMiniDevicePreview(
        hostSkin: skin,
        previewSkin: skin,
        isActive: true,
      );
    }
    if (title.contains('触觉') || title.contains('全屏')) {
      final hw = controller.skinController.hardwareFullScreenMode;
      return _ContextMetricPreviewCard(
        skin: skin,
        icon: Icons.vibration_rounded,
        value: hw ? 'FULL' : 'DUAL',
        title: hw ? '开发板全屏模式' : '双屏虚拟转盘',
        subtitle: 'Click Wheel · 线性马达',
      );
    }
    if (title.contains('播放设置')) {
      return _ContextMetricPreviewCard(
        skin: skin,
        icon: Icons.bedtime_rounded,
        value: controller.sleepTimerLabel,
        title: '睡眠与输出',
        subtitle: '倍速 ${controller.speed.toStringAsFixed(1)}x',
      );
    }
    if (title.contains('音源')) {
      return _ContextMetricPreviewCard(
        skin: skin,
        icon: Icons.cloud_done_rounded,
        value: '7 SRC',
        title: '多音源配置',
        subtitle: 'Navidrome · Spotify · AM',
      );
    }
    return _ContextMetricPreviewCard(
      skin: skin,
      icon: Icons.memory_rounded,
      value: 'RK3566',
      title: 'UltraPod-Lite',
      subtitle: 'v1.1 · Precision Audio',
    );
  }
}

/// 3D 微露黑胶盘唱片机舞台（带封面高光、黑胶同心纹路、磨砂铭牌与进度细条）
class _VinylArtworkPreviewStage extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _VinylArtworkPreviewStage({
    required this.skin,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final album = controller.playingAlbum;
    final isLight = skin.screenBg.computeLuminance() > 0.5;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // 封面 + 侧探黑胶唱片组合
          SizedBox(
            width: 118,
            height: 92,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                // 右侧微露黑胶唱片
                Positioned(
                  right: 2,
                  child: Container(
                    width: 82,
                    height: 82,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          album.coverPrimary,
                          album.coverSecondary,
                          const Color(0xFF141519),
                          const Color(0xFF23252D),
                          const Color(0xFF0E0F12),
                        ],
                        stops: const [0.0, 0.24, 0.26, 0.65, 1.0],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 10,
                          offset: const Offset(3, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: skin.screenBg,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.35),
                            width: 0.8,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // 前景实体专辑封套
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: isLight ? 0.55 : 0.16),
                      width: 1.0,
                    ),
                  ),
                  child: _AlbumArtBox(
                    album: album,
                    size: 86,
                    cacheManager: controller.artworkCache,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // 磨砂玻璃曲目信息铭牌
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              color: skin.statusBarBg.withValues(alpha: isLight ? 0.78 : 0.72),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: skin.divider.withValues(alpha: 0.85),
                width: 0.7,
              ),
            ),
            child: Column(
              children: [
                Text(
                  album.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: skin.primaryText,
                    fontSize: 11.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 1.5),
                Text(
                  album.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: skin.secondaryText,
                    fontSize: 9.6,
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: controller.progress,
                    minHeight: 2.5,
                    backgroundColor: skin.divider,
                    valueColor: AlwaysStoppedAnimation<Color>(skin.accent),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 右侧高定上下文指标预览卡片
class _ContextMetricPreviewCard extends StatelessWidget {
  final SkinModel skin;
  final IconData icon;
  final String value;
  final String title;
  final String subtitle;

  const _ContextMetricPreviewCard({
    required this.skin,
    required this.icon,
    required this.value,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final isLight = skin.screenBg.computeLuminance() > 0.5;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  skin.accent.withValues(alpha: isLight ? 0.16 : 0.24),
                  skin.highlightBg.withValues(alpha: isLight ? 0.10 : 0.14),
                ],
              ),
              border: Border.all(
                color: skin.accent.withValues(alpha: 0.42),
                width: 1.1,
              ),
              boxShadow: [
                BoxShadow(
                  color: skin.accent.withValues(alpha: 0.16),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Icon(icon, size: 28, color: skin.accent),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: skin.primaryText,
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: skin.statusBarBg.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: skin.divider.withValues(alpha: 0.8),
                width: 0.7,
              ),
            ),
            child: Column(
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: skin.primaryText,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 1.5),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: skin.secondaryText,
                    fontSize: 8.8,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 皮肤选择器右侧惊艳预览：实时渲染微缩版 UltraPod 机身效果图（含屏幕高亮条与转盘）
class _SkinMiniDevicePreview extends StatelessWidget {
  final SkinModel hostSkin;
  final SkinModel previewSkin;
  final bool isActive;

  const _SkinMiniDevicePreview({
    required this.hostSkin,
    required this.previewSkin,
    required this.isActive,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 74,
            height: 118,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [previewSkin.chassisHighlight, previewSkin.chassis],
              ),
              border: Border.all(
                color: previewSkin.chassisBorder,
                width: 1.3,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.36),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              children: [
                // 微缩屏幕
                Expanded(
                  flex: 48,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: previewSkin.screenBg,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: previewSkin.divider,
                        width: 0.7,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          height: 8,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(2.5),
                            gradient: LinearGradient(
                              colors: [
                                previewSkin.highlightBg,
                                previewSkin.highlightBgBottom,
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          height: 4,
                          width: 38,
                          decoration: BoxDecoration(
                            color: previewSkin.secondaryText.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Container(
                          height: 4,
                          width: 28,
                          decoration: BoxDecoration(
                            color: previewSkin.accent.withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                // 微缩转盘
                Expanded(
                  flex: 52,
                  child: Center(
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: previewSkin.wheelSurface,
                        border: Border.all(
                          color: previewSkin.chassisBorder,
                          width: 0.8,
                        ),
                      ),
                      child: Center(
                        child: Container(
                          width: 15,
                          height: 15,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: previewSkin.wheelCenter,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            previewSkin.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: hostSkin.primaryText,
              fontSize: 10.2,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
            decoration: BoxDecoration(
              color: (isActive ? hostSkin.accent : hostSkin.divider)
                  .withValues(alpha: isActive ? 0.20 : 0.45),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              isActive ? '● 当前启用' : '中心键切换',
              style: TextStyle(
                color: isActive ? hostSkin.accent : hostSkin.secondaryText,
                fontSize: 8.6,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 语音备忘录右侧动态预览面板：展示实时录音计时振幅波形或选中录音回放进度波形
class _VoiceMemoPreviewPane extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _VoiceMemoPreviewPane({required this.skin, required this.controller});

  @override
  Widget build(BuildContext context) {
    if (controller.isRecordingMemo) {
      final peaks = controller.liveRecordingPeaks.isEmpty
          ? const [0.18, 0.35, 0.52, 0.28, 0.64, 0.42]
          : controller.liveRecordingPeaks;
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: skin.accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '● REC · ${controller.memoRecordingFormat}',
                style: TextStyle(
                  color: skin.accent,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _fmtSec(controller.recordingSeconds),
              style: TextStyle(
                color: skin.primaryText,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 40,
              width: double.infinity,
              child: CustomPaint(
                painter: _MemoBarsPainter(
                  peaks: peaks,
                  progress: 1.0,
                  activeColor: skin.accent,
                  inactiveColor: skin.divider,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '正在采样麦克风波形...',
              style: TextStyle(color: skin.secondaryText, fontSize: 10),
            ),
          ],
        ),
      );
    }

    final preview = controller.previewedMemo;
    if (preview != null) {
      final isPlayingThis = controller.playingMemoId == preview.id;
      final totalMs = math.max(1, preview.duration.inMilliseconds);
      final ratio = isPlayingThis
          ? (controller.memoPlaybackPosition.inMilliseconds / totalMs)
              .clamp(0.0, 1.0)
          : 1.0;
      final peaks = preview.waveformPeaks.isEmpty
          ? const [0.30, 0.58, 0.82, 0.46, 0.68, 0.38, 0.54, 0.42]
          : preview.waveformPeaks;

      return Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isPlayingThis ? Icons.graphic_eq : Icons.audiotrack_outlined,
              size: 30,
              color: isPlayingThis ? skin.accent : skin.primaryText,
            ),
            const SizedBox(height: 6),
            Text(
              preview.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: skin.primaryText,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              '${preview.format} · ${preview.createdLabel}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: skin.secondaryText, fontSize: 10),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 34,
              width: double.infinity,
              child: CustomPaint(
                painter: _MemoBarsPainter(
                  peaks: peaks,
                  progress: ratio,
                  activeColor: isPlayingThis ? skin.accent : skin.primaryText,
                  inactiveColor: skin.divider,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isPlayingThis
                  ? '${_fmtSec(controller.memoPlaybackPosition.inSeconds)} / ${preview.formattedDuration}'
                  : preview.formattedDuration,
              style: TextStyle(
                color: isPlayingThis ? skin.accent : skin.secondaryText,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.mic_none, size: 44, color: skin.primaryText),
            const SizedBox(height: 10),
            Text(
              '语音备忘录',
              style: TextStyle(
                color: skin.primaryText,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${controller.memos.length} 条录音 (${controller.memoRecordingFormat})',
              style: TextStyle(color: skin.secondaryText, fontSize: 10.5),
            ),
          ],
        ),
      ),
    );
  }

  static String _fmtSec(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class _MemoBarsPainter extends CustomPainter {
  final List<double> peaks;
  final double progress;
  final Color activeColor;
  final Color inactiveColor;

  const _MemoBarsPainter({
    required this.peaks,
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (peaks.isEmpty) return;
    final count = peaks.length;
    final step = size.width / count;
    final barW = math.max(2.0, step * 0.52);
    final activeIdx = (count * progress).round();

    for (var i = 0; i < count; i++) {
      final h = math.max(3.0, size.height * peaks[i].clamp(0.12, 1.0));
      final x = i * step + (step - barW) / 2;
      final y = (size.height - h) / 2;
      final paint = Paint()
        ..color = i <= activeIdx ? activeColor : inactiveColor;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, barW, h),
          const Radius.circular(1.5),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MemoBarsPainter oldDelegate) {
    return oldDelegate.peaks != peaks ||
        oldDelegate.progress != progress ||
        oldDelegate.activeColor != activeColor;
  }
}

/// 3D 透视 Album Flow 封面流（支持视口裁剪 60fps 渲染、中心键翻转背面选曲点播与快捷检索过滤）
class _AlbumFlowView extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _AlbumFlowView({required this.skin, required this.controller});

  static const int _visibleRadius = 3;

  @override
  Widget build(BuildContext context) {
    final albums = controller.filteredAlbumFlowAlbums;
    final filterText = controller.albumFlowFilter;

    if (albums.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_off_rounded, size: 38, color: skin.secondaryText),
            const SizedBox(height: 8),
            Text(
              filterText.isEmpty ? '当前音源暂无专辑' : '未找到匹配 "$filterText" 的专辑',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: skin.primaryText,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            GestureDetector(
              onTap: () => controller.setAlbumFlowFilter(''),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: skin.statusBarBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: skin.accent),
                ),
                child: Text(
                  '按中心键修改筛选 · 或点此清除',
                  style: TextStyle(
                    color: skin.accent,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final focusIdx = controller.albumFlowIndex.clamp(0, albums.length - 1);
    final focused = albums[focusIdx];
    final isFlipped = controller.isAlbumFlowFlipped;

    // 仅构建焦点附近 [-3, +3] 的可见窗口，并按从远到近（画家算法 Z-order）排序，确保千张专辑 60fps
    final startIdx = math.max(0, focusIdx - _visibleRadius);
    final endIdx = math.min(albums.length - 1, focusIdx + _visibleRadius);
    final visibleIndices = <int>[
      for (var i = startIdx; i <= endIdx; i++) i,
    ]..sort((a, b) => (b - focusIdx).abs().compareTo((a - focusIdx).abs()));

    return Column(
      children: [
        // 顶部紧凑计数与快捷检索过滤胶囊栏
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
          child: Row(
            children: [
              Text(
                '${focusIdx + 1} / ${albums.length}',
                style: TextStyle(
                  color: skin.secondaryText,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (filterText.isNotEmpty) ...[
                GestureDetector(
                  onTap: () => controller.setAlbumFlowFilter(''),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: skin.accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: skin.accent.withValues(alpha: 0.5),
                        width: 0.8,
                      ),
                    ),
                    child: Text(
                      '筛选: $filterText ✕',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: skin.accent,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              GestureDetector(
                onTap: controller.openAlbumFlowFilterInput,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: skin.statusBarBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: skin.divider, width: 0.8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.search_rounded, size: 11, color: skin.primaryText),
                      const SizedBox(width: 3),
                      Text(
                        '检索',
                        style: TextStyle(
                          color: skin.primaryText,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        // 中央 3D 透视封面流 / 180° 翻转曲目背面舞台（底层叠加聚焦专辑主色环境弥散光晕）
        Expanded(
          child: isFlipped
              ? _AlbumFlowFlippedBackCard(
                  key: ValueKey('flipped-${focused.id}'),
                  skin: skin,
                  controller: controller,
                  album: focused,
                )
              : Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: IgnorePointer(
                        child: AnimatedContainer(
                          key: const ValueKey('album-flow-ambient-glow'),
                          duration: const Duration(milliseconds: 320),
                          curve: Curves.easeOut,
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: const Alignment(0.0, -0.06),
                              radius: 0.78,
                              colors: [
                                focused.coverPrimary.withValues(alpha: 0.24),
                                focused.coverSecondary.withValues(alpha: 0.11),
                                skin.screenBg.withValues(alpha: 0.0),
                              ],
                              stops: const [0.0, 0.48, 1.0],
                            ),
                          ),
                        ),
                      ),
                    ),
                    ...visibleIndices.map((i) {
                      final album = albums[i];
                      final delta = i - focusIdx;
                      final absDelta = delta.abs();
                      final sign = delta == 0 ? 0.0 : (delta > 0 ? 1.0 : -1.0);
                      final offsetX = delta == 0
                          ? 0.0
                          : sign * (66.0 + (absDelta - 1) * 44.0);
                      final scale = delta == 0
                          ? 1.0
                          : math.max(0.58, 0.76 - (absDelta - 1) * 0.10);
                      final rotY = delta == 0 ? 0.0 : (delta > 0 ? -0.72 : 0.72);
                      final opacity = delta == 0
                          ? 1.0
                          : math.max(0.22, 0.88 - absDelta * 0.24);

                      return AnimatedContainer(
                        key: ValueKey('cf-card-${album.id}'),
                        duration: const Duration(milliseconds: 210),
                        curve: Curves.easeOutCubic,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.0024)
                          ..translateByDouble(
                            offsetX,
                            delta == 0 ? -4.0 : 4.0,
                            -absDelta * 46.0,
                            1.0,
                          )
                          ..rotateY(rotY)
                          ..scaleByDouble(scale, scale, 1.0, 1.0),
                        transformAlignment: Alignment.center,
                        child: RepaintBoundary(
                          child: Opacity(
                            opacity: opacity,
                            child: _CoverFlowCardWithReflection(
                              album: album,
                              size: 116,
                              skin: skin,
                              cacheManager: controller.artworkCache,
                              isFocused: delta == 0,
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
        ),
        // 底部聚焦专辑标题与操作指引
        if (!isFlipped)
          Padding(
            padding: const EdgeInsets.only(bottom: 10, left: 16, right: 16),
            child: Column(
              children: [
                Text(
                  focused.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: skin.primaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${focused.artist} · ${focused.year} · 中心键翻转选曲',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: skin.secondaryText, fontSize: 10.5),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 带经典底部镜面微倒影的 3D Cover Flow 单张封面卡片
class _CoverFlowCardWithReflection extends StatelessWidget {
  final AlbumModel album;
  final double size;
  final SkinModel skin;
  final ArtworkCacheManager cacheManager;
  final bool isFocused;

  const _CoverFlowCardWithReflection({
    required this.album,
    required this.size,
    required this.skin,
    required this.cacheManager,
    required this.isFocused,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _AlbumArtBox(
          album: album,
          size: size,
          cacheManager: cacheManager,
        ),
        const SizedBox(height: 3),
        // 经典 Cover Flow 地面渐变倒影条
        Container(
          width: size * 0.94,
          height: 14,
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                album.coverSecondary.withValues(alpha: isFocused ? 0.26 : 0.14),
                skin.screenBg.withValues(alpha: 0.0),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 中心键 180° 3D 翻转后的专辑背面曲目列表与快捷检索卡片
class _AlbumFlowFlippedBackCard extends StatefulWidget {
  final SkinModel skin;
  final PodController controller;
  final AlbumModel album;

  const _AlbumFlowFlippedBackCard({
    super.key,
    required this.skin,
    required this.controller,
    required this.album,
  });

  @override
  State<_AlbumFlowFlippedBackCard> createState() =>
      _AlbumFlowFlippedBackCardState();
}

class _AlbumFlowFlippedBackCardState extends State<_AlbumFlowFlippedBackCard> {
  static const double _rowHeight = 26.0;
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void didUpdateWidget(covariant _AlbumFlowFlippedBackCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToSelected());
  }

  void _scrollToSelected() {
    if (!_scrollCtrl.hasClients) return;
    final items = widget.controller.albumFlowBackItems(widget.album);
    if (items.isEmpty) return;
    final idx =
        widget.controller.albumFlowBackSelectedIndex.clamp(0, items.length - 1);
    final viewport = _scrollCtrl.position.viewportDimension;
    final cur = _scrollCtrl.offset;
    final top = idx * _rowHeight;
    final bottom = top + _rowHeight;
    double? target;
    if (top < cur) {
      target = top;
    } else if (bottom > cur + viewport - 4) {
      target = bottom - viewport + 4;
    }
    if (target != null) {
      _scrollCtrl.jumpTo(
        target.clamp(0.0, _scrollCtrl.position.maxScrollExtent),
      );
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.skin;
    final album = widget.album;
    final items = widget.controller.albumFlowBackItems(album);
    final selectedIdx = items.isEmpty
        ? 0
        : widget.controller.albumFlowBackSelectedIndex.clamp(0, items.length - 1);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: math.pi),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutBack,
      builder: (context, angle, child) {
        final showBackContent = angle >= (math.pi / 2);
        final matrix = Matrix4.identity()
          ..setEntry(3, 2, 0.002)
          ..rotateY(showBackContent ? (angle - math.pi) : angle);
        return Transform(
          alignment: Alignment.center,
          transform: matrix,
          child: showBackContent
              ? child
              : Center(
                  child: _AlbumArtBox(
                    album: album,
                    size: 126,
                    cacheManager: widget.controller.artworkCache,
                  ),
                ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
        child: Container(
          decoration: BoxDecoration(
            color: skin.statusBarBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: skin.accent.withValues(alpha: 0.55)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              // 背面顶栏：迷你封面 + 专辑名与歌手
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: skin.divider, width: 0.8),
                  ),
                ),
                child: Row(
                  children: [
                    _AlbumArtBox(
                      album: album,
                      size: 28,
                      cacheManager: widget.controller.artworkCache,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            album.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: skin.primaryText,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${album.artist} · ${album.tracks.length} 首 (MENU 翻回)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: skin.secondaryText,
                              fontSize: 9.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // 背面曲目与快捷检索列表
              Expanded(
                child: ListView.builder(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final isSelected = index == selectedIdx;
                    return GestureDetector(
                      onTap: item.onSelect,
                      child: Container(
                        height: _rowHeight,
                        margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        decoration: isSelected
                            ? BoxDecoration(
                                borderRadius: BorderRadius.circular(7),
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    skin.highlightBg,
                                    skin.highlightBgBottom,
                                  ],
                                ),
                              )
                            : null,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isSelected
                                      ? skin.highlightText
                                      : skin.primaryText,
                                  fontSize: 11.5,
                                  fontWeight: isSelected
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                            if (item.trailing != null &&
                                item.trailing!.isNotEmpty)
                              Text(
                                item.trailing!,
                                style: TextStyle(
                                  color: isSelected
                                      ? skin.highlightText.withValues(alpha: 0.9)
                                      : skin.secondaryText,
                                  fontSize: 10,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// UltraPod 原版风格正在播放页：全幅呼吸缩放封面 + 底部暗角渐变 + 左下角歌名 + 弹性波形 Scrubber
class _NowPlayingView extends StatefulWidget {
  final SkinModel skin;
  final PodController controller;

  const _NowPlayingView({required this.skin, required this.controller});

  @override
  State<_NowPlayingView> createState() => _NowPlayingViewState();
}

class _NowPlayingViewState extends State<_NowPlayingView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  StreamSubscription<PodInputAction>? _inputSub;
  Timer? _scrubTimer;
  bool _isScrubbing = false;
  int _scrubDirection = 1;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    if (widget.controller.isPlaying) {
      _animController.repeat();
    }
    _subscribeInput();
  }

  void _subscribeInput() {
    _inputSub?.cancel();
    _inputSub = widget.controller.inputBus.stream.listen(_onInputAction);
  }

  void _onInputAction(PodInputAction action) {
    if (!mounted) return;
    final controller = widget.controller;
    if (controller.currentPage != PodPageType.nowPlaying) return;
    if (controller.showNowPlayingControls) return;
    if (action != PodInputAction.scrollNext &&
        action != PodInputAction.scrollPrev) {
      return;
    }

    final dir = action == PodInputAction.scrollNext ? 1 : -1;
    _scrubTimer?.cancel();
    if (!_isScrubbing || _scrubDirection != dir) {
      setState(() {
        _isScrubbing = true;
        _scrubDirection = dir;
      });
    }
    HapticFeedback.selectionClick();
    _scrubTimer = Timer(const Duration(milliseconds: 650), () {
      if (!mounted) return;
      setState(() => _isScrubbing = false);
    });
  }

  @override
  void didUpdateWidget(covariant _NowPlayingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _subscribeInput();
    }
    if (widget.controller.isPlaying && !_animController.isAnimating) {
      _animController.repeat();
    } else if (!widget.controller.isPlaying && _animController.isAnimating) {
      _animController.stop();
    }
  }

  @override
  void dispose() {
    _inputSub?.cancel();
    _scrubTimer?.cancel();
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.skin;
    final controller = widget.controller;
    final album = controller.playingAlbum;
    final totalSec = math.max(1, controller.duration.inSeconds);
    final currentSec = controller.position.inSeconds.clamp(0, totalSec);

    return ColoredBox(
      color: skin.screenBezel,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 全幅背景封面（Apple Music 风格播放/暂停呼吸缩放 + 圆角收放）
          AnimatedScale(
            key: const ValueKey('now-playing-artwork-scale'),
            scale: controller.isPlaying ? 1.0 : 0.94,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(
                  controller.isPlaying ? 0.0 : 14.0,
                ),
                boxShadow: controller.isPlaying
                    ? const []
                    : [
                        BoxShadow(
                          color: skin.screenBezel.withValues(alpha: 0.65),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
              ),
              child: AnimatedBuilder(
                animation: _animController,
                builder: (context, _) => _FullBleedArtwork(
                  album: album,
                  spinAngle: _animController.value * 2 * math.pi,
                  cacheManager: controller.artworkCache,
                ),
              ),
            ),
          ),
          // 底部高斯暗角过渡遮罩（贴合 UltraPod 视觉）
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    skin.screenBezel.withValues(alpha: 0.18),
                    skin.screenBezel.withValues(alpha: 0.0),
                    skin.screenBezel.withValues(alpha: 0.58),
                    skin.screenBezel.withValues(alpha: 0.90),
                  ],
                  stops: const [0.0, 0.35, 0.72, 1.0],
                ),
              ),
            ),
          ),
          // LRC 同步歌词浮层（按第 1 次中心键切换）
          if (controller.showLyrics)
            _LyricsOverlay(skin: skin, controller: controller),
          // 快捷播放控制面板 HUD（按第 2 次中心键切换：模式/0.1x-2.0x倍速/睡眠定时/收藏/队列）
          if (controller.showNowPlayingControls)
            _NowPlayingControlHud(skin: skin, controller: controller),
          // 左下角曲目信息 + 底部贯穿弹性波形进度条 + Scrubber 目标时间气泡
          Positioned(
            left: 16,
            right: 16,
            bottom: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            controller.playingTrackTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: skin.highlightText,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${album.artist} — ${album.title}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: skin.highlightText.withValues(alpha: 0.78),
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${_fmt(currentSec)} / ${_fmt(totalSec)}',
                      style: TextStyle(
                        color: skin.highlightText.withValues(alpha: 0.76),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                // 转盘快进/快退时浮现的精准时间气泡（Scrubber Physics）
                Align(
                  alignment: Alignment(
                    (controller.progress.clamp(0.0, 1.0) * 2.0 - 1.0)
                        .clamp(-0.82, 0.82),
                    0.0,
                  ),
                  child: AnimatedOpacity(
                    opacity: _isScrubbing ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 140),
                    child: AnimatedScale(
                      scale: _isScrubbing ? 1.0 : 0.85,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutBack,
                      child: Container(
                        key: const ValueKey('now-playing-scrub-bubble'),
                        margin: const EdgeInsets.only(top: 6, bottom: 2),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: skin.screenBezel.withValues(alpha: 0.86),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: skin.accent.withValues(alpha: 0.8),
                            width: 0.9,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _scrubDirection >= 0
                                  ? Icons.fast_forward_rounded
                                  : Icons.fast_rewind_rounded,
                              size: 12,
                              color: skin.accent,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${_fmt(currentSec)} / ${_fmt(totalSec)}',
                              style: TextStyle(
                                color: skin.highlightText,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                AnimatedContainer(
                  key: const ValueKey('now-playing-waveform-box'),
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutBack,
                  height: _isScrubbing ? 30.0 : 22.0,
                  width: double.infinity,
                  child: AnimatedBuilder(
                    animation: _animController,
                    builder: (context, _) => CustomPaint(
                      painter: _WaveformProgressPainter(
                        progress: controller.progress,
                        phase: controller.isPlaying
                            ? _animController.value * 24 * math.pi
                            : 0.0,
                        activeColor: skin.accent,
                        inactiveColor:
                            skin.highlightText.withValues(alpha: 0.36),
                        headHighlightColor: skin.highlightText,
                        isScrubbing: _isScrubbing,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _fmt(int s) {
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final r = (s % 60).toString().padLeft(2, '0');
    return '$m:$r';
  }
}

class _LyricsOverlay extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _LyricsOverlay({required this.skin, required this.controller});

  @override
  Widget build(BuildContext context) {
    final doc = LrcDocument.parse(controller.playingTrack?.lyrics);
    final activeIdx = doc.activeIndexAt(controller.position);
    final prevText = (activeIdx > 0 && activeIdx - 1 < doc.lines.length)
        ? doc.lines[activeIdx - 1].text
        : '';
    final currText = (activeIdx >= 0 && activeIdx < doc.lines.length)
        ? doc.lines[activeIdx].text
        : (!controller.activeCapabilities.supportsLyrics
            ? '${controller.activeSource.label} 暂不开放同步歌词文本'
            : '暂无歌词 · 转动转盘快进快退');
    final nextText = (activeIdx >= 0 && activeIdx + 1 < doc.lines.length)
        ? doc.lines[activeIdx + 1].text
        : '再按中心键打开播放控制面板';

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                skin.screenBezel.withValues(alpha: 0.72),
                skin.screenBezel.withValues(alpha: 0.56),
                skin.screenBezel.withValues(alpha: 0.78),
              ],
            ),
          ),
          padding: const EdgeInsets.fromLTRB(22, 46, 22, 74),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (prevText.isNotEmpty)
                Text(
                  prevText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: skin.highlightText.withValues(alpha: 0.44),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              const SizedBox(height: 12),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Text(
                  currText,
                  key: ValueKey('lyric-$activeIdx-$currText'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: skin.highlightText,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                    shadows: [
                      Shadow(
                        color: skin.accent.withValues(alpha: 0.65),
                        blurRadius: 16,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                nextText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: skin.highlightText.withValues(alpha: 0.48),
                  fontSize: 11.8,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NowPlayingControlHud extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _NowPlayingControlHud({required this.skin, required this.controller});

  @override
  Widget build(BuildContext context) {
    final controls = controller.nowPlayingControlItems();
    final sel = controls.isEmpty
        ? 0
        : controller.nowPlayingControlIndex.clamp(0, controls.length - 1);
    final notice = controller.capabilityNotice;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          color: skin.screenBezel.withValues(alpha: 0.64),
          padding: const EdgeInsets.fromLTRB(16, 46, 16, 72),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Container(
                    decoration: BoxDecoration(
                      color: skin.statusBarBg.withValues(alpha: 0.90),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: skin.highlightText.withValues(alpha: 0.14),
                        width: 0.9,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(
                        vertical: 5,
                        horizontal: 5,
                      ),
                      itemCount: controls.length,
                      itemBuilder: (context, index) {
                        final item = controls[index];
                        final isSelected = index == sel;
                        return Container(
                          height: 29,
                          margin: const EdgeInsets.symmetric(vertical: 1),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: isSelected
                              ? BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      skin.highlightBg,
                                      skin.highlightBgBottom,
                                    ],
                                  ),
                                )
                              : null,
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isSelected
                                        ? skin.highlightText
                                        : skin.primaryText,
                                    fontSize: 12,
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (item.trailing != null &&
                                  item.trailing!.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? skin.highlightText
                                            .withValues(alpha: 0.22)
                                        : skin.divider.withValues(alpha: 0.45),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    item.trailing!,
                                    style: TextStyle(
                                      color: isSelected
                                          ? skin.highlightText
                                          : skin.secondaryText,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (notice != null && notice.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    key: const ValueKey('capability-degraded-notice'),
                    width: double.infinity,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: skin.statusBarBg.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: skin.accent.withValues(alpha: 0.55),
                        width: 0.9,
                      ),
                    ),
                    child: Text(
                      notice,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: skin.accent,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FullBleedArtwork extends StatelessWidget {
  final AlbumModel album;
  final double spinAngle;
  final ArtworkCacheManager? cacheManager;

  const _FullBleedArtwork({
    required this.album,
    required this.spinAngle,
    this.cacheManager,
  });

  @override
  Widget build(BuildContext context) {
    return _CachedArtworkImage(
      album: album,
      cacheManager: cacheManager ?? ArtworkCacheManager.instance,
      fit: BoxFit.cover,
      fallbackBuilder: _buildFallback,
    );
  }

  Widget _buildFallback() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [album.coverPrimary, album.coverSecondary],
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: -30,
            right: -30,
            child: Container(
              width: 190,
              height: 190,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.12),
              ),
            ),
          ),
          Transform.rotate(
            angle: spinAngle,
            child: Icon(
              Icons.album,
              size: 132,
              color: Colors.white.withValues(alpha: 0.24),
            ),
          ),
        ],
      ),
    );
  }
}

class _WaveformProgressPainter extends CustomPainter {
  final double progress;
  final double phase;
  final Color activeColor;
  final Color inactiveColor;
  final Color headHighlightColor;
  final bool isScrubbing;

  const _WaveformProgressPainter({
    required this.progress,
    required this.phase,
    required this.activeColor,
    required this.inactiveColor,
    required this.headHighlightColor,
    this.isScrubbing = false,
  });

  static const List<double> _bars = [
    0.28, 0.52, 0.85, 0.42, 0.68, 0.95, 0.36, 0.74, 0.62, 0.90, 0.48, 0.32,
    0.78, 0.92, 0.56, 0.40, 0.82, 0.66, 0.30, 0.72, 0.96, 0.54, 0.44, 0.80,
    0.64, 0.38, 0.86, 0.70, 0.46, 0.92, 0.58, 0.34, 0.76, 0.88, 0.50, 0.42,
    0.68, 0.84, 0.46, 0.60, 0.78, 0.36, 0.52, 0.66, 0.30,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final count = _bars.length;
    final step = size.width / count;
    final barWidth = math.max(2.0, step * (isScrubbing ? 0.52 : 0.46));
    final activeIdx = (count * progress).round().clamp(0, count - 1);

    for (var i = 0; i < count; i++) {
      final pulse =
          phase == 0.0 ? 1.0 : (0.82 + 0.18 * math.sin(phase + i * 0.65));
      final distFromHead = (i - activeIdx).abs();
      final scrubBoost =
          isScrubbing && distFromHead <= 2 ? (1.16 - distFromHead * 0.05) : 1.0;
      final h = math.max(
        3.0,
        size.height * (_bars[i] * pulse * scrubBoost).clamp(0.18, 1.0),
      );
      final x = i * step + (step - barWidth) / 2;
      final y = (size.height - h) / 2;

      final isHead = isScrubbing && i == activeIdx;
      final paint = Paint()
        ..color = isHead
            ? headHighlightColor
            : (i <= activeIdx ? activeColor : inactiveColor)
        ..style = PaintingStyle.fill;

      if (isHead) {
        final glowPaint = Paint()
          ..color = activeColor.withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - 1.5, y - 2, barWidth + 3, h + 4),
            const Radius.circular(2.5),
          ),
          glowPaint,
        );
      }

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, barWidth, h),
          const Radius.circular(1.5),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformProgressPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.phase != phase ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.inactiveColor != inactiveColor ||
        oldDelegate.headHighlightColor != headHighlightColor ||
        oldDelegate.isScrubbing != isScrubbing;
  }
}

class _AlbumArtBox extends StatelessWidget {
  final AlbumModel album;
  final double size;
  final ArtworkCacheManager? cacheManager;

  const _AlbumArtBox({
    required this.album,
    required this.size,
    this.cacheManager,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [album.coverPrimary, album.coverSecondary],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.32),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: _CachedArtworkImage(
        album: album,
        cacheManager: cacheManager ?? ArtworkCacheManager.instance,
        width: size,
        height: size,
        fit: BoxFit.cover,
        fallbackBuilder: _fallbackIcon,
      ),
    );
  }

  Widget _fallbackIcon() {
    return Center(
      child: Icon(
        Icons.album_outlined,
        size: size * 0.48,
        color: Colors.white.withValues(alpha: 0.85),
      ),
    );
  }
}

/// 三级缓存驱动的专辑封面加载器：L1 同步命中直出，L2/L3 异步懒加载无闪烁切换
class _CachedArtworkImage extends StatefulWidget {
  final AlbumModel album;
  final ArtworkCacheManager cacheManager;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget Function() fallbackBuilder;

  const _CachedArtworkImage({
    required this.album,
    required this.cacheManager,
    this.width,
    this.height,
    required this.fit,
    required this.fallbackBuilder,
  });

  @override
  State<_CachedArtworkImage> createState() => _CachedArtworkImageState();
}

class _CachedArtworkImageState extends State<_CachedArtworkImage> {
  Uint8List? _resolvedBytes;
  String? _activeKey;

  @override
  void initState() {
    super.initState();
    _syncOrLoadArtwork();
  }

  @override
  void didUpdateWidget(covariant _CachedArtworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newKey = ArtworkCacheManager.cacheKeyForAlbum(widget.album);
    if (newKey != _activeKey ||
        !identical(oldWidget.album.artworkBytes, widget.album.artworkBytes)) {
      _syncOrLoadArtwork();
    }
  }

  void _syncOrLoadArtwork() {
    _activeKey = ArtworkCacheManager.cacheKeyForAlbum(widget.album);
    final immediate = widget.cacheManager.peekMemoryForAlbum(widget.album);
    if (immediate != null && immediate.isNotEmpty) {
      _resolvedBytes = immediate;
      return;
    }
    _resolvedBytes = null;
    final expectedKey = _activeKey;
    if (expectedKey == null) return;

    widget.cacheManager.resolveAlbumArtwork(widget.album).then((loaded) {
      if (!mounted || _activeKey != expectedKey) return;
      if (loaded != null && loaded.isNotEmpty) {
        setState(() {
          _resolvedBytes = loaded;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _resolvedBytes;
    if (bytes != null && bytes.isNotEmpty) {
      return Image.memory(
        bytes,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => widget.fallbackBuilder(),
      );
    }
    return widget.fallbackBuilder();
  }
}

/// Navidrome / OpenSubsonic 服务器状态与离线缓存右侧动态预览窗
class _SubsonicStatusPreviewPane extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _SubsonicStatusPreviewPane({
    required this.skin,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final adapter = controller.subsonicSourceAdapter;
    final cfg = adapter.config;
    final ping = adapter.lastPingResult;
    final cache = adapter.offlineCache;

    final statusLabel = ping != null
        ? (ping.ok ? '● 在线 (${ping.serverType})' : '● 连接异常')
        : (cfg.isConfigured ? '● 待测试凭证' : '○ 未配置服务器');

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: skin.accent.withValues(alpha: 0.14),
              border: Border.all(
                color: skin.accent.withValues(alpha: 0.35),
                width: 1.2,
              ),
            ),
            child: Icon(
              Icons.dns_rounded,
              size: 28,
              color: skin.accent,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            statusLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: (ping?.ok == true) ? skin.accent : skin.primaryText,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            cfg.serverUrl.isEmpty ? '支持 Navidrome / Gonic' : cfg.normalizedBaseUrl,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(color: skin.secondaryText, fontSize: 9.5),
          ),
          const SizedBox(height: 3),
          Text(
            '认证: ${cfg.maskedTokenSummary}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: skin.secondaryText, fontSize: 9),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: skin.statusBarBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: skin.divider, width: 0.8),
            ),
            child: Text(
              '离线缓存: ${cache.cachedTrackCount} 首 (${cache.formattedSize})',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: skin.primaryText,
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (controller.lastScanMessage != null) ...[
            const SizedBox(height: 6),
            Text(
              controller.lastScanMessage!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: skin.accent, fontSize: 9),
            ),
          ],
        ],
      ),
    );
  }
}

/// Apple Music (MusicKit) 配置页右侧状态与能力边界预览面板
class _AppleMusicPreviewPane extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _AppleMusicPreviewPane({
    required this.skin,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final adapter = controller.appleMusicAdapter;
    final status = adapter.platformStatus;
    final caps = adapter.getCapabilities();
    final titleLine = adapter.isLinuxReceiverMode
        ? '● AirPlay 2 接收端'
        : (adapter.isAuthorized
            ? '● MusicKit 已授权'
            : '○ ${status.authStatus.label}');
    final subLine = adapter.isLinuxReceiverMode
        ? '仅支持 iOS 隔空投屏播放'
        : (adapter.isExternalPlaybackReady
            ? '原生 DRM 播放器已就绪 (ALAC)'
            : '无倍速 · 无离线导出 · 只读队列');

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: skin.accent.withValues(alpha: 0.14),
              border: Border.all(
                color: skin.accent.withValues(alpha: 0.35),
                width: 1.2,
              ),
            ),
            child: Icon(Icons.music_note_rounded, size: 26, color: skin.accent),
          ),
          const SizedBox(height: 8),
          Text(
            titleLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: adapter.isAuthorized ? skin.accent : skin.primaryText,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subLine,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(color: skin.secondaryText, fontSize: 9.5),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: skin.statusBarBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: skin.divider, width: 0.8),
            ),
            child: Text(
              caps.isReceiverOnly
                  ? '接收模式: AirPlay 2'
                  : '倍速:${caps.supportsPlaybackSpeed ? "开" : "不支持"} · 离线:${caps.supportsOfflineCache ? "开" : "DRM限制"}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: skin.primaryText,
                fontSize: 9,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if ((controller.capabilityNotice ?? controller.lastScanMessage) !=
              null) ...[
            const SizedBox(height: 6),
            Text(
              (controller.capabilityNotice ?? controller.lastScanMessage)!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: skin.accent, fontSize: 9),
            ),
          ],
        ],
      ),
    );
  }
}

/// Spotify (OAuth 2.0 PKCE + App Remote) 配置页右侧状态与错误提示预览面板
class _SpotifyPreviewPane extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _SpotifyPreviewPane({
    required this.skin,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final adapter = controller.spotifyAdapter;
    final remote = adapter.remoteStatus;
    final titleLine = adapter.isLoggedIn
        ? '● ${adapter.accountDisplayName.isEmpty ? "Spotify 已登录" : adapter.accountDisplayName} (${adapter.accountTierLabel})'
        : (adapter.isConfigured ? '○ 待 OAuth PKCE 授权' : '○ 未配置 Client ID');
    final subLine = adapter.isNonPremiumAccount
        ? '非 Premium 仅支持浏览，完整点播需 Premium'
        : (remote.isConnected
            ? 'SpotifyAppRemote 已连接，支持实时控制'
            : 'App Remote: ${remote.connectionState.label}');

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: skin.accent.withValues(alpha: 0.14),
              border: Border.all(
                color: skin.accent.withValues(alpha: 0.35),
                width: 1.2,
              ),
            ),
            child: Icon(Icons.graphic_eq_rounded, size: 26, color: skin.accent),
          ),
          const SizedBox(height: 8),
          Text(
            titleLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: adapter.isLoggedIn ? skin.accent : skin.primaryText,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subLine,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(color: skin.secondaryText, fontSize: 9.5),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: skin.statusBarBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: skin.divider, width: 0.8),
            ),
            child: Text(
              'OAuth PKCE · ${adapter.isNonPremiumAccount ? "免费版受限" : (remote.isConnected ? "Remote 在线" : "Web API 浏览")}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: skin.primaryText,
                fontSize: 9,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if ((controller.capabilityNotice ?? controller.lastScanMessage) !=
              null) ...[
            const SizedBox(height: 6),
            Text(
              (controller.capabilityNotice ?? controller.lastScanMessage)!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: skin.accent, fontSize: 9),
            ),
          ],
        ],
      ),
    );
  }
}

/// 开放曲库（Internet Archive / Jamendo / SoundCloud）配置右侧状态预览卡片
class _OpenSourcePreviewPane extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _OpenSourcePreviewPane({
    required this.skin,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final target =
        controller.previewedOpenSource ?? AudioSourceType.internetArchive;
    String statusLine;
    String subLine;
    if (target == AudioSourceType.internetArchive) {
      statusLine = controller.internetArchiveAdapter.hasRemoteCatalog
          ? '● 已同步公开音频档案'
          : '● 免 Key 官方公开直连';
      subLine = 'archive.org (MP3 / FLAC / OGG)';
    } else if (target == AudioSourceType.jamendo) {
      statusLine = controller.jamendoAdapter.isConfigured
          ? '● Client ID 已就绪'
          : '○ 待配置 Client ID';
      subLine = '独立音乐曲库 + 24h 电台流';
    } else {
      statusLine = controller.soundCloudAdapter.isConfigured
          ? '● Client ID 已就绪'
          : '○ 预留 Client ID 配置';
      subLine = 'SoundCloud 公开音频流适配';
    }

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: skin.accent.withValues(alpha: 0.14),
              border: Border.all(
                color: skin.accent.withValues(alpha: 0.35),
                width: 1.2,
              ),
            ),
            child: Icon(target.icon, size: 26, color: skin.accent),
          ),
          const SizedBox(height: 8),
          Text(
            target.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: skin.primaryText,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            statusLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: skin.accent,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(color: skin.secondaryText, fontSize: 9.5),
          ),
          if (controller.lastScanMessage != null) ...[
            const SizedBox(height: 6),
            Text(
              controller.lastScanMessage!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: skin.accent, fontSize: 9),
            ),
          ],
        ],
      ),
    );
  }
}

/// 屏内经典 iPod 转盘字符选择器 + 原生键盘弹窗双模输入组件
class _WheelTextInputView extends StatefulWidget {
  final SkinModel skin;
  final PodController controller;

  const _WheelTextInputView({
    required this.skin,
    required this.controller,
  });

  @override
  State<_WheelTextInputView> createState() => _WheelTextInputViewState();
}

class _WheelTextInputViewState extends State<_WheelTextInputView> {
  bool _dialogShowing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkNativeDialog());
  }

  @override
  void didUpdateWidget(covariant _WheelTextInputView oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkNativeDialog());
  }

  Future<void> _checkNativeDialog() async {
    if (!mounted || _dialogShowing) return;
    final session = widget.controller.wheelInputSession;
    if (session == null || !session.requestNativeDialog) return;

    widget.controller.acknowledgeNativeInputDialogRequest();
    _dialogShowing = true;
    final skin = widget.skin;

    try {
      final submitted = await showDialog<String>(
        context: context,
        builder: (ctx) => _NativeTextInputDialog(
          skin: skin,
          session: session,
        ),
      );

      if (submitted != null && mounted) {
        await widget.controller.submitNativeWheelTextInput(submitted);
      }
    } finally {
      _dialogShowing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.skin;
    final session = widget.controller.wheelInputSession;
    if (session == null) {
      return const SizedBox.shrink();
    }

    final tokens = session.tokens;
    final cur = session.cursorIndex.clamp(0, tokens.length - 1);

    // 提取当前焦点附近的环形滚动字符窗口（共 9 个可见槽位）
    const halfWindow = 4;
    final visibleIndices = <int>[
      for (var offset = -halfWindow; offset <= halfWindow; offset++)
        ((cur + offset) % tokens.length + tokens.length) % tokens.length,
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            session.hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: skin.secondaryText, fontSize: 10),
          ),
          const SizedBox(height: 6),
          // 顶部实时输入栏（点击可直接唤起系统原生输入框粘贴 URL/密码）
          GestureDetector(
            onTap: widget.controller.triggerNativeKeyboardForActiveInput,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: skin.statusBarBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: skin.accent.withValues(alpha: 0.65)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      session.displayText.isEmpty
                          ? '转动转盘选字，或点此打开系统键盘...'
                          : '${session.displayText}▍',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: session.displayText.isEmpty
                            ? skin.secondaryText
                            : skin.primaryText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.keyboard_alt_outlined, size: 15, color: skin.accent),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          // 中央 iPod 经典横向字符滚轮带
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(visibleIndices.length, (slot) {
                    final tokenIdx = visibleIndices[slot];
                    final token = tokens[tokenIdx];
                    final isCenter = slot == halfWindow;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      padding: EdgeInsets.symmetric(
                        horizontal: isCenter ? 11 : 7,
                        vertical: isCenter ? 8 : 5,
                      ),
                      decoration: BoxDecoration(
                        gradient: isCenter
                            ? LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [skin.highlightBg, skin.highlightBgBottom],
                              )
                            : null,
                        color: isCenter ? null : skin.statusBarBg,
                        borderRadius: BorderRadius.circular(isCenter ? 9 : 6),
                        border: Border.all(
                          color: isCenter ? skin.accent : skin.divider,
                          width: isCenter ? 1.3 : 0.8,
                        ),
                      ),
                      child: Text(
                        token.label,
                        style: TextStyle(
                          color: isCenter ? skin.highlightText : skin.primaryText,
                          fontSize: isCenter ? 13.5 : 11,
                          fontWeight:
                              isCenter ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          // 底部快捷功能条与操作提示
          Row(
            children: [
              Flexible(
                child: Text(
                  '焦点: ${tokens[cur].label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: skin.accent,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '中心键输入 · ▶‖ 完成 · MENU 返回',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(color: skin.secondaryText, fontSize: 9.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NativeTextInputDialog extends StatefulWidget {
  final SkinModel skin;
  final WheelTextInputSession session;

  const _NativeTextInputDialog({
    required this.skin,
    required this.session,
  });

  @override
  State<_NativeTextInputDialog> createState() => _NativeTextInputDialogState();
}

class _NativeTextInputDialogState extends State<_NativeTextInputDialog> {
  late final TextEditingController _textCtrl;

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: widget.session.text);
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.skin;
    final session = widget.session;
    return AlertDialog(
      backgroundColor: skin.statusBarBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: skin.divider),
      ),
      title: Text(
        session.title,
        style: TextStyle(
          color: skin.primaryText,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
      content: TextField(
        controller: _textCtrl,
        autofocus: true,
        obscureText: session.obscureText,
        style: TextStyle(color: skin.primaryText, fontSize: 13.5),
        decoration: InputDecoration(
          hintText: session.hint,
          hintStyle: TextStyle(color: skin.secondaryText, fontSize: 12),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: skin.divider),
            borderRadius: BorderRadius.circular(8),
          ),
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(color: skin.accent, width: 1.4),
            borderRadius: BorderRadius.circular(8),
          ),
          isDense: true,
        ),
        onSubmitted: (val) => Navigator.of(context).pop(val),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            '取消',
            style: TextStyle(color: skin.secondaryText),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: skin.highlightBg,
            foregroundColor: skin.highlightText,
          ),
          onPressed: () => Navigator.of(context).pop(_textCtrl.text),
          child: const Text('确定'),
        ),
      ],
    );
  }
}
