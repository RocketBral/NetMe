import 'dart:math';

import 'brands.dart';
import 'lang.dart';
import 'library.dart';
import 'models.dart';
import 'videos.dart';

/// Um bloco horizontal, como nas telas dos streamings.
class Shelf {
  const Shelf(this.name, this.items, {this.logo, this.dated = false});
  final String name;
  final List<Work> items;

  /// Caminho do logo, nos blocos de um serviço.
  final String? logo;

  /// Mostra quando você viu cada um pela última vez.
  final bool dated;
}

bool _loved(Work w) =>
    w.worstSeal == Seal.vida || w.worstSeal == Seal.excelente || (w.score ?? 0) >= 85;

DateTime recency(Work t) =>
    t.lastWatched ?? DateTime.fromMillisecondsSinceEpoch(t.entry.addedAt);

int _byRecency(Work a, Work b) => recency(b).compareTo(recency(a));

/// Blocos dos serviços incluídos na assinatura, do que tem mais títulos ao menor.
List<Shelf> _services(Iterable<Work> works, Random rnd) {
  final by = <String, List<Work>>{};
  final logos = <String, String>{};
  for (final w in works) {
    for (final o in offersOf(w.meta).where((o) => o.included)) {
      by.putIfAbsent(o.name, () => []).add(w);
      if (o.logo != null) logos[o.name] = o.logo!;
    }
  }
  return [
    for (final e in by.entries) Shelf(e.key, e.value..shuffle(rnd), logo: logos[e.key]),
  ]..sort((a, b) => b.items.length.compareTo(a.items.length));
}

/// "Continuar assistindo" fica fora: ele é sempre o primeiro da tela.
/// A mesma [seed] dá a mesma ordem, para nada pular enquanto você navega.
List<Shelf> homeShelves(Iterable<Work> all, int seed, [Category? category]) {
  final rnd = Random(seed);
  final works = [
    for (final w in all) if (category == null || w.category == category) w,
  ]..sort((a, b) => a.id.compareTo(b.id));
  List<Work> where(bool Function(Work) f) => works.where(f).toList()..sort(_byRecency);
  final alive = works.where((w) => w.status != Status.abandonado);

  final genres = <String, List<Work>>{};
  for (final w in alive) {
    for (final g in w.meta.genres) {
      genres.putIfAbsent(g, () => []).add(w);
    }
  }
  final genrePool = genres.entries.where((g) => g.value.length >= 3).toList()..shuffle(rnd);

  return [
    if (rnd.nextBool()) Shelf(tr('Ver novamente'), rewatch(works, rnd), dated: true),
    Shelf(tr('Concluídos'), where((w) => w.status == Status.visto)),
    Shelf(tr('Abandonados'), where((w) => w.status == Status.abandonado)),
    Shelf(tr('Acervo pessoal'), where((w) => w.entry.owned)),
    Shelf(tr('Minha Lista'), where((w) => w.status == Status.querVer)),
    Shelf(tr('Seus favoritos'), where(_loved)),
    Shelf(tr('Na coleção'), where((w) => w.status == Status.colecao && !w.entry.owned)),
    ..._services(alive, rnd),
    for (final g in genrePool.take(2)) Shelf(g.key, g.value..shuffle(rnd)),
  ].where((s) => s.items.isNotEmpty).toList()
    ..shuffle(rnd);
}

/// Alguns concluídos ao acaso, de preferência vistos há mais tempo.
/// Nada recente, nem o que você não gostou.
List<Work> rewatch(Iterable<Work> works, Random rnd) {
  final limit = DateTime.now().subtract(const Duration(days: 7));
  final old = DateTime(1900);
  final pool = [
    for (final w in works)
      if (w.status == Status.visto &&
          w.completed &&
          w.worstSeal != Seal.ruim &&
          (w.score ?? 100) >= 50 &&
          w.markers.isEmpty &&
          (w.lastDone ?? old).isBefore(limit)) w,
  ]..sort((a, b) => (a.lastDone ?? old).compareTo(b.lastDone ?? old));
  return (pool.take(24).toList()..shuffle(rnd)).take(8).toList();
}

int _byDone(Work a, Work b) =>
    (b.lastDone ?? DateTime(1900)).compareTo(a.lastDone ?? DateTime(1900));

/// Blocos dos Concluídos. Todo título aparece em pelo menos um ano.
List<Shelf> finishedShelves(Iterable<Work> finished, [Category? category]) {
  final works = [
    for (final w in finished) if (category == null || w.category == category) w,
  ]..sort(_byDone);
  List<Work> where(bool Function(Work) f) => works.where(f).toList();
  final years = {for (final w in works) ?w.lastDone?.year}.toList()
    ..sort((a, b) => b.compareTo(a));
  return [
    for (final (name, items) in [
      (tr('Vistos há pouco'), works.where((w) => w.lastDone != null).take(12).toList()),
      if (category == null)
        for (final c in Category.values) (c.plural, where((w) => w.category == c)),
      (tr('Seus favoritos'), where(_loved)),
      (tr('Vistos mais de uma vez'), where((w) => w.doneWatches.any((x) => w.seen(x.season, x.episode).length > 1))),
      (tr('Dos seus vídeos'), where((w) => w.doneWatches.any((x) => x.service == Videos.service))),
      (tr('Temporadas concluídas'), where((w) => w.meta.isTv && !w.finished)),
      for (final y in years) (tr('Vistos em {0}', [y]), where((w) => w.lastDone?.year == y)),
      (tr('Sem data'), where((w) => w.lastDone == null)),
    ])
      if (items.isNotEmpty) Shelf(name, items, dated: true),
  ];
}

/// Blocos da "Minha Lista". Todo título aparece em pelo menos um.
List<Shelf> wishShelves(Iterable<Work> wish, [Category? category]) {
  final works = [
    for (final w in wish) if (category == null || w.category == category) w,
  ]..sort((a, b) => b.entry.addedAt.compareTo(a.entry.addedAt));
  List<Work> where(bool Function(List<Offer>, Work) f) =>
      [for (final w in works) if (f(offersOf(w.meta), w)) w];
  return [
    Shelf(tr('Adicionados há pouco'), works.take(12).toList()),
    Shelf(tr('Acervo pessoal'), where((_, w) => w.entry.owned)),
    ..._services(works, Random(1)),
    Shelf(tr('Só aluguel ou compra'), where((o, _) => o.isNotEmpty && !o.any((x) => x.included))),
    Shelf(tr('Fora dos streamings'), where((o, w) => o.isEmpty && !w.entry.owned)),
  ].where((s) => s.items.isNotEmpty).toList();
}
