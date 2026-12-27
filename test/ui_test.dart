import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netme/core/models.dart';
import 'package:netme/ui/seasons.dart';

void main() {
  Future<void> pump(WidgetTester tester, int n, int selected, double width) async {
    final seasons = [for (var i = 1; i <= n; i++) Season(i, 'Temporada $i', null, const [])];
    var now = selected;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: StatefulBuilder(
                builder: (_, set) => SeasonBar(seasons, now, (v) => set(() => now = v))),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  bool enabled(WidgetTester tester, IconData icon) =>
      tester.widget<IconButton>(find.widgetWithIcon(IconButton, icon)).onPressed != null;

  testWidgets('poucas temporadas cabem inteiras, sem setas', (tester) async {
    await pump(tester, 3, 1, 420);
    expect(find.text('Temporada 3'), findsOneWidget);
    expect(find.byType(IconButton), findsNothing);
    await pump(tester, 5, 1, 360);
    expect(find.text('T5'), findsOneWidget);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('muitas temporadas rolam pelas setas, que apagam nas pontas', (tester) async {
    await pump(tester, 20, 1, 360);
    expect(enabled(tester, Icons.chevron_left), isFalse);
    expect(enabled(tester, Icons.chevron_right), isTrue);
    for (var i = 0; i < 8; i++) {
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
    }
    expect(enabled(tester, Icons.chevron_right), isFalse);
    expect(enabled(tester, Icons.chevron_left), isTrue);
    await tester.tap(find.text('T20'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Temporada 20'), findsOneWidget);
  });

  testWidgets('abre com a temporada escolhida à vista', (tester) async {
    await pump(tester, 20, 12, 360);
    expect(find.text('T12').hitTestable(), findsOneWidget);
    expect(enabled(tester, Icons.chevron_left), isTrue);
  });
}
