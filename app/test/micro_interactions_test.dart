import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultrapod_lite/core/input/pod_input_bus.dart';
import 'package:ultrapod_lite/core/navigation/pod_state.dart';
import 'package:ultrapod_lite/core/skin/skin_model.dart';
import 'package:ultrapod_lite/sources/local/local_library_store.dart';
import 'package:ultrapod_lite/widgets/click_wheel.dart';
import 'package:ultrapod_lite/widgets/pod_screen.dart';

void main() {
  Widget wrapScreen({
    required PodController controller,
    required SkinController skinController,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 390,
          height: 460,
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
    );
  }

  testWidgets('ClickWheel 四向翘板按压与弧线滑动稳定触发输入事件且安全销毁', (tester) async {
    final bus = PodInputBus();
    final events = <PodInputAction>[];
    final sub = bus.stream.listen(events.add);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ClickWheel(
              skin: SkinModel.fallbackObsidian,
              inputBus: bus,
              size: 240,
            ),
          ),
        ),
      ),
    );

    final wheelFinder = find.byType(ClickWheel);
    final rect = tester.getRect(wheelFinder);
    final center = rect.center;

    // 点按顶部 MENU 与底部播放暂停、左右切歌、中心确认
    await tester.tapAt(Offset(center.dx, rect.top + 26));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.tapAt(Offset(rect.right - 26, center.dy));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.tapAt(Offset(rect.left + 26, center.dy));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.tapAt(Offset(center.dx, rect.bottom - 26));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 220));

    expect(
      events,
      containsAllInOrder([
        PodInputAction.menu,
        PodInputAction.nextTrack,
        PodInputAction.prevTrack,
        PodInputAction.playPause,
        PodInputAction.select,
      ]),
    );

    // 沿外环做顺时针连续弧线滑动，验证步进滚动及惯性尾滑无异常
    events.clear();
    final radius = 92.0;
    final gesture = await tester.startGesture(
      Offset(center.dx + radius, center.dy),
    );
    for (var step = 1; step <= 10; step++) {
      final angle = step * (math.pi / 12); // 累计 150°
      await gesture.moveTo(
        Offset(
          center.dx + radius * math.cos(angle),
          center.dy + radius * math.sin(angle),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      events.where((e) => e == PodInputAction.scrollNext).length,
      greaterThanOrEqualTo(5),
    );

    // 卸载组件验证所有 Timer 与 AnimationController 均安全释放
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
    sub.cancel();
    bus.dispose();
  });

  testWidgets('二级菜单滑动高亮游标跟随切换且触顶触底橡皮筋回弹无异常', (tester) async {
    final bus = PodInputBus();
    final skinController = SkinController();
    final controller = PodController(
      inputBus: bus,
      skinController: skinController,
      libraryStore: LocalLibraryStore.inMemory(),
    );
    await controller.ready;

    await tester.pumpWidget(
      wrapScreen(controller: controller, skinController: skinController),
    );
    // 主页暂停态下 pumpAndSettle 应正常收敛（验证 _MiniEqualizerBars 不挂起）
    await tester.pumpAndSettle();

    // 按中心键进入「音乐」二级分屏菜单
    bus.emit(PodInputAction.select);
    await tester.pumpAndSettle();
    expect(controller.currentPage, PodPageType.musicMenu);

    final highlightFinder = find.byKey(const ValueKey('split-menu-highlight-bar'));
    expect(highlightFinder, findsOneWidget);
    final top0 = tester.getTopLeft(highlightFinder).dy;

    // 触顶继续向上滚动触发橡皮筋回弹，索引应保持 0 且动画正常收敛
    bus.emit(PodInputAction.scrollPrev);
    await tester.pump(const Duration(milliseconds: 90));
    await tester.pumpAndSettle();
    expect(controller.selectedIndex, 0);

    // 向下滚动两格，游标滑块应平滑下移
    bus.emit(PodInputAction.scrollNext);
    bus.emit(PodInputAction.scrollNext);
    await tester.pumpAndSettle();
    final top2 = tester.getTopLeft(highlightFinder).dy;
    expect(top2, greaterThan(top0 + 40));

    // 滚到底部再继续向下滚动触发底部橡皮筋回弹
    final lastIdx = controller.currentItems().length - 1;
    for (var i = 0; i < lastIdx + 2; i++) {
      bus.emit(PodInputAction.scrollNext);
    }
    await tester.pump(const Duration(milliseconds: 90));
    await tester.pumpAndSettle();
    expect(controller.selectedIndex, lastIdx);

    controller.dispose();
    bus.dispose();
  });

  testWidgets('正在播放页封面呼吸缩放与转盘快进弹性波形时间气泡正常触发与收起', (tester) async {
    final bus = PodInputBus();
    final skinController = SkinController();
    final controller = PodController(
      inputBus: bus,
      skinController: skinController,
      libraryStore: LocalLibraryStore.inMemory(),
    );
    await controller.ready;

    await tester.pumpWidget(
      wrapScreen(controller: controller, skinController: skinController),
    );
    await tester.pumpAndSettle();

    // 主页滚动 3 格到「正在播放」并按中心键进入（当前处于暂停态）
    bus.emit(PodInputAction.scrollNext);
    bus.emit(PodInputAction.scrollNext);
    bus.emit(PodInputAction.scrollNext);
    await tester.pumpAndSettle();
    bus.emit(PodInputAction.select);
    await tester.pump(const Duration(milliseconds: 350));
    expect(controller.currentPage, PodPageType.nowPlaying);

    final scaleFinder = find.byKey(const ValueKey('now-playing-artwork-scale'));
    expect(scaleFinder, findsOneWidget);
    expect(tester.widget<AnimatedScale>(scaleFinder).scale, closeTo(0.94, 0.01));

    // 触发播放后封面缩放应展开至 1.0
    bus.emit(PodInputAction.playPause);
    await tester.pump(const Duration(milliseconds: 320));
    expect(controller.isPlaying, isTrue);
    expect(tester.widget<AnimatedScale>(scaleFinder).scale, closeTo(1.0, 0.01));

    // 转动转盘快进：应弹起 Scrubber 时间气泡并放大波形容器
    final bubbleFinder = find.byKey(const ValueKey('now-playing-scrub-bubble'));
    final waveFinder = find.byKey(const ValueKey('now-playing-waveform-box'));
    expect(bubbleFinder, findsOneWidget);
    expect(waveFinder, findsOneWidget);

    bus.emit(PodInputAction.scrollNext);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    final bubbleOpacityActive = tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: bubbleFinder,
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect(bubbleOpacityActive, 1.0);
    expect(tester.getSize(waveFinder).height, greaterThan(26.0));

    // 650ms 后时间气泡自动收起，波形恢复 22px
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    final bubbleOpacityIdle = tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: bubbleFinder,
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect(bubbleOpacityIdle, 0.0);
    expect(tester.getSize(waveFinder).height, closeTo(22.0, 0.5));

    controller.dispose();
    bus.dispose();
  });

  testWidgets('Album Flow 环境弥散光晕正常渲染并响应切专辑', (tester) async {
    final bus = PodInputBus();
    final skinController = SkinController();
    final controller = PodController(
      inputBus: bus,
      skinController: skinController,
      libraryStore: LocalLibraryStore.inMemory(),
    );
    await controller.ready;

    await tester.pumpWidget(
      wrapScreen(controller: controller, skinController: skinController),
    );
    await tester.pumpAndSettle();

    // 主页第 2 项为专辑流（Album Flow）
    bus.emit(PodInputAction.scrollNext);
    await tester.pumpAndSettle();
    bus.emit(PodInputAction.select);
    await tester.pumpAndSettle();
    expect(controller.currentPage, PodPageType.albumFlow);

    expect(
      find.byKey(const ValueKey('album-flow-ambient-glow')),
      findsOneWidget,
    );

    bus.emit(PodInputAction.scrollNext);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('album-flow-ambient-glow')),
      findsOneWidget,
    );

    controller.dispose();
    bus.dispose();
  });
}
