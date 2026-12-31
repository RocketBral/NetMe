import 'dart:math';

import 'package:intl/intl.dart';

import 'brands.dart';
import 'lang.dart';
import 'library.dart';
import 'models.dart';
import 'recap_lines.dart';
import 'stats.dart';
import 'videos.dart';

/// O que a retrospectiva pode contar. A ordem é a das telas.
enum Moment {
  abertura('Retrospectiva'),
  primeira('O primeiro play'),
  tempo('Tempo de tela'),
  streaming('Streaming favorito'),
  genero('Gênero do ano'),
  topo('Dono do seu ano'),
  top5('Mais tempo com você'),
  nota90('Primeira nota 90+'),
  favorito('Seu favorito'),
  doAno('Saiu este ano'),
  antiga('Direto do baú'),
  estreante('Série estreante'),
  continuada('Série que continuou'),
  repetiuTitulo('Valeu repetir'),
  repetiuEpisodio('Episódio no repeat'),
  repetiuTop('No repeat'),
  maratona('Maior maratona'),
  sequencia('Maior sequência'),
  diaSemana('Seu dia da semana'),
  mes('Mês mais cheio'),
  nota40('Primeira nota 40-'),
  decepcoes('Maiores decepções'),
  chato('Chato demais'),
  fim('Fim');

  const Moment(this._label);
  final String _label;
  String get label => tr(_label);

  /// Revezam: a cada ano aparece uma parte deles, nesta ordem de vez.
  static const turns = [
    primeira, nota90, nota40, decepcoes, chato, genero, estreante, antiga, //
    continuada, doAno, top5, maratona, sequencia, mes, diaSemana,
  ];
  static const perYear = 8;
}

/// Uma linha de lista: nome, valor e, se houver, a obra.
class RecapRow {
  const RecapRow(this.name, this.value, [this.work]);
  final String name;
  final String value;
  final Work? work;
}

/// Uma tela da retrospectiva, sem saber como será desenhada.
class Scene {
  const Scene(this.moment, this.big, this.line,
      {this.works = const [],
      this.rows = const [],
      this.stamp,
      this.count,
      this.bars = const [],
      this.names = const [],
      this.best = 0,
      this.service,
      this.logo});
  final Moment moment;
  final String big;
  final String line;
  final List<Work> works;
  final List<RecapRow> rows;

  /// Destaque curto, para carimbo ou selo: "97", "3x".
  final String? stamp;

  /// O número de [big], que sobe do zero, e como escrever cada passo.
  final (int, String Function(int))? count;

  /// De 0 a 1, um por mês ou dia da semana, com a inicial de cada um.
  final List<double> bars;
  final List<String> names;
  final int best;

  final String? service;
  final String? logo;

  String get kicker => moment.label;
}

/// A frase do ano para a situação. As vinte passam antes de alguma voltar.
String recapLine(Moment m, int year, [List<Object?> values = const []]) {
  final lines = recapLines[m]!;
  final (pt, en, es) = lines[(year - 2026) % lines.length];
  var out = switch (Lang.now) { Lang.pt => pt, Lang.en => en, Lang.es => es };
  final starts = out.startsWith('{');
  for (var i = 0; i < values.length; i++) {
    out = out.replaceAll('{$i}', '${values[i]}');
  }
  return starts && (m == Moment.diaSemana || m == Moment.mes) ? _capital(out) : out;
}

String _capital(String s) => toBeginningOfSentenceCase(s, Lang.now.locale);

const _ordinals = {
  Lang.pt: ['primeira', 'segunda', 'terceira', 'quarta', 'quinta', 'sexta', 'sétima', 'oitava', 'nona', 'décima'],
  Lang.en: ['first', 'second', 'third', 'fourth', 'fifth', 'sixth', 'seventh', 'eighth', 'ninth', 'tenth'],
  Lang.es: ['primera', 'segunda', 'tercera', 'cuarta', 'quinta', 'sexta', 'séptima', 'octava', 'novena', 'décima'],
};

/// "primeira", "segunda"... para temporadas; depois da décima, só o número.
String ordinal(int n) {
  final list = _ordinals[Lang.now]!;
  if (n >= 1 && n <= list.length) return list[n - 1];
  if (Lang.now != Lang.en) return Lang.now == Lang.pt ? '$nª' : '$n.ª';
  final end = n % 100 ~/ 10 == 1 ? 'th' : const {1: 'st', 2: 'nd', 3: 'rd'}[n % 10] ?? 'th';
  return '$n$end';
}

