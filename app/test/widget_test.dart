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
}
