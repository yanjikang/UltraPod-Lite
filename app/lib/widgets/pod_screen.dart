import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart' hide RepeatMode;
import '../core/audio/lrc_parser.dart';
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
                      color: skin.screenBezel.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          controller.isPlaying ? Icons.play_arrow : Icons.pause,
                          size: 12,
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
                        if ((controller.speed - 1.0).abs() >= 0.05) ...[
                          const SizedBox(width: 5),
                          Text(
                            '${controller.speed.toStringAsFixed(1)}x',
                            style: TextStyle(
                              color: skin.accent,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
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
                      color: skin.screenBezel.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(10),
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
    return Container(
      padding: EdgeInsets.fromLTRB(14, topPadding, 14, 6),
      decoration: BoxDecoration(
        color: skin.statusBarBg,
        border: Border(
          bottom: BorderSide(color: skin.divider, width: 0.8),
        ),
      ),
      child: Row(
        children: [
          Icon(
            controller.isPlaying ? Icons.play_arrow : Icons.pause,
            size: 14,
            color: skin.accent,
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              controller.currentTitle,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: skin.primaryText,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            controller.activeSource.badge,
            style: TextStyle(
              color: skin.secondaryText,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.battery_charging_full, size: 14, color: skin.secondaryText),
        ],
      ),
    );
  }
}

/// UltraPod 原版风格主页：复古竖纹背景 + 横向居中放大图标队列 + 底部悬浮「正在播放」胶囊条
class _HomeCarouselView extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _HomeCarouselView({required this.skin, required this.controller});

  static const List<_HomeAppMeta> _apps = [
    _HomeAppMeta(
      title: '音乐',
      subtitle: '曲库与音源',
      icon: Icons.music_note_rounded,
      colorTop: Color(0xFFFF4D5A),
      colorBottom: Color(0xFFC21833),
    ),
    _HomeAppMeta(
      title: 'Album Flow',
      subtitle: '3D 专辑封面流',
      icon: Icons.amp_stories_rounded,
      colorTop: Color(0xFF4F8BFF),
      colorBottom: Color(0xFF1D4ED8),
    ),
    _HomeAppMeta(
      title: '语音备忘录',
      subtitle: 'Voice Memos',
      icon: Icons.mic_rounded,
      colorTop: Color(0xFFFF9F2E),
      colorBottom: Color(0xFFD96B08),
    ),
    _HomeAppMeta(
      title: '正在播放',
      subtitle: 'Now Playing',
      icon: Icons.graphic_eq_rounded,
      colorTop: Color(0xFF2DD4BF),
      colorBottom: Color(0xFF0F766E),
    ),
    _HomeAppMeta(
      title: '设置',
      subtitle: '皮肤与系统',
      icon: Icons.settings_rounded,
      colorTop: Color(0xFF8E8E98),
      colorBottom: Color(0xFF52525B),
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

    return Stack(
      fit: StackFit.expand,
      children: [
        // 复古纵向细条纹背景壁纸
        CustomPaint(
          painter: _RetroStripeBgPainter(
            baseColor: skin.screenBg,
            stripeColor: skin.divider.withValues(alpha: 0.38),
          ),
        ),
        Column(
          children: [
            // 中央横向大图标滚动队列
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return Stack(
                    alignment: Alignment.center,
                    children: List.generate(_apps.length, (i) {
                      final delta = i - focusIdx;
                      final absDelta = delta.abs();
                      if (absDelta > 2) return const SizedBox.shrink();

                      final offsetX = delta * 108.0;
                      final scale = delta == 0 ? 1.0 : 0.66;
                      final opacity = delta == 0 ? 1.0 : (absDelta == 1 ? 0.65 : 0.25);

                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        transform: Matrix4.identity()
                          ..translateByDouble(offsetX, delta == 0 ? -8.0 : 2.0, 0.0, 1.0)
                          ..scaleByDouble(scale, scale, 1.0, 1.0),
                        transformAlignment: Alignment.center,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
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
            // 当前焦点应用名称与副标题
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: Column(
                key: ValueKey('home-label-$focusIdx'),
                children: [
                  Text(
                    focusedApp.title,
                    style: TextStyle(
                      color: skin.primaryText,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    focusIdx == 0
                        ? '${controller.activeSource.label} · 中心键进入'
                        : focusedApp.subtitle,
                    style: TextStyle(
                      color: skin.secondaryText,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            // 底部悬浮「正在播放」磨砂胶囊条
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: skin.statusBarBg.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: skin.divider, width: 0.9),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    _AlbumArtBox(
                      album: album,
                      size: 34,
                      cacheManager: controller.artworkCache,
                    ),
                    const SizedBox(width: 9),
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
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(2),
                                  child: LinearProgressIndicator(
                                    value: controller.progress,
                                    minHeight: 3,
                                    backgroundColor: skin.divider,
                                    valueColor: AlwaysStoppedAnimation<Color>(skin.accent),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                album.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: skin.secondaryText,
                                  fontSize: 9.5,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: skin.accent.withValues(alpha: 0.15),
                      ),
                      child: Icon(
                        controller.isPlaying ? Icons.graphic_eq : Icons.pause,
                        size: 15,
                        color: skin.accent,
                      ),
                    ),
                  ],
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
    return Container(
      width: 92,
      height: 92,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [meta.colorTop, meta.colorBottom],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: isFocused ? 0.35 : 0.15),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: meta.colorBottom.withValues(alpha: isFocused ? 0.45 : 0.2),
            blurRadius: isFocused ? 18 : 8,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // 顶部拟物高光反光层
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 44,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0.32),
                    Colors.white.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          Icon(
            meta.icon,
            size: 46,
            color: Colors.white,
          ),
        ],
      ),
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
      ..strokeWidth = 1.0;
    for (double x = 0; x < size.width; x += 6) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RetroStripeBgPainter oldDelegate) {
    return oldDelegate.baseColor != baseColor || oldDelegate.stripeColor != stripeColor;
  }
}

/// 经典左右分屏菜单（左文字列表 + 右动态预览，支持盲操长列表自动跟随滚动）
class _SplitMenuView extends StatefulWidget {
  final SkinModel skin;
  final PodController controller;

  const _SplitMenuView({required this.skin, required this.controller});

  @override
  State<_SplitMenuView> createState() => _SplitMenuViewState();
}

class _SplitMenuViewState extends State<_SplitMenuView> {
  static const double _itemHeight = 30.0;
  final ScrollController _scrollController = ScrollController();

  @override
  void didUpdateWidget(covariant _SplitMenuView oldWidget) {
    super.didUpdateWidget(oldWidget);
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
      _scrollController.jumpTo(
        target.clamp(0.0, _scrollController.position.maxScrollExtent),
      );
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.skin;
    final controller = widget.controller;
    final items = controller.currentItems();
    final selectedIdx =
        items.isEmpty ? 0 : controller.selectedIndex.clamp(0, items.length - 1);

    return Row(
      children: [
        Expanded(
          flex: 10,
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              final isSelected = index == selectedIdx;
              return Container(
                height: _itemHeight,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: isSelected
                    ? BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [skin.highlightBg, skin.highlightBgBottom],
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
                          color: isSelected ? skin.highlightText : skin.primaryText,
                          fontSize: skin.itemSize,
                          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ),
                    if (item.trailing != null && item.trailing!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 3),
                        child: Text(
                          item.trailing!,
                          style: TextStyle(
                            color: isSelected
                                ? skin.highlightText.withValues(alpha: 0.9)
                                : skin.secondaryText,
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                    if (item.hasChevron)
                      Icon(
                        Icons.chevron_right,
                        size: 15,
                        color: isSelected ? skin.highlightText : skin.secondaryText,
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        Container(width: 0.8, color: skin.divider),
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
    if (controller.currentPage == PodPageType.voiceMemos ||
        controller.currentPage == PodPageType.voiceMemoDetail) {
      return _VoiceMemoPreviewPane(skin: skin, controller: controller);
    }
    if (controller.currentPage == PodPageType.sourceAccounts ||
        controller.currentPage == PodPageType.subsonicSettings) {
      return _SubsonicStatusPreviewPane(skin: skin, controller: controller);
    }
    if (controller.currentPage == PodPageType.openSourceSettings) {
      return _OpenSourcePreviewPane(skin: skin, controller: controller);
    }

    final album = controller.playingAlbum;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _AlbumArtBox(
            album: album,
            size: 106,
            cacheManager: controller.artworkCache,
          ),
          const SizedBox(height: 10),
          Text(
            album.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: skin.primaryText,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            album.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: skin.secondaryText, fontSize: 10.5),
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
        // 中央 3D 透视封面流 / 180° 翻转曲目背面舞台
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
                  children: visibleIndices.map((i) {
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
                  }).toList(growable: false),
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
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: isSelected
                            ? BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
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

/// UltraPod 原版风格正在播放页：全幅铺满封面 + 底部暗角渐变 + 左下角歌名 + 贯穿式动态呼吸波形进度条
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
  }

  @override
  void didUpdateWidget(covariant _NowPlayingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller.isPlaying && !_animController.isAnimating) {
      _animController.repeat();
    } else if (!widget.controller.isPlaying && _animController.isAnimating) {
      _animController.stop();
    }
  }

  @override
  void dispose() {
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

    return Stack(
      fit: StackFit.expand,
      children: [
        // 全幅背景封面（唱片纹理随播放缓缓旋转）
        AnimatedBuilder(
          animation: _animController,
          builder: (context, _) => _FullBleedArtwork(
            album: album,
            spinAngle: _animController.value * 2 * math.pi,
            cacheManager: controller.artworkCache,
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
                  Colors.black.withValues(alpha: 0.15),
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.55),
                  Colors.black.withValues(alpha: 0.88),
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
        // 左下角曲目信息 + 底部贯穿呼吸波形进度条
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
                          style: const TextStyle(
                            color: Colors.white,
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
                            color: Colors.white.withValues(alpha: 0.78),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${_fmt(currentSec)} / ${_fmt(totalSec)}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 22,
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
                      inactiveColor: Colors.white.withValues(alpha: 0.36),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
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
        : '暂无歌词 · 转动转盘快进快退';
    final nextText = (activeIdx >= 0 && activeIdx + 1 < doc.lines.length)
        ? doc.lines[activeIdx + 1].text
        : '再按中心键打开播放控制面板';

    return Container(
      color: skin.screenBezel.withValues(alpha: 0.72),
      padding: const EdgeInsets.fromLTRB(20, 44, 20, 68),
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
                color: skin.highlightText.withValues(alpha: 0.52),
                fontSize: 12.5,
              ),
            ),
          const SizedBox(height: 10),
          Text(
            currText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: skin.accent,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            nextText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: skin.highlightText.withValues(alpha: 0.55),
              fontSize: 12,
            ),
          ),
        ],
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

    return Container(
      color: skin.screenBezel.withValues(alpha: 0.78),
      padding: const EdgeInsets.fromLTRB(16, 46, 16, 72),
      child: Center(
        child: Container(
          decoration: BoxDecoration(
            color: skin.statusBarBg.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: skin.divider, width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: controls.length,
            itemBuilder: (context, index) {
              final item = controls[index];
              final isSelected = index == sel;
              return Container(
                height: 27,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: isSelected
                    ? BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [skin.highlightBg, skin.highlightBgBottom],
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
                          fontWeight:
                              isSelected ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ),
                    if (item.trailing != null && item.trailing!.isNotEmpty)
                      Text(
                        item.trailing!,
                        style: TextStyle(
                          color: isSelected
                              ? skin.highlightText
                              : skin.secondaryText,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              );
            },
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

  const _WaveformProgressPainter({
    required this.progress,
    required this.phase,
    required this.activeColor,
    required this.inactiveColor,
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
    final barWidth = math.max(2.0, step * 0.46);
    final activeCount = (count * progress).round();

    for (var i = 0; i < count; i++) {
      final pulse = phase == 0.0 ? 1.0 : (0.82 + 0.18 * math.sin(phase + i * 0.65));
      final h = math.max(3.0, size.height * (_bars[i] * pulse).clamp(0.18, 1.0));
      final x = i * step + (step - barWidth) / 2;
      final y = (size.height - h) / 2;
      final paint = Paint()
        ..color = i <= activeCount ? activeColor : inactiveColor
        ..style = PaintingStyle.fill;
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
        oldDelegate.activeColor != activeColor;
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
