import 'dart:convert';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:uuid/uuid.dart';

import 'covers.dart';
import 'models.dart';
import 'store.dart';
import 'tmdb.dart';

enum Status {
  querVer('Quero ver'),
  assistindo('Assistindo'),
  visto('Visto'),
  abandonado('Abandonado'),
  colecao('Na coleção');

  const Status(this.label);
  final String label;
}

/// Um título com tudo que se sabe dele, já calculado.
class Work {
  Work(this.meta, this.entry, this.ratings, this.watches, DateTime now) {
    for (final w in watches) {
      _bySlot.putIfAbsent(w.slot, () => []).add(w);
    }
    if (meta.isTv) {
      final aired = [
        for (final s in meta.regular)
          for (final e in s.aired(now)) (s.number, e),
      ];
      airedCount = aired.length;
      watchedCount = aired.where((x) => timesSeen(x.$1, x.$2.number) > 0).length;
      next = aired.where((x) => timesSeen(x.$1, x.$2.number) == 0).firstOrNull;
    } else {
      airedCount = 1;
      watchedCount = watches.isEmpty ? 0 : 1;
      next = null;
    }
  }

  final Meta meta;
  final Entry entry;

  /// Temporada -> avaliação. Filmes usam a chave 0.
  final Map<int, Rating> ratings;
  final List<Watch> watches;
  final Map<String, List<Watch>> _bySlot = {};
  late final int airedCount;
  late final int watchedCount;

  /// Próximo episódio lançado que você ainda não viu.
  late final (int, Episode)? next;

  String get id => meta.id;
  Category get category => entry.category ?? meta.category;
  List<Watch> seen(int season, int ep) => _bySlot['$season:$ep'] ?? const [];
  int timesSeen(int season, int ep) => seen(season, ep).length;
  bool get finished => airedCount > 0 && watchedCount == airedCount;

  Status get status {
    if (entry.dropped) return Status.abandonado;
    if (watches.isNotEmpty) return finished ? Status.visto : Status.assistindo;
    return entry.wish ? Status.querVer : Status.colecao;
  }

  double? get score {
    final v = [for (final r in ratings.values) if (r.score != null) r.score!];
    return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
  }

  Seal? get worstSeal => ratings.values
      .map((r) => r.seal)
      .nonNulls
      .fold<Seal?>(null, (w, s) => w == null || s.index > w.index ? s : w);

  Set<Marker> get markers => {for (final r in ratings.values) ...r.markers};

  DateTime? get lastWatched => watches
      .map((w) => w.at)
      .nonNulls
      .fold<DateTime?>(null, (m, d) => m == null || d.isAfter(m) ? d : m);

  bool matches(String normalizedQuery) =>
      normalize(meta.title).contains(normalizedQuery) ||
      normalize(meta.originalTitle).contains(normalizedQuery);
}

class Library extends ChangeNotifier {
  Library(this.store, this.covers) {
    store.addListener(_changed);
    covers.addListener(notifyListeners);
  }

  final Store store;
  final Covers covers;
  Map<String, Work>? _cache;

  @override
  void dispose() {
    store.removeListener(_changed);
    covers.removeListener(notifyListeners);
    super.dispose();
  }

  void _changed() {
    _cache = null;
    notifyListeners();
  }

  // ---- Leitura ----

  Map<String, Work> get _titles => _cache ??= _build();

  Map<String, Work> _build() {
    final now = DateTime.now();
    final watches = <String, List<Watch>>{};
    for (final r in store.all('watch')) {
      final w = Watch.fromJson(r.id, r.data);
      watches.putIfAbsent(w.titleId, () => []).add(w);
    }
    final ratings = <String, Map<int, Rating>>{};
    for (final r in store.all('rating')) {
      final x = Rating.fromJson(r.data);
      ratings.putIfAbsent(x.titleId, () => {})[x.season] = x;
    }
    return {
      for (final r in store.all('entry'))
        if (store.get('meta', r.id) case final Rec m)
          r.id: Work(
            Meta.fromJson(m.data),
            Entry.fromJson(r.data),
            ratings[r.id] ?? {},
            (watches[r.id] ?? [])
              ..sort((a, b) => (a.at ?? DateTime(1900)).compareTo(b.at ?? DateTime(1900))),
            now,
          ),
    };
  }

  Iterable<Work> get titles => _titles.values;
  Work? find(String id) => _titles[id];

  List<Detection> get pending => [
        for (final r in store.all('detect')) Detection.fromJson(r.id, r.data),
      ].where((d) => d.status == 'pendente').toList()
        ..sort((a, b) => b.start.compareTo(a.start));

  List<(Work, ProviderEvent)> get providerEvents => [
        for (final r in store.all('event'))
          if (find(r.data['title'] as String) case final Work t)
            (t, ProviderEvent.fromJson(r.data)),
      ]..sort((a, b) => b.$2.at.compareTo(a.$2.at));

  // ---- TMDB ----

  String get tmdbKey => store.local('tmdbKey') ?? '';
  String get catalogKey => store.local('catalogKey') ?? '';
  Tmdb get tmdb {
    if (tmdbKey.isEmpty) {
      throw const ApiException('Cadastre sua chave gratuita do TMDB em Ajustes para buscar títulos.');
    }
    return Tmdb(tmdbKey);
  }

  // ---- Escrita ----

