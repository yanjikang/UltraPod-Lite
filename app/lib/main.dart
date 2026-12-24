import 'dart:math' as math;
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
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const UltraPodLiteApp());
}

class UltraPodLiteApp extends StatefulWidget {
  const UltraPodLiteApp({super.key});

  @override
  State<UltraPodLiteApp> createState() => _UltraPodLiteAppState();
}

class _UltraPodLiteAppState extends State<UltraPodLiteApp>
    with WidgetsBindingObserver {
  final PodInputBus _inputBus = PodInputBus();
  final SkinController _skinController = SkinController();
  late final PodController _podController;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _skinController.updateSystemBrightness(
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
    );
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
  void didChangePlatformBrightness() {
    _skinController.updateSystemBrightness(
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _podController.flushPersistence();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _inputBus.emit(PodInputAction.select);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.backspace) {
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
      title: 'UltraPod-Lite',
      debugShowCheckedModeBanner: false,
      home: AnimatedBuilder(
        animation: Listenable.merge([_skinController, _podController]),
        builder: (context, _) {
          final skin = _skinController.current;
          final isFullCover =
              _podController.currentPage == PodPageType.nowPlaying &&
              _podController.isFullScreenDynamicCover;
          final hideWheel = _skinController.hardwareFullScreenMode ||
              skin.hardwareModeHideWheel ||
              isFullCover;
          final isLightChassis = skin.chassis.computeLuminance() > 0.5;
          final isLightScreen = skin.screenBg.computeLuminance() > 0.5;

          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: skin.screenBg.withValues(alpha: 0.0),
              statusBarIconBrightness:
                  isLightScreen ? Brightness.dark : Brightness.light,
              statusBarBrightness:
                  isLightScreen ? Brightness.light : Brightness.dark,
              systemNavigationBarColor: skin.chassis.withValues(alpha: 0.0),
              systemNavigationBarIconBrightness:
                  isLightChassis ? Brightness.dark : Brightness.light,
            ),
            child: Scaffold(
              backgroundColor: skin.chassis,
              resizeToAvoidBottomInset: false,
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
                  child: _PodFullScreenShell(
                    skin: skin,
                    hideWheel: hideWheel,
                    podController: _podController,
                    inputBus: _inputBus,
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

/// 原生移动端与开发板统一全幅机身容器：Edge-to-Edge 上下二分（49% 屏幕 + 51% Click Wheel）
class _PodFullScreenShell extends StatelessWidget {
  final SkinModel skin;
  final bool hideWheel;
  final PodController podController;
  final PodInputBus inputBus;

  const _PodFullScreenShell({
    required this.skin,
    required this.hideWheel,
    required this.podController,
    required this.inputBus,
  });

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.50, 0.88, 1.0],
          colors: [
            skin.chassisHighlight,
            skin.chassis,
            Color.lerp(skin.chassis, skin.screenBezel, 0.35) ?? skin.chassis,
            skin.chassis,
          ],
        ),
        image: (skin.chassisBgBytes != null && skin.chassisBgBytes!.isNotEmpty)
            ? DecorationImage(
                image: MemoryImage(skin.chassisBgBytes!),
                fit: BoxFit.cover,
              )
            : null,
      ),
      child: Column(
        children: [
          // 上半屏：Edge-to-Edge 屏幕区（移动端占 49% 高度，开发板无虚拟转盘模式占 100%）
          Expanded(
            flex: 49,
            child: PodScreen(
              skin: skin,
              controller: podController,
              showNotch: false,
              safeTopInset: padding.top,
            ),
          ),
          // CNC 沉降式接缝（暗槽 + 下缘高光切边）+ 下半屏饱满大尺寸虚拟 Click Wheel（占 51% 高度）
          if (!hideWheel) ...[
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 1.5,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        skin.chassisBorder.withValues(alpha: 0.45),
                        skin.screenBezel.withValues(alpha: 0.9),
                        skin.chassisBorder.withValues(alpha: 0.45),
                      ],
                    ),
                  ),
                ),
                Container(
                  height: 1.0,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        skin.chassisHighlight.withValues(alpha: 0.05),
                        skin.chassisHighlight.withValues(alpha: 0.35),
                        skin.chassisHighlight.withValues(alpha: 0.05),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Expanded(
              flex: 51,
              child: Padding(
                padding: EdgeInsets.only(bottom: padding.bottom * 0.5),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final wheelSize = math
                        .min(
                          constraints.maxWidth * 0.78,
                          constraints.maxHeight * 0.82,
                        )
                        .clamp(190.0, 320.0);
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        // 转盘底部极克制的机身径向氛围衬底
                        Container(
                          width: wheelSize * 1.18,
                          height: wheelSize * 1.18,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                skin.screenBezel.withValues(alpha: 0.30),
                                skin.chassis.withValues(alpha: 0.0),
                              ],
                              stops: const [0.45, 1.0],
                            ),
                          ),
                        ),
                        ClickWheel(
                          skin: skin,
                          inputBus: inputBus,
                          size: wheelSize,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
