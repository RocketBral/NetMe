import 'models.dart';
import 'tmdb.dart';
import 'video_name.dart';

/// Procura a obra no TMDB. Só aceita quando o nome é o mesmo e o episódio existe.
///
/// [episodeName] é o nome do episódio, quando se sabe: um nome igual a ele só
/// serve como nome da série se o TMDB também der esse nome ao episódio.
Future<(Meta, int, int)?> lookUp(Tmdb tmdb, FileGuess g, {String? episodeName}) async {
  Future<Meta?> search(String name, bool tv, int? year) async {
    if (name.length < 2) return null;
    final key = nameKey(name);
    List<Meta> of(List<Meta> r) => [
          for (final m in r)
            if (m.isTv == tv &&
                (year == null || m.year == null || (m.year! - year).abs() <= 1))
              m,
        ];
    Meta? same(List<Meta> r) => r
        .where((m) => nameKey(m.title) == key || nameKey(m.originalTitle) == key)
        .firstOrNull;
    final here = of(await tmdb.search(name));
    if (same(here) case final Meta m) return m;
    // O arquivo pode trazer o nome em inglês de uma obra que não é inglesa.
    if (here.isEmpty) return null;
    if (same(of(await tmdb.search(name, language: 'en-US'))) case final Meta m) return m;
    // Um código de episódio e um só resultado: é outro nome da mesma série.
    return g.sure && here.length == 1 ? here.single : null;
  }

  if (!g.sure) {
    for (final (name, year) in g.films.take(3)) {
      final m = await search(name, false, year);
      if (m != null) return (await tmdb.details(false, m.tmdbId), 0, 0);
    }
  }
  final episode = g.episode;
  if (episode == null) return null;
  for (final name in {...g.shows, ...g.folders}.take(4)) {
    final m = await search(name, true, null);
    if (m == null) continue;
    final full = await tmdb.details(true, m.tmdbId);
    final e = full.episode(g.season ?? 1, episode);
    if (e == null) continue;
    if (episodeName != null &&
        nameKey(name) == nameKey(episodeName) &&
        nameKey(e.name) != nameKey(episodeName)) {
      continue;
    }
    return (full, g.season ?? 1, episode);
  }
  return null;
}
