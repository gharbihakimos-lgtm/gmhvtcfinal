import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmh_vtc_driver/screens/driver_help_screen.dart';

void main() {
  testWidgets('La recherche trouve les questions sur les versements', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: DriverHelpScreen()));
    await tester.enterText(find.byType(TextField), 'versement');
    await tester.pump();
    expect(
      find.text('Un montant ou un versement me semble incorrect'),
      findsOneWidget,
    );
    expect(find.text('Comment passer en ligne ?'), findsNothing);
  });

  testWidgets('La catégorie réservations filtre les questions', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DriverHelpScreen()));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Réservations'));
    await tester.pumpAndSettle();
    expect(find.text('Où voir les courses réservées ?'), findsOneWidget);
    expect(find.text('Comment passer en ligne ?'), findsNothing);
  });
}
