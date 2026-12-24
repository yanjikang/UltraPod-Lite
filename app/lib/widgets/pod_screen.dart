import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature, ImageFilter;
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import '../core/audio/lrc_parser.dart';
import '../core/input/pod_input_bus.dart';
import '../core/navigation/pod_state.dart';
import '../core/skin/skin_model.dart';
import 'home_app_icons.dart';
import 'liquid_glass_player.dart';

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
                  duration: const Duration(milliseconds: 300),
                  switchInCurve: Curves.easeOutQuart,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    final isNowPlayingChild =
                        child.key == const ValueKey('page-nowPlaying');
                    if (isNowPlayingChild && controller.lastTransitionIsPush) {
                      return FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.86, end: 1.0)
                              .animate(CurvedAnimation(
                            parent: animation,
                            curve: Curves.easeOutBack,
                          )),
                          child: child,
                        ),
                      );
                    }
                    final beginOffset = controller.lastTransitionIsPush
                        ? const Offset(0.28, 0.0)
                        : const Offset(-0.20, 0.0);
                    final beginScale = controller.lastTransitionIsPush
                        ? 0.96
                        : 1.03;
                    return SlideTransition(
                      position: Tween<Offset>(
                        begin: beginOffset,
                        end: Offset.zero,
                      ).animate(animation),
                      child: ScaleTransition(
                        scale: Tween<double>(begin: beginScale, end: 1.0)
                            .animate(animation),
                        child: FadeTransition(
                          opacity: animation,
                          child: child,
                        ),
                      ),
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
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 一键切换全屏动态封面按钮
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          key: const ValueKey('toggle-fullscreen-cover-btn'),
                          behavior: HitTestBehavior.opaque,
                          onTap: controller.toggleFullScreenDynamicCover,
                          child: Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: skin.screenBezel.withValues(alpha: 0.58),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: skin.highlightText.withValues(
                                  alpha: controller.isFullScreenDynamicCover
                                      ? 0.45
                                      : 0.16,
                                ),
                                width: 0.7,
                              ),
                            ),
                            child: Icon(
                              controller.isFullScreenDynamicCover
                                  ? Icons.fullscreen_exit_rounded
                                  : Icons.fullscreen_rounded,
                              size: 14,
                              color: skin.highlightText,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 3),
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
                            _MiniBatteryGlyph(
                              primaryColor: skin.highlightText,
                              secondaryColor:
                                  skin.highlightText.withValues(alpha: 0.78),
                              accentColor: skin.accent,
                              charging: false,
                            ),
                          ],
                        ),
                      ),
                    ],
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
    final isHome = depth <= 1;
    final isLight = skin.screenBg.computeLuminance() > 0.5;
    final progress = controller.progress.clamp(0.0, 1.0);

    // 与主页顶部背景保持同一基色，实现真正无界一体化顶栏（消除割裂灰条）
    final blendedTop = Color.lerp(
          skin.screenBg,
          isLight ? Colors.white : skin.statusBarBg,
          isLight ? 0.55 : 0.45,
        ) ??
        skin.screenBg;

    final badgeBg = isLight
        ? skin.primaryText.withValues(alpha: 0.048)
        : Colors.white.withValues(alpha: 0.075);
    final badgeBorder = isLight
        ? skin.primaryText.withValues(alpha: 0.09)
        : Colors.white.withValues(alpha: 0.12);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: isHome ? blendedTop : skin.screenBg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(18, topPadding + 4, 18, isHome ? 8 : 9),
            child: Row(
              children: [
                if (isHome) ...[
                  // 主页极简状态微点（播放态亮起强调色，暂停态柔和中性灰，告别笨拙双竖线）
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: controller.isPlaying
                          ? skin.accent
                          : skin.secondaryText.withValues(alpha: 0.42),
                      boxShadow: controller.isPlaying
                          ? [
                              BoxShadow(
                                color: skin.accent.withValues(alpha: 0.45),
                                blurRadius: 6,
                              ),
                            ]
                          : const [],
                    ),
                  ),
                  const SizedBox(width: 8),
                ] else if (controller.isPlaying) ...[
                  _MorphPlayPauseIcon(
                    isPlaying: true,
                    size: 12,
                    color: skin.accent,
                  ),
                  const SizedBox(width: 7),
                ],
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    layoutBuilder: (currentChild, previousChildren) => Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        ...previousChildren,
                        if (currentChild != null) currentChild,
                      ],
                    ),
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0.08, 0.0),
                          end: Offset.zero,
                        ).animate(anim),
                        child: child,
                      ),
                    ),
                    child: Row(
                      key: ValueKey('title-${controller.currentTitle}-$depth'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (parent != null && depth >= 3) ...[
                          Flexible(
                            flex: 0,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 68),
                              child: Text(
                                parent,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: skin.secondaryText
                                      .withValues(alpha: 0.72),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              '›',
                              style: TextStyle(
                                color:
                                    skin.secondaryText.withValues(alpha: 0.46),
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                        Flexible(
                          child: Text(
                            controller.currentTitle,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: skin.primaryText,
                              fontSize: isHome ? 15.0 : 14.0,
                              fontWeight: FontWeight.w700,
                              letterSpacing: isHome ? -0.35 : -0.15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                // 精致音源微胶囊（替代突兀裸文本）
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: badgeBorder, width: 0.6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: controller.isPlaying
                              ? skin.accent
                              : skin.secondaryText.withValues(alpha: 0.65),
                        ),
                      ),
                      const SizedBox(width: 4.5),
                      Text(
                        controller.activeSource.badge,
                        style: TextStyle(
                          color: skin.primaryText.withValues(alpha: 0.68),
                          fontSize: 8.6,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.55,
                          height: 1.0,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _MiniBatteryGlyph(
                  primaryColor: skin.primaryText,
                  secondaryColor: skin.secondaryText,
                  accentColor: skin.accent,
                  charging: false,
                ),
              ],
            ),
          ),
          // 主页彻底去除生硬横线；子菜单使用内缩呼吸发丝线与播放进度微光丝
          if (!isHome)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: SizedBox(
                height: 1.0,
                width: double.infinity,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(
                        color: skin.divider.withValues(alpha: 0.55),
                      ),
                    ),
                    if (progress > 0.005)
                      FractionallySizedBox(
                        widthFactor: progress,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: skin.accent.withValues(alpha: 0.85),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            )
          else if (controller.isPlaying && progress > 0.005)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: SizedBox(
                height: 1.0,
                width: double.infinity,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: progress,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            skin.accent.withValues(alpha: 0.15),
                            skin.accent.withValues(alpha: 0.70),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 拟物精密电池电量微图标
/// 现代极简细线单色电池图标（修长比例 + 柔和圆角 + 纯净高对比填充）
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
    final rimColor = primaryColor.withValues(alpha: 0.34);
    final fillColor = charging
        ? accentColor.withValues(alpha: 0.92)
        : primaryColor.withValues(alpha: 0.82);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 21,
          height: 10.5,
          padding: const EdgeInsets.all(1.7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(3.2),
            border: Border.all(
              color: rimColor,
              width: 0.95,
            ),
          ),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: 0.84,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fillColor,
                borderRadius: BorderRadius.circular(1.4),
              ),
            ),
          ),
        ),
        const SizedBox(width: 1.2),
        Container(
          width: 1.5,
          height: 4.0,
          decoration: BoxDecoration(
            color: rimColor,
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(1.4),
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

/// UltraPod 极简现代主页：纯净哑光留白 + 等粗几何线条圆角图标队列 + 极简悬浮播放条
class _HomeCarouselView extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _HomeCarouselView({required this.skin, required this.controller});

  static const List<_HomeAppMeta> _apps = [
    _HomeAppMeta(
      title: '音乐',
      subtitle: '曲库与音源',
      kind: HomeAppIconKind.music,
    ),
    _HomeAppMeta(
      title: 'Album Flow',
      subtitle: '专辑封面流',
      kind: HomeAppIconKind.albumFlow,
    ),
    _HomeAppMeta(
      title: '语音备忘录',
      subtitle: 'Voice Memos',
      kind: HomeAppIconKind.voiceMemos,
    ),
    _HomeAppMeta(
      title: '正在播放',
      subtitle: 'Now Playing',
      kind: HomeAppIconKind.nowPlaying,
    ),
    _HomeAppMeta(
      title: '设置',
      subtitle: '外观与系统',
      kind: HomeAppIconKind.settings,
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
        // 纯净哑光底色 + 底部柔和专辑色光学环境衬底（供厚玻璃舱透射折射，上半屏保持纯净）
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(
                      skin.screenBg,
                      isLight ? Colors.white : skin.statusBarBg,
                      isLight ? 0.55 : 0.45,
                    ) ??
                    skin.screenBg,
                skin.screenBg,
              ],
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: Builder(
              builder: (_) {
                final pal = controller.artworkCache.peekPaletteForAlbum(album);
                return CustomPaint(
                  painter: _HomeGlassBackdropPainter(
                    primary: pal.primary,
                    secondary: pal.secondary,
                    isLight: isLight,
                  ),
                );
              },
            ),
          ),
        ),
        Column(
          children: [
            // 中央极简横向图标队列
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                children: List.generate(_apps.length, (i) {
                  final delta = i - focusIdx;
                  final absDelta = delta.abs();
                  if (absDelta > 2) return const SizedBox.shrink();

                  final offsetX = delta == 0
                      ? 0.0
                      : delta.sign * (108.0 + (absDelta - 1) * 76.0);
                  final offsetY = delta == 0 ? -4.0 : 2.0;
                  final scale = delta == 0
                      ? 1.0
                      : (absDelta == 1 ? 0.72 : 0.54);
                  final opacity = delta == 0
                      ? 1.0
                      : (absDelta == 1 ? 0.55 : 0.18);

                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    transform: Matrix4.identity()
                      ..translateByDouble(offsetX, offsetY, 0.0, 1.0)
                      ..scaleByDouble(scale, scale, 1.0, 1.0),
                    transformAlignment: Alignment.center,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: opacity,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => controller.selectMenuIndex(
                            i,
                            activate: delta == 0,
                          ),
                          child: _HomeAppTile(
                            meta: _apps[i],
                            skin: skin,
                            isFocused: delta == 0,
                            isPlaying: controller.isPlaying,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
            // 简洁标题与副标题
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
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    focusIdx == 0
                        ? controller.activeSource.label
                        : focusedApp.subtitle,
                    style: TextStyle(
                      color: skin.secondaryText,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            // 极简分页细点
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_apps.length, (i) {
                final active = i == focusIdx;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: active ? 14 : 4,
                  height: 3.5,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    color: active
                        ? skin.accent
                        : skin.secondaryText.withValues(alpha: 0.25),
                  ),
                );
              }),
            ),
            const SizedBox(height: 12),
            // 光学染色玻璃舱播放器（左封面进专辑、中主体进播放页、右丝带播停核）
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: LiquidGlassMiniPlayer(
                skin: skin,
                album: controller.playingTrack != null ? album : null,
                title: controller.playingTrack != null
                    ? controller.playingTrackTitle
                    : '无曲目',
                subtitle: controller.playingTrack != null
                    ? album.artist
                    : '开始播放',
                progress: controller.progress,
                position: controller.position,
                duration: controller.duration,
                isPlaying: controller.isPlaying,
                cacheManager: controller.artworkCache,
                height: 70,
                onTapArtwork: controller.openCurrentAlbum,
                onTapBody: controller.openNowPlaying,
                onTapOrb: () =>
                    controller.inputBus.emit(PodInputAction.playPause),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 主页底部柔和环境光晕与微棱镜纵深衬底：
/// 仅在中下部为厚玻璃播放舱提供通透的色彩与明暗折射源，上半屏图标区保持纯净克制
class _HomeGlassBackdropPainter extends CustomPainter {
  final Color primary;
  final Color secondary;
  final bool isLight;

  const _HomeGlassBackdropPainter({
    required this.primary,
    required this.secondary,
    required this.isLight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // 1. 柔和专辑主/副色底部环境光雾（穿过播放舱背面产生真实透色玻璃感）
    void ambientOrb(Offset center, double radius, Color color, double alpha) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: alpha * 0.32),
              Colors.transparent,
            ],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    ambientOrb(
      Offset(w * 0.22, h * 0.86),
      w * 0.56,
      primary,
      isLight ? 0.20 : 0.38,
    );
    ambientOrb(
      Offset(w * 0.82, h * 0.82),
      w * 0.54,
      secondary,
      isLight ? 0.18 : 0.34,
    );
    ambientOrb(
      Offset(w * 0.50, h * 0.94),
      w * 0.44,
      Color.lerp(primary, Colors.white, isLight ? 0.3 : 0.22) ?? primary,
      isLight ? 0.12 : 0.16,
    );

    // 2. 极轻柔的底部光学纵深棱镜暗纹（渐变收隐至中线上方，不打扰中央图标）
    final bandTop = h * 0.62;
    final bandHeight = h - bandTop;
    const stripeCount = 15;
    final stripeW = w / stripeCount;
    for (var i = 0; i < stripeCount; i++) {
      final wave = 0.5 + 0.5 * math.sin(i * 1.15);
      final alpha = (isLight ? 0.036 : 0.052) * wave;
      if (alpha <= 0.002) continue;
      final rect = Rect.fromLTWH(i * stripeW, bandTop, stripeW * 0.62, bandHeight);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.white.withValues(alpha: isLight ? alpha * 1.6 : alpha),
              Color.lerp(primary, Colors.white, isLight ? 0.35 : 0.72)!
                  .withValues(alpha: alpha * 0.72),
            ],
            stops: const [0.0, 0.58, 1.0],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HomeGlassBackdropPainter oldDelegate) {
    return oldDelegate.primary != primary ||
        oldDelegate.secondary != secondary ||
        oldDelegate.isLight != isLight;
  }
}

class _HomeAppMeta {
  final String title;
  final String subtitle;
  final HomeAppIconKind kind;

  const _HomeAppMeta({
    required this.title,
    required this.subtitle,
    required this.kind,
  });
}

class _HomeAppTile extends StatelessWidget {
  final _HomeAppMeta meta;
  final SkinModel skin;
  final bool isFocused;
  final bool isPlaying;

  const _HomeAppTile({
    required this.meta,
    required this.skin,
    required this.isFocused,
    required this.isPlaying,
  });

  @override
  Widget build(BuildContext context) {
    final isLight = skin.screenBg.computeLuminance() > 0.5;
    final tileBg = isFocused
        ? (isLight
            ? Colors.white
            : (Color.lerp(skin.statusBarBg, skin.primaryText, 0.06) ??
                skin.statusBarBg))
        : skin.statusBarBg.withValues(alpha: isLight ? 0.72 : 0.58);
    final borderColor = isFocused
        ? skin.primaryText.withValues(alpha: isLight ? 0.16 : 0.22)
        : skin.divider.withValues(alpha: 0.75);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: 98,
      height: 98,
      decoration: BoxDecoration(
        color: tileBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: borderColor,
          width: isFocused ? 1.1 : 0.8,
        ),
        boxShadow: isFocused
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isLight ? 0.09 : 0.36),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ]
            : const [],
      ),
      child: Center(
        child: HomeAppIconArtwork(
          kind: meta.kind,
          size: 72,
          skin: skin,
          isFocused: isFocused,
          isPlaying: isPlaying,
        ),
      ),
    );
  }
}

