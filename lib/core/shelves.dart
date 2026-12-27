import 'dart:math';

import 'brands.dart';
import 'lang.dart';
import 'library.dart';
import 'models.dart';

/// Um bloco horizontal, como nas telas dos streamings.
class Shelf {
  const Shelf(this.name, this.items, {this.logo});
  final String name;
  final List<Work> items;

  /// Caminho do logo, nos blocos de um serviço.
  final String? logo;
}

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
    Shelf(tr('Concluídos'), where((w) => w.status == Status.visto)),
    Shelf(tr('Abandonados'), where((w) => w.status == Status.abandonado)),
    Shelf(tr('Acervo pessoal'), where((w) => w.entry.owned)),
    Shelf(tr('Minha Lista'), where((w) => w.status == Status.querVer)),
    Shelf(tr('Seus favoritos'), where((w) =>
        w.worstSeal == Seal.vida || w.worstSeal == Seal.excelente || (w.score ?? 0) >= 85)),
    Shelf(tr('Na coleção'), where((w) => w.status == Status.colecao && !w.entry.owned)),
    ..._services(alive, rnd),
    for (final g in genrePool.take(2)) Shelf(g.key, g.value..shuffle(rnd)),
  ].where((s) => s.items.isNotEmpty).toList()
    ..shuffle(rnd);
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
