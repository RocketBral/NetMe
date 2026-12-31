import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netme/core/covers.dart';
import 'package:netme/core/lang.dart';
import 'package:netme/core/library.dart';
import 'package:netme/core/models.dart';
import 'package:netme/core/recap.dart';
import 'package:netme/core/recap_lines.dart';
import 'package:netme/core/store.dart';
import 'package:netme/ui/recap.dart';
import 'package:netme/ui/recap_card.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('cartão só na época e com registros; todos os temas abrem e avançam', (tester) async {
    late Library lib;
    final dir = Directory.systemTemp.createTempSync('netme_recap');
    await tester.runAsync(() async {
      await Lang.prepare();
      // A letra padrão dos testes é quadrada, bem mais larga que as de verdade.
      final font = File(
              '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf')
          .readAsBytesSync();
      for (final name in ['Roboto', 'Impact', 'Consolas', 'Georgia']) {
        await (FontLoader(name)..addFont(Future.value(ByteData.sublistView(font)))).load();
      }
      lib = Library(await Store.open('${dir.path}/a.db'), Covers(Directory('${dir.path}/c')));
    });
    Future<void> show(DateTime now, {bool models = false}) async {
      await tester.pumpWidget(ChangeNotifierProvider.value(
          value: lib,
          child: MaterialApp(
              home: Scaffold(
                  body: Column(children: [
            RecapCard(key: ValueKey(now), now: now),
            if (models) RecapModels(2026),
          ])))));
      await tester.pump(const Duration(milliseconds: 100));
    }

    await show(DateTime(2026, 12, 20));
    expect(find.text('2026 Recap'), findsNothing, reason: 'nada registrado');
    await tester.runAsync(() => lib.watch(
        Meta(tmdbId: 2, isTv: false, title: 'Anticonstitucionalissimamente', originalTitle: 'x',
            runtime: 110, fetchedAt: 1),
        [(0, 0)],
        DateTime(2026, 5, 16)));
    await show(DateTime(2026, 12, 14));
    expect(find.text('2026 Recap'), findsNothing);
    await show(DateTime(2027, 1, 3), models: true);
    expect(find.text('2026 Recap'), findsOneWidget);
    for (final s in RecapStyle.values.take(4)) {
      expect(find.text(s.label), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    void clean(Object where) {
      final e = tester.takeException();
      expect(e, isNull, reason: '$where ${e is FlutterError ? e.toStringDeep() : ''}');
    }

    Future<void> open(RecapStyle s, {List<Scene>? now, int start = 0}) => tester.pumpWidget(
        ChangeNotifierProvider.value(
            value: lib,
            child: MaterialApp(
                home: RecapPage(2026, key: UniqueKey(), style: s, now: now, start: start))));
    for (final s in RecapStyle.values) {
      await open(s);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 400));
        clean('$s $i');
        if (i < 4) await tester.tapAt(const Offset(600, 300));
      }
    }

    // Toda situação, em celular estreito, com nome comprido e nos três idiomas.
    tester.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const long = 'Dr. Fantástico ou: Como Aprendi a Parar de Me Preocupar e Amar a Bomba';
    final work = lib.titles.first;
    final wrong = <String>[];
    for (final lang in Lang.values) {
      Lang.now = lang;
      final scenes = [
        for (final (k, m) in Moment.values.indexed)
          Scene(m, long, recapLine(m, 2026 + k * 3, [long, '12 de novembro', long, 9]),
              works: List.filled(k % 4, work),
              stamp: const ['12 de novembro', '92', null][k ~/ 4 % 3],
              rows: k % 3 == 1 ? List.filled(5, RecapRow(long, '1234h 55min', work)) : const [],
              bars: k % 5 == 2 ? List.filled(12, .5) : const [],
              names: k % 5 == 2 ? List.filled(12, 'M') : const []),
      ];
      for (final s in RecapStyle.values) {
        for (var i = 0; i < scenes.length; i += 1) {
          await open(s, now: scenes, start: i);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 100));
          final e = tester.takeException();
          if (e != null) {
            wrong.add('${lang.code} ${s.name} ${scenes[i].moment.name}: ${'$e'.split('\n').first}');
          }
        }
      }
    }
    Lang.now = Lang.pt;
    expect(wrong, isEmpty, reason: wrong.join('\n'));

    // Avança sozinha, espera quando pausada e guarda a escolha do som.
    await open(RecapStyle.cinema);
    await tester.pump();
    final count = recapScenes(lib.titles, 2026).length;
    Future<void> seconds(int n) async {
      for (var k = 0; k < n * 10; k++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    expect(find.text('Poltrona A1'), findsOneWidget);
    await tester.tap(find.byTooltip('Pausar'));
    await seconds(15);
    expect(find.text('Poltrona A1'), findsOneWidget);
    await tester.tap(find.byTooltip('Continuar'));
    await seconds(11);
    expect(find.text('Poltrona A1'), findsNothing);
    await seconds(15 * count);
    expect(find.text('Poltrona ${String.fromCharCode(64 + count)}$count'), findsOneWidget,
        reason: 'para na última');
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Tirar o som'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    expect(lib.store.local('recapSound'), '0');
    clean('fim');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(lib.store.close);
  });

  test('vinte frases por situação, sem repetir antes da volta', () {
    for (final m in Moment.values) {
      final lines = recapLines[m]!;
      expect(lines.length, 20, reason: m.name);
      expect({for (final l in lines) l.$1}.length, 20, reason: m.name);
      expect({for (final l in lines) l.$2}.length, 20, reason: m.name);
      expect({for (final l in lines) l.$3}.length, 20, reason: m.name);
      final years = {for (var y = 2026; y < 2046; y++) recapLine(m, y)};
      expect(years.length, 20);
      expect(recapLine(m, 2046), recapLine(m, 2026));
    }
  });

  test('os momentos do ano', () async {
    final dir = Directory.systemTemp.createTempSync('netme_momentos');
    final lib = Library(await Store.open('${dir.path}/a.db'), Covers(Directory('${dir.path}/c')));
    var id = 1;
    Meta movie(String t, int year, [List<String> genres = const ['Drama']]) => Meta(
        tmdbId: id++, isTv: false, title: t, originalTitle: t, year: year, runtime: 100, genres: genres, fetchedAt: 1);
    Meta show(String t, int year, int seasons) => Meta(
            tmdbId: id++, isTv: true, title: t, originalTitle: t, year: year, runtime: 40, fetchedAt: 1, seasons: [
          for (var s = 1; s <= seasons; s++)
            Season(s, '', DateTime(year + s - 1), [
              for (var e = 1; e <= 3; e++) Episode(e, e == 2 ? 'A Volta' : 'Episódio $e', 40, DateTime(year + s - 1, 1, e)),
            ]),
        ]);
    final old = movie('Antigo', 1990, ['Terror']), fresh = movie('Novo', 2026), bad = movie('Ruim', 2020);
    final series = show('Série', 2024, 3), debut = show('Estreia', 2026, 1);
    await lib.watch(bad, [(0, 0)], DateTime(2026, 1, 2));
    await lib.watch(old, [(0, 0)], DateTime(2026, 2, 2), service: 'Netflix');
    await lib.watch(fresh, [(0, 0)], DateTime(2026, 3, 2), service: 'Prime Video');
    await lib.watch(series, [(3, 1), (3, 2), (3, 3)], DateTime(2026, 4, 2), service: 'Netflix');
    await lib.watch(series, [(3, 2)], DateTime(2026, 5, 2));
    await lib.watch(debut, [(1, 1)], DateTime(2026, 6, 2));
    await lib.rate(bad, Rating(bad.id, 0, score: 40, markers: {Marker.chato}));
    await lib.rate(old, Rating(old.id, 0, score: 91));
    await lib.rate(series, Rating(series.id, 3, score: 99));
    Map<Moment, Scene> scenes() =>
        {for (final s in recapScenes(lib.titles, 2026, all: true)) s.moment: s};
    var x = scenes();
    String? big(Moment m) => x[m]?.big;
    expect(big(Moment.primeira), 'Ruim');
    expect(big(Moment.streaming), 'Netflix');
    expect(big(Moment.nota90), 'Antigo');
    expect(big(Moment.favorito), 'Série');
    expect(big(Moment.nota40), 'Ruim');
    expect(big(Moment.decepcoes), isNull, reason: 'é a mesma da nota baixa');
    expect(big(Moment.chato), 'Ruim');
    expect(big(Moment.antiga), 'Antigo');
    expect(big(Moment.doAno), 'Novo');
    expect(big(Moment.estreante), 'Estreia');
    expect(big(Moment.continuada), 'Série');
    expect(x[Moment.repetiuEpisodio]!.line,
        'Você gostou mesmo do episódio 2, "A Volta", da terceira temporada de Série. 2 vezes assistidas.');
    expect(x[Moment.repetiuTop], isNull);

    // Com um segundo repetido, vira lista; o ano que vem não conta neste.
    await lib.watch(old, [(0, 0)], DateTime(2026, 7, 2));
    await lib.watch(old, [(0, 0)], DateTime(2027, 7, 2));
    x = scenes();
    expect(x[Moment.repetiuEpisodio], isNull);
    expect({for (final r in x[Moment.repetiuTop]!.rows) (r.name, r.value)},
        {('Antigo', '2x'), ('Série, T3 E2', '2x')});

    // Nem todo ano mostra tudo, mas em três anos tudo tem a sua vez.
    final now = recapScenes(lib.titles, 2026);
    expect(now.length, lessThan(x.length));
    expect(now.where((s) => Moment.turns.contains(s.moment)).length, Moment.perYear);
    expect(recapScenes(lib.titles, 2020), isEmpty);
    await lib.store.close();
  });
}
