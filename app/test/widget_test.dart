import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultrapod_lite/main.dart';

void main() {
  testWidgets('UltraPod-Lite renders horizontal home carousel and scrolls', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const UltraPodLiteApp());
    await tester.pump();

    expect(find.text('UltraPod'), findsOneWidget);
    expect(find.text('音乐'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    expect(find.text('Album Flow'), findsOneWidget);
  });

  testWidgets('Phase 1 blind-navigation: switch skin, import sample .upskin, and navigate music/memos', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const UltraPodLiteApp());
    await tester.pumpAndSettle();

    // 从主页 (index 0: 音乐) 向下滚动 4 次到达 index 4: 设置
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    expect(find.text('设置'), findsOneWidget);

    // Enter 进入「设置」 -> 再 Enter 进入第 1 项「皮肤与外观」
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('皮肤与外观'), findsWidgets);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('+ 导入 .upskin 皮肤包'), findsOneWidget);
    expect(find.text('+ 载入示例琥珀 .upskin'), findsOneWidget);

    // Escape 返回设置 -> 再 Escape 返回主页
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // 向上滚 2 次到达 index 2: 语音备忘录
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(find.text('语音备忘录'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('● 开始新录音'), findsOneWidget);
    expect(find.text('录音编码格式'), findsOneWidget);
  });
}