  /// Garante que o título está salvo, com detalhes e capa no aparelho.
  Future<void> ensure(Meta meta) async {
    final has = store.get('entry', meta.id) != null;
    if (!has || (store.get('meta', meta.id)?.data['at'] as int? ?? 0) < meta.fetchedAt) {
      await store.put('meta', meta.id, meta.toJson());
    }
    if (!has) {
      await store.put('entry', meta.id,
          Entry(addedAt: DateTime.now().millisecondsSinceEpoch).toJson());
    }
    // A capa pode chegar depois; não segura a marcação.
    covers.ensure(meta).ignore();
  }

  Future<void> edit(Meta meta, Entry Function(Entry) change) async {
    await ensure(meta);
    final e = Entry.fromJson(store.get('entry', meta.id)!.data);
    await store.put('entry', meta.id, change(e).toJson());
  }

  Future<void> rate(Meta meta, Rating r) async {
    await ensure(meta);
    r.isEmpty
        ? await store.remove('rating', [r.id])
        : await store.put('rating', r.id, r.toJson());
  }

  /// Marca um ou mais episódios. Para filmes, use [(0, 0)].
  Future<void> watch(Meta meta, List<(int, int)> slots, DateTime? at,
      {int? minutes, String? service, bool auto = false}) async {
    await edit(meta, (e) => e.copyWith(wish: false, dropped: false));
    await store.putAll('watch', {
      for (final (s, e) in slots)
        const Uuid().v4(): Watch('', meta.id, s, e, at, minutes ?? meta.minutesFor(s, e),
                service: service, auto: auto)
            .toJson(),
    });
  }

  Future<void> updateWatch(Watch w, {required DateTime? at, required int minutes}) =>
      store.put('watch', w.id, {...w.toJson(), 'at': at?.millisecondsSinceEpoch, 'min': minutes});

  Future<void> unwatch(Iterable<Watch> ws) => store.remove('watch', ws.map((w) => w.id));

  Future<void> delete(Work t) async {
    await store.remove('watch', t.watches.map((w) => w.id));
    await store.remove('rating', t.ratings.values.map((r) => r.id));
    await store.remove('event', [
      for (final r in store.all('event')) if (r.data['title'] == t.id) r.id,
    ]);
    await store.remove('entry', [t.id]);
    await store.remove('meta', [t.id]);
    await covers.remove(t.meta);
  }

  Future<void> resolve(Detection d, String status) =>
      store.put('detect', d.id, {...d.toJson(), 'status': status});

  /// Atualiza os dados públicos antigos e registra entradas e saídas.
  /// Também cumpre a regra do TMDB de não guardar nada por mais de 6 meses.
  Future<void> refresh({bool force = false, int limit = 60}) async {
    await ensureCovers();
    if (tmdbKey.isEmpty) return;
    final now = DateTime.now();
    bool stale(Work t) {
      final age = now.difference(DateTime.fromMillisecondsSinceEpoch(t.meta.fetchedAt));
      return force || age > Duration(hours: t.meta.isTv && !t.meta.ended ? 20 : 24 * 7);
    }

    final due = titles.where(stale).toList()
      ..sort((a, b) => a.meta.fetchedAt.compareTo(b.meta.fetchedAt));
    for (final t in due.take(limit)) {
      try {
        final fresh = await tmdb.details(t.meta.isTv, t.meta.tmdbId);
        if (find(t.id) == null) continue; // excluído enquanto buscava
        await store.put('meta', t.id, fresh.toJson());
        if (t.meta.fetchedAt > 0) await _recordChanges(t.meta, fresh, now);
        await covers.ensure(fresh);
      } on ApiException {
        return; // sem rede ou limite: tenta na próxima
      }
    }
  }

  Future<void> ensureCovers() => covers.ensureAll(titles.map((t) => t.meta));

  Future<void> _recordChanges(Meta old, Meta fresh, DateTime now) async {
    final day = now.toIso8601String().substring(0, 10);
    final events = <String, Map<String, dynamic>>{};
    void add(String service, bool entered) =>
        events['${old.id}:$service:${entered ? 'in' : 'out'}:$day'] =
            ProviderEvent(old.id, service, entered, now).toJson();
    fresh.included.difference(old.included).forEach((s) => add(s, true));
    old.included.difference(fresh.included).forEach((s) => add(s, false));
    if (events.isNotEmpty) await store.putAll('event', events);
  }

  /// Entradas e saídas do catálogo geral. Guarda por 12h para poupar a cota.
  Future<List<CatalogChange>> catalog(String type, Set<String> services,
      {bool force = false}) async {
    final slot = 'catalog:$type:${(services.toList()..sort()).join(',')}';
    final saved = store.local(slot);
    if (saved != null && !force) {
      final j = jsonDecode(saved) as Map;
      if (DateTime.now().millisecondsSinceEpoch - (j['at'] as int) < 12 * 3600 * 1000) {
        return [for (final c in j['items'] as List) CatalogChange.fromJson(c as Map)];
      }
    }
    final raw = await Catalog(catalogKey).changes(type, services);
    // Essa API não responde em português; o TMDB completa título e capa.
    final items = await Future.wait(raw.map((c) async {
      if (c.tmdbId == null || tmdbKey.isEmpty) return c;
      try {
        return c.localized(await tmdb.brief(c.isTv, c.tmdbId!));
      } on ApiException {
        return c;
      }
    }));
    await store.setLocal(
        slot,
        jsonEncode({
          'at': DateTime.now().millisecondsSinceEpoch,
          'items': [for (final c in items) c.toJson()],
        }));
    return items;
  }
}
