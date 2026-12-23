import 'package:flutter_test/flutter_test.dart';
import 'package:gmh_vtc_app/main.dart';

void main() {
  testWidgets('App starts correctly', (WidgetTester tester) async {
    await tester.pumpWidget(const GMHVTCApp());
    expect(find.text('GMH'), findsOneWidget);
    expect(find.text('VTC'), findsOneWidget);
  });
}
