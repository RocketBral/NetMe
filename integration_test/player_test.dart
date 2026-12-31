// Reprodutor no Android, com os arquivos de teste em /sdcard/Movies/NetMeTeste:
//   Formatos/  um vídeo de 30 s ou mais por formato
//   Goblin/    S01E01.mkv (áudio por/eng; legendas SRT por/kor/jpn, ASS eng e PGS),
//              S01E02.mov (.srt, .ja.srt em Shift_JIS, .ko.smi em CP949, .pt-BR.srt em UTF-16),
//              S01E03.mp4 (vídeo em pé)
//   Filmes/    um "... (2019).mp4" e um "quebrado.mp4" que não abre
//              e um "Sunken.City.S02E03.Capitulo.2020.1080p.mp4" para o servidor de mentira
//              (adb reverse tcp:8099 tcp:8099, com --dart-define=TMDB_BASE=http://localhost:8099/3)
// `parte.txt` com "som", "formatos", "legendas", "registro", "gestos" ou "tela" roda só aquele trecho.
// Ao ler "GRANT" no log, dê a permissão:
//   adb shell appops set br.netme.netme MANAGE_EXTERNAL_STORAGE allow
// O emulador pode não criar a tela do mpv; use um aparelho real se o vídeo sair preto.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:netme/core/library.dart';
import 'package:netme/core/models.dart';
import 'package:netme/core/player_prefs.dart';
import 'package:netme/core/store.dart';
import 'package:netme/core/videos.dart';
import 'package:netme/main.dart' as app;
import 'package:netme/ui/player/panels.dart';
import 'package:netme/ui/player/player_page.dart';
import 'package:netme/ui/player/player_settings.dart';
import 'package:netme/ui/player/seek_bar.dart';
import 'package:netme/ui/player/subtitle_style.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import 'gestos.dart';
import 'som.dart';
import 'traduzir.dart';

