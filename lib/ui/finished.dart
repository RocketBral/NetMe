import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/lang.dart';
import '../core/library.dart';
import '../core/models.dart';
import '../core/shelves.dart';
import '../core/videos.dart';
import 'back_steps.dart';
import 'common.dart';
import 'home.dart';

/// Como o app soube que você viu.
enum Origin {
  detectado('Detectado sozinho'),
  arquivo('Seus vídeos'),
  manual('Marcado por você');

  const Origin(this._label);
  final String _label;
  String get label => tr(_label);

  bool has(Watch w) => this == (w.service == Videos.service ? arquivo : w.auto ? detectado : manual);
}

void openFinished(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(
        builder: (_) => Scaffold(
            appBar: AppBar(title: Text(tr('Concluídos'))), body: const FinishedView())));

/// Tudo que você já terminou: em blocos ou, com algum filtro, em grade.
class FinishedView extends StatefulWidget {
  const FinishedView({super.key});
  @override
  State<FinishedView> createState() => _FinishedViewState();
}

class _FinishedViewState extends State<FinishedView> with BackStep {
  final _text = TextEditingController();
  Category? _category;
  int? _year; // zero para os sem data
  String? _genre;
  Seal? _seal;
  Origin? _origin;
  Sort? _sort;

  bool get _filtered =>
      _text.text.trim().isNotEmpty ||
      _year != null ||
      _genre != null ||
      _seal != null ||
      _origin != null ||
      _sort != null;

  void _clear() => setState(() {
        _text.clear();
        _year = _genre = _seal = _origin = _sort = null;
      });

  /// Voltar limpa os filtros antes de sair.
  @override
  bool stepBack() {
    if (!_filtered) return false;
    _clear();
    return true;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final all = lib.titles.where((w) => w.completed).toList();
    if (all.isEmpty) {
      return EmptyState(Icons.emoji_events_outlined, tr('Nada concluído ainda'),
          tr('Os filmes e as temporadas que você terminar ficam guardados aqui, mesmo se você apagar o vídeo.'));
    }
    final category = CategoryBar.valid(all, _category);
    final q = normalize(_text.text);
    Set<int> years(Work w) => {for (final x in w.doneWatches) x.at?.year ?? 0};
    final items = [
      for (final w in all)
        if ((category == null || w.category == category) &&
            (q.isEmpty || w.matches(q)) &&
            (_year == null || years(w).contains(_year)) &&
            (_genre == null || w.meta.genres.contains(_genre)) &&
            (_seal == null || w.ratings.values.any((r) => r.seal == _seal)) &&
            (_origin == null || w.doneWatches.any(_origin!.has)))
          w,
    ]..sort((a, b) => switch (_sort ?? Sort.recente) {
          Sort.recente => (b.lastDone ?? DateTime(1900)).compareTo(a.lastDone ?? DateTime(1900)),
          Sort.nota => (b.score ?? -1).compareTo(a.score ?? -1),
          Sort.alfabetica => normalize(a.meta.title).compareTo(normalize(b.meta.title)),
        });
    final shelves = _filtered ? const <Shelf>[] : finishedShelves(all, category);
    final seals = {for (final w in all) for (final r in w.ratings.values) ?r.seal};
    final genres = {for (final w in all) ...w.meta.genres}.toList()
      ..sort((a, b) => normalize(a).compareTo(normalize(b)));

    return CustomScrollView(slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: SearchBar(
                controller: _text,
                hintText: tr('Buscar nos concluídos'),
                leading: const Padding(
                    padding: EdgeInsets.only(left: 8, right: 4), child: Icon(Icons.search)),
                elevation: const WidgetStatePropertyAll(0),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
          child: CategoryBar(all, category, (c) => setState(() => _category = c))),
      SliverToBoxAdapter(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(children: [
            _Filter(tr('Ano'), [
              for (final y in {for (final w in all) ...years(w)}.toList()
                ..sort((a, b) => b.compareTo(a)))
                (y, y == 0 ? tr('Sem data') : '$y'),
            ], _year, (v) => setState(() => _year = v)),
            _Filter(tr('Gênero'), [for (final g in genres) (g, g)], _genre,
                (v) => setState(() => _genre = v)),
            _Filter(tr('Selo'), [
              for (final s in Seal.values) if (seals.contains(s)) (s, s.label),
            ], _seal, (v) => setState(() => _seal = v)),
            _Filter(tr('Origem'), [
              for (final o in Origin.values)
                if (all.any((w) => w.doneWatches.any(o.has))) (o, o.label),
            ], _origin, (v) => setState(() => _origin = v)),
            _Filter(tr('Ordenar'), [for (final s in Sort.values) (s, s.label)], _sort,
                (v) => setState(() => _sort = v),
                none: tr('Em blocos')),
            if (_filtered)
              TextButton.icon(
                  icon: const Icon(Icons.close), label: Text(tr('Limpar')), onPressed: _clear),
          ]),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        sliver: SliverToBoxAdapter(
          child: Text(
              items.length == 1
                  ? tr('1 título concluído')
                  : tr('{0} títulos concluídos', [items.length]),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
      ),
      if (!_filtered)
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 28),
          sliver: SliverList.builder(
              itemCount: shelves.length, itemBuilder: (_, i) => ShelfRow(shelves[i])),
        )
      else if (items.isEmpty)
        SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(Icons.search_off, tr('Nenhum concluído com esses filtros'),
                tr('Tire algum filtro para ver mais.')))
      else
        TitleGrid(items, dated: true),
    ]);
  }
}

/// Um filtro em forma de botão, que abre as opções.
class _Filter<T extends Object> extends StatelessWidget {
  const _Filter(this.name, this.options, this.value, this.onChanged, {this.none});
  final String name;
  final List<(T, String)> options;
  final T? value;
  final ValueChanged<T?> onChanged;

  /// Texto da opção que desliga o filtro.
  final String? none;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme;
    final on = value != null;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: PopupMenuButton<(T?,)>(
        tooltip: name,
        borderRadius: BorderRadius.circular(8),
        initialValue: (value,),
        onSelected: (v) => onChanged(v.$1),
        itemBuilder: (_) => [
          PopupMenuItem(value: (null,), child: Text(none ?? tr('Todos'))),
          for (final (v, label) in options) PopupMenuItem(value: (v,), child: Text(label)),
        ],
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
          decoration: BoxDecoration(
              color: on ? c.secondaryContainer : null,
              border: Border.all(color: on ? c.secondaryContainer : c.outline),
              borderRadius: BorderRadius.circular(8)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(options.where((o) => o.$1 == value).firstOrNull?.$2 ?? name,
                style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: on ? c.onSecondaryContainer : c.onSurface)),
            Icon(Icons.arrow_drop_down, color: on ? c.onSecondaryContainer : c.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}