/// Um filme ou uma temporada com nota, e quando você terminou no ano.
class _Rated {
  _Rated(this.work, this.season, this.rating, this.at);
  final Work work;
  final int season;
  final Rating rating;
  final DateTime at;
  String get name =>
      work.meta.isTv ? '${work.meta.title} (${tr('T{0}', [season])})' : work.meta.title;
}

/// Um filme ou episódio visto mais de uma vez.
class _Again {
  _Again(this.work, this.first, this.times);
  final Work work;
  final Watch first;
  final int times;

  String get episode {
    final name = work.meta.episode(first.season, first.episode)?.name.trim() ?? '';
    // "Episódio 2" já está dito pelo número.
    final plain = name.isEmpty || RegExp('^\\S+ ${first.episode}\$').hasMatch(name);
    return plain ? '${first.episode}' : '${first.episode}, "$name",';
  }

  String get label => work.meta.isTv
      ? '${work.meta.title}, ${tr('T{0} E{1}', [first.season, first.episode])}'
      : work.meta.title;
}

/// As telas de um ano: as fixas, mais as que estão na vez.
/// [all] traz tudo que o ano permite contar.
List<Scene> recapScenes(Iterable<Work> titles, int year, {bool all = false}) {
  final list = titles.toList();
  final period = Period.of(PeriodKind.ano, DateTime(year));
  final s = Stats.of(list, period);
  if (s.isEmpty) return const [];

  bool inYear(Watch w) => w.at != null && period.contains(w.at!);
  final plays = [
    for (final t in s.byTime)
      for (final w in t.title.watches.where(inYear)) (t.title, w),
  ]..sort((a, b) => a.$2.at!.compareTo(b.$2.at!));

  final rated = <_Rated>[];
  for (final t in s.byTime) {
    final w = t.title;
    for (final season in w.meta.isTv ? t.seasons : {0}) {
      final r = w.ratings[season];
      if (r == null) continue;
      final dates = [
        for (final x in w.watches)
          if (inYear(x) && (!w.meta.isTv || x.season == season)) x.at!,
      ]..sort();
      // O filme conta da primeira vez; a temporada, de quando acabou.
      rated.add(_Rated(w, season, r, w.meta.isTv ? dates.last : dates.first));
    }
  }
  rated.sort((a, b) => a.at.compareTo(b.at));

  final found = <Moment, Scene>{};
  void add(Scene x) => found[x.moment] = x;
  String line(Moment m, [List<Object?> values = const []]) => recapLine(m, year, values);

  final movies = s.movies == 1 ? tr('1 filme') : tr('{0} filmes', [s.movies]);
  final episodes = s.episodes == 1 ? tr('1 episódio') : tr('{0} episódios', [s.episodes]);
  final what = s.episodes == 0
      ? movies
      : s.movies == 0
          ? episodes
          : tr('{0} e {1}', [movies, episodes]);
  final time = formatMinutes(s.minutes);
  final top = s.byTime.first;

  add(Scene(Moment.abertura, '$year', line(Moment.abertura, [year]),
      works: [for (final x in s.byTime.take(6)) x.title]));
  add(Scene(Moment.tempo, time, line(Moment.tempo, [time, what]),
      count: (s.minutes, formatMinutes), works: [for (final x in s.byTime.take(6)) x.title]));

  final (firstWork, firstWatch) = plays.first;
  final firstDay = fullDay.format(firstWatch.at!);
  add(Scene(Moment.primeira, firstWork.meta.title,
      line(Moment.primeira, [firstWork.meta.title, firstDay]),
      works: [firstWork], stamp: firstDay));

  List<MapEntry<K, int>> ranked<K>(Map<K, int> m) =>
      m.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));

  final services = <String, int>{};
  s.byService.forEach((k, v) {
    // Os seus arquivos não são um streaming.
    if (k != Videos.service) services.update(brandOf(k), (x) => x + v, ifAbsent: () => v);
  });
  if (ranked(services) case [final first, ...] && final all) {
    String? logo;
    for (final w in list) {
      logo ??= offersOf(w.meta).where((o) => o.name == first.key).firstOrNull?.logo;
    }
    final t = formatMinutes(first.value);
    add(Scene(Moment.streaming, first.key, line(Moment.streaming, [first.key, t]),
        service: first.key,
        logo: logo,
        stamp: t,
        rows: all.length < 2
            ? const []
            : [for (final e in all.take(4)) RecapRow(e.key, formatMinutes(e.value))]));
  }

  final genres = <String, int>{};
  for (final x in s.byTime) {
    for (final g in x.title.meta.genres.toSet()) {
      genres.update(g, (v) => v + x.minutes, ifAbsent: () => x.minutes);
    }
  }
  if (ranked(genres) case [final first, ...] && final all) {
    final t = formatMinutes(first.value);
    add(Scene(Moment.genero, first.key, line(Moment.genero, [first.key, t]),
        stamp: t,
        works: [
          for (final x in s.byTime.where((x) => x.title.meta.genres.contains(first.key)).take(3)) x.title,
        ],
        rows: all.length < 2
            ? const []
            : [for (final e in all.take(5)) RecapRow(e.key, formatMinutes(e.value))]));
  }

  final topTime = formatMinutes(top.minutes);
  add(Scene(Moment.topo, top.title.meta.title, line(Moment.topo, [top.title.meta.title, topTime]),
      works: [top.title], stamp: topTime));
  if (s.byTime.length > 2) {
    final n = min(5, s.byTime.length);
    add(Scene(Moment.top5, tr('Top {0}', [n]), line(Moment.top5, [top.title.meta.title]),
        works: [for (final x in s.byTime.take(5)) x.title],
        rows: [
          for (final x in s.byTime.take(5))
            RecapRow(x.title.meta.title, formatMinutes(x.minutes), x.title),
        ]));
  }

  if (s.favorites.firstOrNull case final fav?) {
    add(Scene(Moment.favorito, fav.title.meta.title, line(Moment.favorito, [fav.title.meta.title]),
        works: [for (final x in s.favorites.take(3)) x.title],
        stamp: fav.score == null ? null : '${fav.score!.round()}'));
  }

  Scene single(Moment m, _Rated r, [List<Object?> more = const []]) =>
      Scene(m, r.work.meta.title, line(m, [r.name, ...more]),
          works: [r.work], stamp: r.rating.score == null ? null : '${r.rating.score}');
  final high = rated.where((r) => (r.rating.score ?? 0) >= 90).firstOrNull;
  if (high != null) add(single(Moment.nota90, high, [high.rating.score]));
  final low = rated.where((r) => (r.rating.score ?? 100) <= 40).firstOrNull;
  if (low != null) add(single(Moment.nota40, low, [low.rating.score]));

  final sad = rated
      .where((r) =>
          (r.rating.score ?? 100) <= 50 ||
          r.rating.markers.contains(Marker.decepcionante) ||
          r.rating.seal == Seal.ruim)
      .toList()
    ..sort((a, b) => (a.rating.score ?? 45).compareTo(b.rating.score ?? 45));
  if (sad.length > 1 || sad.length == 1 && sad.first != low) {
    add(Scene(Moment.decepcoes, sad.first.work.meta.title, line(Moment.decepcoes, [sad.first.name]),
        works: [for (final r in sad.take(3)) r.work],
        stamp: sad.first.rating.score == null ? null : '${sad.first.rating.score}',
        rows: sad.length < 2
            ? const []
            : [
                for (final r in sad.take(5))
                  RecapRow(r.name, '${r.rating.score ?? r.rating.seal?.label ?? '-'}', r.work),
              ]));
  }
  final dull = rated.where((r) => r.rating.markers.contains(Marker.chato)).toList()
    ..sort((a, b) => (a.rating.score ?? 50).compareTo(b.rating.score ?? 50));
  if (dull.firstOrNull case final x?) add(single(Moment.chato, x));

  // Uma série nova é a que estreou no ano; a que continuou teve temporada
  // nova, ou você já via antes.
  for (final x in s.byTime.where((x) => x.title.meta.isTv)) {
    final m = x.title.meta;
    final last = x.seasons.reduce(max);
    if (m.year == year) {
      found.putIfAbsent(Moment.estreante,
          () => Scene(Moment.estreante, m.title, line(Moment.estreante, [m.title]), works: [x.title]));
    } else if (last > 1 &&
        (m.season(last)?.airDate?.year == year ||
            x.title.watches.any((w) => w.season < last && !(w.at?.isAfter(period.start) ?? false)))) {
      found.putIfAbsent(
          Moment.continuada,
          () => Scene(Moment.continuada, m.title, line(Moment.continuada, [m.title, last]),
              works: [x.title], stamp: tr('T{0}', [last])));
    }
  }

  final fresh = [for (final x in s.byTime) if (!x.title.meta.isTv && x.title.meta.year == year) x]
    ..sort((a, b) => (b.score ?? 0).compareTo(a.score ?? 0));
  if (fresh.firstOrNull case final x?) {
    add(Scene(Moment.doAno, x.title.meta.title, line(Moment.doAno, [x.title.meta.title, year]),
        works: [for (final y in fresh.take(3)) y.title], stamp: '$year'));
  }

  int made(TitleStat x) => [
        if (x.title.meta.isTv)
          for (final n in x.seasons) x.title.meta.season(n)?.airDate?.year ?? x.title.meta.year ?? year
        else
          x.title.meta.year ?? year,
      ].fold(year, min);
  final old = [for (final x in s.byTime) if (year - made(x) > 15) x]
    ..sort((a, b) => made(a).compareTo(made(b)));
  if (old.firstOrNull case final x?) {
    add(Scene(Moment.antiga, x.title.meta.title,
        line(Moment.antiga, [x.title.meta.title, made(x), year - made(x)]),
        works: [x.title], stamp: '${made(x)}'));
  }

  final again = <_Again>[];
  for (final x in s.byTime.where((x) => x.rewatches > 0)) {
    final slots = <String, List<Watch>>{};
    for (final w in x.title.watches) {
      if (w.at == null || w.at!.isBefore(period.end)) slots.putIfAbsent(w.slot, () => []).add(w);
    }
    final some = [
      for (final v in slots.values)
        // Alguma das repetições foi neste ano.
        if (v.length > 1 && v.where(inYear).length > (inYear(v.first) ? 1 : 0))
          _Again(x.title, v.first, v.length),
    ]..sort((a, b) => b.times.compareTo(a.times));
    // Uma temporada inteira revista não toma a lista toda.
    again.addAll(some.take(2));
  }
  again.sort((a, b) => b.times.compareTo(a.times));
  if (again.length > 1) {
    final x = again.first;
    add(Scene(Moment.repetiuTop, x.work.meta.title, line(Moment.repetiuTop, [x.label, x.times]),
        works: [for (final a in {for (final a in again.take(5)) a.work}.take(3)) a],
        stamp: '${x.times}x',
        rows: [for (final a in again.take(5)) RecapRow(a.label, '${a.times}x', a.work)]));
  } else if (again.firstOrNull case final x?) {
    final tv = x.work.meta.isTv, name = x.work.meta.title;
    add(Scene(
        tv ? Moment.repetiuEpisodio : Moment.repetiuTitulo,
        name,
        tv
            ? line(Moment.repetiuEpisodio, [x.episode, ordinal(x.first.season), name, x.times])
                .replaceAll(',.', '.')
                .replaceAll(',,', ',')
            : line(Moment.repetiuTitulo, [name, x.times]),
        works: [x.work],
        stamp: '${x.times}x'));
  }

  final (day, dayMinutes) = s.biggestDay!;
  final dayName = fullDay.format(day), dayTime = formatMinutes(dayMinutes);
  add(Scene(Moment.maratona, dayTime, line(Moment.maratona, [dayName, dayTime]),
      count: (dayMinutes, formatMinutes),
      stamp: dayName,
      works: {
        for (final (w, x) in plays)
          if (x.at!.month == day.month && x.at!.day == day.day) w,
      }.take(3).toList()));

  if (s.longestStreak > 2) {
    String days(int n) => n == 1 ? tr('1 dia') : tr('{0} dias', [n]);
    add(Scene(Moment.sequencia, days(s.longestStreak), line(Moment.sequencia, [days(s.longestStreak)]),
        count: (s.longestStreak, days), stamp: '${s.longestStreak}'));
  }

  Scene chart(Moment m, List<int> values, String Function(int) name) {
    final most = values.reduce(max), best = values.indexOf(most);
    return Scene(m, _capital(name(best)), line(m, [name(best), formatMinutes(most)]),
        stamp: formatMinutes(most),
        bars: [for (final v in values) v / most],
        names: [for (var i = 0; i < values.length; i++) name(i).substring(0, 1).toUpperCase()],
        best: best);
  }

  // 1º de janeiro de 2024 foi uma segunda-feira.
  final weekday = dateIn('EEEE'), month = dateIn('MMMM');
  add(chart(Moment.diaSemana, s.weekdays, (i) => weekday.format(DateTime(2024, 1, 1 + i))));
  if (s.buckets.where((v) => v > 0).length > 1) {
    add(chart(Moment.mes, s.buckets, (i) => month.format(DateTime(2024, 1 + i))));
  }

  add(Scene(Moment.fim, tr('Até {0}', [year + 1]), line(Moment.fim, [year + 1, year]),
      works: [for (final x in s.byTime.take(3)) x.title]));

  if (!all) {
    final can = [for (final m in Moment.turns) if (found.containsKey(m)) m];
    if (can.length > Moment.perYear) {
      final from = (year - 2026) * 5;
      final now = {for (var i = 0; i < Moment.perYear; i++) can[(from + i) % can.length]};
      can.where((m) => !now.contains(m)).forEach(found.remove);
    }
  }
  return [for (final m in Moment.values) ?found[m]];
}
