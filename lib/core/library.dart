import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:uuid/uuid.dart';

import 'brands.dart';
import 'covers.dart';
import 'lang.dart';
import 'locks.dart';
import 'models.dart';
import 'store.dart';
import 'tmdb.dart';

enum Status {
  querVer('Minha Lista'),
  assistindo('Assistindo'),
  visto('Visto'),
  abandonado('Abandonado'),
  colecao('Na coleção');

  const Status(this._label);
  final String _label;
  String get label => tr(_label);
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
      doneSeasons = [
        for (final s in meta.regular)
          if (s.aired(now).isNotEmpty &&
              (meta.ended || s.aired(now).length == s.episodes.length) &&
              s.aired(now).every((e) => timesSeen(s.number, e.number) > 0))
            s.number,
      ];
    } else {
      airedCount = 1;
      watchedCount = watches.isEmpty ? 0 : 1;
      next = null;
      doneSeasons = const [];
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

  /// Temporadas que já acabaram de sair e você viu inteiras.
  late final List<int> doneSeasons;

  /// Entra nos Concluídos: o filme visto ou a série com ao menos uma temporada
  /// inteira. Continua lá quando sai uma temporada nova.
  bool get completed =>
      meta.isTv ? doneSeasons.isNotEmpty : watches.isNotEmpty && !entry.dropped;

  /// As vezes em que você viu o que está concluído.
  Iterable<Watch> get doneWatches =>
      meta.isTv ? watches.where((w) => doneSeasons.contains(w.season)) : watches;

  /// A última delas. Nulo se você não lembra a data.
  DateTime? get lastDone => _latest(doneWatches);

  String get id => meta.id;
  Category get category => entry.category ?? meta.category;
  List<Watch> seen(int season, int ep) => _bySlot['$season:$ep'] ?? const [];
  int timesSeen(int season, int ep) => seen(season, ep).length;
  bool get finished => airedCount > 0 && watchedCount == airedCount;

  /// O app detectou este filme (0, 0) ou episódio sozinho.
  bool autoSeen(int season, int ep) => seen(season, ep).any((w) => w.auto);

  /// Detectou a obra toda, do primeiro ao último episódio.
  bool get allAuto =>
      finished &&
      (meta.isTv
          ? watches.where((w) => w.season > 0).map((w) => (w.season, w.episode)).toSet().every(
              (x) => autoSeen(x.$1, x.$2))
          : watches.any((w) => w.auto));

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

  DateTime? get lastWatched => _latest(watches);

  static DateTime? _latest(Iterable<Watch> watches) => watches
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
    covers
      ..addListener(notifyListeners)
      ..keep = () => store.local('keepCovers') != '0';
  }

  final Store store;
  final Covers covers;
  late final locks = Locks(store);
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

  // ---- Perfis ----

  late String _profile = store.local('profile') ?? Profile.main;

  List<Profile> get profiles => [
        if (store.get('profile', Profile.main) == null)
          Profile(Profile.main, tr('Perfil 1'), 0),
        for (final r in store.all('profile')) Profile.fromJson(r.id, r.data),
      ]..sort((a, b) => a.id == Profile.main
          ? -1
          : b.id == Profile.main
              ? 1
              : a.name.compareTo(b.name));

  /// Volta ao principal se o perfil em uso foi excluído em outro aparelho.
  Profile get profile {
    final all = profiles;
    return all.where((p) => p.id == _profile).firstOrNull ?? all.first;
  }

  Future<void> useProfile(String id) async {
    _profile = id;
    revealHidden = false;
    _cache = null;
    await store.setLocal('profile', id);
  }

  Future<String> saveProfile(String? id, String name, int avatar, [int? color]) async {
    final key = id ?? const Uuid().v4();
    await store.put('profile', key, Profile(key, name, avatar, color).toJson());
    return key;
  }

  /// Zera o app neste aparelho.
  Future<void> wipe() async {
    _profile = Profile.main;
    _reveal = false;
    await store.wipe();
    await covers.clear();
  }

  Future<void> deleteProfile(String id) async {
    if (id == Profile.main) return;
    for (final kind in ['watch', 'rating', 'event', 'detect', 'entry']) {
      await store.remove(
          kind, [for (final r in store.all(kind)) if (ownerOf(r.id) == id) r.id]);
    }
    await store.remove('lock', [id, Locks.vault(id), 'prefs|$id']);
    await store.remove('profile', [id]);
    for (final k in ['progress', 'links', 'startTab']) {
      await store.setLocal('$k:$id', null);
    }
    await _dropOrphans();
  }

  String _k(String id) => profile.id == Profile.main ? id : '${profile.id}|$id';

  Iterable<Rec> _mine(String kind) {
    final p = profile.id;
    return store.all(kind).where((r) => ownerOf(r.id) == p);
  }

  // ---- Títulos ocultos ----

  bool _reveal = false;

  /// Ligado só quando a entrada no perfil foi pelo cadeado.
  bool get revealHidden => _reveal;
  set revealHidden(bool v) {
    if (_reveal == v) return;
    _reveal = v;
    notifyListeners();
  }

  String get vaultId => Locks.vault(profile.id);
  bool concealedId(String id) => switch (find(id)) {
        final Work t => concealed(t),
        _ => false,
      };
  bool concealed(Work t) => t.entry.hidden && !_reveal;

  /// Há ocultos fora da tela agora.
  bool get concealing => !_reveal && hiddenTitles.isNotEmpty;

  // ---- Leitura ----

  Map<String, Work> get _titles => _cache ??= _build();

  Map<String, Work> _build() {
    final now = DateTime.now();
    final watches = <String, List<Watch>>{};
    for (final r in _mine('watch')) {
      final w = Watch.fromJson(r.id, r.data);
      watches.putIfAbsent(w.titleId, () => []).add(w);
    }
    final ratings = <String, Map<int, Rating>>{};
    for (final r in _mine('rating')) {
      final x = Rating.fromJson(r.data);
      ratings.putIfAbsent(x.titleId, () => {})[x.season] = x;
    }
    final out = <String, Work>{};
    for (final r in _mine('entry')) {
      final id = bareId(r.id);
      final m = store.get('meta', id);
      if (m == null) continue;
      out[id] = Work(
        Meta.fromJson(m.data),
        Entry.fromJson(r.data),
        ratings[id] ?? {},
        (watches[id] ?? [])
          ..sort((a, b) => (a.at ?? DateTime(1900)).compareTo(b.at ?? DateTime(1900))),
        now,
      );
    }
    return out;
  }

  /// Tudo do perfil, inclusive o que está oculto. Não use direto em telas.
  Iterable<Work> get allTitles => _titles.values;

  /// O que pode aparecer agora.
  Iterable<Work> get titles => _titles.values.where((t) => !concealed(t));

  /// Sem os ocultos, nem pelo cadeado. Para avisos, que aparecem fora do app.
  Iterable<Work> get openTitles => _titles.values.where((t) => !t.entry.hidden);

  Iterable<Work> get hiddenTitles => _titles.values.where((t) => t.entry.hidden);

  Iterable<Work> get wishTitles => titles.where((t) => t.status == Status.querVer);

  /// Inclui os ocultos. Em telas, use [see].
  Work? find(String id) => _titles[id];

  /// Nulo também para um oculto no acesso normal: ele aparece como não salvo.
  Work? see(String id) => switch (_titles[id]) {
        final Work t when !concealed(t) => t,
        _ => null,
      };

  List<Detection> get pending => [
        for (final r in _mine('detect')) Detection.fromJson(r.id, r.data),
      ].where((d) => d.status == 'pendente').toList()
        ..sort((a, b) => b.start.compareTo(a.start));

  List<(Work, ProviderEvent)> get providerEvents => [
        for (final r in _mine('event'))
          if (find(r.data['title'] as String) case final Work t)
            if (!concealed(t)) (t, ProviderEvent.fromJson(r.data)),
      ]..sort((a, b) => b.$2.at.compareTo(a.$2.at));

  // ---- TMDB ----

  String get tmdbKey => store.local('tmdbKey') ?? '';
  String get catalogKey => store.local('catalogKey') ?? '';
  Tmdb get tmdb {
    if (tmdbKey.isEmpty) {
      throw ApiException(tr('Cadastre sua chave gratuita do TMDB em Ajustes para buscar títulos.'));
    }
    return Tmdb(tmdbKey);
  }

  /// Obras reconhecidas pela internet que ainda não estão na biblioteca.
  /// Entram nela quando você termina de assistir.
  Map<String, Work> get foundWorks {
    final now = DateTime.now();
    return {
      for (final j in jsonDecode(store.local('foundWorks') ?? '[]') as List)
        if (Meta.fromJson(j as Map<String, dynamic>) case final Meta m
            // O TMDB não permite guardar dados por mais de 6 meses.
            when now.millisecondsSinceEpoch - m.fetchedAt < 180 * 24 * 3600 * 1000)
          m.id: Work(m, const Entry(), const {}, const [], now),
    };
  }

  Future<void> rememberFound(Meta meta) {
    final all = foundWorks..remove(meta.id);
    final keep = [for (final w in all.values) w.meta, meta];
    return store.setLocal('foundWorks',
        jsonEncode([for (final m in keep.skip(max(0, keep.length - 40))) m.toJson()]));
  }

  // ---- Escrita ----

  /// Garante que o título está salvo, com detalhes e capa no aparelho.
  Future<void> ensure(Meta meta) async {
    final has = store.get('entry', _k(meta.id)) != null;
    if (!has || (store.get('meta', meta.id)?.data['at'] as int? ?? 0) < meta.fetchedAt) {
      await store.put('meta', meta.id, meta.toJson());
    }
    if (!has) {
      await store.put('entry', _k(meta.id),
          Entry(addedAt: DateTime.now().millisecondsSinceEpoch).toJson());
    }
    // A capa pode chegar depois; não segura a marcação.
    covers.ensure(meta).ignore();
  }

  Future<void> edit(Meta meta, Entry Function(Entry) change) async {
    await ensure(meta);
    final e = Entry.fromJson(store.get('entry', _k(meta.id))!.data);
    await store.put('entry', _k(meta.id), change(e).toJson());
  }

  Future<void> hide(Iterable<Work> works, bool hidden) => store.putAll('entry', {
        for (final w in works) _k(w.id): w.entry.copyWith(hidden: hidden).toJson(),
      });

  Future<void> rate(Meta meta, Rating r) async {
    await ensure(meta);
    if (concealedId(meta.id)) {
      // A tela mostrou a avaliação em branco: completa a antiga, sem apagar.
      if (r.isEmpty) return;
      r = r.over(find(meta.id)!.ratings[r.season]);
    }
    r.isEmpty
        ? await store.remove('rating', [_k(r.id)])
        : await store.put('rating', _k(r.id), r.toJson());
  }

  /// Marca um ou mais episódios. Para filmes, use [(0, 0)].
  Future<void> watch(Meta meta, List<(int, int)> slots, DateTime? at,
      {int? minutes, String? service, bool auto = false}) async {
    await edit(meta, (e) => e.copyWith(wish: false, dropped: false));
    await store.putAll('watch', {
      for (final (s, e) in slots)
        _k(const Uuid().v4()): Watch('', meta.id, s, e, at, minutes ?? meta.minutesFor(s, e),
                service: service, auto: auto)
            .toJson(),
    });
  }

  Future<void> updateWatch(Watch w, {required DateTime? at, required int minutes}) =>
      store.put('watch', w.id, {...w.toJson(), 'at': at?.millisecondsSinceEpoch, 'min': minutes});

  Future<void> unwatch(Iterable<Watch> ws) => store.remove('watch', ws.map((w) => w.id));

  Future<void> delete(Work t) async {
    await store.remove('watch', t.watches.map((w) => w.id));
    await store.remove('rating', t.ratings.values.map((r) => _k(r.id)));
    await store.remove('event', [
      for (final r in _mine('event')) if (r.data['title'] == t.id) r.id,
    ]);
    await store.remove('entry', [_k(t.id)]);
    await _dropOrphans();
  }

  /// Os dados públicos são de todos os perfis: saem quando ninguém mais usa.
  Future<void> _dropOrphans() async {
    final used = {for (final r in store.all('entry')) bareId(r.id)};
    final gone = [for (final r in store.all('meta')) if (!used.contains(r.id)) r];
    await store.remove('meta', gone.map((r) => r.id));
    for (final r in gone) {
      await covers.remove(Meta.fromJson(r.data));
    }
  }

  Future<void> addDetection(Detection d) => store.put('detect', _k(d.id), d.toJson());

  Future<void> resolve(Detection d, String status) =>
      store.put('detect', d.id, {...d.toJson(), 'status': status});

  /// Atualiza os dados públicos antigos e registra entradas e saídas.
  /// Também cumpre a regra do TMDB de não guardar nada por mais de 6 meses.
  Future<void> refresh({bool force = false, int limit = 60}) async {
    await ensureCovers();
    if (tmdbKey.isEmpty) return;
    final now = DateTime.now();
    bool stale(Meta m) {
      final age = now.difference(DateTime.fromMillisecondsSinceEpoch(m.fetchedAt));
      return force ||
          m.logos == null || // salvo antes de existirem logos
          age > Duration(hours: m.isTv && !m.ended ? 20 : 24 * 7);
    }

    final due = _allMetas().where(stale).toList()
      ..sort((a, b) => a.fetchedAt.compareTo(b.fetchedAt));
    for (final old in due.take(limit)) {
      try {
        final fresh = await tmdb.details(old.isTv, old.tmdbId);
        if (store.get('meta', old.id) == null) continue; // excluído enquanto buscava
        await store.put('meta', old.id, fresh.toJson());
        if (old.fetchedAt > 0) await _recordChanges(old, fresh, now);
        await covers.ensure(fresh);
      } on ApiException {
        return; // sem rede ou limite: tenta na próxima
      }
    }
  }

  /// De todos os perfis, uma vez cada.
  List<Meta> _allMetas() => [
        for (final id in {for (final r in store.all('entry')) bareId(r.id)})
          if (store.get('meta', id) case final Rec m) Meta.fromJson(m.data),
      ];

  Future<void> ensureCovers() => covers.ensureAll(_allMetas());

  Future<void> _recordChanges(Meta old, Meta fresh, DateTime now) async {
    final day = now.toIso8601String().substring(0, 10);
    final events = <String, Map<String, dynamic>>{};
    final owners = [
      for (final r in store.all('entry'))
        if (bareId(r.id) == old.id) r.id.substring(0, r.id.length - old.id.length),
    ];
    void add(String service, bool entered) {
      for (final owner in owners) {
        events['$owner${old.id}:$service:${entered ? 'in' : 'out'}:$day'] =
            ProviderEvent(old.id, service, entered, now).toJson();
      }
    }

    final was = includedBrands(old), current = includedBrands(fresh);
    current.difference(was).forEach((s) => add(s, true));
    was.difference(current).forEach((s) => add(s, false));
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
