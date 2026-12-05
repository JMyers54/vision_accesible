// Prueba básica de la app Visión AI.
import 'package:flutter_test/flutter_test.dart';

import 'package:vision_accesible/main.dart';

void main() {
  testWidgets('La app muestra el título principal', (WidgetTester tester) async {
    await tester.pumpWidget(const VisionAI());
    expect(find.text('VISIÓN AI'), findsOneWidget);
  });
}
