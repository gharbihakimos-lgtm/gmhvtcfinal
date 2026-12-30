import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:gmh_vtc_app/screens/legal_screen.dart';

void main() {
  testWidgets('Les mentions légales affichent le médiateur provisoire',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: LegalScreen()),
    );
    expect(find.text('Mentions Légales'), findsOneWidget);
    expect(
      find.text('Médiation de la consommation — adhésion en cours'),
      findsOneWidget,
    );
  });
}
