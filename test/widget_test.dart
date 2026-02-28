import 'package:atualizador_autotok_pro/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Incrementa versao no componente escolhido', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const AtualizadorApp());
    await tester.pumpAndSettle();

    expect(find.text('1.0.0.0'), findsOneWidget);

    await tester.ensureVisible(find.textContaining('Gerar novo build'));
    await tester.tap(find.textContaining('Gerar novo build'));
    await tester.pump();

    expect(find.text('1.0.0.1'), findsOneWidget);

    await tester.ensureVisible(find.textContaining('Nova funcionalidade (Minor)'));
    await tester.tap(find.textContaining('Nova funcionalidade (Minor)'));
    await tester.pump();

    expect(find.text('1.1.0.0'), findsOneWidget);
  });
}
