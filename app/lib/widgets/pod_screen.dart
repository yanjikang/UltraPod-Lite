import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/navigation/pod_state.dart';
import '../core/skin/skin_model.dart';

/// 经典 iPod 屏幕视图：状态栏 + 分屏菜单 / Album Flow / 正在播放
class PodScreen extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const PodScreen({
    super.key,
    required this.skin,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: skin.screenBezel,
        borderRadius: BorderRadius.circular(skin.screenCornerRadius + 3),
        border: Border.all(
          color: skin.chassisBorder.withValues(alpha: 0.6),
          width: 1.5,
        ),
      ),
      padding: const EdgeInsets.all(5),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(skin.screenCornerRadius),
        child: Container(
          color: skin.screenBg,
          child: Column(
            children: [
              _StatusBar(skin: skin, controller: controller),
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    switch (controller.currentPage) {
      case PodPageType.albumFlow:
        return _AlbumFlowView(skin: skin, controller: controller);
      case PodPageType.nowPlaying:
        return _NowPlayingView(skin: skin, controller: controller);
      default:
        return _SplitMenuView(skin: skin, controller: controller);
    }
  }
}

class _StatusBar extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _StatusBar({required this.skin, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 8),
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
            size: 13,
            color: skin.accent,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              controller.currentTitle,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: skin.primaryText,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: skin.accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              controller.activeSource.badge,
              style: TextStyle(
                color: skin.accent,
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 5),
          Icon(Icons.battery_charging_full, size: 14, color: skin.secondaryText),
        ],
      ),
    );
  }
}

/// 经典分屏：左侧列表 + 右侧动态预览区
class _SplitMenuView extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _SplitMenuView({required this.skin, required this.controller});

  @override
  Widget build(BuildContext context) {
    final items = controller.currentItems();
    final selectedIdx =
        items.isEmpty ? 0 : controller.selectedIndex.clamp(0, items.length - 1);

    return Row(
      children: [
        // 左侧菜单栏
        Expanded(
          flex: 11,
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 2),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              final isSelected = index == selectedIdx;
              return Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 8),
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
                          fontSize: skin.itemSize - 1,
                          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ),
                    if (item.trailing != null && item.trailing!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 2),
                        child: Text(
                          item.trailing!,
                          style: TextStyle(
                            color: isSelected
                                ? skin.highlightText.withValues(alpha: 0.9)
                                : skin.secondaryText,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    if (item.hasChevron)
                      Icon(
                        Icons.chevron_right,
                        size: 14,
                        color: isSelected ? skin.highlightText : skin.secondaryText,
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        Container(width: 0.8, color: skin.divider),
        // 右侧预览区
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
    if (controller.currentPage == PodPageType.voiceMemos) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                controller.isRecordingMemo ? Icons.mic : Icons.mic_none,
                size: 38,
                color: controller.isRecordingMemo ? Colors.redAccent : skin.accent,
              ),
              const SizedBox(height: 8),
              Text(
                controller.isRecordingMemo ? '正在录音...' : '语音备忘录',
                style: TextStyle(
                  color: skin.primaryText,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${controller.memos.length} 条本地录音',
                style: TextStyle(color: skin.secondaryText, fontSize: 10),
              ),
            ],
          ),
        ),
      );
    }

    final album = controller.playingAlbum;
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _AlbumArtBox(album: album, size: 78),
          const SizedBox(height: 8),
          Text(
            album.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: skin.primaryText,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            album.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: skin.secondaryText, fontSize: 9.5),
          ),
        ],
      ),
    );
  }
}

/// 3D 透视 Album Flow 封面流
class _AlbumFlowView extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _AlbumFlowView({required this.skin, required this.controller});

  @override
  Widget build(BuildContext context) {
    final albums = controller.currentAlbums;
    final focusIdx = controller.albumFlowIndex.clamp(0, albums.length - 1);
    final focused = albums[focusIdx];

    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return Stack(
                alignment: Alignment.center,
                children: List.generate(albums.length, (i) {
                  final delta = i - focusIdx;
                  final absDelta = delta.abs();
                  if (absDelta > 2) return const SizedBox.shrink();

                  final offsetX = delta * 56.0;
                  final scale = delta == 0 ? 1.0 : 0.74;
                  final rotY = delta == 0 ? 0.0 : (delta > 0 ? -0.68 : 0.68);

                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 0.0022)
                      ..translateByDouble(offsetX, 0.0, -absDelta * 45.0, 1.0)
                      ..rotateY(rotY)
                      ..scaleByDouble(scale, scale, 1.0, 1.0),
                    transformAlignment: Alignment.center,
                    child: Opacity(
                      opacity: delta == 0 ? 1.0 : math.max(0.35, 1.0 - absDelta * 0.3),
                      child: _AlbumArtBox(album: albums[i], size: 88),
                    ),
                  );
                }),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10, left: 12, right: 12),
          child: Column(
            children: [
              Text(
                focused.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: skin.primaryText,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '${focused.artist} · ${focused.year} (中心键播放)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: skin.secondaryText, fontSize: 10),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 正在播放页面（含封面、进度条、模拟歌词切换）
class _NowPlayingView extends StatelessWidget {
  final SkinModel skin;
  final PodController controller;

  const _NowPlayingView({required this.skin, required this.controller});

  @override
  Widget build(BuildContext context) {
    final album = controller.playingAlbum;
    final totalSec = 228;
    final currentSec = (totalSec * controller.progress).round();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        children: [
          Expanded(
            child: controller.showLyrics
                ? Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: skin.statusBarBg.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '[00:18] Click wheel spinning in the night',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: skin.secondaryText, fontSize: 10),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '[00:24] Lossless waves in monochrome light',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: skin.accent,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '[00:31] 按中心键返回封面视图',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: skin.secondaryText, fontSize: 10),
                        ),
                      ],
                    ),
                  )
                : Row(
                    children: [
                      _AlbumArtBox(album: album, size: 78),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              controller.playingTrackTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: skin.primaryText,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              album.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: skin.secondaryText,
                                fontSize: 11,
                              ),
                            ),
                            Text(
                              album.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: skin.secondaryText,
                                fontSize: 10,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${controller.speed.toStringAsFixed(1)}x · ${controller.repeatMode.label}',
                              style: TextStyle(color: skin.accent, fontSize: 9.5),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: controller.progress,
              minHeight: 5,
              backgroundColor: skin.divider,
              valueColor: AlwaysStoppedAnimation<Color>(skin.accent),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _fmt(currentSec),
                style: TextStyle(color: skin.secondaryText, fontSize: 9.5),
              ),
              Text(
                '-${_fmt(totalSec - currentSec)}',
                style: TextStyle(color: skin.secondaryText, fontSize: 9.5),
              ),
            ],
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

class _AlbumArtBox extends StatelessWidget {
  final DemoAlbum album;
  final double size;

  const _AlbumArtBox({required this.album, required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [album.coverPrimary, album.coverSecondary],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Center(
        child: Icon(
          Icons.album_outlined,
          size: size * 0.48,
          color: Colors.white.withValues(alpha: 0.85),
        ),
      ),
    );
  }
}
