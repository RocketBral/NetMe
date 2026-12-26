import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:netme/core/alerts.dart';
import 'package:netme/core/backup.dart';
import 'package:netme/core/covers.dart';
import 'package:netme/core/library.dart';
import 'package:netme/core/models.dart';
import 'package:netme/core/stats.dart';
import 'package:netme/core/store.dart';
import 'package:netme/core/sync.dart';
import 'package:netme/core/tmdb.dart';
import 'package:netme/core/tracker.dart';

final offline = MockClient((_) async => http.Response('', 404));

Meta show({List<int> airYears = const [2020, 2021], String title = 'Cidade Submersa'}) => Meta(
      tmdbId: 1,
      isTv: true,
      title: title,
      originalTitle: 'Sunken City',
      runtime: 50,
      fetchedAt: 1,
      seasons: [
        for (final (i, y) in airYears.indexed)
          Season(i + 1, 'Temporada ${i + 1}', DateTime(y), [
            Episode(1, 'Maré Alta', 48, DateTime(y)),
            Episode(2, 'Episódio 2', null, DateTime(y, 1, 8)),
          ]),
      ],
    );
final movie = Meta(
    tmdbId: 2, isTv: false, title: 'O Farol', originalTitle: 'The Lighthouse', runtime: 110, fetchedAt: 1);

