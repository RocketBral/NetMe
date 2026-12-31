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
import 'package:netme/core/session.dart';
import 'package:netme/core/shelves.dart';
import 'package:netme/main.dart' as app;
import 'package:netme/ui/detail.dart';
import 'package:netme/ui/profiles.dart';
import 'package:netme/ui/recap.dart';
import 'package:netme/ui/recap_card.dart';
import 'package:netme/ui/seasons.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

const shots = String.fromEnvironment('SHOTS');

/// Pula as retrospectivas, para repetir o resto mais depressa.
const quick = bool.fromEnvironment('QUICK');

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
    await until(find.text('Quem está assistindo?'));
    if (Platform.isWindows) await windowManager.setSize(const Size(1180, 820));
    await shot('00-perfis');
    await tester.tap(find.text('Perfil 1'));
    await until(find.text('Sua estante está vazia'));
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
    await tester.tap(find.byTooltip('Pôr na Minha Lista'));
    await until(find.byTooltip('Tirar da Minha Lista'));
    expect(lib.find('tv:201')!.status, Status.querVer);
    expect(lib.find('tv:201')!.meta.seasons.first.episodes.length, 6);

    /// Rola a página do título até o texto existir e ficar à vista.
    Future<void> reach(Finder f) async {
      final p = tester
          .state<ScrollableState>(find
              .descendant(of: find.byType(DetailPage), matching: find.byType(Scrollable))
              .first)
          .position;
      p.jumpTo(0);
      await wait(200);
      while (f.evaluate().isEmpty && p.pixels < p.maxScrollExtent) {
        p.jumpTo((p.pixels + 200).clamp(0, p.maxScrollExtent));
        await wait(100);
      }
      await tester.ensureVisible(f.first);
      await wait(300);
    }

    // Detalhes: marca um episódio e avalia a temporada.
    await tester.tap(find.text('Cidade Submersa').last);
    await until(find.text('Temporada 1'));
    expect(find.text('ALUGUEL'), findsOneWidget); // Google Play
    expect(find.text('COMPRA'), findsOneWidget); // Prime Video
    expect(find.text(r'$$$'), findsOneWidget); // Apple TV
    expect(find.textContaining('Sinopse fictícia'), findsNothing);
    await tester.ensureVisible(find.byTooltip('Tenho no acervo pessoal'));
    await wait(300);
    await tester.tap(find.byTooltip('Tenho no acervo pessoal'));
    await until(find.byTooltip('Tirar do acervo pessoal'));
    expect(lib.find('tv:201')!.entry.owned, isTrue);
    await shot('04b-detalhe-topo');
    await tester.tap(find.byTooltip('Tirar do acervo pessoal'));
    await until(find.byTooltip('Tenho no acervo pessoal'));
    await tester.tap(find.text('Sinopse'));
    await until(find.textContaining('Sinopse fictícia'));
    // Em tela estreita, a faixa usa o nome curto.
    Finder season(int n) => find.descendant(
        of: find.byType(SeasonBar),
        matching: find.byWidgetPredicate(
            (w) => w is Text && (w.data == 'Temporada $n' || w.data == 'T$n')));
    await reach(season(2));
    await tester.tap(season(2));
    await reach(find.text('Avaliar temporada'));
    expect(find.text('Temporada 2'), findsWidgets);
    await reach(season(1));
    await tester.tap(season(1));
    await wait();
    await reach(find.text('1. Capítulo 1'));
    await tester.tap(find.byType(Checkbox).first);
    await wait();
    expect(lib.find('tv:201')!.timesSeen(1, 1), 1);
    expect(lib.find('tv:201')!.status, Status.assistindo);
    await reach(find.text('Avaliar temporada'));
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

    // Os blocos mudam de ordem: percorre a tela até achar o texto.
    ScrollPosition page() => tester
        .state<ScrollableState>(find
            .descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable))
            .first)
        .position;
    Future<void> top() async {
      page().jumpTo(0);
      await wait(300);
    }

    Future<bool> seek(String text) async {
      await top();
      while (true) {
        if (find.text(text).evaluate().isNotEmpty) {
          await tester.ensureVisible(find.text(text).first);
          await wait(300);
          return true;
        }
        if (page().pixels >= page().maxScrollExtent) return false;
        page().jumpTo((page().pixels + 300).clamp(0, page().maxScrollExtent));
        await wait(200);
      }
    }

    await back();
    await shot('05-inicio-escuro');
    expect(await seek('72'), isTrue); // média de 50 e 93
    await top();
    await tab('Minha Lista');
    await shot('06-quero-ver');
    expect(find.text('Novidades'), findsNothing, reason: 'só com a chave do catálogo');
    await lib.store.setLocal('catalogKey', 'chave-de-teste');
    await wait();
    await tab('Novidades');
    expect(find.text('Entrou: Netflix'), findsOneWidget);
    await shot('07-novidades');
    await tab('Relatórios');
    await shot('08-relatorio-semana');
    await tester.tap(find.text('Ano'));
    await wait();
    await shot('09-relatorio-ano');
    final report = tester
        .state<ScrollableState>(find
            .ancestor(of: find.byType(RecapCard), matching: find.byType(Scrollable))
            .first)
        .position;
    for (var k = 0; k < 20 && find.byType(RecapModels).evaluate().isEmpty; k++) {
      report.jumpTo(report.pixels + 300);
      await wait(100);
    }
    await tester.ensureVisible(find.byType(RecapModels));
    await shot('09-modelos');
    await tester.tap(find.text('Concluídos'));
    await until(find.text('Vistos há pouco'));
    await shot('09-concluidos');
    expect(await seek('Séries'), isTrue);
    await top();
    await tester.tap(find.text('Selo'));
    await until(find.text('Excelente'));
    await wait(600); // o menu termina de abrir
    await shot('09-concluidos-selo');
    await tester.tap(find.text('Excelente').last);
    await until(find.text('1 título concluído'));
    expect(find.text('O Farol de Vidro'), findsOneWidget);
    await shot('09-concluidos-filtro');
    await tester.binding.handlePopRoute(); // limpa os filtros
    await until(find.text('Vistos há pouco'));
    await tester.binding.handlePopRoute(); // volta ao relatório
    await until(find.text('Mês'));
    await tab('Ajustes');
    await shot('10-ajustes');
    for (final name in ['Preferências', 'Chaves de API', 'Notificações', 'Backup e sincronização', 'Sobre']) {
      await tester.tap(find.text(name));
      await wait();
      await shot('10-$name');
      await back();
    }
    await tester.tap(find.text('Preferências'));
    await wait();
    await tester.tap(find.text('Idioma'));
    await until(find.text('English'));
    await shot('10-idioma');
    await tester.tap(find.text('English'));
    await until(find.text('Language'));
    await tester.tap(find.text('Português'));
    await until(find.text('Idioma'));
    await back();
    await tab('Início');
    await top();
    await tester.tap(find.textContaining('sessões detectadas'));
    await until(find.text('Confirmar'));
    await shot('11-detectadas');
    await tester.tap(find.text('Confirmar'));
    await wait();
    expect(lib.pending.length, 1);
    expect(lib.find('tv:201')!.timesSeen(2, 3), 1);
    await back();

    for (final style in quick ? const <RecapStyle>[] : RecapStyle.values) {
      nav.push(MaterialPageRoute<void>(builder: (_) => RecapPage(now.year, style: style)));
      await wait();
      for (var i = 0; i < 24 && find.byType(RecapPage).evaluate().isNotEmpty; i++) {
        if (const [0, 2, 4].contains(i)) {
          await wait(i == 0 && style == RecapStyle.tv ? 4500 : 1800);
          await shot('20-${style.name}-$i');
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await wait(300);
      }
      expect(find.byType(RecapPage), findsNothing, reason: 'termina na última tela');
    }

    // Muitas temporadas: a faixa ganha setas.
    final long = Meta(
        tmdbId: 999, isTv: true, title: 'Série Longa', originalTitle: 'Série Longa',
        runtime: 40, fetchedAt: now.millisecondsSinceEpoch, seasons: [
      for (var i = 1; i <= 24; i++)
        Season(i, 'Temporada $i', DateTime(2000 + i), [Episode(1, 'Piloto', 40, DateTime(2000 + i))]),
    ]);
    nav.push(MaterialPageRoute<void>(builder: (_) => DetailPage(long)));
    await until(find.byTooltip('Próximas temporadas'));
    await tester.tap(find.byTooltip('Próximas temporadas'));
    await shot('04c-muitas-temporadas');
    await back();

    // Ocultar: cria o cadeado, e o título só volta para quem entra por ele.
    final session = tester.element(find.byType(app.Shell)).read<Session>();
    Future<void> typeIn(int i, String v) async {
      await tester.enterText(find.byType(TextField).at(i), v);
      await wait(200);
    }

    expect(await seek('O Farol de Vidro'), isTrue);
    await tester.tap(find.text('O Farol de Vidro').first);
    await wait();
    await tester.tap(find.byType(PopupMenuButton<void>).first);
    await wait();
    await tester.tap(find.text('Ocultar com cadeado'));
    await until(find.text('Cadeado dos títulos ocultos'));
    await typeIn(0, '4321');
    await typeIn(1, '4321');
    await shot('12-criar-cadeado');
    await tester.tap(find.text('Salvar'));
    await until(find.byType(app.Shell));
    await wait(2500);
    expect(await seek('O Farol de Vidro'), isFalse);
    expect(lib.titles.any((t) => t.id == farol.id), isFalse);

    // Pela busca, ele aparece como um título que você nunca salvou.
    await top();
    await tester.tap(find.byType(SearchBar));
    await wait();
    await tester.enterText(find.byType(TextField), 'farol');
    await until(find.text('O Farol de Vidro'));
    expect(find.text('Na sua biblioteca'), findsNothing);
    expect(find.byTooltip('Pôr na Minha Lista'), findsWidgets);
    await tester.tap(find.text('O Farol de Vidro'));
    await until(find.text('Já assisti'));
    expect(find.text('97'), findsNothing);
    expect(find.text('Avaliar'), findsOneWidget);
    expect(find.byIcon(Icons.lock), findsNothing);
    expect(find.byIcon(Icons.event_available), findsNothing);
    await shot('13-oculto-no-acesso-normal');
    await back();
    await tab('Ajustes');
    await tester.tap(find.text('Preferências'));
    await wait();
    expect(find.text('Títulos ocultos'), findsNothing);
    await back();

    /// Segura o perfil e arrasta até o cadeado que aparece acima dele.
    Future<void> dragToLock(String name) async {
      session.leave();
      await until(find.byType(ProfilesPage));
      await wait();
      final g = await tester.startGesture(tester.getCenter(find.text(name)));
      await wait(800);
      expect(find.byIcon(Icons.lock), findsWidgets);
      await shot('14-segurando');
      await g.moveTo(tester.getCenter(find.byIcon(Icons.lock).last));
      await wait(300);
      expect(find.byIcon(Icons.lock_open), findsOneWidget);
      await shot('14-sobre-o-cadeado');
      await g.up();
      await until(find.text('Entrar pelo cadeado'));
    }

    // Soltar fora do cadeado não faz nada.
    session.leave();
    await until(find.byType(ProfilesPage));
    await wait();
    final g = await tester.startGesture(tester.getCenter(find.text('Perfil 1')));
    await wait(800);
    await g.moveBy(const Offset(0, 40));
    await g.up();
    await wait();
    expect(find.byIcon(Icons.lock), findsNothing);
    expect(session.entered, isFalse);

    await dragToLock('Perfil 1');
    await typeIn(0, '1111');
    await tester.tap(find.text('Entrar'));
    await until(find.text('PIN incorreto.'));
    await typeIn(0, '4321');
    await tester.tap(find.text('Entrar'));
    await until(find.byType(app.Shell));
    await wait();
    await tab('Início');
    expect(await seek('O Farol de Vidro'), isTrue);
    await shot('15-inicio-pelo-cadeado');
    await tester.tap(find.text('O Farol de Vidro').first);
    await until(find.byTooltip('Título oculto: tirar o cadeado'));
    expect(find.text('97'), findsWidgets);
    await shot('15-detalhe-pelo-cadeado');
    await back();
    await tab('Relatórios');
    // Na tela do celular, a lista começa abaixo do que aparece.
    final list = tester
        .state<ScrollableState>(
            find.ancestor(of: find.text('Mês'), matching: find.byType(Scrollable)).first)
        .position;
    for (var k = 0; k < 20 && find.text('O Farol de Vidro').evaluate().isEmpty; k++) {
      list.jumpTo(list.pixels + 200);
      await wait(100);
    }
    expect(find.text('O Farol de Vidro'), findsWidgets);
    await tab('Ajustes');
    await tester.tap(find.text('Preferências'));
    await wait();
    await tester.ensureVisible(find.text('Títulos ocultos'));
    await tester.tap(find.text('Títulos ocultos'));
    await until(find.text('Tirar daqui'));
    await shot('15-lista-de-ocultos');
    session.paused(); // sair do app
    session.resumed();
    await until(find.byType(ProfilesPage));
    expect(find.text('Tirar daqui'), findsNothing, reason: 'fecha tudo ao sair');
    await tester.tap(find.text('Perfil 1'));
    await until(find.byType(app.Shell));
    await wait();
    await tab('Início');
    expect(await seek('O Farol de Vidro'), isFalse, reason: 'bloqueia de novo ao sair');
    await lib.hide(lib.hiddenTitles.toList(), false);

    // Perfil com PIN e outro perfil com a própria lista.
    await lib.locks.set(Profile.main, '1234', pin: true, bio: false);
    await lib.saveProfile(null, 'Bia', 4);
    session.leave();
    await until(find.byType(ProfilesPage));
    await shot('14-perfis-pin');
    await tester.tap(find.text('Gerenciar perfis'));
    await wait();
    await tester.tap(find.text('Bia'));
    await until(find.text('Cor'));
    await tester.tap(find.byTooltip('Verde-escuro'));
    await shot('16-editar-perfil');
    await tester.ensureVisible(find.text('Salvar'));
    await wait(300);
    await tester.tap(find.text('Salvar'));
    await until(find.text('Concluir'));
    expect(lib.profiles.last.color, 0xFF1B5E20);
    await tester.tap(find.text('Concluir'));
    await wait();
    await tester.tap(find.text('Bia'));
    await until(find.text('Sua estante está vazia'));
    await tester.tap(find.byType(ProfileButton));
    await until(find.byType(ProfilesPage));
    await tester.tap(find.text('Perfil 1'));
    await until(find.text('Entrar em Perfil 1'));
    await typeIn(0, '9999');
    await tester.tap(find.text('Entrar'));
    await until(find.text('PIN incorreto.'));
    await typeIn(0, '1234');
    await tester.tap(find.text('Entrar'));
    await until(find.byType(app.Shell));
    await wait();

    await lib.store.setLocal('theme', 'light');
    if (Platform.isWindows) await windowManager.setSize(const Size(430, 860));
    await wait();
    await shot('30-celular-inicio');
    await tab('Relatórios');
    await shot('31-celular-relatorio');
    await tester.tap(find.text('Concluídos'));
    await until(find.text('Vistos há pouco'));
    await shot('31-celular-concluidos');
    await tab('Ajustes');
    await shot('32-celular-ajustes');
    await tab('Início');
    expect(await seek('O Farol de Vidro'), isTrue);
    await tester.tap(find.text('O Farol de Vidro').first);
    await wait();
    await shot('33-celular-detalhe');
    await back();
    nav.push(MaterialPageRoute<void>(builder: (_) => DetailPage(cidade)));
    await until(season(1));
    await shot('34-celular-temporadas');
    await back();
    nav.push(MaterialPageRoute<void>(builder: (_) => DetailPage(long)));
    await until(find.byTooltip('Próximas temporadas'));
    await shot('35-celular-muitas-temporadas');
    await back();
    // "Ver novamente" aparece em algumas entradas.
    await lib.watch(abismo, [(0, 0)], ago(400));
    while (!homeShelves(lib.titles, session.seed).any((s) => s.name == 'Ver novamente')) {
      await session.enter(Profile.main);
    }
    await wait();
    await tab('Início');
    expect(await seek('Ver novamente'), isTrue);
    await shot('36-ver-novamente');
    if (Platform.isWindows) await windowManager.setPreventClose(false);
  }, timeout: const Timeout(Duration(minutes: 7)));
}