/// 极简灵动二三级分屏菜单：
/// 左列（纯净大留白文字 + 错峰级联入场 + 克制圆角高亮块 + 触界橡皮筋回弹）
/// 右列（极简无边框预览舞台：旋转黑胶唱片 / 迷你机身皮肤预览 / 轻盈图标预览）
class _SplitMenuView extends StatefulWidget {
  final SkinModel skin;
  final PodController controller;

  const _SplitMenuView({required this.skin, required this.controller});

  @override
  State<_SplitMenuView> createState() => _SplitMenuViewState();
}

class _SplitMenuViewState extends State<_SplitMenuView>
    with TickerProviderStateMixin {
  static const double _itemHeight = 36.0;
  static const double _listTopPadding = 10.0;
  static const double _maxBounceOffset = 6.0;

  final ScrollController _scrollController = ScrollController();
  late final AnimationController _bounceCtrl;
  late final AnimationController _cascadeCtrl;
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
    _cascadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    )..forward();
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
    final pageChanged = _boundPage != widget.controller.currentPage;
    _boundPage = widget.controller.currentPage;
    if (pageChanged) {
      _cascadeCtrl.forward(from: 0.0);
    }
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
    } else if (itemBottom > currentOffset + viewport - 12) {
      target = itemBottom - viewport + 12;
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
    _cascadeCtrl.dispose();
    super.dispose();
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
    final pillRadius = BorderRadius.circular(9);

    return Row(
      children: [
        // 左半屏：纯净大留白菜单列表
        Expanded(
          flex: 10,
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
                  // 极简扁平圆角高亮条（克制纯色微渐变，无浮夸阴影）
                  if (items.isNotEmpty)
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 120),
                      curve: Curves.easeOutCubic,
                      left: 10,
                      right: 10,
                      top: highlightTop + 3,
                      height: _itemHeight - 6,
                      child: IgnorePointer(
                        child: Container(
                          key: const ValueKey('split-menu-highlight-bar'),
                          decoration: BoxDecoration(
                            borderRadius: pillRadius,
                            color: skin.highlightBg,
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
                      final startFrac = (index * 0.08).clamp(0.0, 0.55);
                      final endFrac = (startFrac + 0.45).clamp(0.2, 1.0);

                      return AnimatedBuilder(
                        animation: _cascadeCtrl,
                        builder: (context, child) {
                          final raw = ((_cascadeCtrl.value - startFrac) /
                                  (endFrac - startFrac))
                              .clamp(0.0, 1.0);
                          final t = Curves.easeOutCubic.transform(raw);
                          return Opacity(
                            opacity: t,
                            child: Transform.translate(
                              offset: Offset((1.0 - t) * 14.0, 0.0),
                              child: child,
                            ),
                          );
                        },
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => controller.selectMenuIndex(
                              index,
                              activate: true,
                            ),
                            child: SizedBox(
                              height: _itemHeight,
                              child: AnimatedPadding(
                                duration: const Duration(milliseconds: 120),
                                curve: Curves.easeOutCubic,
                                padding: EdgeInsets.only(
                                  left: isSelected ? 22 : 18,
                                  right: 18,
                                ),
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
                                          fontSize: skin.itemSize + 0.2,
                                          fontWeight: isSelected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    if (item.trailing != null &&
                                        item.trailing!.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(right: 4),
                                        child: Text(
                                          item.trailing!,
                                          style: TextStyle(
                                            color: isSelected
                                                ? skin.highlightText
                                                    .withValues(alpha: 0.85)
                                                : skin.secondaryText
                                                    .withValues(alpha: 0.8),
                                            fontSize: 10.2,
                                            fontWeight: FontWeight.w500,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ),
                                    if (item.hasChevron)
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        size: 16,
                                        color: isSelected
                                            ? skin.highlightText
                                                .withValues(alpha: 0.92)
                                            : skin.secondaryText
                                                .withValues(alpha: 0.55),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  // 极简隐形细线滚动提示（仅在列表超过 7 项时轻现）
                  if (items.length > 7)
                    Positioned(
                      right: 3,
                      top: 12,
                      bottom: 12,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final trackH = constraints.maxHeight;
                          final thumbH =
                              (trackH * (7 / items.length)).clamp(20.0, trackH);
                          final ratio = selectedIdx / (items.length - 1);
                          final thumbTop = (trackH - thumbH) * ratio;
                          return SizedBox(
                            width: 2,
                            child: Stack(
                              children: [
                                AnimatedPositioned(
                                  duration: const Duration(milliseconds: 140),
                                  curve: Curves.easeOutCubic,
                                  top: thumbTop,
                                  left: 0,
                                  right: 0,
                                  height: thumbH,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: skin.secondaryText
                                          .withValues(alpha: 0.35),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        // 极淡竖向分隔丝线
        Container(
          width: 0.6,
          color: skin.divider.withValues(alpha: 0.65),
        ),
        // 右半屏：无边框纯净光学预览舞台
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

    if (page == PodPageType.voiceMemos || page == PodPageType.voiceMemoDetail) {
      glowColor = skin.accent;
      inner = _VoiceMemoPreviewPane(skin: skin, controller: controller);
    } else if (page == PodPageType.sourceAccounts ||
        page == PodPageType.subsonicSettings) {
      glowColor = skin.accent;
      inner = _SubsonicStatusPreviewPane(skin: skin, controller: controller);
    } else if (page == PodPageType.appleMusicSettings) {
      glowColor = skin.accent;
      inner = _AppleMusicPreviewPane(skin: skin, controller: controller);
    } else if (page == PodPageType.spotifySettings) {
      glowColor = skin.accent;
      inner = _SpotifyPreviewPane(skin: skin, controller: controller);
    } else if (page == PodPageType.relaySettings) {
      glowColor = skin.accent;
      inner = _RelayPreviewPane(skin: skin, controller: controller);
    } else if (page == PodPageType.openSourceSettings) {
      glowColor = skin.accent;
      inner = _OpenSourcePreviewPane(skin: skin, controller: controller);
    } else if (page == PodPageType.skinPicker) {
      final skins = controller.skinController.skins;
      final idx = controller.selectedIndex;
      if (idx == 0) {
        glowColor = skin.accent;
        final isSysLight =
            controller.skinController.systemBrightness == Brightness.light;
        inner = _ContextPreviewGlyph(
          skin: skin,
          kind: PodGlyphKind.palette,
          title: '跟随系统外观',
          subtitle: controller.skinController.followSystemAppearance
              ? (isSysLight ? '已开启 · 当前浅色 (经典白)' : '已开启 · 当前深色 (曜石黑)')
              : '开启后自动随系统深浅色切换皮肤',
        );
      } else {
        final skinIdx = idx - 1;
        if (skinIdx >= 0 && skinIdx < skins.length) {
          final previewSkin = skins[skinIdx];
          glowColor = previewSkin.highlightBg;
          inner = _SkinMiniDevicePreview(
            hostSkin: skin,
            previewSkin: previewSkin,
            isActive: !controller.skinController.followSystemAppearance &&
                previewSkin.id == skin.id,
          );
        } else {
          glowColor = skin.accent;
          inner = _ContextPreviewGlyph(
            skin: skin,
            kind: PodGlyphKind.palette,
            title: '自定义皮肤',
            subtitle: '导入 .upskin 皮肤包',
          );
        }
      }
    } else if (page == PodPageType.musicMenu) {
      final items = controller.currentItems();
      final idx = items.isEmpty
          ? 0
          : controller.selectedIndex.clamp(0, items.length - 1);
      final title = items.isEmpty ? '' : items[idx].title;
      glowColor = title.contains('专辑')
          ? controller.playingAlbum.coverPrimary
          : skin.highlightBg;
      inner = _buildMusicContextPreview(title);
    } else if (page == PodPageType.libraryManage) {
      final items = controller.currentItems();
      final idx = items.isEmpty
          ? 0
          : controller.selectedIndex.clamp(0, items.length - 1);
      final title = items.isEmpty ? '' : items[idx].title;
      glowColor = skin.accent;
      inner = _buildLibraryManagePreview(title);
    } else if (page == PodPageType.settings) {
      final items = controller.currentItems();
      final idx = items.isEmpty
          ? 0
          : controller.selectedIndex.clamp(0, items.length - 1);
      final title = items.isEmpty ? '' : items[idx].title;
      glowColor = skin.accent;
      inner = _buildSettingsContextPreview(title);
    } else {
      inner = _VinylArtworkPreviewStage(skin: skin, controller: controller);
    }

    final isLight = skin.screenBg.computeLuminance() > 0.5;
    return Stack(
      fit: StackFit.expand,
      children: [
        // 极淡柔和底光
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.0, -0.06),
              radius: 0.88,
              colors: [
                glowColor.withValues(alpha: isLight ? 0.06 : 0.09),
                skin.screenBg.withValues(alpha: 0.0),
              ],
            ),
          ),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.90, end: 1.0).animate(anim),
              child: child,
            ),
          ),
          child: KeyedSubtree(
            key: ValueKey(
              'preview-${page.name}-${controller.selectedIndex}-${controller.activeSource.name}-${controller.playingAlbum.id}-${controller.repeatMode.name}-${controller.speed.toStringAsFixed(1)}-${controller.skinController.hardwareFullScreenMode}',
            ),
            child: inner,
          ),
        ),
      ],
    );
  }

  Widget _buildMusicContextPreview(String title) {
    if (title.contains('播放列表')) {
      return _ContextPreviewGlyph(
        skin: skin,
        kind: PodGlyphKind.playlists,
        title: '播放列表',
        subtitle: controller.activeSource.label,
      );
    }
    if (title.contains('艺术家')) {
      return _ContextPreviewGlyph(
        skin: skin,
        kind: PodGlyphKind.artists,
        title: '艺术家',
        subtitle: '按创作者浏览',
      );
    }
    if (title.contains('专辑')) {
      return _VinylArtworkPreviewStage(skin: skin, controller: controller);
    }
    if (title.contains('歌曲')) {
      return _ContextPreviewGlyph(
        skin: skin,
        kind: PodGlyphKind.songs,
        title: '全部歌曲',
        subtitle: controller.playingTrack?.format.toUpperCase() ?? '无损音频',
      );
    }
    if (title.contains('切换音源')) {
      return _ContextPreviewGlyph(
        skin: skin,
        kind: PodGlyphKind.sources,
        title: controller.activeSource.label,
        subtitle: '独立曲库与队列',
      );
    }
    if (title.contains('曲库管理')) {
      return _ContextPreviewGlyph(
        skin: skin,
        kind: PodGlyphKind.libraryManage,
        title: '曲库管理',
        subtitle: '文件夹 · 队列 · 导入',
      );
    }
    return _VinylArtworkPreviewStage(skin: skin, controller: controller);
  }

  Widget _buildLibraryManagePreview(String title) {
    if (title.contains('文件夹')) {
      return _ContextPreviewGlyph(
        skin: skin,
        kind: PodGlyphKind.folders,
        title: '文件夹',
        subtitle: controller.activeAdapter.getCapabilities().supportsFolderBrowse
            ? '按目录浏览'
            : '当前音源不支持',
      );
    }
    if (title.contains('播放队列')) {
      return _ContextPreviewGlyph(
        skin: skin,
        kind: PodGlyphKind.playlists,
        title: '播放队列',
        subtitle: '${controller.playbackState.queue.length} 首待播',
      );
    }
    if (title.contains('Navidrome') || title.contains('远程')) {
      return _ContextPreviewGlyph(
        skin: skin,
        kind: PodGlyphKind.server,
        title: '远程曲库',
        subtitle: '同步与服务器配置',
      );
    }
    return _ContextPreviewGlyph(
      skin: skin,
      kind: PodGlyphKind.libraryManage,
      title: '曲库管理',
      subtitle: controller.activeSource.label,
    );
  }

  Widget _buildSettingsContextPreview(String title) {
    if (title.contains('皮肤')) {
      return _SkinMiniDevicePreview(
        hostSkin: skin,
        previewSkin: skin,
        isActive: true,
      );
    }
    if (title.contains('音源')) {
      return _ContextPreviewGlyph(
        skin: skin,
        kind: PodGlyphKind.cloud,
        title: '音源账号',
        subtitle: '服务器与授权管理',
      );
    }
    if (title.contains('开发板') || title.contains('全屏') || title.contains('触觉')) {
      final hw = controller.skinController.hardwareFullScreenMode;
      return _ContextPreviewGlyph(
        skin: skin,
        kind: PodGlyphKind.hardwareMode,
        title: hw ? '开发板全屏模式' : '虚拟转盘模式',
        subtitle: hw ? '实体圆环驱动' : '双屏触控交互',
      );
    }
    if (title.contains('循环')) {
      final mode = controller.repeatMode;
      final variant = switch (mode) {
        RepeatMode.sequential => 0,
        RepeatMode.repeatAll => 1,
        RepeatMode.repeatOne => 2,
        RepeatMode.shuffle => 3,
      };
      return _ContextPreviewGlyph(
        skin: skin,
        kind: PodGlyphKind.repeatMode,
        repeatVariant: variant,
        title: mode.label,
        subtitle: '点击或回车切换',
      );
    }
    if (title.contains('倍速')) {
      return _ContextPreviewGlyph(
        skin: skin,
        kind: PodGlyphKind.speed,
        speedValue: controller.speed,
        title: '${controller.speed.toStringAsFixed(1)}x',
        subtitle: controller.activeCapabilities.supportsPlaybackSpeed
            ? '播放倍速调节'
            : '当前音源不支持',
      );
    }
    if (title.contains('睡眠')) {
      return _ContextPreviewGlyph(
        skin: skin,
        kind: PodGlyphKind.sleepTimer,
        title: '睡眠定时',
        subtitle: controller.sleepTimerLabel,
      );
    }
    return _ContextPreviewGlyph(
      skin: skin,
      kind: PodGlyphKind.settings,
      title: '系统设置',
      subtitle: 'UltraPod-Lite',
    );
  }
}

/// 真实旋转黑胶唱片舞台（播放中持续 360° 旋转并呈现动态扇形高光，暂停时优雅归位）
class _VinylArtworkPreviewStage extends StatefulWidget {
  final SkinModel skin;
  final PodController controller;

  const _VinylArtworkPreviewStage({
    required this.skin,
    required this.controller,
  });

  @override
  State<_VinylArtworkPreviewStage> createState() =>
      _VinylArtworkPreviewStageState();
}

class _VinylArtworkPreviewStageState extends State<_VinylArtworkPreviewStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinCtrl;

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    if (widget.controller.isPlaying) {
      _spinCtrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _VinylArtworkPreviewStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller.isPlaying && !_spinCtrl.isAnimating) {
      _spinCtrl.repeat();
    } else if (!widget.controller.isPlaying && _spinCtrl.isAnimating) {
      _spinCtrl.stop();
    }
  }

  @override
  void dispose() {
    _spinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.skin;
    final controller = widget.controller;
    final album = controller.playingAlbum;
    final isPlaying = controller.isPlaying;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 126,
            height: 98,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                // 播放时滑出并持续旋转的立体黑胶唱片
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 360),
                  curve: Curves.easeOutBack,
                  right: isPlaying ? 0 : 22,
                  child: AnimatedBuilder(
                    animation: _spinCtrl,
                    builder: (context, _) => Transform.rotate(
                      angle: _spinCtrl.value * 2 * math.pi,
                      child: Container(
                        width: 86,
                        height: 86,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: SweepGradient(
                            colors: const [
                              Color(0xFF141519),
                              Color(0xFF2D313B),
                              Color(0xFF111216),
                              Color(0xFF292D36),
                              Color(0xFF141519),
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.42),
                              blurRadius: 12,
                              offset: const Offset(3, 5),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: [album.coverPrimary, album.coverSecondary],
                              ),
                            ),
                            child: Center(
                              child: Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: skin.screenBg,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // 前景实体专辑封套（点按直接进入所属专辑曲目页）
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: controller.openCurrentAlbum,
                    child: _AlbumArtBox(
                      album: album,
                      size: 92,
                      cacheManager: controller.artworkCache,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            album.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: skin.primaryText,
              fontSize: 12.2,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            album.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: skin.secondaryText,
              fontSize: 10.2,
            ),
          ),
        ],
      ),
    );
  }
}

/// 极简悬空线条预览（全套自研 PodGlyph，无灰色圆圈套娃与默认 Material 杂乱图标）
class _ContextPreviewGlyph extends StatelessWidget {
  final SkinModel skin;
  final PodGlyphKind kind;
  final String title;
  final String subtitle;
  final double speedValue;
  final int repeatVariant;

  const _ContextPreviewGlyph({
    required this.skin,
    required this.kind,
    required this.title,
    required this.subtitle,
    this.speedValue = 1.0,
    this.repeatVariant = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          PodGlyph(
            kind: kind,
            size: 66,
            skin: skin,
            emphasized: true,
            speedValue: speedValue,
            repeatVariant: repeatVariant,
          ),
          const SizedBox(height: 10),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: skin.primaryText,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: skin.secondaryText,
              fontSize: 10.2,
            ),
          ),
        ],
      ),
    );
  }
}

