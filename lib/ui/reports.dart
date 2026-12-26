import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/library.dart';
import '../core/models.dart';
import '../core/stats.dart';
import 'common.dart';
import 'detail.dart';
import 'recap.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  Period _period = Period.of(PeriodKind.semana, DateTime.now());

  String get _label => switch (_period.kind) {
        PeriodKind.semana =>
          '${DateFormat('d MMM', 'pt_BR').format(_period.start)} a ${DateFormat('d MMM y', 'pt_BR').format(DateTime(_period.end.year, _period.end.month, _period.end.day - 1))}',
        PeriodKind.mes => toBeginningOfSentenceCase(
            DateFormat("MMMM 'de' y", 'pt_BR').format(_period.start), 'pt_BR'),
        PeriodKind.ano => '${_period.start.year}',
      };

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final s = Stats.of(lib.titles, _period);
    final before = Stats.of(lib.titles, _period.previous);
    final now = DateTime.now();
    final years = {
      for (final t in lib.titles)
        for (final w in t.watches) ?w.at?.year,
    }.where((y) => y < now.year || now.month == 12).toList()
      ..sort((a, b) => b.compareTo(a));
    final t = Theme.of(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 36), children: [
          SegmentedButton<PeriodKind>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: PeriodKind.semana, label: Text('Semana')),
              ButtonSegment(value: PeriodKind.mes, label: Text('Mês')),
              ButtonSegment(value: PeriodKind.ano, label: Text('Ano')),
            ],
            selected: {_period.kind},
            onSelectionChanged: (v) => setState(() => _period = Period.of(
                v.first, _period.contains(now) ? now : _period.start)),
          ),
          const SizedBox(height: 8),
          Row(children: [
            IconButton(
                tooltip: 'Período anterior',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(() => _period = _period.previous)),
            Expanded(
                child: Text(_label, textAlign: TextAlign.center, style: t.textTheme.titleMedium)),
            IconButton(
                tooltip: 'Próximo período',
                icon: const Icon(Icons.chevron_right),
                onPressed: _period.contains(now)
                    ? null
                    : () => setState(() => _period = _period.following)),
          ]),
          if (s.isEmpty)
            const EmptyState(Icons.insights_outlined, 'Nada registrado neste período',
                'Marque um filme ou episódio com data para ver seus números aqui.')
          else ...[
            const SizedBox(height: 12),
            Text(formatMinutes(s.minutes),
                style: t.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
            Text(_compare(s.minutes, before.minutes),
                style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 18),
            Wrap(spacing: 32, runSpacing: 14, children: [
              _Figure('${s.movies}', s.movies == 1 ? 'filme' : 'filmes'),
              _Figure('${s.episodes}', s.episodes == 1 ? 'episódio' : 'episódios'),
              _Figure('${s.rewatches}', s.rewatches == 1 ? 'reassistido' : 'reassistidos'),
              _Figure('${s.longestStreak}',
                  s.longestStreak == 1 ? 'dia seguido' : 'dias seguidos'),
            ]),
            SectionTitle(_period.kind == PeriodKind.ano ? 'Tempo por mês' : 'Tempo por dia'),
            _Columns(s),
            const SectionTitle('O que mais ocupou seu tempo'),
            _Bars([
              for (final x in s.byTime.take(8))
                (x.title.meta.title, x.minutes, () => openDetail(context, x.title.meta)),
            ]),
            if (s.byCategory.length > 1) ...[
              const SectionTitle('Por categoria'),
              _Bars([
                for (final e in _sorted(s.byCategory)) (e.key.plural, e.value, null),
              ]),
            ],
            if (s.byService.isNotEmpty) ...[
              const SectionTitle('Por serviço (sessões detectadas)'),
              _Bars([for (final e in _sorted(s.byService)) (e.key, e.value, null)]),
            ],
            if (s.favorites.isNotEmpty) ...[
              const SectionTitle('O que você mais gostou'),
              for (final x in s.favorites.take(5))
                _WorkTile(x.title,
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (x.score != null) ScoreText(x.score!, style: const TextStyle(fontSize: 16)),
                      const SizedBox(width: 8),
                      if (x.bestSeal != null) SealIcon(x.bestSeal!),
                    ])),
            ],
            if (s.repeated.isNotEmpty) ...[
              const SectionTitle('O que você repetiu'),
              for (final x in s.repeated.take(5))
                _WorkTile(x.title,
                    trailing: Text(x.title.meta.isTv
                        ? '${x.rewatches} ep. de novo'
                        : '${x.rewatches}x de novo')),
            ],
          ],
          if (years.isNotEmpty) ...[
            const SectionTitle('Retrospectivas'),
            for (final y in years)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: ListTile(
                    leading: const Icon(Icons.auto_awesome),
                    title: Text('Seu $y'),
                    subtitle: Text('Estilo: ${RecapStyle.of(y).label}'),
                    trailing: const Icon(Icons.play_arrow),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                            fullscreenDialog: true, builder: (_) => RecapPage(y))),
                  ),
                ),
              ),
          ],
        ]),
      ),
    );
  }

  static List<MapEntry<K, int>> _sorted<K>(Map<K, int> m) =>
      m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

  static String _compare(int now, int before) {
    if (before == 0) return 'Sem registros no período anterior para comparar';
    final d = now - before;
    if (d == 0) return 'Igual ao período anterior';
    return '${formatMinutes(d.abs())} a ${d > 0 ? 'mais' : 'menos'} que no período anterior';
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.value, this.label);
  final String value;
  final String label;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(value, style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
      Text(label, style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
    ]);
  }
}

