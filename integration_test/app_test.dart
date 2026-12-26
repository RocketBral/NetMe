// Percurso completo no app real, contra o servidor fictício:
//   dart run tool/fake_tmdb.dart
//   flutter test integration_test -d windows --dart-define=TMDB_BASE=http://localhost:8099/3
//     --dart-define=TMDB_IMAGES=http://localhost:8099/img [--dart-define=SHOTS=pasta]
// Defina NETME_DATA para uma pasta vazia, para não usar seu banco de verdade.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:netme/core/library.dart';
import 'package:netme/core/models.dart';
import 'package:netme/main.dart' as app;
import 'package:netme/ui/recap.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

const shots = String.fromEnvironment('SHOTS');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('percurso completo', (tester) async {
    Future<void> wait([int ms = 900]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> until(Finder f) async {
      for (var i = 0; i < 80 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
    }

    Future<void> shot(String name) async {
      if (shots.isEmpty) return;
      await wait(700);
      final view = tester.binding.renderViews.first;
      // ignore: invalid_use_of_protected_member
      final image = await (view.layer! as OffsetLayer).toImage(view.paintBounds);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    if (!Platform.isAndroid) {
      expect(Platform.environment['NETME_DATA'], isNotNull, reason: 'use um banco separado');
    }
    await app.main([]);
    await until(find.text('Sua estante está vazia'));
    if (Platform.isWindows) await windowManager.setSize(const Size(1180, 820));
    await shot('01-vazio');

    final lib = tester.element(find.byType(app.Shell)).read<Library>();
    await lib.store.setLocal('tmdbKey', 'chave-de-teste');
    await lib.store.setLocal('notify', '0');
    await lib.store.setLocal('theme', 'dark');
    await wait();

    if (Platform.isWindows) {
      final snap = await const MethodChannel('netme/media').invokeMapMethod<String, dynamic>('snapshot');
      expect((snap!['windows'] as List), isNotEmpty, reason: 'leitura nativa das janelas');
      expect(snap['sessions'], isA<List<Object?>>());
    }

    // Busca pelo título original encontra o nome em português.
    await tester.tap(find.byType(SearchBar));
    await wait();
    await tester.enterText(find.byType(TextField), 'sunken');
    await until(find.text('Cidade Submersa'));
    await shot('02-busca');
    await tester.tap(find.byTooltip('Quero ver'));
    await until(find.byTooltip('Tirar de Quero ver'));
    expect(lib.find('tv:201')!.status, Status.querVer);
    expect(lib.find('tv:201')!.meta.seasons.first.episodes.length, 6);

    // Detalhes: marca um episódio e avalia a temporada.
    await tester.tap(find.text('Cidade Submersa').last);
    await until(find.text('Temporada 1'));
    await tester.ensureVisible(find.text('Temporada 1'));
    await tester.tap(find.text('Temporada 1'));
    await until(find.text('1. Capítulo 1'));
    await tester.ensureVisible(find.text('1. Capítulo 1'));
    await wait(400);
    await tester.tap(find.byType(Checkbox).first);
    await wait();
    expect(lib.find('tv:201')!.status, Status.assistindo);
    await tester.ensureVisible(find.text('Avaliar temporada').first);
    await wait(300);
    await tester.tap(find.text('Avaliar temporada').first);
    await until(find.text('Gostosinho de ver'));
    await tester.tap(find.byType(Slider));
    await tester.tap(find.text('Gostosinho de ver'));
    await shot('03-avaliacao');
    await tester.ensureVisible(find.text('Salvar'));
    await wait(300);
    await tester.tap(find.text('Salvar'));
    await wait();
    expect(lib.find('tv:201')!.ratings[1]!.score, 50);
    expect(lib.find('tv:201')!.worstSeal, Seal.boa);
    await shot('04-detalhe');

    // Histórico variado para relatórios e retrospectiva.
    final now = DateTime.now();
    DateTime ago(int d, [int h = 21]) => DateTime(now.year, now.month, now.day - d, h);
    Future<Meta> get(bool tv, int id) => lib.tmdb.details(tv, id);
    final cidade = await get(true, 201), cozinha = await get(true, 202);
    final relojo = await get(true, 203), farol = await get(false, 101);
    final receita = await get(false, 102), abismo = await get(false, 103);
    await lib.watch(cidade, [for (var e = 2; e <= 6; e++) (1, e)], ago(1));
    await lib.watch(cidade, [(2, 1), (2, 2)], ago(3));
    await lib.rate(cidade, Rating(cidade.id, 2, score: 93, seal: Seal.vida));
    await lib.watch(cozinha, [for (var s = 1; s <= 2; s++) for (var e = 1; e <= 6; e++) (s, e)], ago(40));
    await lib.rate(cozinha,
        Rating(cozinha.id, 1, score: 41, seal: Seal.ok, markers: {Marker.decepcionante, Marker.chato}));
    await lib.watch(farol, [(0, 0)], ago(2));
    await lib.watch(farol, [(0, 0)], ago(200));
    await lib.rate(farol, Rating(farol.id, 0, score: 97, seal: Seal.excelente, comment: 'Que final.'));
    await lib.edit(farol, (e) => e.copyWith(owned: true));
    await lib.watch(receita, [(0, 0)], ago(4));
    await lib.edit(relojo, (e) => e.copyWith(wish: true));
    await lib.edit(abismo, (e) => e.copyWith(wish: true));
    await lib.store.put('detect', 'd1',
        Detection('d1', 'Netflix', const [], ago(0, 1), 47).toJson());
    await lib.store.put('detect', 'd2',
        Detection('d2', 'Prime Video', const ['Cidade Submersa T2:E3'], ago(1, 1), 30).toJson());
    await lib.store.put('event', 'e1', ProviderEvent(farol.id, 'Netflix', true, ago(1)).toJson());
    await lib.store.put('event', 'e2', ProviderEvent(receita.id, 'HBO Max', false, ago(5)).toJson());
    await wait(1500);
    expect(lib.covers.file(farol.id).existsSync(), isTrue, reason: 'capa salva no aparelho');

    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    Future<void> back() async {
      nav.popUntil((r) => r.isFirst);
      await wait();
    }

    Future<void> tab(String name) async {
      await tester.tap(find.descendant(
          of: find.byWidgetPredicate((w) => w is NavigationRail || w is NavigationBar),
          matching: find.text(name)));
      await wait();
    }

    await back();
    await shot('05-inicio-escuro');
    expect(find.text('72'), findsOneWidget); // média de 50 e 93
    await tab('Quero ver');
    await shot('06-quero-ver');
    await tab('Novidades');
    expect(find.text('Entrou: Netflix'), findsOneWidget);
    await shot('07-novidades');
    await tab('Relatórios');
    await shot('08-relatorio-semana');
    await tester.tap(find.text('Ano'));
    await wait();
    await shot('09-relatorio-ano');
    await tab('Ajustes');
    await shot('10-ajustes');
    await tab('Início');
    await tester.tap(find.textContaining('sessões detectadas'));
    await until(find.text('Confirmar'));
    await shot('11-detectadas');
    await tester.tap(find.text('Confirmar'));
    await wait();
    expect(lib.pending.length, 1);
    expect(lib.find('tv:201')!.timesSeen(2, 3), 1);
    await back();

    for (final style in RecapStyle.values) {
      nav.push(MaterialPageRoute<void>(builder: (_) => RecapPage(now.year, style: style)));
      await wait();
      for (var i = 0; i < 8; i++) {
        if (const [1, 2, 3, 4].contains(i)) await shot('20-${style.name}-$i');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await wait(500);
      }
      expect(find.byType(RecapPage), findsNothing, reason: 'termina na última tela');
    }

    await lib.store.setLocal('theme', 'light');
    if (Platform.isWindows) await windowManager.setSize(const Size(430, 860));
    await wait();
    await shot('30-celular-inicio');
    await tab('Relatórios');
    await shot('31-celular-relatorio');
    await tab('Ajustes');
    await shot('32-celular-ajustes');
    await tab('Início');
    await tester.tap(find.text('O Farol de Vidro'));
    await wait();
    await shot('33-celular-detalhe');
    if (Platform.isWindows) await windowManager.setPreventClose(false);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
