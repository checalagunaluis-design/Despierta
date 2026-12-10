import 'package:flutter_test/flutter_test.dart';
import 'package:despierta/main.dart';

void main() {
  testWidgets('Despierta inicia correctamente', (WidgetTester tester) async {
    await tester.pumpWidget(const DespiertaApp());

    expect(find.text('Despierta'), findsOneWidget);
    expect(find.text('Mis Paraderos'), findsOneWidget);
  });
}