class _WorkTile extends StatelessWidget {
  const _WorkTile(this.title, {required this.trailing});
  final Work title;
  final Widget trailing;
  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Cover(title.meta, width: 38, radius: 6),
        title: Text(title.meta.title),
        subtitle: Text(title.category.label),
        trailing: trailing,
        onTap: () => openDetail(context, title.meta),
      );
}

/// Uma série só, então uma cor só. O valor exato aparece ao apontar ou tocar.
class _Columns extends StatelessWidget {
  const _Columns(this.stats);
  final Stats stats;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 11, color: c.onSurfaceVariant);
    final values = stats.buckets;
    final top = _ceiling(values.reduce(max));
    final start = stats.period.start;
    String full(int i) => stats.period.kind == PeriodKind.ano
        ? DateFormat('MMMM', 'pt_BR').format(DateTime(start.year, i + 1))
        : DateFormat("EEEE, d 'de' MMMM", 'pt_BR')
            .format(DateTime(start.year, start.month, start.day + i));
    String tick(int i) => switch (stats.period.kind) {
          PeriodKind.ano => DateFormat('MMM', 'pt_BR').format(DateTime(start.year, i + 1)).substring(0, 3),
          PeriodKind.semana =>
            DateFormat('EEE', 'pt_BR').format(DateTime(start.year, start.month, start.day + i)).substring(0, 3),
          PeriodKind.mes => i == 0 || (i + 1) % 5 == 0 ? '${i + 1}' : '',
        };

    return SizedBox(
      height: 190,
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 44,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_axis(top), style: small),
                  Text(_axis(top ~/ 2), style: small),
                  Text('0', style: small),
                ]),
          ),
        ),
        Expanded(
          child: Column(children: [
            const SizedBox(height: 7),
            Expanded(
              child: Stack(children: [
                Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  for (var i = 0; i < 3; i++) Divider(height: 1, thickness: 1, color: c.outlineVariant),
                ]),
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var i = 0; i < values.length; i++)
                    Expanded(
                      child: Tooltip(
                        message: '${full(i)}: ${formatMinutes(values[i])}',
                        triggerMode: TooltipTriggerMode.tap,
                        // Transparente para a coluna toda reagir, não só a barra.
                        child: Container(
                          color: Colors.transparent,
                          alignment: Alignment.bottomCenter,
                          padding: const EdgeInsets.symmetric(horizontal: 1),
                          child: FractionallySizedBox(
                            heightFactor: values[i] / top,
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 24),
                              decoration: BoxDecoration(
                                  color: c.primary,
                                  borderRadius:
                                      const BorderRadius.vertical(top: Radius.circular(4))),
                            ),
                          ),
                        ),
                      ),
                    ),
                ]),
              ]),
            ),
            SizedBox(
              height: 20,
              child: Row(children: [
                for (var i = 0; i < values.length; i++)
                  Expanded(
                      // No mês as colunas são estreitas e o rótulo passa da largura delas.
                      child: OverflowBox(
                          minWidth: 0,
                          maxWidth: double.infinity,
                          child: Text(tick(i),
                              textAlign: TextAlign.center, style: small, maxLines: 1))),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }

  static String _axis(int m) =>
      m % 60 == 0 ? '${m ~/ 60}h' : (m > 60 ? '${(m / 60).toStringAsFixed(1).replaceAll('.', ',')}h' : '$m min');

  static int _ceiling(int m) {
    for (final h in [1, 2, 4, 6, 8, 10, 12, 16, 20, 24, 40, 60, 80, 100, 150, 200, 300, 400, 600]) {
      if (m <= h * 60) return h * 60;
    }
    return m;
  }
}

class _Bars extends StatelessWidget {
  const _Bars(this.rows);
  final List<(String, int, VoidCallback?)> rows;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final top = max(1, rows.map((r) => r.$2).reduce(max));
    return Column(children: [
      for (final (label, value, tap) in rows)
        InkWell(
          onTap: tap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 12),
                Text(formatMinutes(value), style: TextStyle(color: c.onSurfaceVariant)),
              ]),
              const SizedBox(height: 5),
              FractionallySizedBox(
                widthFactor: max(.005, value / top),
                child: Container(
                    height: 8,
                    decoration: BoxDecoration(
                        color: c.primary,
                        borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)))),
              ),
            ]),
          ),
        ),
    ]);
  }
}