void main() {
  late Directory dir;
  var n = 0;
  setUp(() => dir = Directory.systemTemp.createTempSync('netme_test'));
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // O SQLite pode segurar o arquivo por um instante no Windows.
    }
  });
  Future<Library> open([String? name]) async {
    final id = name ?? 'l${n++}';
    return Library(await Store.open('${dir.path}/$id.db'),
        Covers(Directory('${dir.path}/$id-covers'), client: offline));
  }

  test('início mostra nota média e pior selo entre as temporadas', () async {
    final lib = await open();
    final m = show();
    await lib.rate(m, Rating(m.id, 1, score: 90, seal: Seal.vida));
    await lib.rate(m, Rating(m.id, 2, score: 61, seal: Seal.bom, markers: {Marker.decepcionante}));
    final w = lib.find(m.id)!;
    expect(w.score, 75.5);
    expect(w.worstSeal, Seal.bom);
    expect(w.markers, {Marker.decepcionante});
  });

  test('situação acompanha os episódios e a lista de desejos', () async {
    final lib = await open();
    final m = show();
    await lib.edit(m, (e) => e.copyWith(wish: true));
    expect(lib.find(m.id)!.status, Status.querVer);
    await lib.watch(m, [(1, 1)], DateTime(2026, 1, 1));
    expect(lib.find(m.id)!.status, Status.assistindo);
    expect(lib.find(m.id)!.next?.$2.number, 2);
    await lib.watch(m, [(1, 2), (2, 1), (2, 2)], null);
    expect(lib.find(m.id)!.status, Status.visto);
  });

  test('dados sobrevivem a fechar e abrir', () async {
    final a = await open('x');
    await a.rate(movie, Rating(movie.id, 0, score: 77));
    await a.store.close();
    expect((await open('x')).find(movie.id)!.score, 77);
  });

  test('relatório soma tempo, repetições e ignora registros sem data', () async {
    final lib = await open();
    final m = show();
    await lib.watch(movie, [(0, 0)], null);
    await lib.watch(movie, [(0, 0)], DateTime(2026, 3, 10, 21));
    await lib.watch(m, [(1, 1), (1, 2)], DateTime(2026, 3, 11, 21));
    await lib.watch(m, [(1, 1)], DateTime(2026, 4, 1));
    await lib.rate(m, Rating(m.id, 1, score: 95));
    final s = Stats.of(lib.titles, Period.of(PeriodKind.mes, DateTime(2026, 3, 15)));
    expect(s.minutes, 110 + 48 + 50);
    expect((s.movies, s.episodes, s.rewatches), (1, 2, 1));
    expect(s.longestStreak, 2);
    expect(s.buckets.length, 31);
    expect(s.buckets[9], 110);
    expect(s.favorites.first.title.id, m.id);
    final year = Stats.of(lib.titles, Period.of(PeriodKind.ano, DateTime(2026)));
    expect(year.rewatches, 2);
    expect(year.buckets[3], 48);
  });

  test('semana começa na segunda e atravessa o mês', () {
    final p = Period.of(PeriodKind.semana, DateTime(2026, 3, 1)); // domingo
    expect(p.start, DateTime(2026, 2, 23));
    expect(p.end, DateTime(2026, 3, 2));
    expect(p.following.start, DateTime(2026, 3, 2));
    expect(p.previous.start, DateTime(2026, 2, 16));
  });

  test('avisa de temporada nova só para quem terminou a anterior', () async {
    final lib = await open();
    final now = DateTime.now();
    Meta with3(DateTime air) => Meta(
        tmdbId: 1, isTv: true, title: 'A', originalTitle: 'A', fetchedAt: 1,
        seasons: [...show().seasons, Season(3, '', air, [Episode(1, '', 40, air)])]);
    final m = with3(now);
    await lib.watch(m, [(1, 1), (1, 2), (2, 1)], now);
    expect(seasonAlerts(lib.titles, now), isEmpty);
    await lib.watch(m, [(2, 2)], now);
    expect(seasonAlerts(lib.titles, now).single.released, isTrue);
    final future = with3(now.add(const Duration(days: 30)));
    await lib.store.put('meta', m.id, future.toJson());
    expect(seasonAlerts(lib.titles, now).single.released, isFalse);
    await lib.edit(m, (e) => e.copyWith(dropped: true));
    expect(seasonAlerts(lib.titles, now), isEmpty);
  });

  test('exporta e importa sem levar senha nem chaves', () async {
    final a = await open(), b = await open();
    await a.store.setLocal('tmdbKey', 'segredo-tmdb');
    await a.store.setLocal('syncKey', 'segredo-conta');
    await a.watch(movie, [(0, 0)], DateTime(2026, 1, 2));
    a.covers.file(movie.id)
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);
    final bytes = await Backup.export(a);
    expect(await Backup.import(b, bytes), greaterThan(0));
    expect(b.find(movie.id)!.watches.length, 1);
    expect(b.covers.file(movie.id).readAsBytesSync(), [1, 2, 3]);
    expect(b.tmdbKey, isEmpty);
    expect(await Backup.import(b, bytes), 0);
    expect(() => Backup.import(b, utf8.encode('lixo')), throwsFormatException);
  });

  test('capa que falhou sem rede é baixada quando a internet volta', () async {
    var up = false;
    final store = await Store.open('${dir.path}/rede.db');
    final lib = Library(store, Covers(Directory('${dir.path}/rede'), client: MockClient((_) async {
      if (!up) throw const SocketException('sem rede');
      return http.Response.bytes([5], 200);
    })));
    final m = Meta(
        tmdbId: 3, isTv: false, title: 'C', originalTitle: 'C', poster: '/c.jpg', fetchedAt: 1);
    await lib.edit(m, (e) => e.copyWith(wish: true));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(lib.covers.has(m.id), isFalse);
    up = true;
    var told = 0;
    lib.addListener(() => told++);
    await lib.refresh(); // mesmo sem chave do TMDB
    expect(lib.covers.has(m.id), isTrue);
    expect(told, greaterThan(0));
  });

  test('nome da capa nunca sai da pasta', () {
    final c = Covers(Directory('${dir.path}/capas'));
    expect(c.file('../../fora').parent.path, c.dir.path);
  });

  group('sincronização', () {
    late String key, wrong;
    setUpAll(() async {
      key = await deriveKey('Ana', 'senha-longa');
      wrong = await deriveKey('Ana', 'outra-senha');
    });
    Future<SyncService> service(Library l, String k) async {
      await l.store.setLocal('syncKey', k);
      final s = SyncService(l.store, deviceName: 'teste', discoveryPort: 0);
      await s.start();
      addTearDown(s.stop);
      return s;
    }

    test('usuário ignora maiúsculas e senha muda a chave', () async {
      expect(await deriveKey(' ana ', 'senha-longa'), key);
      expect(wrong, isNot(key));
    });

    test('dois aparelhos ficam iguais, com exclusões e a edição mais nova', () async {
      final a = await open(), b = await open();
      await a.store.setLocal('tmdbKey', 'chave');
      await a.watch(movie, [(0, 0)], DateTime(2026, 1, 1));
      await b.rate(show(), Rating('tv:1', 1, score: 50));
      final sa = await service(a, key), sb = await service(b, key);
      await sa.syncWith('127.0.0.1', sb.port!);
      expect(a.find('tv:1')!.score, 50);
      expect(b.find(movie.id)!.watches.length, 1);
      expect(b.tmdbKey, 'chave');

      await b.rate(show(), Rating('tv:1', 1, score: 88));
      await a.unwatch(a.find(movie.id)!.watches);
      await sb.syncWith('127.0.0.1', sa.port!);
      expect(a.find('tv:1')!.score, 88);
      expect(b.find(movie.id)!.watches, isEmpty);
      await sa.syncWith('127.0.0.1', sb.port!);
      expect(sa.message, 'Tudo em dia.');
    });

    test('capas vão nos dois sentidos, sem internet', () async {
      final a = await open(), b = await open();
      final old = DateTime(2026, 11, 3, 10);
      // Mais de um lote de A para B e uma de B para A.
      Meta film(int id) => Meta(
          tmdbId: id, isTv: false, title: 'F$id', originalTitle: 'F$id', poster: '/x', fetchedAt: 1);
      for (var i = 100; i < 145; i++) {
        await a.edit(film(i), (e) => e.copyWith(wish: true));
        await a.covers.save('movie:$i', [i, 1, 2], old);
      }
      await b.edit(film(7), (e) => e.copyWith(wish: true));
      await b.covers.save('movie:7', [7], old);
      final s = <SyncService>[];
      for (final l in [a, b]) {
        await l.store.setLocal('syncKey', key);
        s.add(SyncService(l.store, covers: l.covers, discoveryPort: 0));
        await s.last.start();
        addTearDown(s.last.stop);
      }
      await s[1].syncWith('127.0.0.1', s[0].port!);
      for (var i = 100; i < 145; i++) {
        expect(b.covers.file('movie:$i').readAsBytesSync(), [i, 1, 2]);
      }
      expect(a.covers.file('movie:7').readAsBytesSync(), [7]);
      expect(b.covers.file('movie:100').lastModifiedSync(), old); // mantém a idade real
      expect(s[1].message, contains('Capas trocadas: 46'));
      await s[0].syncWith('127.0.0.1', s[1].port!);
      expect(s[0].message, 'Tudo em dia.');
    });

    test('aparelhos se acham sozinhos na rede e sincronizam', () async {
      final a = await open(), b = await open();
      await a.watch(movie, [(0, 0)], DateTime(2026, 1, 1));
      final services = <SyncService>[];
      for (final l in [a, b]) {
        await l.store.setLocal('syncKey', key);
        services.add(SyncService(l.store, deviceName: 'teste', discoveryPort: 47899));
        await services.last.start();
        addTearDown(services.last.stop);
      }
      for (var i = 0; i < 50 && b.titles.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(services.first.peers.length, 1);
      expect(b.find(movie.id)!.watches.length, 1);
    });

    test('senha diferente é recusada e nada passa', () async {
      final a = await open(), b = await open();
      await a.watch(movie, [(0, 0)], DateTime(2026, 1, 1));
      final sa = await service(a, wrong), sb = await service(b, key);
      await expectLater(sa.syncWith('127.0.0.1', sb.port!), throwsA(isA<SyncException>()));
      expect(b.titles, isEmpty);
    });
  });

  group('detecção', () {
    test('entende os formatos comuns de temporada e episódio', () {
      for (final t in ['Cidade Submersa T2:E5', 'Cidade Submersa S02E05', 'Cidade Submersa 2x05',
          'Cidade Submersa: Temporada 2 Episódio 5', 'Cidade.Submersa.S02E05.1080p.WEB-DL.mkv']) {
        final p = parseTexts([t]);
        expect((p.season, p.episode), (2, 5), reason: t);
        expect(p.names, contains('cidade submersa'), reason: t);
      }
    });

    test('acha pelo título em português, original ou nome do episódio', () async {
      final lib = await open();
      await lib.ensure(show());
      await lib.ensure(movie);
      expect(matchLibrary(lib.titles, ['the lighthouse'])!.title.id, movie.id);
      expect(matchLibrary(lib.titles, ['Sunken City', 'S1:E2'])!.title.id, 'tv:1');
      final byName = matchLibrary(lib.titles, ['Maré alta', 'Cidade Submersa'])!;
      expect((byName.season, byName.episode), (1, 1));
      expect(matchLibrary(lib.titles, ['Cidade Submersa'])!.complete, isFalse);
      expect(matchLibrary(lib.titles, ['Outra coisa']), isNull);
    });

    test('Windows: só passa streaming e player de vídeo', () {
      Map win(String p, String t) => {'process': p, 'title': t};
      Map media(String app, String t, {bool playing = true}) =>
          {'app': app, 'title': t, 'artist': '', 'album': '', 'playing': playing};
      final netflix = win('chrome.exe', 'Netflix - Google Chrome');
      expect(interpretWindows([media('Chrome', 'Netflix')], [netflix]).single.texts, isEmpty);
      expect(interpretWindows([media('Chrome', 'O Farol')], [netflix]).single.texts, ['O Farol']);
      expect(interpretWindows([media('Chrome', 'O Farol', playing: false)], [netflix]), isEmpty);
      expect(
          interpretWindows([media('Chrome', 'Música - YouTube')],
              [win('chrome.exe', 'Música - YouTube - Google Chrome')]),
          isEmpty);
      expect(
          interpretWindows([media('Chrome', 'Música')],
              [win('chrome.exe', 'Prime Video: O Farol - Google Chrome')]),
          isEmpty);
      expect(interpretWindows([media('Spotify.exe', 'Canção')], []), isEmpty);
      expect(
          interpretWindows([], [win('vlc.exe', 'O.Farol.2019.mkv - Reprodutor de Mídias VLC')])
              .single.service,
          'Arquivo pessoal');
    });

    test('registra sozinho quando tem certeza e pergunta na dúvida', () async {
      final lib = await open();
      await lib.ensure(movie);
      final t = Tracker(lib);
      final at = DateTime(2026, 5, 1, 20);
      await t.record(const Playing('Netflix', ['O Farol']), at, 100);
      expect(lib.find(movie.id)!.watches.single.minutes, 100);
      expect(lib.pending, isEmpty);
      await t.record(const Playing('Netflix', ['O Farol']), at, 20);
      await t.record(const Playing('Netflix', []), at, 45);
      await t.record(const Playing('Netflix', ['O Farol']), at, 2);
      expect(lib.find(movie.id)!.watches.length, 1);
      expect(lib.pending.length, 2);
    });

    test('conta só o tempo tocando, sem pausas nem PC dormindo', () async {
      final lib = await open();
      final t = Tracker(lib);
      const p = Playing('Netflix', ['X']);
      var at = DateTime(2026, 5, 1, 20);
      for (var i = 0; i <= 40; i++) {
        await t.observe([p], at);
        at = at.add(const Duration(seconds: 15));
      }
      at = at.add(const Duration(minutes: 5));
      await t.observe([p], at);
      await t.observe([], at.add(const Duration(hours: 3)));
      expect(lib.pending.single.minutes, 10);
    });
  });

  group('TMDB', () {
    http.Response ok(Object j) => http.Response.bytes(utf8.encode(jsonEncode(j)), 200);

    test('detalhes trazem episódios, duração e serviços do Brasil', () async {
      final calls = <Uri>[];
      final api = Tmdb('chave', client: MockClient((r) async {
        calls.add(r.url);
        final append = r.url.queryParameters['append_to_response']!;
        return ok({
          'id': 9, 'name': 'Série', 'original_name': 'シリーズ', 'first_air_date': '2020-01-01',
          'genres': [{'id': 10764, 'name': 'Reality'}], 'status': 'Ended', 'episode_run_time': <int>[],
          'seasons': [for (var i = 1; i <= 25; i++) {'season_number': i, 'name': 'T$i', 'air_date': null}],
          'watch/providers': {'results': {'BR': {'flatrate': [{'provider_name': 'Netflix'}]}, 'US': {'buy': [{'provider_name': 'X'}]}}},
          for (final a in append.split(',').where((a) => a.startsWith('season/')))
            a: {'episodes': [
              {'episode_number': 1, 'name': 'Um', 'runtime': 40, 'air_date': '2020-01-01'},
              {'episode_number': 2, 'name': 'Dois', 'runtime': null, 'air_date': ''},
            ]},
        });
      }));
      final m = await api.details(true, 9);
      expect(calls.length, 3); // básico + 20 temporadas + 5
      expect(calls.first.queryParameters['language'], 'pt-BR');
      expect(m.seasons.length, 25);
      expect(m.minutesFor(25, 1), 40);
      expect(m.minutesFor(25, 2), 40); // sem duração, usa a típica
      expect(m.providers, {'assinatura': ['Netflix']});
      expect(m.category, Category.reality);
      expect(Meta.fromJson(jsonDecode(jsonEncode(m)) as Map).toJson(), m.toJson());
    });

    test('busca ignora pessoas e explica chave recusada', () async {
      final api = Tmdb('k', client: MockClient((r) async => ok({'results': [
            {'media_type': 'person', 'id': 1, 'name': 'Alguém'},
            {'media_type': 'movie', 'id': 2, 'title': 'O Farol', 'original_title': 'The Lighthouse', 'release_date': ''},
          ]})));
      expect((await api.search('farol')).single.originalTitle, 'The Lighthouse');
      final bad = Tmdb('k', client: MockClient((_) async => http.Response('{}', 401)));
      await expectLater(bad.search('x'),
          throwsA(isA<ApiException>().having((e) => e.message, 'mensagem', contains('chave'))));
    });

    test('catálogo aceita o id no formato movie/123', () async {
      final api = Catalog('k', client: MockClient((r) async {
        expect(r.headers['X-API-Key'], 'k');
        expect(r.url.queryParameters['country'], 'br');
        return ok({
          'changes': [{'showId': '7', 'showType': 'series', 'service': {'id': 'netflix', 'name': 'Netflix'}, 'timestamp': 1767225600}],
          'shows': {'7': {'title': 'A', 'originalTitle': 'B', 'tmdbId': 'tv/55'}},
        });
      }));
      final c = (await api.changes('new', ['netflix'])).single;
      expect((c.tmdbId, c.isTv, c.service), (55, true, 'Netflix'));
    });
  });
}
