// Reprodutor no Windows, com os mesmos arquivos de teste do player_test.dart.
//   $env:NETME_DATA = pasta vazia (não toca no seu banco)
//   $env:NETME_VIDEOS = pasta com Formatos/, Goblin/ e Filmes/
//   flutter test integration_test/player_windows_test.dart -d windows
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:netme/core/library.dart';
import 'package:netme/core/models.dart';
import 'package:netme/core/videos.dart';
import 'package:netme/main.dart' as app;
import 'package:netme/core/player_prefs.dart';
import 'package:netme/ui/player/frame_peek.dart';
import 'package:netme/ui/player/player_page.dart';
import 'package:netme/ui/player/player_settings.dart';
import 'package:netme/ui/player/seek_bar.dart';
import 'package:netme/ui/player/subtitle_style.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import 'gestos.dart';
import 'som.dart';
import 'traduzir.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  final root = Platform.environment['NETME_VIDEOS']!;

  testWidgets('reprodutor no Windows', (tester) async {
    expect(Platform.environment['NETME_DATA'], isNotNull);
    Future<void> wait(int ms) async {
      await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
      await tester.pump();
    }

    Future<void> until(bool Function() ok, String what, [int seconds = 15]) async {
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (!ok()) {
        if (DateTime.now().isAfter(end)) fail('Demorou demais: $what');
        await wait(60);
      }
    }

    // Só com o programa de captura na pasta build, que não vai para o git.
    Future<void> shot(String name) async {
      await wait(150);
      if (!File('build/print.ps1').existsSync()) return;
      await tester.runAsync(() => Process.run('powershell', [
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', 'build/print.ps1', //
            '-Id', '$pid', '-To', p.absolute('build/capturas/w-$name.png'),
          ]));
    }

    // Longe dos números que o mouse de verdade usa.
    var finger = 500;
    Future<void> tap(Finder f) => tester.tap(f, pointer: finger++);

    await app.main([]);
    await until(() => find.text('Quem está assistindo?').evaluate().isNotEmpty, 'perfis');
    await tap(find.text('Perfil 1'));
    await until(() => find.byType(app.Shell).evaluate().isNotEmpty, 'início');
    final shell = tester.element(find.byType(app.Shell));
    final lib = shell.read<Library>(), videos = shell.read<Videos>();
    expect(await Videos.host.roots(lib.store), isNotEmpty);
    await lib.store.setLocal('theme', 'dark');
    await lib.store.setLocal('playerVolume', '0.1');
    // A subpasta repetida não pode duplicar os vídeos.
    final loose = Directory('$root-win');
    await videos.setRoots([root, p.join(root, 'Goblin'), if (loose.existsSync()) loose.path]);
    await until(() => videos.files.length >= 18, 'arquivos');
    expect({for (final f in videos.files) f.path}.length, videos.files.length);
    await tap(find.text('Vídeos'));
    await wait(2500);
    await shot('videos');

    VideoFile named(String n) => videos.files.firstWhere((f) => f.path.endsWith(n));
    PlayerPageState state() => tester.state<PlayerPageState>(find.byType(PlayerPage));
    Future<void> open(VideoFile f) async {
      unawaited(playVideo(tester.element(find.byType(app.Shell)), f));
      await until(() => find.byType(PlayerPage).evaluate().isNotEmpty, 'tela');
      await until(() => state().ready || state().error != null, 'abrir ${f.path}', 20);
    }

    Duration at() => state().player.state.position;
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await wait(120);
    }

    final (image, seconds) = await videos.preview(named('h264.mp4'));
    debugPrint('MINIATURA ${image?.lengthSync()} bytes, $seconds s');
    expect(seconds, greaterThan(5));
    expect(image, isNotNull);

    // NETME_PART roda só um trecho: continuar, som, formatos, avulsas, traduzir ou controles.
    final part = Platform.environment['NETME_PART'];
    // ---- Continuar: segurar abre as opções ----
    if (part == null || part == 'continuar') {
      // Abrir a janela cancela o toque em andamento; sem isto, o teste descarta o
      // aviso e o cartão fica esperando para sempre.
      binding.shouldPropagateDevicePointerEvents = true;
      final movie = named('(2019).mp4'), clip = named('h264.mp4'), short = named('vp9.webm');
      const half = Progress(600, 3600, 600, 1);
      await videos.saveProgress(movie, half);
      await videos.saveProgress(clip, half);
      await videos.saveProgress(short, const Progress(100, 200, 100, 1));
      await wait(500);
      expect(videos.started.length, 2, reason: 'menos de 5 minutos não aparece');
      await videos.link(movie, Meta(tmdbId: 77, isTv: false, title: 'Parasita', originalTitle: 'Parasita', runtime: 132, fetchedAt: 1), 0, 0);
      await wait(500);
      await tester.longPress(find.text('Parasita').first, pointer: finger++);
      await until(() => find.text('Marcar como concluído').evaluate().isNotEmpty, 'opções');
      await wait(400);
      for (final t in ['Renomear', 'Apagar', 'Sobre a mídia']) {
        expect(find.text(t), findsOneWidget);
      }
      await shot('opcoes');
      await tap(find.text('Marcar como concluído'));
      await until(() => lib.find('movie:77')!.completed, 'concluir');
      await wait(500);
      await shot('concluido');
      // Sem título: um vídeo pessoal só sai da lista.
      await tester.tap(find.text('h264').first, pointer: finger++, buttons: kSecondaryButton);
      await until(() => find.text('Marcar como concluído').evaluate().isNotEmpty, 'opções');
      await wait(400);
      await tap(find.text('Marcar como concluído'));
      await until(() => find.text('É um vídeo pessoal').evaluate().isNotEmpty, 'pergunta');
      await wait(400);
      await shot('pessoal');
      await tap(find.text('É um vídeo pessoal'));
      await until(() => videos.started.isEmpty, 'sair de Continuar');
      expect(lib.titles.where((w) => w.completed).length, 1);
      binding.shouldPropagateDevicePointerEvents = false;
      await wait(4500);
      if (part != null) return;
    }
    // ---- Efeitos da barra, com vídeos que só existem na pasta build ----
    final effects = p.absolute('build/som');
    if ((part == null || part == 'som') && Directory(effects).existsSync()) {
      await checkEffects(tester, effects,
          state: state,
          open: open,
          wait: wait,
          shot: shot,
          close: () async {
            await key(LogicalKeyboardKey.escape);
            await until(() => find.byType(PlayerPage).evaluate().isEmpty, 'Esc fecha');
          });
      if (part != null) return;
    }
    // ---- Formatos ----
    for (final f in videos.files.where((f) => p.basename(f.folder) == 'Formatos')) {
      if (part != null && part != 'formatos') break;
      final clock = Stopwatch()..start();
      await open(f);
      final opened = clock.elapsedMilliseconds;
      expect(state().error, isNull, reason: f.path);
      await until(() => at() > const Duration(milliseconds: 700), 'tocar ${f.path}');
      final m = state().mpv;
      debugPrint('FORMATO ${p.basename(f.path)}: ${await m.getProperty('video-codec')}'
          ' | ${await m.getProperty('audio-codec-name')} | ${await m.getProperty('hwdec-current')}'
          ' | abriu em $opened ms, tocou em ${clock.elapsedMilliseconds}');
      expect(await m.getProperty('video-codec'), isNotEmpty, reason: f.path);
      expect(await m.getProperty('audio-codec-name'), isNotEmpty, reason: f.path);
      await key(LogicalKeyboardKey.escape);
      await until(() => find.byType(PlayerPage).evaluate().isEmpty, 'Esc fecha');
      debugPrint('fechou em ${clock.elapsedMilliseconds}');
    }

    if (part == 'formatos') return;

    // ---- Legendas em arquivo separado: SUB de texto, SUP, IDX com SUB e SMI ----
    for (final f in videos.files.where((f) => p.basename(f.folder) == 'Externas')) {
      if (part != null && part != 'avulsas') break;
      await open(f);
      await state().player.pause();
      final subs = state().tracks.where((t) => t.type == 'sub').toList();
      debugPrint('AVULSA ${p.basename(f.path)}: ${[for (final t in subs) '${t.codec} ${t.language}']}');
      expect(subs.length, 1, reason: f.path);
      await state().chooseSubtitle(subs.single);
      await state().seek(const Duration(seconds: 2));
      await wait(1500);
      if (subs.single.isImage) {
        expect(await state().mpv.getProperty('sub-visibility'), 'yes');
      } else {
        await until(() => find.byType(SubtitleText).evaluate().isNotEmpty, 'fala ${f.path}');
        debugPrint('  ${tester.widget<SubtitleText>(find.byType(SubtitleText)).text}');
      }
      await shot(p.basename(f.path).substring(10, 13));
      await key(LogicalKeyboardKey.escape);
      await until(() => find.byType(PlayerPage).evaluate().isEmpty, 'Esc fecha');
    }

    if (part == 'avulsas') return;

    // ---- Tradução ----
    if (part == null || part == 'traduzir') {
      await open(named('Goblin S01E01.mkv'));
      await translate(tester, state(), wait, until, tap);
      await shot('traduzida');
      await key(LogicalKeyboardKey.escape);
      if (find.byType(PlayerPage).evaluate().isNotEmpty) await key(LogicalKeyboardKey.escape);
      await until(() => find.byType(PlayerPage).evaluate().isEmpty, 'Esc fecha');
    }
    if (part == 'traduzir') return;

    // ---- Legendas antigas ----
    await open(named('Goblin S01E02.mov'));
    final subs = state().tracks.where((t) => t.type == 'sub').toList();
    expect(subs.length, 4);
    for (final t in subs) {
      await state().chooseSubtitle(t);
      await state().seek(const Duration(seconds: 2));
      await wait(600);
      await until(() => find.byType(SubtitleText).evaluate().isNotEmpty, 'fala ${t.language}');
      final text = tester.widget<SubtitleText>(find.byType(SubtitleText)).text;
      debugPrint('LEGENDA ${t.language}: ${text.replaceAll('\n', ' / ')}');
      expect(text, isNot(contains('\uFFFD')));
    }
    await key(LogicalKeyboardKey.keyL);
    await until(() => !state().tracks.any((t) => t.type == 'sub' && t.selected), 'desligar legenda');
    await key(LogicalKeyboardKey.keyL);
    await until(() => state().tracks.any((t) => t.type == 'sub' && t.selected), 'religar legenda');

    // ---- Teclado ----
    await until(() => state().playing, 'tocando');
    await key(LogicalKeyboardKey.space);
    await until(() => !state().playing, 'pausar');
    await state().seek(const Duration(seconds: 3));
    await until(() => at().inSeconds == 3, 'ir para 3 s');
    await key(LogicalKeyboardKey.arrowRight);
    await until(() => at().inSeconds >= 12, 'avançar 10 s');
    await key(LogicalKeyboardKey.arrowLeft);
    await until(() => at().inSeconds <= 4, 'voltar 10 s');
    await wait(500);
    Future<double> time() async => double.parse(await state().mpv.getProperty('time-pos'));
    final before = await time();
    await key(LogicalKeyboardKey.period);
    await wait(500);
    final after = await time();
    await key(LogicalKeyboardKey.comma);
    await wait(700);
    debugPrint('QUADRO $before -> $after -> ${await time()} (app ${at()})');
    expect(after - before, inExclusiveRange(0, .1));
    expect(await time(), closeTo(before, .005));
    expect(state().playing, isFalse);
    final volume = state().player.state.volume;
    await key(LogicalKeyboardKey.arrowUp);
    await until(() => state().player.state.volume > volume, 'volume');
    await key(LogicalKeyboardKey.keyM);
    await until(() => state().player.state.volume == 0, 'sem som');
    await key(LogicalKeyboardKey.keyM);
    await until(() => state().player.state.volume > 0, 'com som');
    await shot('controles');

    // ---- Mouse e tela cheia ----
    Future<void> click(Offset at) =>
        tester.tapAt(at, kind: PointerDeviceKind.mouse, pointer: finger++);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse, pointer: 900);
    await mouse.addPointer(location: const Offset(300, 200));
    final middle = tester.getCenter(find.byType(PlayerPage)) - const Offset(0, 140);
    await mouse.moveTo(middle);
    await wait(100);
    await click(middle);
    await until(() => state().playing, 'clique continua');
    await until(() => find.byType(SeekBar).evaluate().isEmpty, 'botões somem', 8);
    await mouse.moveTo(middle + const Offset(30, 5));
    await until(() => find.byType(SeekBar).evaluate().isNotEmpty, 'mouse mostra os botões');
    for (var i = 0; i < 2; i++) {
      await click(middle);
      await wait(80);
    }
    await wait(900);
    expect(await windowManager.isFullScreen(), isTrue);
    expect(state().playing, isTrue, reason: 'clique duplo não pausa');
    await shot('tela-cheia');
    await key(LogicalKeyboardKey.escape);
    await wait(700);
    expect(await windowManager.isFullScreen(), isFalse);
    expect(find.byType(PlayerPage), findsOneWidget);
    await mouse.moveTo(middle);
    await wait(200);
    await tap(find.byTooltip('Mais opções'));
    await wait(300);
    await shot('menu');
    expect(find.textContaining(RegExp(r'^\d+x\d+p$')), findsOneWidget);
    expect(find.text('Girar a tela'), findsNothing);
    await tap(find.text('Efeito da barra'));
    await wait(300);
    await tap(find.text('Onda'));
    await wait(300);
    expect(tester.widget<SeekBar>(find.byType(SeekBar)).prefs.bar, BarEffect.onda);
    await shot('efeitos');
    await tap(find.byTooltip('Voltar').last);
    await wait(300);
    await tap(find.text('Atalhos do teclado'));
    await wait(300);
    await shot('atalhos');
    await key(LogicalKeyboardKey.escape);
    await key(LogicalKeyboardKey.escape);
    expect(find.byType(PlayerPage), findsOneWidget);
    await mouse.moveTo(middle + const Offset(20, 0));
    await wait(300);
    await shot('onda');

    // ---- Quadro debaixo do mouse ----
    final track = tester.getRect(find.byType(GlowBar));
    final playedAt = state().player.state.position;
    for (final x in [.2, .5, .8]) {
      await mouse.moveTo(Offset(track.left + track.width * x, track.center.dy));
      final clock = Stopwatch()..start();
      await wait(60);
      await until(() => tester.widget<FrameCard>(find.byType(FrameCard)).peek.ready.value, 'quadro');
      debugPrint('QUADRO em ${clock.elapsedMilliseconds} ms');
      await wait(700);
      await shot('quadro-${(x * 10).round()}');
    }
    expect((state().player.state.position - playedAt).inSeconds, lessThan(8), reason: 'o vídeo não pula');
    await mouse.moveTo(middle);
    await wait(200);
    expect(find.byType(FrameCard), findsNothing);

    // ---- Segurar, repetição e preenchimento ----
    await checkHold(tester, state: state, wait: wait, shot: shot);
    var shake = 0.0;
    await checkButtons(tester, state: state, wait: wait, shot: shot, controls: () async {
      await mouse.moveTo(middle + Offset(shake += 3, 0));
      await wait(150);
    });
    await state().seek(const Duration(seconds: 15));

    // ---- Captura ----
    final pictures = Directory(p.join(
        (await const MethodChannel('netme/player').invokeMethod<String>('folder', 'pictures'))!, 'NetMe'));
    final had = pictures.existsSync();
    final old = {if (had) for (final f in pictures.listSync()) f.path};
    await state().screenshot();
    final made = pictures.listSync().where((f) => !old.contains(f.path)).toList();
    debugPrint('CAPTURA ${made.map((f) => '${p.basename(f.path)} ${(f as File).lengthSync()}')}');
    expect(made, hasLength(1));
    made.single.deleteSync();
    if (!had) pictures.deleteSync();
    await key(LogicalKeyboardKey.keyF);
    await wait(700);
    expect(await windowManager.isFullScreen(), isTrue);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await until(() => find.byType(PlayerPage).evaluate().isEmpty, 'fechar');
    await wait(700);
    expect(await windowManager.isFullScreen(), isFalse, reason: 'sair do vídeo devolve a janela');

    // ---- Danificado e continuar ----
    await open(named('quebrado.mp4'));
    expect(state().error, isNotNull);
    await key(LogicalKeyboardKey.escape);
    await until(() => find.byType(PlayerPage).evaluate().isEmpty, 'fechar o danificado');
    expect(videos.started, isNotNull);
    final progress = jsonDecode(lib.store.local('progress:${lib.profile.id}')!) as Map;
    expect(progress.keys.any((k) => '$k'.endsWith('Goblin S01E02.mov')), isTrue);

    unawaited(openFolders(tester.element(find.byType(app.Shell))));
    await wait(600);
    await shot('pastas');
    debugPrint('FIM');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
