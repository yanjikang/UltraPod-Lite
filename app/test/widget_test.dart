import 'package:flutter_test/flutter_test.dart';
import 'package:ultrapod_lite/main.dart';

void main() {
  testWidgets('UltraPod-Lite renders main menu and skins', (WidgetTester tester) async {
    await tester.pumpWidget(const UltraPodLiteApp());
    await tester.pump();

    expect(find.text('UltraPod'), findsOneWidget);
    expect(find.text('音乐'), findsOneWidget);
    expect(find.text('Album Flow'), findsOneWidget);
    expect(find.text('语音备忘录'), findsOneWidget);
  });
}
