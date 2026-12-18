import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultrapod_lite/core/input/pod_input_bus.dart';
import 'package:ultrapod_lite/core/navigation/pod_state.dart';
import 'package:ultrapod_lite/core/skin/skin_model.dart';
import 'package:ultrapod_lite/sources/local/local_library_store.dart';
import 'package:ultrapod_lite/widgets/liquid_glass_player.dart';
import 'package:ultrapod_lite/widgets/pod_screen.dart';

void main() {
  testWidgets('LiquidGlassMiniPlayer renders on home, toggles playback & toggles fullscreen dynamic cover', (
    WidgetTester tester,
  ) async {
    final bus = PodInputBus();
    final skinController = SkinController();
    final controller = PodController(
      inputBus: bus,
      skinController: skinController,
      libraryStore: LocalLibraryStore.inMemory(),
    );
    await controller.ready;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 390,
            height: 844,
            child: ListenableBuilder(
              listenable: Listenable.merge([controller, skinController]),
              builder: (context, _) => PodScreen(
                skin: skinController.current,
                controller: controller,
                showNotch: false,
              ),
            ),
          ),
        ),
      ),
    );
    // 暂停态下应正常收敛不挂起
    await tester.pumpAndSettle();

    expect(find.byType(LiquidGlassMiniPlayer), findsOneWidget);
    expect(find.byType(FluidWaveOrb), findsOneWidget);

    // 点按右侧发光声波球可直接切换播放态
    await tester.tap(find.byType(FluidWaveOrb));
    await tester.pump(const Duration(milliseconds: 220));
    expect(controller.isPlaying, isTrue);

    // 再次点按暂停，避免重复动画阻塞后续 pumpAndSettle
    await tester.tap(find.byType(FluidWaveOrb));
    await tester.pumpAndSettle();
    expect(controller.isPlaying, isFalse);

    // 进入正在播放页并点击右上角全屏动态封面切换按钮
    controller.openNowPlaying();
    await tester.pumpAndSettle();
    expect(controller.currentPage, PodPageType.nowPlaying);
    expect(controller.isFullScreenDynamicCover, isFalse);

    final toggleBtn = find.byKey(const ValueKey('toggle-fullscreen-cover-btn'));
    expect(toggleBtn, findsOneWidget);

    await tester.tap(toggleBtn);
    await tester.pumpAndSettle();
    expect(controller.isFullScreenDynamicCover, isTrue);
    expect(
      find.byKey(const ValueKey('fullscreen-liquid-glass-player')),
      findsOneWidget,
    );
    expect(find.byType(DynamicMotionArtwork), findsOneWidget);

    // 按 MENU 键优先退出全屏动态封面回到标准双屏模式
    bus.emit(PodInputAction.menu);
    await tester.pumpAndSettle();
    expect(controller.isFullScreenDynamicCover, isFalse);
    expect(controller.currentPage, PodPageType.nowPlaying);

    // 再次按 MENU 才退回主页
    bus.emit(PodInputAction.menu);
    await tester.pumpAndSettle();
    expect(controller.currentPage, PodPageType.mainMenu);

    controller.dispose();
    bus.dispose();
  });
}