const root = '/storage/emulated/0/Movies/NetMeTeste';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('reprodutor', (tester) async {
    Future<void> wait(int ms) =>
        tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
    Future<void> until(bool Function() ok, String what, [int seconds = 20]) async {
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (!ok()) {
        if (DateTime.now().isAfter(end)) {
          final shown = find.byType(SubtitleText).evaluate();
          fail(
            'Demorou demais: $what (legenda: ${shown.isEmpty ? '-' : (shown.first.widget as SubtitleText).text})',
          );
        }
        await wait(80);
        await tester.pump();
      }
    }

    // Quem roda o teste captura a tela ao ler esta linha.
    Future<void> shot(String name) async {
      await tester.pump();
      debugPrint('SHOT:$name');
      await wait(1600);
    }

    await app.main([]);
    await until(() => find.text('Quem está assistindo?').evaluate().isNotEmpty, 'perfis');
    await wait(400);
    await shot('00-perfis');
    await tester.tap(find.text('Perfil 1'));
    await until(() => find.byType(app.Shell).evaluate().isNotEmpty, 'início');
    final context = tester.element(find.byType(app.Shell));
    final lib = context.read<Library>();
    final videos = context.read<Videos>();
    // Duas conexões gravando juntas, como a tela e a checagem periódica.
    final other = await Store.open(
      p.join((await getApplicationSupportDirectory()).path, 'netme.db'),
    );
    final clock = Stopwatch()..start();
    await Future.wait([
      for (var i = 0; i < 40; i++) ...[
        lib.store.putAll('teste', {
          'a$i': {'n': i},
        }),
        other.putAll('teste', {
          'b$i': {'n': i},
        }),
      ],
    ]).timeout(const Duration(seconds: 20));
    await other.close();
    debugPrint('DUAS CONEXOES ${clock.elapsedMilliseconds} ms');
    await lib.store.remove('teste', [for (final r in lib.store.all('teste')) r.id]);

    await lib.store.setLocal('tmdbKey', 'x');
    await lib.store.setLocal('theme', 'dark');
    await lib.ensure(
      Meta(
        tmdbId: 1,
        isTv: true,
        title: 'Goblin',
        originalTitle: '도깨비',
        runtime: 60,
        fetchedAt: 1,
        seasons: [
          Season(1, 'Temporada 1', DateTime(2016), [
            for (var e = 1; e <= 4; e++) Episode(e, 'Episódio $e', 60, DateTime(2016)),
          ]),
        ],
      ),
    );
    await lib.edit(lib.find('tv:1')!.meta, (e) => e.copyWith(wish: true));
    await tester.tap(find.text('Vídeos'));
    await wait(800);
    if (!videos.access) await shot('01-sem-permissao');
    debugPrint('GRANT');
    final end = DateTime.now().add(const Duration(seconds: 60));
    while (!videos.access && DateTime.now().isBefore(end)) {
      await wait(500);
      await videos.refresh();
      await tester.pump();
    }
    expect(videos.access, isTrue);
    await until(() => videos.files.length >= 18, 'arquivos');
    await shot('02-videos');

    PlayerPageState state() => tester.state<PlayerPageState>(find.byType(PlayerPage));
    VideoFile named(String n) => videos.files.firstWhere((f) => f.path.endsWith(n));
    Future<void> open(VideoFile f) async {
      unawaited(playVideo(tester.element(find.byType(app.Shell)), f));
      await until(() => find.byType(PlayerPage).evaluate().isNotEmpty, 'tela');
      await until(() => state().ready || state().error != null, 'abrir ${f.path}');
    }

    Future<void> close() async {
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await until(() => find.byType(PlayerPage).evaluate().isEmpty, 'fechar');
      await wait(300);
    }

    // `parte.txt` na pasta de teste roda só um trecho: formatos, legendas ou registro.
    final choice = File('$root/parte.txt');
    final only = choice.existsSync() ? choice.readAsStringSync().trim() : '';
    bool part(String name) => only.isEmpty || only == name;

    String subtitle() => find.byType(SubtitleText).evaluate().isEmpty
        ? ''
        : tester.widget<SubtitleText>(find.byType(SubtitleText).first).text;

    if (part('som') && Directory('$root/Som').existsSync()) {
      await checkEffects(tester, '$root/Som',
          state: state, open: open, close: close, wait: wait, shot: shot);
      if (only == 'som') return;
    }

    if (part('segurar')) {
      await open(named('S01E01.mkv'));
      await until(() => state().player.state.position.inMilliseconds > 500, 'tocar');
      await until(
        () => MediaQuery.orientationOf(state().context) == Orientation.landscape,
        'deitar',
      );
      await wait(600);
      await checkHold(tester, state: state, wait: wait, shot: shot);
      var finger = 1200;
      await checkButtons(tester, state: state, wait: wait, shot: shot, controls: () async {
        // Um toque no vídeo alterna os botões, que somem sozinhos.
        for (var i = 0; i < 2 && find.byType(SeekBar).evaluate().isEmpty; i++) {
          final size = tester.getSize(find.byType(PlayerPage));
          await tester.tapAt(Offset(size.width / 2, size.height * .3), pointer: finger++);
          await wait(500);
          await tester.pump();
        }
      });
      await close();
      if (only == 'segurar') return;
    }

    if (part('formatos')) {
      // ---- Formatos ----
      final report = <String>[];
      for (final f in videos.files.where((f) => f.folder.endsWith('Formatos')).toList()) {
        await open(f);
        final s = state();
        if (s.error != null) {
          report.add('${f.name}: FALHOU ${s.error}');
        } else {
          await until(() => s.player.state.position.inMilliseconds > 700, 'tocar ${f.name}');
          await s.player.seek(const Duration(seconds: 15));
          await until(() => s.player.state.position.inMilliseconds > 15400, 'avançar ${f.name}');
          final image = await s.player.screenshot();
          final sound = await s.mpv.getProperty('audio-codec');
          final video = await s.mpv.getProperty('video-codec');
          final hw = await s.mpv.getProperty('hwdec-current');
          report.add(
            '${f.name}: $video | $sound | hwdec=$hw | '
            '${s.player.state.width}x${s.player.state.height} | imagem=${image?.length}',
          );
          if (sound.isEmpty || video.isEmpty || image == null) report.add('  ^ INCOMPLETO');
        }
        await close();
      }
      for (final r in report) {
        debugPrint('FORMATO $r');
      }
    }

    if (part('legendas')) {
      // ---- Trilhas e legendas ----
      await open(named('S01E01.mkv'));
      var s = state();
      final log = <String>[
        for (final t in s.tracks) '${t.type} ${t.id} ${t.label} (${t.detail}) sel=${t.selected}',
      ];
      log.forEach(debugPrint);
      // Áudio em português: a legenda embutida não liga sozinha.
      expect(s.tracks.where((t) => t.type == 'sub' && t.selected), isEmpty);
      await s.chooseSubtitle(s.tracks.firstWhere((t) => t.type == 'sub' && t.language == 'por'));
      await until(() => subtitle().startsWith('Ação e emoção'), 'legenda em português');
      await s.setPrefs(s.prefs.copyWith(color: 0xFFFFEB3B, background: .6, size: 1.3));
      await shot('03-legenda');
      final subs = s.tracks.where((t) => t.type == 'sub').toList();
      for (final (lang, start) in [('eng', 'Hello'), ('kor', '안녕'), ('jpn', 'こんにちは')]) {
        await s.chooseSubtitle(subs.firstWhere((t) => t.language == lang));
        await until(() => subtitle().startsWith(start), 'legenda $lang');
      }
      await shot('04-japones');
      await translate(tester, state(), wait, until, tester.tap);
      await shot('04-traduzida');
      await s.chooseSubtitle(subs.firstWhere((t) => t.isImage));
      await wait(1500);
      await shot('05-imagem');
      await s.chooseSubtitle(subs.firstWhere((t) => t.isStyled));
      await s.setPrefs(s.prefs.copyWith(original: true));
      await wait(1500);
      await shot('06-ass-original');
      await s.setPrefs(s.prefs.copyWith(original: false));
      await s.chooseAudio(s.tracks.firstWhere((t) => t.type == 'audio' && t.language == 'eng'));
      expect(await s.mpv.getProperty('aid'), '2');

      // Atraso de 1 s: em 20,5 s a fala ainda não chegou; em 21,5 s, sim.
      await s.chooseSubtitle(subs.firstWhere((t) => t.language == 'por'));
      await s.player.pause();
      Future<void> at(double sec, String expected) async {
        await s.seek(Duration(milliseconds: (sec * 1000).round()));
        await until(
          () => expected.isEmpty ? subtitle().isEmpty : subtitle().endsWith(expected),
          'fala "$expected" em $sec',
          5,
        );
      }

      await at(20.5, 'legenda 6');
      await s.setSubtitleDelay(1);
      await at(20.5, '');
      await at(21.5, 'legenda 6');
      await s.setSubtitleDelay(0);
      await s.setSubtitleSpeed(1.1); // a fala dos 20 s passa para os 22 s
      await at(20.5, 'legenda 5');
      await at(22.5, 'legenda 6');
      await s.setSubtitleSpeed(1);

      // ---- Decodificadores ----
      await s.player.play();
      for (final d in Decoder.values) {
        await s.setPrefs(s.prefs.copyWith(decoder: d));
        await wait(1200);
        final before = s.player.state.position;
        await wait(1200);
        debugPrint(
          'DECODER ${d.name}: ${await s.mpv.getProperty('hwdec-current')} '
          'andou=${s.player.state.position - before} imagem=${(await s.player.screenshot())?.length}',
        );
      }
      await s.setPrefs(s.prefs.copyWith(decoder: Decoder.auto));
      await s.setSpeed(2);
      expect(await s.mpv.getProperty('speed'), startsWith('2'));
      await s.setSpeed(1);

      // ---- Tela ----
      for (final f in VideoFit.values) {
        await s.setPrefs(s.prefs.copyWith(fit: f));
        await wait(300);
        if (f == VideoFit.classico || f == VideoFit.original) await shot('10-${f.name}');
      }
      await s.setPrefs(s.prefs.copyWith(fit: VideoFit.ajustar));
      await s.screenshot();
      await wait(500);
      await shot('11-captura');
      await close();

      // ---- Continuar, legendas em arquivo e registro ----
      expect(videos.progressOf(named('S01E01.mkv'))!.position, greaterThan(20));
      await open(named('S01E01.mkv'));
      s = state();
      await until(() => s.player.state.position.inSeconds > 20, 'continuar');
      expect(s.tracks.firstWhere((t) => t.type == 'audio' && t.selected).language, 'eng');
      await close();
    }

    if (part('registro')) {
      await open(named('S01E02.mov'));
      var s = state();
      for (final t in s.tracks) {
        debugPrint('ARQUIVO ${t.type} ${t.label} (${t.detail}) sel=${t.selected}');
      }
      for (final (name, start) in [
        ('S01E02.srt', 'Coração à mão'),
        ('ko.smi', '안녕하세요'),
        ('ja.srt', 'こんにちは'),
        ('pt-BR.srt', 'Ação e emoção'),
      ]) {
        await s.chooseSubtitle(
          s.tracks.firstWhere((t) => t.type == 'sub' && (t.title ?? '').endsWith(name)),
        );
        await until(() => subtitle().startsWith(start), 'arquivo $name');
      }
      await shot('12-arquivo');
      // Vê mais da metade em 4x e chega ao fim: marca e abre o próximo sozinho.
      await s.player.seek(Duration.zero);
      await s.setSpeed(4);
      await until(() => lib.find('tv:1')!.timesSeen(1, 2) == 1, 'marcar visto', 40);
      await shot('13-marcado');
      await until(() => find.textContaining('A seguir em').evaluate().isNotEmpty, 'a seguir', 20);
      await shot('14-a-seguir');
      await until(() => s.file.path.endsWith('S01E03.mp4') && s.ready, 'próximo', 20);
      await until(() => MediaQuery.orientationOf(s.context) == Orientation.portrait, 'ficar em pé');
      await wait(1500);
      await shot('15-em-pe');
      await close();
      expect(lib.find('tv:1')!.watches.single.service, Videos.service);

      // ---- Nomes difíceis e arquivo quebrado ----
      await open(named('(2019).mp4'));
      expect(state().error, isNull);
      await close();
      await open(named('quebrado.mp4'));
      expect(state().error, isNotNull);
      await shot('16-quebrado');
      await close();

      // ---- Oculto some da aba, e volta com o cadeado ----
      final n = videos.files.length;
      await lib.hide([lib.find('tv:1')!], true);
      expect(videos.files.length, n - 3);
      lib.revealHidden = true;
      expect(videos.files.length, n);
      lib.revealHidden = false;
      await lib.hide([lib.find('tv:1')!], false);
      await tester.pump();
      await shot('17-videos-depois');
    }
    if (part('gestos')) {
      // ---- Pasta, dedo na tela e ajustes ----
      Future<double> level(String name) async =>
          await Videos.host.level(volume: name == 'volume');
      await tester.tap(find.text('Goblin').first);
      await until(
        () =>
            find
                .byType(RawImage)
                .evaluate()
                .where((e) => (e.widget as RawImage).image != null)
                .length >=
            2,
        'miniaturas',
      );
      await wait(1500);
      await shot('20-pasta');
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await wait(500);
      await open(named('S01E02.mov'));
      final s = state();
      await until(() => s.player.state.position.inMilliseconds > 500, 'tocar');
      await until(() => MediaQuery.orientationOf(s.context) == Orientation.landscape, 'deitar');
      await s.player.pause();
      await wait(400);
      final size = tester.getSize(find.byType(PlayerPage));
      Offset spot(double x, double y) => Offset(size.width * x, size.height * y);
      Future<void> settle([int ms = 700]) async {
        await wait(ms);
        await tester.pump();
      }

      Future<void> drag(Offset from, Offset by) async {
        final g = await tester.startGesture(from);
        for (var i = 0; i < 12; i++) {
          await g.moveBy(by / 12);
          await wait(40);
        }
        await g.up();
        await settle();
      }

      // Volume à direita, brilho à esquerda.
      await drag(spot(.8, .2), Offset(0, size.height * .5));
      final low = await level('volume');
      await drag(spot(.8, .68), Offset(0, -size.height * .5));
      final loud = await level('volume');
      expect(loud, greaterThan(low));
      await drag(spot(.2, .2), Offset(0, size.height * .5));
      final dark = await level('brightness');
      await drag(spot(.2, .68), Offset(0, -size.height * .5));
      final bright = await level('brightness');
      expect(bright, greaterThan(dark));
      debugPrint('NIVEIS volume $low->$loud brilho $dark->$bright');

      // Para o lado avança; dois toques pulam.
      await s.seek(const Duration(seconds: 10));
      await settle();
      await drag(spot(.3, .3), Offset(size.width * .2, 0));
      final slid = s.player.state.position.inSeconds;
      expect(slid, greaterThan(12));
      Future<void> twice(Offset at) async {
        await tester.tapAt(at);
        await wait(90);
        await tester.tapAt(at);
        await settle(900);
      }

      await twice(spot(.85, .5));
      final ahead = s.player.state.position.inSeconds;
      await twice(spot(.15, .5));
      final back = s.player.state.position.inSeconds;
      debugPrint('PULOS arrastar=$slid frente=$ahead volta=$back passo=${s.prefs.step}');
      expect(ahead - slid, closeTo(s.prefs.step, 1));
      expect(ahead - back, closeTo(s.prefs.back, 1));

      // Trava: os gestos param até destravar.
      if (find.byTooltip('Travar a tela').evaluate().isEmpty) {
        await tester.tapAt(spot(.5, .15));
        await settle();
      }
      await tester.tap(find.byTooltip('Travar a tela'));
      await settle();
      await twice(spot(.85, .5));
      expect(s.player.state.position.inSeconds, back);
      await shot('21-travado');
      expect(tester.getSize(find.byType(VideoPicture)), size);
      if (find.byTooltip('Destravar a tela').evaluate().isEmpty) {
        await tester.tapAt(spot(.5, .5));
        await settle();
      }
      await tester.tap(find.byTooltip('Destravar a tela'));
      await settle();
      await close();
      expect(await level('brightness'), isNot(closeTo(bright, .001)));

      unawaited(
        Navigator.of(
          tester.element(find.byType(app.Shell)),
        ).push(MaterialPageRoute<void>(builder: (_) => const PlayerSettingsPage())),
      );
      await settle(900);
      await shot('22-ajustes');
      Navigator.of(tester.element(find.byType(PlayerSettingsPage))).pop();
      await settle();
    }
    if (part('tela')) {
      Future<void> settle([int ms = 600]) async {
        await wait(ms);
        await tester.pump();
      }

      Future<void> controls() async {
        if (find.byTooltip('Mais opções').evaluate().isEmpty) {
          await tester.tapAt(tester.getSize(find.byType(PlayerPage)).center(const Offset(0, -110)));
          await settle();
        }
      }

      Future<void> tapTip(String tip) async {
        await controls();
        await tester.tap(find.byTooltip(tip));
        await settle();
      }

      // ---- Obra ----
      await open(named('Sunken.City.S02E03.Capitulo.2020.1080p.mp4'));
      await until(() => videos.matchOf(state().file) != null, 'identificar');
      expect(lib.find('tv:201'), isNull);
      await tapTip('Obra');
      await settle(1200);
      expect(find.text('T02 E03 (S02 E03)'), findsOneWidget);
      await shot('40-obra');
      await tester.tap(find.text('Não é este título'));
      await settle();
      expect(find.text('Título não identificado'), findsOneWidget);
      await shot('41-obra-nao');
      await close();

      await open(named('S01E01.mkv'));
      final s = state();
      await until(() => s.player.state.position.inMilliseconds > 500, 'tocar');
      await until(() => MediaQuery.orientationOf(s.context) == Orientation.landscape, 'deitar');
      final size = tester.getSize(find.byType(PlayerPage));
      await s.seek(const Duration(seconds: 25));
      await controls();
      await shot('30-controles');

      // ---- Ordem e lugar dos botões ----
      double x(String tip) => tester.getCenter(find.byTooltip(tip)).dx;
      final middle = [
        for (final t in ['Capturar imagem', 'Velocidade', 'Repetição', 'Travar a tela', 'Preenchimento'])
          x(t),
      ];
      expect([...middle]..sort(), middle);
      expect((middle.first + middle.last) / 2, closeTo(size.width / 2, 12));
      expect(x('Vídeo anterior'), lessThan(size.width * .1));
      expect(x('Próximo vídeo'), greaterThan(size.width * .9));

      // ---- Arrastar mostra os quadros e pausa ----
      Future<int> frame() async => Object.hashAll((await s.player.screenshot())!);
      final finger = await tester.startGesture(Offset(size.width * .3, size.height * .3));
      final frames = <int>{};
      for (var i = 0; i < 4; i++) {
        for (var k = 0; k < 4; k++) {
          await finger.moveBy(Offset(size.width * .02, 0));
          await wait(30);
          await tester.pump();
        }
        await settle(500);
        frames.add(await frame());
        expect(s.playing, isFalse);
      }
      await shot('31-arrastando');
      expect(frames.length, 4);
      final shown = tester.widget<SeekBar>(find.byType(SeekBar)).at;
      expect((s.player.state.position - shown).inMilliseconds.abs(), lessThan(120));
      await finger.up();
      await until(() => s.playing && s.player.state.position > shown, 'continuar depois de soltar');
      debugPrint('ARRASTE quadros=${frames.length} em $shown');

      // ---- Barra e tempo restante ----
      await s.player.pause();
      await controls();
      final bar = tester.getRect(find.byType(GlowBar)), zero = BarPainter.start(s.prefs.bar);
      await tester.tapAt(Offset(bar.left + zero + (bar.width - zero) * .5, bar.center.dy));
      await settle(900);
      final half = s.player.state.duration.inMilliseconds / 2;
      expect(s.player.state.position.inMilliseconds, closeTo(half, 700));
      await tapTip('Mostrar o tempo restante');
      expect(find.textContaining(RegExp(r'^-\d')), findsOneWidget);
      await shot('32-restante');
      await tapTip('Mostrar o tempo corrido');

      // ---- Velocidade ----
      await tapTip('Velocidade');
      expect(find.byTooltip('Mais opções'), findsNothing);
      await tester.tap(find.text('1.5x'));
      await settle();
      expect(await s.mpv.getProperty('speed'), startsWith('1.5'));
      await shot('33-velocidade');
      await tester.tap(find.text('Normal').last);
      await settle();
      expect(s.speed, 1);
      await tester.tapAt(Offset(size.width / 2, size.height * .2));
      await settle();

      // ---- Trilhas ----
      await tapTip('Áudio e legenda');
      await shot('34-trilhas');
      expect(tester.getSize(find.byType(TracksPanel)).height, lessThanOrEqualTo(size.height * .65));
      await tester.tap(find.text('Escolher um arquivo'));
      await settle();
      await shot('35-arquivos');
      await tester.tapAt(Offset(size.width * .1, size.height * .5));
      await settle();
      await s.chooseSubtitle(null);

      // ---- 3 pontinhos ----
      await controls();
      expect(tester.getCenter(find.byTooltip('Girar a tela')).dx,
          greaterThan(tester.getCenter(find.byTooltip('Velocidade')).dx));
      await tapTip('Girar a tela');
      await settle(1500);
      expect(tester.getSize(find.byType(PlayerPage)).aspectRatio, lessThan(1));
      await controls();
      await shot('36-em-pe');
      expect(tester.takeException(), isNull, reason: 'os botões cabem em pé');
      await tapTip('Mais opções');
      await tester.tap(find.text('Efeito da barra'));
      await settle();
      expect(find.bySemanticsLabel('Rosa').hitTestable(), findsOneWidget);
      await shot('36-cores-em-pe');
      await tester.tapAt(const Offset(200, 720));
      await settle();
      await tapTip('Girar a tela');
      await settle(1500);
      await tapTip('Mais opções');
      await shot('36-menu');
      expect(find.textContaining(RegExp(r'^\d+x\d+p$')), findsOneWidget);
      await tester.tap(find.text('Efeito da barra'));
      await settle();
      expect(find.bySemanticsLabel('Rosa').hitTestable(), findsOneWidget);
      await shot('36-cores');
      await tester.tap(find.byTooltip('Voltar').last);
      await settle();
      await tester.tap(find.text('Legenda'));
      await settle();
      expect(find.textContaining('A legenda vai aparecer assim'), findsNothing);
      await s.chooseSubtitle(s.tracks.firstWhere((t) => t.type == 'sub' && t.language == 'por'));
      await settle();
      await tester.tap(find.text('+0,1 s'));
      await settle();
      await shot('37-legenda');
      expect(s.subtitleDelay, .1);
      await tester.tap(find.byTooltip('Sincronia: voltar ao original'));
      await settle();
      expect(s.subtitleDelay, 0);
      await s.chooseSubtitle(null);
      await tester.ensureVisible(find.text('Cor da letra'));
      await settle();
      debugPrint('COR ${tester.getRect(find.text('Cor da letra'))}');
      await tester.tap(find.bySemanticsLabel('Amarela').first);
      await settle();
      expect(subtitle(), startsWith('A legenda vai aparecer assim'));
      await shot('38-exemplo');
      await tester.tap(find.byTooltip('Voltar').last);
      await settle();
      expect(subtitle(), isEmpty);
      await tester.tap(find.text('Avanço'));
      await settle();
      await shot('39-avanco');
      // Em cima ficam os tempos de voltar; embaixo, os de avançar.
      await tester.tap(find.text('10 s').first);
      await tester.ensureVisible(find.text('25 s').last);
      await settle();
      await tester.tap(find.text('25 s').last);
      await settle();
      expect((s.prefs.back, s.prefs.step), (10, 25));
      await tester.tap(find.byTooltip('Voltar').last);
      await settle();
      await tester.tap(find.text('Efeito da barra'));
      await settle(900);
      await shot('42-efeitos');
      await s.setPrefs(s.prefs.copyWith(bar: BarEffect.raio, barColor: 0xFF2E8BFF));
      await settle();
      await shot('43-raio');
      await s.setPrefs(s.prefs.copyWith(bar: BarEffect.sabre));
      await tester.tapAt(Offset(size.width * .1, size.height * .4));
      await settle();
      await tapTip('Avançar 25 segundos');
      await shot('44-azul');
      await close();

      // ---- Em pé ----
      await open(named('S01E03.mp4'));
      await until(() => MediaQuery.orientationOf(state().context) == Orientation.portrait, 'em pé');
      await state().player.pause();
      await controls();
      await shot('45-em-pe');
      await tapTip('Velocidade');
      await shot('46-em-pe-velocidade');
      await tester.tapAt(const Offset(150, 200));
      await settle();
      await tapTip('Legenda');
      expect(find.text('Áudio'), findsNothing, reason: 'um áudio só');
      await shot('47-em-pe-trilhas');
      await tester.tapAt(const Offset(30, 640));
      await settle();
      await close();
    }
    final volume = await Videos.host.level(volume: true);
    debugPrint('VOLUME $volume');
    debugPrint('FIM');
  }, timeout: const Timeout(Duration(minutes: 8)));
}
