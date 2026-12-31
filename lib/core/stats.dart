import 'library.dart';
import 'models.dart';

enum PeriodKind { semana, mes, ano }

class Period {
  const Period(this.kind, this.start, this.end);
  final PeriodKind kind;
  final DateTime start;

  /// Exclusivo.
  final DateTime end;

  factory Period.of(PeriodKind kind, DateTime d) => switch (kind) {
        PeriodKind.semana => Period(kind, DateTime(d.year, d.month, d.day - (d.weekday - 1)),
            DateTime(d.year, d.month, d.day - (d.weekday - 1) + 7)),
        PeriodKind.mes => Period(kind, DateTime(d.year, d.month), DateTime(d.year, d.month + 1)),
        PeriodKind.ano => Period(kind, DateTime(d.year), DateTime(d.year + 1)),
      };

  Period get previous => Period.of(kind, DateTime(start.year, start.month, start.day - 1));
  Period get following => Period.of(kind, end);
  bool contains(DateTime d) => !d.isBefore(start) && d.isBefore(end);
}

/// O ano da retrospectiva em destaque, de 15 de dezembro a 5 de janeiro.
int? recapYear(DateTime d) => switch ((d.month, d.day)) {
      (12, >= 15) => d.year,
      (1, <= 5) => d.year - 1,
      _ => null,
    };

class TitleStat {
  TitleStat(this.title);
  final Work title;
  int minutes = 0;
  int plays = 0;
  int rewatches = 0;
  final Set<int> seasons = {};

  /// Nota do que foi visto no período: só as temporadas assistidas.
  double? get score {
    final v = [
      for (final s in seasons)
        if (title.ratings[title.meta.isTv ? s : 0]?.score case final int x) x,
    ];
    return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
  }

  Seal? get bestSeal => [
        for (final s in seasons)
          if (title.ratings[title.meta.isTv ? s : 0]?.seal case final Seal x) x,
      ].fold<Seal?>(null, (b, s) => b == null || s.index < b.index ? s : b);
}

class Stats {
  Stats._(this.period);
  final Period period;

  int minutes = 0;
  int movies = 0;
  int episodes = 0;
  int rewatches = 0;
  int longestStreak = 0;
  (DateTime, int)? biggestDay;
  final Map<Category, int> byCategory = {};
  final Map<String, int> byService = {};

  /// Minutos por dia (semana e mês) ou por mês (ano).
  late final List<int> buckets;

  /// Minutos por dia da semana, de segunda a domingo.
  final List<int> weekdays = List.filled(7, 0);
  List<TitleStat> byTime = [];

  bool get isEmpty => byTime.isEmpty;

  List<TitleStat> get favorites => byTime.where((t) => t.score != null || t.bestSeal != null).toList()
    ..sort((a, b) {
      final s = (b.score ?? -1).compareTo(a.score ?? -1);
      return s != 0 ? s : (a.bestSeal?.index ?? 99).compareTo(b.bestSeal?.index ?? 99);
    });

  List<TitleStat> get repeated =>
      byTime.where((t) => t.rewatches > 0).toList()..sort((a, b) => b.rewatches.compareTo(a.rewatches));

  factory Stats.of(Iterable<Work> titles, Period period) {
    final s = Stats._(period);
    final monthly = period.kind == PeriodKind.ano;
    s.buckets = List.filled(
        monthly ? 12 : DateTime.utc(period.end.year, period.end.month, period.end.day)
            .difference(DateTime.utc(period.start.year, period.start.month, period.start.day))
            .inDays,
        0);
    final days = <DateTime, int>{};

    for (final t in titles) {
      final stat = TitleStat(t);
      final before = <String>{};
      // As datas desconhecidas vêm primeiro na lista, então contam como "antes".
      for (final w in t.watches) {
        final again = !before.add(w.slot);
        final at = w.at;
        if (at == null || !period.contains(at)) continue;
        stat
          ..plays += 1
          ..minutes += w.minutes
          ..seasons.add(w.season);
        if (again) {
          stat.rewatches++;
          s.rewatches++;
        }
        s.minutes += w.minutes;
        t.meta.isTv ? s.episodes++ : s.movies++;
        s.byCategory.update(t.category, (v) => v + w.minutes, ifAbsent: () => w.minutes);
        if (w.service != null) {
          s.byService.update(w.service!, (v) => v + w.minutes, ifAbsent: () => w.minutes);
        }
        s.weekdays[at.weekday - 1] += w.minutes;
        s.buckets[monthly ? at.month - 1 : _dayIndex(period.start, at)] += w.minutes;
        final day = DateTime.utc(at.year, at.month, at.day);
        days.update(day, (v) => v + w.minutes, ifAbsent: () => w.minutes);
      }
      if (stat.plays > 0) s.byTime.add(stat);
    }
    s.byTime.sort((a, b) => b.minutes.compareTo(a.minutes));

    final sorted = days.keys.toList()..sort();
    var run = 0;
    for (var i = 0; i < sorted.length; i++) {
      run = i > 0 && sorted[i].difference(sorted[i - 1]).inDays == 1 ? run + 1 : 1;
      if (run > s.longestStreak) s.longestStreak = run;
      if (s.biggestDay == null || days[sorted[i]]! > s.biggestDay!.$2) {
        s.biggestDay = (sorted[i], days[sorted[i]]!);
      }
    }
    return s;
  }

  static int _dayIndex(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day)
      .difference(DateTime.utc(a.year, a.month, a.day))
      .inDays;
}
