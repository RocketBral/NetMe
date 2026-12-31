import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:netme/core/decode_text.dart';
import 'package:netme/core/covers.dart';
import 'package:netme/core/library.dart';
import 'package:netme/core/models.dart';
import 'package:netme/core/player_host.dart';
import 'package:netme/core/player_prefs.dart';
import 'package:netme/core/store.dart';
import 'package:netme/core/subtitles.dart';
import 'package:netme/core/video_name.dart';
import 'package:netme/core/videos.dart';
import 'package:netme/ui/player/player_page.dart';
import 'package:path/path.dart' as p;

Meta film(int id, String title, {int? year, String? original}) => Meta(
    tmdbId: id, isTv: false, title: title, originalTitle: original ?? title, year: year, runtime: 100, fetchedAt: 1);

Meta show(int id, String title, {String? original, int seasons = 2, int episodes = 12}) => Meta(
    tmdbId: id,
    isTv: true,
    title: title,
    originalTitle: original ?? title,
    fetchedAt: 1,
    seasons: [
      for (var s = 1; s <= seasons; s++)
        Season(s, 'Temporada $s', DateTime(2020), [
          for (var e = 1; e <= episodes; e++) Episode(e, 'Episódio $e', 60, DateTime(2020)),
        ]),
    ]);

