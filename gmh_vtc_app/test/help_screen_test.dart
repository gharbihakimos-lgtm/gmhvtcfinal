import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmh_vtc_app/screens/help_screen.dart';

void main() {
  testWidgets('La recherche trouve les sujets sans accents', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HelpScreen()));
    await tester.enterText(find.byType(TextField), 'paiement ne fonctionne');
    await tester.pump();
    expect(find.text('Mon paiement ne fonctionne pas'), findsOneWidget);
    expect(find.text('Comment commander une course ?'), findsNothing);
  });

  testWidgets('Les catégories filtrent les questions', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HelpScreen()));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Objets perdus'));
    await tester.pumpAndSettle();
    expect(find.text('J’ai oublié un objet dans un véhicule'), findsOneWidget);
    expect(find.text('Comment commander une course ?'), findsNothing);
  });
}
