import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netme/core/lang.dart';
import 'package:netme/core/library.dart';
import 'package:netme/core/models.dart';
import 'package:netme/core/player_prefs.dart';
import 'package:netme/core/words.dart';
import 'package:netme/ui/finished.dart';
import 'package:netme/ui/home.dart';
import 'package:netme/ui/home_tab.dart';
import 'package:netme/ui/profiles.dart';
import 'package:netme/ui/recap.dart';
import 'package:netme/ui/segments.dart';

void main() {
  tearDown(() => Lang.now = Lang.pt);

  /// Os textos dentro de tr('...'), já com as partes vizinhas juntas.
  Set<String> used() {
    const part = r"'(?:[^'\\]|\\.)*'";
    final call = RegExp('\\btr\\(\\s*((?:$part\\s*)+)');
    String plain(String s) => s.replaceAll(r'\n', '\n').replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!);
    return {
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && !f.path.endsWith('lang.dart'))
          for (final m in call.allMatches(f.readAsStringSync()))
            [
              for (final x in RegExp(part).allMatches(m[1]!)) plain(x[0]!.substring(1, x[0]!.length - 1)),
            ].join(),
    };
  }

  test('todo texto do app tem inglês e espanhol', () {
    final texts = used();
    expect(texts.length, greaterThan(500));
    expect([for (final t in texts) if (!words.containsKey(t)) t], isEmpty);
    final slot = RegExp(r'\{\d\}');
    List<String> slots(String s) => [for (final m in slot.allMatches(s)) m[0]!]..sort();
    for (final e in words.entries) {
      expect(slots(e.value.$1), slots(e.key), reason: e.key);
      expect(slots(e.value.$2), slots(e.key), reason: e.key);
      expect(e.value.$1.trim(), isNotEmpty);
    }
  });

  test('opções, cores e selos também', () {
    final labels = <Object>[
      for (final x in Seal.values) ...[x.label, x.description],
      for (final x in Marker.values) x.label,
      for (final x in Category.values) ...[x.label, x.plural],
      for (final x in Status.values) x.label,
      for (final x in VideoFit.values) x.label,
      for (final x in BarEffect.values) x.label,
      for (final x in Repeat.values) x.label,
      for (final x in Decoder.values) ...[if (!x.label.contains('W')) x.label, x.about],
      for (final x in Sort.values) x.label,
      for (final x in Origin.values) x.label,
      for (final x in HomeTab.values) x.label,
      for (final x in RecapStyle.values) x.label,
      for (final (_, name) in PlayerPrefs.barColors) name,
      for (final (_, name) in PlayerPrefs.colors) name,
      for (final (name, _) in avatarColors) name,
    ];
    expect([for (final t in labels) if (!words.containsKey(t)) t], isEmpty);
  });

  test('troca texto, datas e números', () async {
    await Lang.prepare();
    final day = DateTime(2026, 3, 9);
    expect((tr('Temporada {0}', [2]), dateFormat.format(day), formatDecimal(1.5, 1)),
        ('Temporada 2', '9 de mar. de 2026', '1,5'));
    Lang.now = Lang.en;
    expect((tr('Temporada {0}', [2]), dateFormat.format(day), formatDecimal(1.5, 1)),
        ('Season 2', 'Mar 9, 2026', '1.5'));
    expect(tr('T{0} E{1}', [1, 8]), 'S1 E8');
    Lang.now = Lang.es;
    expect((tr('Minha Lista'), dateFormat.format(day)), ('Mi lista', '9 de mar de 2026'));
  });

  for (final lang in Lang.values) {
    testWidgets('opções cabem no celular estreito: ${lang.label}', (tester) async {
      Lang.now = lang;
      for (final labels in [
        [for (final t in HomeTab.values) t.label],
        [tr('Sistema'), for (final l in Lang.values) l.label],
        [tr('Semana'), tr('Mês'), tr('Ano')],
      ]) {
        var chosen = labels.first;
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 296,
                child: StatefulBuilder(
                    builder: (_, set) => Segments(
                        [for (final l in labels) Segment(l, l)], chosen, (v) => set(() => chosen = v))),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(labels[1]));
        await tester.pumpAndSettle();
        await tester.tap(find.text(labels[1]));
        await tester.pumpAndSettle();
        expect(chosen, labels[1]);
        expect(tester.takeException(), isNull);
      }
    });
  }


  testWidgets('opções funcionam dentro de uma janela', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Material(
            child: AlertDialog(
                scrollable: true,
                content: SizedBox(
                    width: 360,
                    child: Column(children: [
                      Segments(const [Segment(true, 'PIN'), Segment(false, 'Senha')], true, (_) {}),
                    ]))))));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text('PIN').hitTestable()).height, greaterThan(0));
  });
}
