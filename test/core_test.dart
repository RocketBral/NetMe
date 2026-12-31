import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:netme/core/alerts.dart';
import 'package:netme/core/backup.dart';
import 'package:netme/core/brands.dart';
import 'package:netme/core/covers.dart';
import 'package:netme/core/library.dart';
import 'package:netme/core/locks.dart';
import 'package:netme/core/models.dart';
import 'package:netme/core/session.dart';
import 'package:netme/core/shelves.dart';
import 'package:netme/core/stats.dart';
import 'package:netme/core/store.dart';
import 'package:netme/core/sync.dart';
import 'package:netme/core/tmdb.dart';
import 'package:netme/core/tracker.dart';
import 'package:netme/core/version.dart';
import 'package:netme/ui/home_tab.dart';
import 'package:netme/ui/profiles.dart';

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

  test('a retrospectiva aparece de 15 de dezembro a 5 de janeiro', () {
    expect([
      for (final d in [
        DateTime(2026, 12, 14, 23, 59),
        DateTime(2026, 12, 15),
        DateTime(2026, 12, 31, 23, 59),
        DateTime(2027),
        DateTime(2027, 1, 5, 23, 59),
        DateTime(2027, 1, 6),
      ])
        recapYear(d),
    ], [null, 2026, 2026, 2026, 2026, null]);
  });

  test('Novidades só existe com a chave do catálogo', () async {
    final lib = await open();
    await lib.store.setLocal('startTab:${lib.profile.id}', 'novidades');
    expect(HomeTab.shown(lib), isNot(contains(HomeTab.novidades)));
    expect(HomeTab.of(lib), HomeTab.inicio);
    await lib.store.setLocal('catalogKey', 'x');
    expect(HomeTab.shown(lib), contains(HomeTab.novidades));
    expect(HomeTab.of(lib), HomeTab.novidades);
    await lib.store.close();
  });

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

  test('sem guardar capas, nada fica no aparelho', () async {
    var asked = 0;
    final covers = Covers(Directory('${dir.path}/sem'), client: MockClient((_) async {
      asked++;
      return http.Response.bytes(List.filled(2000, 7), 200);
    }));
    final lib = Library(await Store.open('${dir.path}/sem.db'), covers);
    final m = Meta(tmdbId: 9, isTv: false, title: 'A', originalTitle: 'A', fetchedAt: 1, poster: '/a.jpg');
    await lib.store.setLocal('keepCovers', '0');
    await lib.edit(m, (e) => e.copyWith(wish: true));
    await lib.ensureCovers();
    expect((asked, covers.size), (0, 0));
    await lib.store.setLocal('keepCovers', null);
    await lib.ensureCovers();
    expect(covers.size, 2000);
    await covers.clear();
    expect(covers.size, 0);
  });

  test('apagar tudo deixa o app como novo', () async {
    final lib = await open();
    await lib.watch(movie, [(0, 0)], DateTime(2026));
    await lib.store.setLocal('theme', 'dark');
    await lib.wipe();
    expect((lib.titles.length, lib.store.local('theme'), lib.profiles.length), (0, null, 1));
    // E continua funcionando.
    await lib.watch(movie, [(0, 0)], DateTime(2026));
    expect(lib.titles, hasLength(1));
  });

  test('selo automático: no episódio, e na obra só se foi toda detectada', () async {
    final lib = await open();
    final m = show(airYears: const [2020]);
    await lib.watch(m, [(1, 1)], DateTime(2026), auto: true);
    expect((lib.find(m.id)!.autoSeen(1, 1), lib.find(m.id)!.allAuto), (true, false));
    await lib.watch(m, [(1, 2)], DateTime(2026));
    expect((lib.find(m.id)!.autoSeen(1, 2), lib.find(m.id)!.allAuto), (false, false));
    await lib.watch(m, [(1, 2)], DateTime(2026, 2), auto: true);
    expect(lib.find(m.id)!.allAuto, isTrue);
  });

  test('nome da capa nunca sai da pasta', () {
    final c = Covers(Directory('${dir.path}/capas'));
    expect(c.file('../../fora').parent.path, c.dir.path);
  });

  group('perfis e ocultos', () {
    Meta film(int id, [Map<String, List<String>> prov = const {}]) => Meta(
        tmdbId: id, isTv: false, title: 'Filme $id', originalTitle: 'Film $id', runtime: 100,
        providers: prov, fetchedAt: 1);
    Future<Library> open(String n) async => Library(await Store.open('${dir.path}/$n.db'),
        Covers(Directory('${dir.path}/$n'), client: MockClient((_) async => http.Response('', 404))));

    test('cada perfil tem a própria lista e excluir um não afeta o outro', () async {
      final lib = await open('perfis');
      final at = DateTime(2026, 12, 1, 20);
      await lib.watch(film(1), [(0, 0)], at);
      await lib.rate(film(1), Rating('movie:1', 0, score: 90));
      final bia = await lib.saveProfile(null, 'Bia', 2);
      await lib.useProfile(bia);
      expect(lib.titles, isEmpty);
      await lib.rate(film(1), Rating('movie:1', 0, score: 10));
      await lib.edit(film(2), (e) => e.copyWith(wish: true));
      expect(lib.titles.map((t) => t.id), unorderedEquals(['movie:1', 'movie:2']));
      expect(lib.find('movie:1')!.score, 10);
      await lib.useProfile(Profile.main);
      expect(lib.titles.single.score, 90);
      expect(lib.titles.single.watches.length, 1);
      await lib.deleteProfile(bia);
      expect(lib.profiles.length, 1);
      expect(lib.titles.single.score, 90);
      expect(lib.store.get('meta', 'movie:2'), isNull); // ninguém mais usa
      expect(lib.store.get('meta', 'movie:1'), isNotNull);
    });

    test('oculto só aparece e conta para quem entrou pelo cadeado', () async {
      final lib = await open('ocultos');
      await lib.watch(film(1), [(0, 0)], DateTime.now());
      await lib.edit(film(2), (e) => e.copyWith(wish: true));
      await lib.addDetection(
          Detection('d', 'Netflix', const ['Filme 1'], DateTime.now(), 9));
      expect(visiblePending(lib).length, 1);
      await lib.hide(lib.titles.toList(), true);
      expect(lib.titles, isEmpty);
      expect(lib.wishTitles, isEmpty);
      expect(lib.see('movie:1'), isNull); // na busca, parece não salvo
      expect(visiblePending(lib), isEmpty);
      expect(lib.hiddenTitles.length, 2);

      WidgetsFlutterBinding.ensureInitialized(); // a sessão fecha as telas abertas
      final session = Session(lib);
      await session.enter(Profile.main, vault: true);
      expect(lib.titles.length, 2);
      expect(lib.wishTitles.single.id, 'movie:2');
      expect(lib.see('movie:1')!.watches.length, 1);
      expect(visiblePending(lib).length, 1);
      expect(lib.openTitles, isEmpty); // avisos saem do app: nunca citam ocultos

      session.paused(); // sair do app
      expect(session.entered, isFalse);
      expect(lib.titles, isEmpty);
      session.resumed();
      expect(session.entered, isFalse);
      await session.enter(Profile.main);
      expect(lib.titles, isEmpty);
      session.dispose();
    });

    test('detecção continua registrando o oculto, sem mostrar no acesso normal', () async {
      final lib = await open('detecta');
      await lib.edit(film(1), (e) => e.copyWith(hidden: true));
      await lib.edit(film(3), (e) => e.copyWith(wish: true));
      final tracker = Tracker(lib);
      final at = DateTime(2026, 12, 26, 20);
      await tracker.record(const Playing('Netflix', ['Filme 1']), at, 95); // certeza
      await tracker.record(const Playing('Netflix', ['Filme 1']), at, 10); // dúvida
      await tracker.record(const Playing('Netflix', ['Assistindo Filme 1 agora']), at, 95);
      await tracker.record(const Playing('Netflix', ['Outra coisa']), at, 95);
      expect(lib.titles.map((t) => t.id), ['movie:3']);
      expect(visiblePending(lib).single.texts, ['Outra coisa']);
      lib.revealHidden = true;
      final w = lib.see('movie:1')!;
      expect(w.entry.hidden, isTrue);
      expect(w.watches.single.minutes, 95);
      // Os 10 minutos a mais do mesmo filme fazem parte da mesma sessão.
      expect(visiblePending(lib).length, 2);
    });

    test('no acesso normal, mexer num oculto completa o registro sem apagar', () async {
      final lib = await open('completa');
      await lib.rate(film(1), Rating('movie:1', 0, score: 90, comment: 'bom'));
      await lib.edit(film(1), (e) => e.copyWith(hidden: true));
      await lib.rate(film(1), Rating('movie:1', 0, seal: Seal.boa));
      await lib.rate(film(1), const Rating('movie:1', 0));
      await lib.watch(film(1), [(0, 0)], DateTime.now());
      expect(lib.titles, isEmpty);
      final w = lib.find('movie:1')!;
      expect(w.entry.hidden, isTrue);
      expect((w.score, w.worstSeal, w.ratings[0]!.comment), (90, Seal.boa, 'bom'));
      expect(w.watches.length, 1);
    });

    test('cor do perfil é guardada, e perfil antigo segue sem cor', () async {
      final lib = await open('cor');
      final id = await lib.saveProfile(null, 'Bia', 11, 0xFF1B5E20);
      expect(lib.profiles.last.color, 0xFF1B5E20);
      await lib.store.put('profile', id, {'name': 'Bia', 'avatar': 3});
      expect(lib.profiles.last.color, isNull);
      expect(avatars.length, 12);
      expect(avatarColors.length, 15);
    });

    test('senhas: diferentes entre si, com espera após erros e fora do backup', () async {
      final lib = await open('senhas');
      final locks = lib.locks;
      await locks.set(Profile.main, '1234', pin: true, bio: false);
      await expectLater(locks.set(lib.vaultId, '1234', pin: false, bio: false),
          throwsA(isA<LockException>()));
      await lib.store.setLocal('user', 'eu');
      await lib.store.setLocal('syncKey', await deriveKey('eu', 'conta-longa'));
      await expectLater(locks.set(lib.vaultId, 'conta-longa', pin: false, bio: false),
          throwsA(isA<LockException>()));
      await locks.set(lib.vaultId, 'segredo', pin: false, bio: false);
      expect(await locks.verify(lib.vaultId, 'segredo'), isTrue);
      for (var i = 0; i < 5; i++) {
        expect(await locks.verify(Profile.main, '0000'), isFalse);
      }
      await expectLater(locks.verify(Profile.main, '1234'), throwsA(isA<LockException>()));
      final other = await open('senhas2');
      await Backup.import(other, await Backup.export(lib));
      expect(other.store.all('lock'), isEmpty);
    });

    test('serviços: junta nomes, etiqueta só o que é pago à parte', () {
      final o = offersOf(film(1, {
        'assinatura': ['Netflix', 'Netflix Standard with Ads', 'Amazon Prime Video'],
        'aluguel': ['Apple TV', 'Google Play Movies', 'Amazon Video'],
        'compra': ['Apple TV', 'Claro video'],
      }));
      expect({for (final x in o) x.name: x.tag}, {
        'Netflix': null,
        'Prime Video': null,
        'Apple TV': r'$$$',
        'Google Play': 'ALUGUEL',
        'Claro tv+': 'COMPRA',
      });
    });

    test('blocos mudam com a entrada, mas não perdem título', () async {
      final lib = await open('blocos');
      for (var i = 1; i <= 9; i++) {
        await lib.edit(film(i, {i.isEven ? 'assinatura' : 'aluguel': [i % 4 == 0 ? 'Netflix' : 'Disney Plus']}),
            (e) => e.copyWith(wish: i < 7, owned: i == 7, dropped: i == 8));
      }
      Set<String> ids(List<Shelf> s) => {for (final x in s) for (final w in x.items) w.id};
      final orders = <String>{};
      for (var seed = 0; seed < 20; seed++) {
        final s = homeShelves(lib.titles, seed);
        expect(ids(s).length, 9);
        expect(s.map((x) => x.name).toSet().length, s.length);
        orders.add(s.map((x) => x.name).join());
      }
      expect(orders.length, greaterThan(5));
      expect(homeShelves(lib.titles, 3).map((s) => s.name),
          homeShelves(lib.titles, 3).map((s) => s.name));
      expect(ids(wishShelves(lib.wishTitles)).length, 6);
    });

    test('concluídos: obra vista, temporada inteira e blocos', () async {
      final lib = await open('concluidos');
      Meta show(int id, List<List<DateTime?>> seasons) => Meta(
          tmdbId: id, isTv: true, title: 'S$id', originalTitle: 'S$id', fetchedAt: 1, seasons: [
        for (final (i, eps) in seasons.indexed)
          Season(i + 1, '', DateTime(2020), [
            for (final (j, d) in eps.indexed) Episode(j + 1, '', 40, d),
          ]),
      ]);
      final old = DateTime(2020), ahead = DateTime.now().add(const Duration(days: 9));
      final open1 = show(1, [[old, old], [old, old]]); // só a primeira temporada
      final airing = show(2, [[old, ahead]]); // em dia, mas ainda saindo
      final whole = show(3, [[old]]);
      await lib.watch(open1, [(1, 1), (1, 2), (2, 1)], DateTime(2025, 5));
      await lib.watch(airing, [(1, 1)], DateTime(2025, 5));
      await lib.watch(whole, [(1, 1)], DateTime(2024, 5));
      await lib.watch(film(4, {}), [(0, 0)], null);
      await lib.watch(film(5, {}), [(0, 0)], DateTime(2025, 6));
      await lib.edit(film(5, {}), (e) => e.copyWith(dropped: true));
      await lib.edit(film(6, {}), (e) => e.copyWith(wish: true));
      expect(lib.find('tv:1')!.doneSeasons, [1]);
      final done = lib.titles.where((w) => w.completed).toList();
      expect({for (final w in done) w.id}, {'tv:1', 'tv:3', 'movie:4'});
      final s = {for (final x in finishedShelves(done)) x.name: [for (final w in x.items) w.id]};
      expect(s['Séries'], ['tv:1', 'tv:3']);
      expect(s['Filmes'], ['movie:4']);
      expect(s['Temporadas concluídas'], ['tv:1']);
      expect(s['Vistos em 2024'], ['tv:3']);
      expect(s['Sem data'], ['movie:4']);
      expect(finishedShelves(done, Category.filme).map((x) => x.name), ['Sem data']);
      // "Ver novamente": só às vezes, e nada recente nem do que não gostou.
      await lib.watch(film(7, {}), [(0, 0)], DateTime.now());
      await lib.watch(film(8, {}), [(0, 0)], DateTime(2023));
      await lib.rate(film(8, {}), const Rating('movie:8', 0, seal: Seal.ruim));
      final seen = [
        for (var i = 0; i < 40; i++)
          homeShelves(lib.titles, i).where((x) => x.name == 'Ver novamente').firstOrNull,
      ];
      expect(seen.nonNulls.length, inInclusiveRange(8, 32));
      expect({for (final w in seen.nonNulls.first.items) w.id}, {'tv:3', 'movie:4'});
    });

    test('versão do Sobre é a do pubspec', () {
      expect(File('pubspec.yaml').readAsStringSync(), contains('version: $appVersion+'));
    });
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
      expect(lib.pending.length, 1); // só a sessão sem título
      await t.record(const Playing('Netflix', ['O Farol']), at.add(const Duration(days: 3)), 20);
      expect(lib.pending.length, 2); // outro dia: é uma sessão nova
    });

    // Textos reais do app da Netflix em um tablet: ele não diz o nome da série.
    const netflix = ['Mais Nunca é Demais', 'T1:E7 - Mais Nunca é Demais'];
    Meta series(int id, String title, String seventh) => Meta(
          tmdbId: id, isTv: true, title: title, originalTitle: title, runtime: 50, fetchedAt: 1,
          seasons: [
            Season(1, 'Temporada 1', DateTime(2020), [
              for (var e = 1; e <= 8; e++)
                Episode(e, e == 7 ? seventh : 'Episódio $e', 50, DateTime(2020)),
            ]),
          ],
        );

    test('Netflix sem o nome da série: acha pelo nome do episódio', () async {
      final lib = await open();
      await lib.ensure(series(1, 'Uma Série', 'Mais nunca é demais'));
      await lib.ensure(series(2, 'Outra Série', 'Fim'));
      final m = matchLibrary(lib.titles, netflix)!;
      expect((m.title.id, m.season, m.episode), ('tv:1', 1, 7));
      expect(textsLabel(netflix), 'Mais Nunca é Demais · T1 E7');
      await Tracker(lib).record(const Playing('Netflix', netflix), DateTime(2026, 12, 26, 20), 45);
      expect(lib.find('tv:1')!.timesSeen(1, 7), 1);
      expect(lib.pending, isEmpty);
      // Duas séries com o mesmo nome de episódio: não chuta.
      await lib.ensure(series(3, 'Terceira', 'Mais Nunca é Demais'));
      expect(matchLibrary(lib.titles, netflix), isNull);
    });

    test('uma série com o nome do episódio não engana', () async {
      final lib = await open();
      await lib.ensure(series(4, 'Mais Nunca é Demais', 'Fim'));
      expect(matchLibrary(lib.titles, netflix), isNull);
    });

    test('o nome da série manda, mesmo com episódio de nome igual ou genérico', () async {
      final lib = await open();
      final at = DateTime(2026, 12, 26, 20);
      await lib.watch(series(1, 'Uma Série', 'Fim'), [(1, 6)], at, minutes: 50, service: 'Netflix');
      expect(matchLibrary(lib.titles, ['Outra', 'T1:E7 - Fim']), isNull);
      expect(suggest(lib, Detection('', 'Netflix', const ['Outra', 'T1:E7 - Fim'], at, 40)), isNull);
      await lib.ensure(series(2, 'Mais Uma', 'Capítulo 7'));
      expect(matchLibrary(lib.titles, ['T1:E7 - Capítulo 7']), isNull);
    });

    test('sugere a série em que você está, sem marcar sozinho', () async {
      final lib = await open();
      final at = DateTime(2026, 12, 26, 20);
      await lib.watch(series(1, 'Uma Série', 'Outro nome'), [(1, 6)], at,
          minutes: 50, service: 'Netflix');
      await Tracker(lib)
          .record(const Playing('Netflix', netflix), at.add(const Duration(hours: 1)), 45);
      final d = lib.pending.single;
      final m = suggest(lib, d)!;
      expect((m.title.id, m.season, m.episode), ('tv:1', 1, 7));
      expect(lib.find('tv:1')!.timesSeen(1, 7), 0);
      expect(suggest(lib, Detection('', 'Disney+', d.texts, d.start, 45)), isNull);
    });

    test('sem o nome da série, mostra o do episódio e sugere as que você vê', () async {
      final lib = await open();
      final m = show();
      await lib.watch(m, [(1, 1)], DateTime(2026));
      const texts = ['T1:E2 Game Over'];
      expect(episodeLabel(texts), 'T1 E2 · Game Over');
      final d = Detection('d', 'Netflix', texts, DateTime(2026), 52);
      expect(candidates(lib, d).map((t) => t.id), [m.id]);
    });

    test('pausar e voltar soma os pedaços até marcar como visto', () async {
      final lib = await open();
      await lib.ensure(series(1, 'Uma Série', 'Mais Nunca é Demais'));
      final t = Tracker(lib);
      final at = DateTime(2026, 12, 26, 20);
      await t.record(const Playing('Netflix', netflix), at, 20);
      expect(lib.pending.single.minutes, 20);
      await t.record(const Playing('Netflix', netflix), at.add(const Duration(hours: 1)), 3);
      expect(lib.pending.single.minutes, 23);
      await t.record(const Playing('Netflix', netflix), at.add(const Duration(hours: 2)), 20);
      expect(lib.pending, isEmpty);
      final w = lib.find('tv:1')!.watches.single;
      expect((w.minutes, w.at), (43, at));
      // Os créditos, depois, não viram uma pendência nova.
      await t.record(const Playing('Netflix', netflix), at.add(const Duration(hours: 3)), 6);
      expect(lib.pending, isEmpty);
      expect(lib.find('tv:1')!.timesSeen(1, 7), 1);
    });

    test('identifica pelo TMDB o que não está salvo', () async {
      final lib = await open();
      await lib.store.setLocal('tmdbKey', 'x');
      var online = false;
      final server = MockClient((r) async {
        if (!online) throw http.ClientException('sem internet');
        Object body(Object o) => o;
        final q = r.url.queryParameters['query'];
        final Object out;
        if (r.url.path.endsWith('/search/multi')) {
          out = body({
            'results': [
              if (q == 'cidade submersa')
                {'id': 7, 'media_type': 'tv', 'name': 'Cidade Submersa', 'original_name': 'Sunken City'},
              if (q == 'o farol')
                {'id': 8, 'media_type': 'movie', 'title': 'O Farol', 'original_title': 'The Lighthouse'},
              if (q == 'emma')
                for (final id in [9, 10])
                  {'id': id, 'media_type': 'movie', 'title': 'Emma', 'original_title': 'Emma'},
            ],
          });
        } else if (r.url.path.endsWith('/movie/8')) {
          out = body({'id': 8, 'title': 'O Farol', 'original_title': 'The Lighthouse', 'runtime': 100});
        } else {
          out = body({
            'id': 7, 'name': 'Cidade Submersa', 'original_name': 'Sunken City',
            'seasons': [{'season_number': 1, 'name': 'Temporada 1', 'air_date': '2020-01-01'}],
            'season/1': {
              'episodes': [
                {'episode_number': 2, 'name': 'Maré', 'runtime': 50, 'air_date': '2020-01-01'},
              ],
            },
          });
        }
        return http.Response.bytes(utf8.encode(jsonEncode(out)), 200);
      });
      await http.runWithClient(() async {
        final t = Tracker(lib);
        final at = DateTime(2026, 12, 26, 20);
        await t.record(const Playing('Netflix', ['Cidade Submersa', 'T1:E2 - Maré']), at, 45);
        expect(lib.pending.length, 1); // sem internet, espera
        online = true;
        await t.drain();
        expect(lib.pending, isEmpty);
        expect(lib.find('tv:7')!.timesSeen(1, 2), 1);
        await t.record(const Playing('Prime Video', ['O Farol']), at, 90);
        expect(lib.find('movie:8')!.watches.single.service, 'Prime Video');
        // Dois filmes com o mesmo nome: pergunta.
        await t.record(const Playing('Prime Video', ['Emma']), at, 90);
        expect(lib.pending.single.texts, ['Emma']);
      }, () => server);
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