void main() {
  late Directory dir;
  late Library lib;
  late Videos videos;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('netme_video');
    lib = Library(await Store.open(p.join(dir.path, 'a.db')), Covers(dir));
    videos = Videos(lib);
  });
  tearDown(() async {
    await lib.store.close();
    await dir.delete(recursive: true);
  });

  void put(List<String> paths) =>
      videos.files = [for (final f in paths) VideoFile(f, 1000, 1)];
  /// As pastas do sistema, trocadas pela do teste.
  void fakeFolders() {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final name in ['netme/player', 'plugins.flutter.io/path_provider']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (_) async => dir.path);
    }
  }

  String? label(String path) =>
      videos.matchOf(VideoFile(path, 1000, 1))?.label;

  test('reconhece episódios por nomes e pastas comuns', () async {
    await lib.ensure(show(1, 'Goblin', original: '도깨비'));
    await lib.ensure(show(2, 'Dark'));
    const d = '/storage/emulated/0/Download';
    final cases = {
      '$d/Goblin.S01E05.720p.WEB-DL.x264.mkv': 'Goblin · T1 E5',
      '$d/goblin 1x07.mkv': 'Goblin · T1 E7',
      '$d/[Grupo] Goblin - 09 [1080p].mkv': 'Goblin · T1 E9',
      '$d/Goblin.E11.1080p.mp4': 'Goblin · T1 E11',
      '$d/Goblin Episódio 3.mp4': 'Goblin · T1 E3',
      '$d/도깨비 EP04.mp4': 'Goblin · T1 E4',
      '$d/Goblin (2016) - S02E01 - Nome.mkv': 'Goblin · T2 E1',
      '$d/Goblin.2016.S01E02.mkv': 'Goblin · T1 E2',
      '$d/Dark/Temporada 2/03.mkv': 'Dark · T2 E3',
      '$d/Dark/Season 1/Dark - 04.mkv': 'Dark · T1 E4',
      '$d/Dark T02E08 Dublado.avi': 'Dark · T2 E8',
      '$d/Dark S01E99.mkv': null,
      '$d/Dark trailer.mkv': null,
      '$d/VID_20240102.mp4': null,
    };
    put(cases.keys.toList());
    for (final e in cases.entries) {
      expect(label(e.key), e.value, reason: e.key);
    }
  });

  test('lê nomes com pontos, nome do episódio, ano e sobras', () {
    (String?, int?, int?, bool) of(String name) {
      final g = parseFile('/storage/emulated/0/Download/$name');
      return (g.shows.firstOrNull, g.season, g.episode, g.likely);
    }

    final cases = {
      'Game.of.Thrones.S01E02.The.Kingsroad.2011.1080p.BluRay.x264.mkv': ('game of thrones', 1, 2, true),
      'Game.Of.Thrones.T01E02.1080p.Dublado.mp4': ('game of thrones', 1, 2, true),
      'Greys.Anatomy.S10E03E04.720p.mkv': ('greys anatomy', 10, 3, true),
      'www.Site.com - Dark - S02E05.mkv': ('dark', 2, 5, true),
      '[www.Site.com] Dark.S02.E05.mkv': ('dark', 2, 5, true),
      'The.Office.US.S3EP7.WEB.mkv': ('the office us', 3, 7, true),
    };
    for (final e in cases.entries) {
      expect(of(e.key), e.value, reason: e.key);
    }
    for (final (name, likely) in [
      ('Oppenheimer.2023.1080p.mkv', true),
      ('Coraline.Dublado.avi', true),
      ('VID_20240102_123000.mp4', false),
      ('Gravação de tela 2024-01-02 101500.mp4', false),
      ('aniversário da vovó.mp4', false),
    ]) {
      expect(parseFile('/x/$name').likely, likely, reason: name);
    }
    final film = parseFile('/x/Oppenheimer.2023.1080p.BluRay.mkv').films;
    expect(film, contains(('oppenheimer', 2023)));
  });

  group('legendas antigas no Windows', () {
    test('cada idioma sai com os acentos certos', () {
      Uint8List bytes(List<int> b) => Uint8List.fromList(b);
      expect(decodeText(bytes([0xEF, 0xBB, 0xBF, ...utf8.encode('Olá')])), 'Olá');
      expect(decodeText(bytes([0xFF, 0xFE, 0x4F, 0, 0x6C, 0, 0xE1, 0])), 'Olá');
      expect(decodeText(bytes([0xFE, 0xFF, 0, 0x4F, 0, 0x6C, 0, 0xE1])), 'Olá');
      // "Não é você, irmão" em Windows-1252.
      expect(decodeText(bytes([0x4E, 0xE3, 0x6F, 0x20, 0xE9, 0x20, 0x76, 0x6F, 0x63, 0xEA, 0x2C,
          0x20, 0x69, 0x72, 0x6D, 0xE3, 0x6F])), 'Não é você, irmão');
      // "안녕하세요 도깨비" em CP949 e "こんにちは、さくら" em Shift_JIS.
      expect(decodeText(bytes([0xBE, 0xC8, 0xB3, 0xE7, 0xC7, 0xCF, 0xBC, 0xBC, 0xBF, 0xE4, 0x20,
          0xB5, 0xB5, 0xB1, 0xFA, 0xBA, 0xF1])), '안녕하세요 도깨비');
      expect(decodeText(bytes([0x82, 0xB1, 0x82, 0xF1, 0x82, 0xC9, 0x82, 0xBF, 0x82, 0xCD, 0x81,
          0x41, 0x82, 0xB3, 0x82, 0xAD, 0x82, 0xE7])), 'こんにちは、さくら');
    }, skip: !Platform.isWindows);

    test('caminho longo do Windows volta ao normal', () {
      expect(plainPath(r'\\?\D:\Filmes\a.mkv'), r'D:\Filmes\a.mkv');
      expect(plainPath(r'\\?\UNC\nas\tv\a.mkv'), r'\\nas\tv\a.mkv');
      expect(plainPath('/storage/a.mkv'), '/storage/a.mkv');
    });

    test('SMI vira SRT com o idioma principal', () {
      const smi = '''
<SAMI><HEAD><STYLE><!-- P { font: x } --></STYLE></HEAD><BODY>
<SYNC Start=1000><P Class=KRCC>안녕<br>도깨비 &amp; 나
<SYNC Start=1000><P Class=ENCC>Hi
<SYNC Start=3500><P Class=KRCC>&nbsp;
<SYNC Start=3661001><P Class=KRCC><font color="red">끝</font>
</BODY></SAMI>''';
      expect(smiToSrt(smi), '1\n00:00:01,000 --> 00:00:03,500\n안녕\n도깨비 & 나\n\n'
          '2\n01:01:01,001 --> 01:01:06,001\n끝\n\n');
      expect(smiToSrt('nada'), '');
    });
  });

  group('identifica pela internet', () {
    final asked = <String>[];
    http.Response json(Object o) => http.Response.bytes(utf8.encode(jsonEncode(o)), 200);
    final server = MockClient((r) async {
      asked.add('${r.url.path} ${r.url.queryParameters['query'] ?? ''}');
      final english = r.url.queryParameters['language'] == 'en-US';
      Map<String, Object?> tv(int id, String pt, String en, String original) => {
            'id': id, 'media_type': 'tv', 'name': english ? en : pt, //
            'original_name': original, 'first_air_date': '2019-12-14',
          };
      final crash = tv(7, 'Pousando no Amor', 'Crash Landing on You', '사랑의 불시착');
      final path = r.url.path;
      if (path.endsWith('/search/multi')) {
        final q = r.url.queryParameters['query']!;
        return json({
          'results': [
            if ('crash landing on you'.contains(q)) crash,
            if (q == 'grey') tv(9, 'Greys', 'Greys', 'Greys'),
            if (q == 'oppenheimer')
              for (final (id, year) in [(1, '1980'), (2, '2023')])
                {'id': id, 'media_type': 'movie', 'title': 'Oppenheimer', 'original_title': 'Oppenheimer', 'release_date': '$year-07-20'},
          ],
        });
      }
      if (path.endsWith('/movie/2')) {
        return json({'id': 2, 'title': 'Oppenheimer', 'release_date': '2023-07-20', 'runtime': 180});
      }
      return json({
        ...crash,
        'seasons': [{'season_number': 1, 'name': 'Temporada 1', 'air_date': '2019-12-14'}],
        'season/1': {
          'episodes': [
            for (var e = 1; e <= 16; e++)
              {'episode_number': e, 'name': 'Ep $e', 'runtime': 80, 'air_date': '2019-12-14'},
          ],
        },
      });
    });
    Future<T> online<T>(Future<T> Function() run) => http.runWithClient(run, () => server);
    const a = '/v/Crash.Landing.on.You.S01E02.1080p.mkv', b = '/v/Crash.Landing.on.You.S01E03.1080p.mkv';
    setUp(asked.clear);

    test('nome em inglês, sem entrar na biblioteca antes de assistir', () => online(() async {
          await lib.store.setLocal('tmdbKey', 'x');
          put([a, b]);
          final m = await videos.identify(videos.files[0]);
          expect((m?.title.meta.title, m?.code), ('Pousando no Amor', 'T01 E02 (S01 E02)'));
          expect(lib.allTitles, isEmpty);
          // O próximo episódio já é reconhecido, sem nova consulta.
          final n = asked.length;
          expect(label(b), 'Pousando no Amor · T1 E3');
          await videos.identify(videos.files[1]);
          expect(asked.length, n);
          await videos.finished(videos.files[0], DateTime(2026), 80);
          expect(lib.find('tv:7')!.timesSeen(1, 2), 1);
        }));

    test('o ano separa filmes de mesmo nome', () => online(() async {
          await lib.store.setLocal('tmdbKey', 'x');
          put(['/v/Oppenheimer.2023.1080p.mkv']);
          expect((await videos.identify(videos.files.single))?.title.id, 'movie:2');
        }));

    test('sem chave, recusado, oculto ou desconhecido fica sem título', () => online(() async {
          put([a, b, '/v/Nada.Disso.S01E01.mkv']);
          expect(await videos.identify(videos.files[0]), isNull);
          expect(asked, isEmpty);
          await lib.store.setLocal('tmdbKey', 'x');
          expect(await videos.identify(videos.files[2]), isNull);
          await videos.identify(videos.files[0]);
          await videos.unlink(videos.files[0]);
          asked.clear();
          expect(await videos.identify(videos.files[0]), isNull);
          expect(asked, isEmpty);
          // Mesmo sem conferir o nome em inglês, um oculto não aparece.
          await lib.ensure(show(7, 'Pousando no Amor', original: '사랑의 불시착'));
          await lib.hide([lib.find('tv:7')!], true);
          expect(await videos.identify(VideoFile(b, 1000, 1)), isNull);
        }));
  });

  test('reconhece filmes sem confundir continuações e anos', () async {
    for (final m in [
      film(1, 'Toy Story', year: 1995),
      film(2, 'Toy Story 3', year: 2010),
      film(3, 'Blade Runner', year: 1982),
      film(4, '1917', year: 2019),
      film(5, 'Avatar', year: 2009),
      film(6, 'Parasita', year: 2019, original: '기생충'),
    ]) {
      await lib.ensure(m);
    }
    const d = '/storage/emulated/0/Filmes';
    final cases = {
      '$d/Toy.Story.3.2010.1080p.BluRay.mkv': 'Toy Story 3',
      '$d/Toy Story (1995).mp4': 'Toy Story',
      '$d/Blade.Runner.2049.2017.mkv': null,
      '$d/Blade Runner 2049.mkv': null,
      '$d/Blade.Runner.1982.mkv': 'Blade Runner',
      '$d/1917.2019.1080p.mkv': '1917',
      '$d/Avatar - O Caminho da Agua.mkv': null,
      '$d/Avatar 2.mkv': null,
      '$d/Parasita [Dual Áudio].mkv': 'Parasita',
      '$d/Parasita (2019)/filme.mkv': 'Parasita',
    };
    put(cases.keys.toList());
    for (final e in cases.entries) {
      expect(label(e.key), e.value, reason: e.key);
    }
  });

  test('ligar um episódio leva os irmãos da pasta', () async {
    const d = '/v/coisa';
    put(['$d/gb 01.mkv', '$d/gb 02.mkv', '$d/outra 02.mkv']);
    final m = show(1, 'Goblin');
    await videos.link(videos.files[0], m, 2, 5);
    expect(label('$d/gb 01.mkv'), 'Goblin · T2 E5');
    expect(label('$d/gb 02.mkv'), 'Goblin · T2 E6');
    expect(label('$d/outra 02.mkv'), isNull);
    expect(videos.fileOf('tv:1', 2, 6)!.path, '$d/gb 02.mkv');
    await videos.unlink(videos.files[0]);
    expect(label('$d/gb 01.mkv'), isNull);
    expect(label('$d/gb 02.mkv'), isNull);
  });

  test('oculto não aparece no acesso normal, mas registra', () async {
    final m = show(1, 'Goblin');
    await lib.ensure(m);
    await lib.ensure(film(2, 'Parasita'));
    const f = '/v/Goblin S01E01.mkv';
    put([f, '/v/Goblin extras.mkv', '/v/Parasita.mkv', '/x/Goblin S01E02.mkv']);
    await videos.saveProgress(videos.files[0], const Progress(600, 3600, 600, 5));
    expect(videos.started.length, 1);
    await lib.hide([lib.find(m.id)!], true);
    expect([for (final f in videos.files) f.path], ['/v/Parasita.mkv']);
    expect(videos.started, isEmpty);
    expect(videos.allFolders.keys, ['/v']);
    expect(videos.fileOf(m.id, 1, 1), isNull);
    const file = VideoFile(f, 1000, 1);
    expect(await videos.finished(file, DateTime(2026), 55), 'Salvo.');
    lib.revealHidden = true;
    expect(videos.files.length, 4);
    expect(videos.matchOf(file)!.seen, isTrue);
    expect(videos.started.length, 1);
  });

  test('terminar registra; sem título, guarda para conferir', () async {
    await lib.ensure(film(2, 'Parasita'));
    put(['/v/Parasita.mkv', '/v/zzz.mkv']);
    final [a, b] = videos.files;
    expect(await videos.finished(a, DateTime(2026, 1, 2), 98), contains('marcado como visto'));
    final w = lib.find('movie:2')!.watches.single;
    expect((w.minutes, w.service, w.auto, w.at), (98, Videos.service, true, DateTime(2026, 1, 2)));
    expect(await videos.finished(b, DateTime(2026), 2), isNull);
    expect(await videos.finished(b, DateTime(2026), 40), isNotNull);
    expect(lib.pending.single.texts, ['zzz.mkv']);
    // Quem você desligou de propósito não volta a perguntar.
    await videos.unlink(b);
    expect(await videos.finished(b, DateTime(2026), 40), isNull);
  });

  test('Continuar só tem vídeos de 5 minutos ou mais', () async {
    put(['/v/a.mp4', '/v/b.mp4']);
    await videos.saveProgress(videos.files[0], const Progress(200, 299, 200, 1));
    await videos.saveProgress(videos.files[1], const Progress(200, 300, 200, 1));
    expect(videos.started.single.$1.name, 'b');
  });

  test('marcar como concluído registra a obra; vídeo pessoal só sai da lista', () async {
    await lib.ensure(film(2, 'Parasita'));
    put(['/v/Parasita.mkv', '/v/praia.mp4']);
    final [a, b] = videos.files;
    for (final f in [a, b]) {
      await videos.saveProgress(f, const Progress(600, 3600, 600, 1));
    }
    expect(videos.started.length, 2);
    expect(await videos.complete(a), contains('marcado como visto'));
    expect(await videos.complete(b), 'Saiu de Continuar.');
    expect(videos.started, isEmpty);
    expect(lib.pending, isEmpty);
    final w = lib.titles.where((t) => t.completed).single;
    expect((w.id, w.watches.single.minutes, w.watches.single.auto), ('movie:2', 60, false));
  });

  test('ligar depois de terminar registra uma vez só', () async {
    put(['/v/zzz.mkv', '/v/outro.mkv']);
    final f = videos.files.firstWhere((f) => f.name == 'zzz');
    await videos.finished(f, DateTime(2026, 1, 2), 98);
    await videos.saveProgress(f, const Progress(5900, 6000, 5900, 1, done: true));
    expect(lib.pending.length, 1);
    expect(lib.titles, isEmpty);
    await videos.link(f, film(2, 'Parasita'), 0, 0);
    expect(lib.pending, isEmpty);
    expect(lib.find('movie:2')!.watches.single.at, DateTime(2026, 1, 2));
    await videos.link(f, film(2, 'Parasita'), 0, 0);
    expect(lib.find('movie:2')!.watches.length, 1);
  });

  test('apagar o vídeo mantém a obra nos concluídos', () async {
    fakeFolders();
    final path = p.join(dir.path, 'Parasita.mkv');
    File(path).writeAsStringSync('x');
    await lib.ensure(film(2, 'Parasita'));
    put([path]);
    await videos.finished(videos.files.single, DateTime(2026, 1, 2), 98);
    await videos.delete(videos.files.single);
    expect(File(path).existsSync(), isFalse);
    expect(videos.files, isEmpty);
    expect(lib.titles.where((t) => t.completed).single.lastDone, DateTime(2026, 1, 2));
  });

  test('pastas escolhidas filtram, com as subpastas', () async {
    put(['/v/a/1.mkv', '/v/a/s/2.mkv', '/v/ab/3.mkv']);
    await videos.choose({'/v/a'});
    expect(videos.files.length, 2);
    await videos.choose(null);
    expect(videos.files.length, 3);
  });

  test('visto exige chegar a 95% sem pular tudo', () {
    expect(const Progress(95, 100, 90, 0).finished, isTrue);
    expect(const Progress(94, 100, 90, 0).finished, isFalse);
    expect(const Progress(94, 100, 90, 0).resumable, isTrue);
    expect(const Progress(95, 100, 10, 0).finished, isFalse);
    expect(const Progress(80, 100, 80, 0).finished, isFalse);
    expect(const Progress(50, 100, 50, 0).resumable, isTrue);
    expect(const Progress(99, 100, 50, 0).resumable, isFalse);
    expect(const Progress(5, 100, 5, 0).resumable, isFalse);
  });

  test('acha legendas ao lado, em subpastas e do mesmo episódio', () async {
    void touch(String f) => File(p.join(dir.path, f)).createSync(recursive: true);
    for (final f in [
      'v/Goblin S01E01.mkv', 'v/Goblin S01E01.srt', 'v/Goblin S01E01.en.srt', //
      'v/Goblin S01E01.pt-BR.ass', 'v/Goblin S01E010.srt', 'v/Goblin S01E02.srt',
      'v/Legendas/Goblin S01E01.ko.smi', 'v/Goblin S01E01.txt',
      'w/Goblin.S01E03.1080p.NF.mkv', 'w/goblin.s01e03.hdtv.srt', 'w/goblin.s01e04.hdtv.srt',
      'z/Filme.mkv', 'z/Subs/Filme/2_English.srt', 'z/Filme.idx', 'z/Filme.sub',
    ]) {
      touch(f);
    }
    List<(String, String?)> of(String f) => [
          for (final s in sidecars(p.join(dir.path, f))) (p.basename(s.path), s.language),
        ];
    expect(of('v/Goblin S01E01.mkv').toSet(), {
      ('Goblin S01E01.srt', null),
      ('Goblin S01E01.en.srt', 'eng'),
      ('Goblin S01E01.pt-BR.ass', 'por'),
      ('Goblin S01E01.ko.smi', 'kor'),
    });
    expect(of('w/Goblin.S01E03.1080p.NF.mkv'), [('goblin.s01e03.hdtv.srt', null)]);
    expect(of('z/Filme.mkv').toSet(), {('Filme.idx', null), ('2_English.srt', 'eng')});
  });

  test('escolhe a legenda como eu escolheria', () {
    const kor = MediaTrack(1, 'sub', language: 'kor', codec: 'subrip');
    const eng = MediaTrack(2, 'sub', language: 'eng', codec: 'subrip', isDefault: true);
    const por = MediaTrack(3, 'sub', language: 'por', codec: 'subrip');
    const signs = MediaTrack(4, 'sub', language: 'por', codec: 'subrip', forced: true);
    const file = MediaTrack(5, 'sub', external: '/x.srt');
    expect(pickSubtitle([kor, eng, signs, por], null, 'kor'), por);
    expect(pickSubtitle([kor, eng, por, file], null, 'kor'), file);
    expect(pickSubtitle([kor, eng], null, 'kor'), eng);
    expect(pickSubtitle([kor, por], null, 'por'), isNull);
    expect(pickSubtitle([kor, por, file], subtitlesOff, 'kor'), isNull);
    expect(pickSubtitle([kor, eng, por], eng.memory, 'kor'), eng);
    expect(languageCode('pt-BR'), 'por');
    expect(languageCode('Portuguese'), 'por');
    expect(languageCode('und'), isNull);
  });

  test('ordena como as pessoas e varre as pastas', () async {
    expect(['ep 10', 'ep 2', 'Ep 1']..sort(naturalCompare), ['Ep 1', 'ep 2', 'ep 10']);
    void touch(String f, [String text = 'x']) =>
        (File(p.join(dir.path, f))..createSync(recursive: true)).writeAsStringSync(text);
    touch('r/a.mkv');
    touch('r/b.txt');
    touch('r/vazio.mkv', '');
    touch('r/.lixo/c.mkv');
    touch('r/semmidia/.nomedia');
    touch('r/semmidia/d.mkv');
    touch('r/Android/data/e.mkv');
    touch('r/sub/F.MP4');
    expect([for (final f in scanVideos([p.join(dir.path, 'r')])) p.basename(f.path)],
        ['a.mkv', 'F.MP4']);
  });

  test('preenchimento calcula o tamanho da imagem', () {
    const video = Size(1920, 800), screen = Size(800, 400);
    Size of(VideoFit f) => VideoPicture.sizeFor(f, video, screen, 2);
    expect(of(VideoFit.ajustar).width, 800);
    expect(of(VideoFit.ajustar).height, closeTo(333.3, .1));
    expect(of(VideoFit.preencher).height, 400);
    expect(of(VideoFit.preencher).width, closeTo(960, .1));
    expect(of(VideoFit.esticar), screen);
    expect(of(VideoFit.original), const Size(960, 400));
    expect(of(VideoFit.classico).width, closeTo(533.3, .1));
  });

  test('renomear leva a legenda, o ponto e a ligação junto', () async {
    fakeFolders();
    final m = film(7, 'O Farol');
    await lib.ensure(m);
    final folder = Directory(p.join(dir.path, 'v'))..createSync();
    String at(String name) => p.join(folder.path, name);
    File(at('abc.mkv')).writeAsStringSync('v');
    File(at('abc.pt.srt')).writeAsStringSync('l');
    File(at('ocupado.mkv')).writeAsStringSync('x');
    put([at('abc.mkv'), at('ocupado.mkv')]);
    final f = videos.files.firstWhere((f) => f.name == 'abc');
    await videos.link(f, m, 0, 0);
    expect(Videos.subtitlesOf(f), hasLength(1));
    for (final bad in ['', 'a/b', 'a?', '.x', 'ocupado']) {
      await expectLater(videos.rename(f, bad), throwsFormatException, reason: bad);
    }
    final now = await videos.rename(f, 'Outro nome');
    expect((now.name, File(at('Outro nome.mkv')).existsSync(), File(at('abc.mkv')).existsSync()),
        ('Outro nome', true, false));
    expect(File(at('Outro nome.pt.srt')).existsSync(), isTrue);
    expect(videos.matchOf(now)?.title.id, m.id);
    expect(videos.files.map((f) => f.name), isNot(contains('abc')));
  });

  test('guarda os ajustes do reprodutor', () async {
    // No primeiro uso, a barra é a simples, que também é a primeira da lista.
    expect((PlayerPrefs.load(lib.store).bar, BarEffect.values.first),
        (BarEffect.simples, BarEffect.simples));
    await const PlayerPrefs(size: 1.5, color: 0xFFFFEB3B, decoder: Decoder.sw, fit: VideoFit.esticar, repeat: Repeat.este, hold: 1.5)
        .save(lib.store);
    final x = PlayerPrefs.load(lib.store);
    expect((x.size, x.color, x.decoder, x.fit, x.step),
        (1.5, 0xFFFFEB3B, Decoder.sw, VideoFit.esticar, 10));
    expect((x.repeat, x.hold, const PlayerPrefs().hold), (Repeat.este, 1.5, 2));
  });
}