/// 极简 3D 迷你机身皮肤海报（转动转盘切换皮肤时实时变色并带优雅侧倾透视）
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
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0022)
              ..rotateY(-0.18)
              ..rotateZ(-0.025),
            child: Container(
              width: 78,
              height: 126,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [previewSkin.chassisHighlight, previewSkin.chassis],
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.38),
                    blurRadius: 18,
                    offset: const Offset(6, 10),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Expanded(
                    flex: 48,
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: previewSkin.screenBg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            height: 8,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(3),
                              gradient: LinearGradient(
                                colors: [
                                  previewSkin.highlightBg,
                                  previewSkin.highlightBgBottom,
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Container(
                            height: 4,
                            width: 36,
                            decoration: BoxDecoration(
                              color: previewSkin.secondaryText
                                  .withValues(alpha: 0.42),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(height: 3.5),
                          Container(
                            height: 4,
                            width: 24,
                            decoration: BoxDecoration(
                              color: previewSkin.accent.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Expanded(
                    flex: 52,
                    child: Center(
                      child: Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: previewSkin.wheelSurface,
                        ),
                        child: Center(
                          child: Container(
                            width: 16,
                            height: 16,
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
          ),
          const SizedBox(height: 12),
          Text(
            previewSkin.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: hostSkin.primaryText,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            isActive ? '当前使用' : '按中心键切换',
            style: TextStyle(
              color: isActive ? hostSkin.accent : hostSkin.secondaryText,
              fontSize: 9.6,
              fontWeight: FontWeight.w500,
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
            PodGlyph(
              kind: isPlayingThis
                  ? PodGlyphKind.nowPlaying
                  : PodGlyphKind.voiceMemos,
              size: 40,
              skin: skin,
              emphasized: true,
              isPlaying: isPlayingThis,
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
            PodGlyph(
              kind: PodGlyphKind.voiceMemos,
              size: 56,
              skin: skin,
              emphasized: true,
            ),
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

    return Stack(
      fit: StackFit.expand,
      children: [
        // 全舞台封面感知流体背景（随当前聚焦专辑真实封面像素色板实时流动变色）
        Positioned.fill(
          child: IgnorePointer(
            child: _AlbumFlowFluidBackdrop(
              key: const ValueKey('album-flow-ambient-glow'),
              album: focused,
              albumIndex: focusIdx,
              isPlaying: controller.isPlaying,
              skin: skin,
              cacheManager: controller.artworkCache,
            ),
          ),
        ),
        Column(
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
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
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
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: skin.statusBarBg.withValues(alpha: 0.82),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: skin.divider, width: 0.8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.search_rounded,
                              size: 11, color: skin.primaryText),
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
            // 中央自适应大尺寸 3D 透视封面流 / 180° 翻转曲目背面舞台
            Expanded(
              child: isFlipped
                  ? _AlbumFlowFlippedBackCard(
                      key: ValueKey('flipped-${focused.id}'),
                      skin: skin,
                      controller: controller,
                      album: focused,
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final cardSize = math
                            .min(
                              constraints.maxWidth * 0.58,
                              constraints.maxHeight * 0.78,
                            )
                            .clamp(148.0, 236.0);
                        final baseStep = cardSize * 0.54;
                        final outerStep = cardSize * 0.34;
                        final focusedPalette =
                            controller.artworkCache.peekPaletteForAlbum(focused);

                        return Stack(
                          alignment: Alignment.center,
                          children: [
                            ...visibleIndices.map((i) {
                              final album = albums[i];
                              final delta = i - focusIdx;
                              final absDelta = delta.abs();
                              final sign =
                                  delta == 0 ? 0.0 : (delta > 0 ? 1.0 : -1.0);
                              final offsetX = delta == 0
                                  ? 0.0
                                  : sign * (baseStep + (absDelta - 1) * outerStep);
                              final scale = delta == 0
                                  ? 1.0
                                  : math.max(0.56, 0.78 - (absDelta - 1) * 0.11);
                              final rotY = delta == 0
                                  ? 0.0
                                  : (delta > 0 ? -0.62 : 0.62);
                              final opacity = delta == 0
                                  ? 1.0
                                  : math.max(0.24, 0.88 - absDelta * 0.24);

                              return AnimatedContainer(
                                key: ValueKey('cf-card-${album.id}'),
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                transform: Matrix4.identity()
                                  ..setEntry(3, 2, 0.0020)
                                  ..translateByDouble(
                                    offsetX,
                                    delta == 0 ? -2.0 : 6.0,
                                    -absDelta * 44.0,
                                    1.0,
                                  )
                                  ..rotateY(rotY)
                                  ..scaleByDouble(scale, scale, 1.0, 1.0),
                                transformAlignment: Alignment.center,
                                child: RepaintBoundary(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () =>
                                        controller.selectAlbumFlowIndex(i),
                                    child: Opacity(
                                      opacity: opacity,
                                      child: _CoverFlowCardWithReflection(
                                        album: album,
                                        size: cardSize,
                                        skin: skin,
                                        cacheManager: controller.artworkCache,
                                        isFocused: delta == 0,
                                        ambientGlowColor: delta == 0
                                            ? focusedPalette.primary
                                            : null,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ],
                        );
                      },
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
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${focused.artist} · ${focused.year} · 点封面或中心键翻转选曲',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: skin.secondaryText, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// 专辑封面流专属「封面感知流体背景」：
/// 结合真实封面高半径模糊色场与 3 层随真实封面像素色板平滑变形的液态光波，兼顾曜石黑与经典白皮肤可读性
class _AlbumFlowFluidBackdrop extends StatefulWidget {
  final AlbumModel album;
  final int albumIndex;
  final bool isPlaying;
  final SkinModel skin;
  final ArtworkCacheManager cacheManager;

  const _AlbumFlowFluidBackdrop({
    super.key,
    required this.album,
    required this.albumIndex,
    required this.isPlaying,
    required this.skin,
    required this.cacheManager,
  });

  @override
  State<_AlbumFlowFluidBackdrop> createState() =>
      _AlbumFlowFluidBackdropState();
}

class _AlbumFlowFluidBackdropState extends State<_AlbumFlowFluidBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flowCtrl;
  Uint8List? _coverBytes;
  late CoverFluidPalette _fromPalette;
  late CoverFluidPalette _targetPalette;
  double _paletteLerp = 1.0;
  double _fromSwirl = 0.0;
  double _targetSwirl = 0.0;
  String? _activeKey;

  @override
  void initState() {
    super.initState();
    _flowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    if (widget.isPlaying) {
      _flowCtrl.repeat();
    }
    final initial = widget.cacheManager.peekPaletteForAlbum(widget.album);
    _fromPalette = initial;
    _targetPalette = initial;
    _fromSwirl = widget.albumIndex * 0.92;
    _targetSwirl = _fromSwirl;
    _syncAlbum();
  }

  @override
  void didUpdateWidget(covariant _AlbumFlowFluidBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_flowCtrl.isAnimating) {
      _flowCtrl.repeat();
    } else if (!widget.isPlaying && _flowCtrl.isAnimating) {
      _flowCtrl.stop(canceled: false);
    }
    final nextKey = ArtworkCacheManager.cacheKeyForAlbum(widget.album);
    if (nextKey != _activeKey ||
        oldWidget.album.id != widget.album.id ||
        oldWidget.albumIndex != widget.albumIndex) {
      _fromSwirl =
          _fromSwirl + (_targetSwirl - _fromSwirl) * _paletteLerp;
      _targetSwirl = widget.albumIndex * 0.92;
      _syncAlbum();
    }
  }

  void _transitionToPalette(CoverFluidPalette next) {
    if (next == _targetPalette) return;
    _fromPalette = CoverFluidPalette.lerp(
      _fromPalette,
      _targetPalette,
      _paletteLerp,
    );
    _targetPalette = next;
    _paletteLerp = 0.0;
  }

  void _syncAlbum() {
    _activeKey = ArtworkCacheManager.cacheKeyForAlbum(widget.album);
    final peekedPalette = widget.cacheManager.peekPaletteForAlbum(widget.album);
    _transitionToPalette(peekedPalette);
    _coverBytes = widget.cacheManager.peekMemoryForAlbum(widget.album);

    final expectedKey = _activeKey;
    if (expectedKey == null) return;
    if (_coverBytes == null) {
      widget.cacheManager.resolveAlbumArtwork(widget.album).then((loaded) {
        if (!mounted || _activeKey != expectedKey) return;
        if (loaded != null && loaded.isNotEmpty) {
          setState(() => _coverBytes = loaded);
        }
      });
    }
    widget.cacheManager.resolvePaletteForAlbum(widget.album).then((resolved) {
      if (!mounted || _activeKey != expectedKey) return;
      if (resolved != _targetPalette) {
        setState(() => _transitionToPalette(resolved));
      }
    });
  }

  @override
  void dispose() {
    _flowCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = widget.skin.screenBg.computeLuminance() > 0.5;
    final bytes = _coverBytes;

    return TweenAnimationBuilder<double>(
      key: ValueKey(
        'fluid-pal-${widget.albumIndex}-${_targetPalette.primary.toARGB32()}-${_targetPalette.secondary.toARGB32()}',
      ),
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 620),
      curve: Curves.easeOutCubic,
      builder: (context, palT, _) {
        _paletteLerp = palT;
        final livePalette = CoverFluidPalette.lerp(
          _fromPalette,
          _targetPalette,
          palT,
        );
        final swirlPhase = _fromSwirl + (_targetSwirl - _fromSwirl) * palT;

        return Stack(
          fit: StackFit.expand,
          children: [
            // 1. 真实专辑封面超柔模糊背景层（切换专辑时平滑交叉淡入淡出）
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 420),
              child: (bytes != null && bytes.isNotEmpty)
                  ? Opacity(
                      key: ValueKey('fluid-img-${_activeKey ?? widget.album.id}'),
                      opacity: isLight ? 0.24 : 0.44,
                      child: Transform.scale(
                        scale: 1.32,
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(sigmaX: 46, sigmaY: 46),
                          child: Image.memory(
                            bytes,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(key: ValueKey('fluid-img-empty')),
            ),
            // 2. 随真实封面色板与转盘切换实时律动的 3 层有机流体光波
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _flowCtrl,
                builder: (context, _) => CustomPaint(
                  painter: _CoverFluidMeshPainter(
                    palette: livePalette,
                    phase: swirlPhase + _flowCtrl.value * 2 * math.pi,
                    isLight: isLight,
                  ),
                ),
              ),
            ),
            // 3. 上下柔边暗角/融合罩，确保顶部计数与底部专辑名高对比清晰可读
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    widget.skin.screenBg.withValues(alpha: isLight ? 0.52 : 0.46),
                    widget.skin.screenBg.withValues(alpha: 0.0),
                    widget.skin.screenBg.withValues(alpha: 0.0),
                    widget.skin.screenBg.withValues(alpha: isLight ? 0.78 : 0.76),
                  ],
                  stops: const [0.0, 0.22, 0.74, 1.0],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 三层有机液态色场画笔（主色 / 互补副色 / 柔光点缀色在画布中缓慢流动交融）
class _CoverFluidMeshPainter extends CustomPainter {
  final CoverFluidPalette palette;
  final double phase;
  final bool isLight;

  const _CoverFluidMeshPainter({
    required this.palette,
    required this.phase,
    required this.isLight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final maxR = math.max(w, h) * 0.72;

    void fluidOrb(Offset center, double radius, Color color, double alpha) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: alpha * 0.42),
              color.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.50, 1.0],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    fluidOrb(
      Offset(
        w * (0.28 + 0.18 * math.sin(phase)),
        h * (0.34 + 0.14 * math.cos(phase * 0.85)),
      ),
      maxR * 0.92,
      palette.primary,
      isLight ? 0.30 : 0.48,
    );
    fluidOrb(
      Offset(
        w * (0.74 + 0.17 * math.cos(phase * 0.9 + 0.8)),
        h * (0.58 + 0.16 * math.sin(phase * 0.75)),
      ),
      maxR * 0.88,
      palette.secondary,
      isLight ? 0.26 : 0.42,
    );
    fluidOrb(
      Offset(
        w * (0.50 + 0.22 * math.sin(phase * 0.65 + 2.1)),
        h * (0.44 + 0.15 * math.cos(phase * 1.1)),
      ),
      maxR * 0.64,
      palette.accent,
      isLight ? 0.20 : 0.30,
    );
  }

  @override
  bool shouldRepaint(covariant _CoverFluidMeshPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.palette != palette ||
        oldDelegate.isLight != isLight;
  }
}

/// 带经典底部镜面微倒影与真实封面染色投影的 3D Cover Flow 单张封面卡片
class _CoverFlowCardWithReflection extends StatelessWidget {
  final AlbumModel album;
  final double size;
  final SkinModel skin;
  final ArtworkCacheManager cacheManager;
  final bool isFocused;
  final Color? ambientGlowColor;

  const _CoverFlowCardWithReflection({
    required this.album,
    required this.size,
    required this.skin,
    required this.cacheManager,
    required this.isFocused,
    this.ambientGlowColor,
  });

  @override
  Widget build(BuildContext context) {
    final palette = cacheManager.peekPaletteForAlbum(album);
    final glow = ambientGlowColor ?? palette.primary;
    final isLight = skin.screenBg.computeLuminance() > 0.5;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: isFocused
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isLight ? 0.18 : 0.48),
                      blurRadius: 28,
                      offset: const Offset(0, 14),
                      spreadRadius: -4,
                    ),
                    BoxShadow(
                      color: glow.withValues(alpha: isLight ? 0.28 : 0.40),
                      blurRadius: 34,
                      offset: const Offset(0, 10),
                      spreadRadius: -6,
                    ),
                  ]
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isLight ? 0.10 : 0.28),
                      blurRadius: 14,
                      offset: const Offset(0, 8),
                      spreadRadius: -4,
                    ),
                  ],
          ),
          child: _AlbumArtBox(
            album: album,
            size: size,
            cacheManager: cacheManager,
          ),
        ),
        const SizedBox(height: 5),
        // 经典 Cover Flow 地面渐变倒影条（随真实封面色板染色）
        Container(
          width: size * 0.90,
          height: 16,
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                palette.secondary.withValues(alpha: isFocused ? 0.34 : 0.14),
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
                    size: 184,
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

    final isFullCover = controller.isFullScreenDynamicCover;

    return ColoredBox(
      color: skin.screenBezel,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 三层全覆盖动态封面（官方/伴生/自定义循环视频与动图 -> Apple Music 构图智能活封面兜底）
          AnimatedScale(
            key: const ValueKey('now-playing-artwork-scale'),
            scale: isFullCover
                ? 1.0
                : (controller.isPlaying ? 1.0 : 0.94),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(
                  (isFullCover || controller.isPlaying) ? 0.0 : 14.0,
                ),
                boxShadow: (isFullCover || controller.isPlaying)
                    ? const []
                    : [
                        BoxShadow(
                          color: skin.screenBezel.withValues(alpha: 0.65),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
              ),
              child: DynamicMotionArtwork(
                album: album,
                isPlaying: controller.isPlaying,
                cacheManager: controller.artworkCache,
                motionManager: controller.motionArtworkManager,
                isFullScreen: isFullCover,
              ),
            ),
          ),
          // 底部融合渐变遮罩（全屏态改用当前专辑真实提取主色深色融合底，避免经典白皮肤下出现惨白灰雾）
          Positioned.fill(
            child: Builder(
              builder: (_) {
                final pal = controller.artworkCache.peekPaletteForAlbum(album);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: isFullCover
                          ? [
                              Colors.black.withValues(alpha: 0.16),
                              Colors.transparent,
                              (Color.lerp(
                                        pal.primary,
                                        const Color(0xFF090B10),
                                        0.66,
                                      ) ??
                                      const Color(0xFF090B10))
                                  .withValues(alpha: 0.42),
                              (Color.lerp(
                                        pal.primary,
                                        const Color(0xFF090B10),
                                        0.72,
                                      ) ??
                                      const Color(0xFF090B10))
                                  .withValues(alpha: 0.80),
                            ]
                          : [
                              skin.screenBezel.withValues(alpha: 0.16),
                              skin.screenBezel.withValues(alpha: 0.0),
                              skin.screenBezel.withValues(alpha: 0.50),
                              skin.screenBezel.withValues(alpha: 0.86),
                            ],
                      stops: const [0.0, 0.36, 0.66, 1.0],
                    ),
                  ),
                );
              },
            ),
          ),
          // LRC 同步歌词浮层（按第 1 次中心键切换）
          if (controller.showLyrics)
            _LyricsOverlay(skin: skin, controller: controller),
          // 快捷播放控制面板 HUD（按第 2 次中心键切换）
          if (controller.showNowPlayingControls)
            _NowPlayingControlHud(skin: skin, controller: controller),
          // 全屏动态封面模式：Apple Music 风格无缝沉浸式底部控制区（去除重复小封面与厚框盒子）
          if (isFullCover)
            Positioned(
              left: 24,
              right: 24,
              bottom: math.max(28.0, MediaQuery.paddingOf(context).bottom + 18.0),
              child: KeyedSubtree(
                key: const ValueKey('fullscreen-liquid-glass-player'),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: controller.openCurrentAlbum,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    controller.playingTrack != null
                                        ? controller.playingTrackTitle
                                        : '无曲目',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 21,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                      height: 1.15,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    controller.playingTrack != null
                                        ? '${album.artist} — ${album.title}'
                                        : '开始播放',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.72),
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              final track = controller.playingTrack;
                              if (track != null) {
                                controller.toggleFavorite(track);
                              }
                            },
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                              child: Icon(
                                controller.playingTrack?.isFavorite == true
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                size: 17,
                                color: controller.playingTrack?.isFavorite == true
                                    ? skin.accent
                                    : Colors.white.withValues(alpha: 0.88),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    // 宽幅丝滑圆角进度条（Apple Music 比例）
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: SizedBox(
                        height: 4.5,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ColoredBox(
                              color: Colors.white.withValues(alpha: 0.24),
                            ),
                            FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: controller.progress.clamp(0.0, 1.0),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _fmt(currentSec),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 10.8,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          '-${_fmt(math.max(0, totalSec - currentSec))}',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 10.8,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    // 极简对称播放控制栏
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          iconSize: 32,
                          color: Colors.white.withValues(alpha: 0.88),
                          onPressed: () =>
                              controller.inputBus.emit(PodInputAction.prevTrack),
                          icon: const Icon(Icons.fast_rewind_rounded),
                        ),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () =>
                              controller.inputBus.emit(PodInputAction.playPause),
                          child: Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                            child: Icon(
                              controller.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 38,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        IconButton(
                          iconSize: 32,
                          color: Colors.white.withValues(alpha: 0.88),
                          onPressed: () =>
                              controller.inputBus.emit(PodInputAction.nextTrack),
                          icon: const Icon(Icons.fast_forward_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // 底部轻盈辅助动作（歌词 / 退出全屏 / 曲库封面菜单）
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        IconButton(
                          iconSize: 20,
                          color: controller.showLyrics
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.58),
                          onPressed: () =>
                              controller.inputBus.emit(PodInputAction.select),
                          icon: const Icon(Icons.lyrics_outlined),
                        ),
                        IconButton(
                          iconSize: 20,
                          color: Colors.white.withValues(alpha: 0.58),
                          onPressed: controller.toggleFullScreenDynamicCover,
                          icon: const Icon(Icons.fullscreen_exit_rounded),
                        ),
                        IconButton(
                          iconSize: 20,
                          color: Colors.white.withValues(alpha: 0.58),
                          onPressed: controller.openCurrentAlbum,
                          icon: const Icon(Icons.album_outlined),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          else
            // 标准双屏模式：左下角曲目信息 + 底部贯穿弹性波形进度条 + Scrubber 目标时间气泡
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
          PodGlyph(
            kind: PodGlyphKind.server,
            size: 58,
            skin: skin,
            emphasized: true,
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
          PodGlyph(
            kind: PodGlyphKind.appleMusic,
            size: 56,
            skin: skin,
            emphasized: true,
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
          PodGlyph(
            kind: PodGlyphKind.spotify,
            size: 56,
            skin: skin,
            emphasized: true,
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

/// 网易云 / QQ 音乐配置页右侧完整状态与错误反馈面板（支持多行展示登录进度与风控提示）
class _RelayPreviewPane extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _RelayPreviewPane({
    required this.skin,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final source = controller.previewedRelaySource;
    final adapter = source == AudioSourceType.qqMusic
        ? controller.qqMusicAdapter
        : controller.neteaseAdapter;
    final titleLine = adapter.isLoggedIn
        ? '● ${adapter.authClient.session.displayName}'
        : '○ ${source.label} 未登录';
    final statusMsg = controller.capabilityNotice ??
        adapter.syncError ??
        adapter.authClient.lastError;
    final hasError = statusMsg != null &&
        (statusMsg.contains('失败') ||
            statusMsg.contains('风控') ||
            statusMsg.contains('错误') ||
            statusMsg.contains('缺少') ||
            statusMsg.contains('切换'));

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          PodGlyph(
            kind: PodGlyphKind.cloud,
            size: 52,
            skin: skin,
            emphasized: true,
          ),
          const SizedBox(height: 8),
          Text(
            titleLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: adapter.isLoggedIn ? skin.accent : skin.primaryText,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: skin.statusBarBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: skin.divider, width: 0.8),
            ),
            child: Text(
              adapter.authClient.connectionLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: skin.primaryText,
                fontSize: 9,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (statusMsg != null && statusMsg.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: (hasError ? skin.highlightBg : skin.accent)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: (hasError ? skin.highlightBg : skin.accent)
                      .withValues(alpha: 0.50),
                  width: 0.8,
                ),
              ),
              child: Text(
                statusMsg,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: hasError ? skin.primaryText : skin.accent,
                  fontSize: 9.2,
                  height: 1.32,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ] else ...[
            const SizedBox(height: 6),
            Text(
              adapter.isLoggedIn
                  ? (adapter.hasRemoteCatalog ? '个人歌单已同步' : '已登录，点左侧同步歌单')
                  : '支持手机直连登录，免电脑中继',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: skin.secondaryText, fontSize: 9.5),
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
          PodGlyph(
            kind: PodGlyphKind.openArchive,
            size: 56,
            skin: skin,
            emphasized: true,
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
