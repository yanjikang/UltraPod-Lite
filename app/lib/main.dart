import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'core/audio/just_audio_player_engine.dart';
import 'core/input/pod_input_bus.dart';
import 'core/navigation/pod_state.dart';
import 'core/skin/skin_model.dart';
import 'widgets/click_wheel.dart';
import 'widgets/pod_screen.dart';

void main() {
  runApp(const UltraPodLiteApp());
}

class UltraPodLiteApp extends StatefulWidget {
  const UltraPodLiteApp({super.key});

  @override
  State<UltraPodLiteApp> createState() => _UltraPodLiteAppState();
}

class _UltraPodLiteAppState extends State<UltraPodLiteApp> {
  final PodInputBus _inputBus = PodInputBus();
  final SkinController _skinController = SkinController();
  late final PodController _podController;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    final audioEngine = JustAudioPlayerEngine();
    audioEngine.initAudioService();
    _podController = PodController(
      inputBus: _inputBus,
      skinController: _skinController,
      playerEngine: audioEngine,
    );
    _skinController.loadBuiltinSkins();
  }

  @override
  void dispose() {
    _podController.dispose();
    _skinController.dispose();
    _inputBus.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  KeyEventResult _onKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      _inputBus.emit(PodInputAction.scrollNext);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _inputBus.emit(PodInputAction.scrollPrev);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      _inputBus.emit(PodInputAction.select);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.backspace) {
      _inputBus.emit(PodInputAction.menu);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space) {
      _inputBus.emit(PodInputAction.playPause);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _inputBus.emit(PodInputAction.nextTrack);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _inputBus.emit(PodInputAction.prevTrack);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'UltraPod-Lite Web Preview',
      debugShowCheckedModeBanner: false,
      home: AnimatedBuilder(
        animation: Listenable.merge([_skinController, _podController]),
        builder: (context, _) {
          final skin = _skinController.current;
          final hideWheel =
              _skinController.hardwareFullScreenMode || skin.hardwareModeHideWheel;

          return Scaffold(
            backgroundColor: const Color(0xFF0A0B0E),
            body: Focus(
              focusNode: _focusNode,
              autofocus: true,
              onKeyEvent: _onKeyEvent,
              child: Listener(
                onPointerSignal: (signal) {
                  if (signal is PointerScrollEvent) {
                    if (signal.scrollDelta.dy > 0) {
                      _inputBus.emit(PodInputAction.scrollNext);
                    } else if (signal.scrollDelta.dy < 0) {
                      _inputBus.emit(PodInputAction.scrollPrev);
                    }
                  }
                },
                child: SafeArea(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _PodChassis(
                            skin: skin,
                            hideWheel: hideWheel,
                            podController: _podController,
                            inputBus: _inputBus,
                          ),
                          const SizedBox(height: 18),
                          _PreviewToolbar(
                            skinController: _skinController,
                            podController: _podController,
                            skin: skin,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PodChassis extends StatelessWidget {
  final SkinModel skin;
  final bool hideWheel;
  final PodController podController;
  final PodInputBus inputBus;

  const _PodChassis({
    required this.skin,
    required this.hideWheel,
    required this.podController,
    required this.inputBus,
  });

  @override
  Widget build(BuildContext context) {
    // 贴合 UltraPod 原版的现代手机上下二分 Edge-to-Edge 全屏比例
    final deviceWidth = hideWheel ? 360.0 : 344.0;
    final deviceHeight = hideWheel ? 360.0 : 700.0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      width: deviceWidth,
      height: deviceHeight,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(hideWheel ? 16 : 42),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [skin.chassisHighlight, skin.chassis],
        ),
        image: (skin.chassisBgBytes != null && skin.chassisBgBytes!.isNotEmpty)
            ? DecorationImage(
                image: MemoryImage(skin.chassisBgBytes!),
                fit: BoxFit.cover,
              )
            : null,
        border: Border.all(color: skin.chassisBorder, width: 3.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.65),
            blurRadius: 38,
            offset: const Offset(0, 20),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(hideWheel ? 13 : 38.5),
        child: Column(
          children: [
            // 上半屏：Edge-to-Edge 屏幕区（占 ~49% 高度，开发板全屏模式占 100%）
            Expanded(
              flex: 49,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: PodScreen(
                      skin: skin,
                      controller: podController,
                      showNotch: !hideWheel,
                    ),
                  ),
                  if (!hideWheel)
                    Positioned(
                      top: 7,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          width: 78,
                          height: 18,
                          decoration: BoxDecoration(
                            color: Colors.black,
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // 水平分割线 + 下半屏大尺寸 Click Wheel（占 ~51% 高度）
            if (!hideWheel) ...[
              Container(height: 1, color: skin.chassisBorder),
              Expanded(
                flex: 51,
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [skin.chassis, skin.chassisHighlight.withValues(alpha: 0.7)],
                    ),
                  ),
                  child: Center(
                    child: ClickWheel(
                      skin: skin,
                      inputBus: inputBus,
                      size: 266,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 网页端调试快捷栏（方便快速切换黑白皮肤与开发板全屏模式）
class _PreviewToolbar extends StatelessWidget {
  final SkinController skinController;
  final PodController podController;
  final SkinModel skin;

  const _PreviewToolbar({
    required this.skinController,
    required this.podController,
    required this.skin,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 520),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF17191E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF2B2E36)),
      ),
      child: Column(
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              ...List.generate(skinController.skins.length, (i) {
                final s = skinController.skins[i];
                final active = s.id == skin.id;
                return OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: active ? Colors.white : Colors.white70,
                    backgroundColor: active ? skin.accent : Colors.transparent,
                    side: BorderSide(color: active ? skin.accent : Colors.white24),
                  ),
                  onPressed: () => skinController.selectSkin(i),
                  child: Text(s.name, style: const TextStyle(fontSize: 12)),
                );
              }),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: skinController.hardwareFullScreenMode
                      ? Colors.white
                      : Colors.white70,
                  backgroundColor: skinController.hardwareFullScreenMode
                      ? skin.accent
                      : Colors.transparent,
                  side: BorderSide(
                    color: skinController.hardwareFullScreenMode
                        ? skin.accent
                        : Colors.white24,
                  ),
                ),
                onPressed: skinController.toggleHardwareMode,
                child: Text(
                  skinController.hardwareFullScreenMode
                      ? '开发板全屏模式: 开'
                      : '开发板全屏模式: 关',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white70,
                  side: const BorderSide(color: Colors.white24),
                ),
                onPressed: skinController.pickAndImportUpskinFile,
                icon: const Icon(Icons.folder_zip_outlined, size: 15),
                label: const Text('导入 .upskin', style: TextStyle(fontSize: 12)),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white70,
                  side: const BorderSide(color: Colors.white24),
                ),
                onPressed: podController.importLocalAudioFiles,
                icon: const Icon(Icons.library_music_outlined, size: 15),
                label: const Text('导入本地音乐', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (skinController.lastImportMessage != null ||
              podController.lastScanMessage != null) ...[
            const SizedBox(height: 6),
            Text(
              podController.lastScanMessage ?? skinController.lastImportMessage!,
              style: TextStyle(color: skin.accent, fontSize: 11),
            ),
          ],
          const SizedBox(height: 8),
          const Text(
            '操作提示：鼠标按住转盘画圈滑动 / 鼠标滚轮上下滚动 / 键盘 ↑↓ 选歌 · Enter 确认 · Esc 返回 · Space 播放暂停',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white54, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
