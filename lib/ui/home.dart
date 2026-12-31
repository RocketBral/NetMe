import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/lang.dart';
import '../core/library.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/shelves.dart';
import '../core/tracker.dart';
import '../core/videos.dart';
import 'auto_seal.dart';
import 'common.dart';
import 'detail.dart';
import 'finished.dart';
import 'inbox.dart';
import 'player/player_page.dart';
import 'profiles.dart';
import 'recap_card.dart';
import 'search.dart';
import 'segments.dart';

enum Sort {
  recente('Mais recentes'),
  nota('Maior nota'),
  alfabetica('A a Z');

  const Sort(this._label);
  final String _label;
  String get label => tr(_label);
}

class _TopBar extends StatelessWidget {
  const _TopBar();
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
          child: Row(children: [
            // Do tamanho do perfil, para a busca ficar bem no meio.
            if (box.maxWidth > barWidth) const SizedBox(width: 52),
            const Expanded(child: SearchLauncher()),
            const SizedBox(width: 4),
            const ProfileButton(),
          ]),
        ),
      );
}

/// Tudo, Filmes, Séries... Só as categorias que existem em [works].
class CategoryBar extends StatelessWidget {
  const CategoryBar(this.works, this.selected, this.onSelected, {super.key});
  final Iterable<Work> works;
  final Category? selected;
  final ValueChanged<Category?> onSelected;

  /// Nulo se a categoria escolhida deixou de existir na lista.
  static Category? valid(Iterable<Work> works, Category? c) =>
      works.any((w) => w.category == c) ? c : null;

  @override
  Widget build(BuildContext context) => Middle(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: Segments<Category?>.line([
          Segment(null, tr('Tudo')),
          for (final c in Category.values)
            if (works.any((w) => w.category == c)) Segment(c, c.plural),
        ], selected, onSelected),
      );
}

/// O que a detecção está vendo agora, para você saber que funciona.
class LiveCard extends StatefulWidget {
  const LiveCard({super.key});
  @override
  State<LiveCard> createState() => _LiveCardState();
}

class _LiveCardState extends State<LiveCard> with WidgetsBindingObserver {
  late final _tracker = context.read<Tracker>();
  late final Timer _timer;
  List<Live> _live = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _look());
    _look();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _look();
  }

  Future<void> _look() async {
    if (!_tracker.enabled && _live.isEmpty) return;
    try {
      await _tracker.drain(again: false);
      final now = await _tracker.live();
      if (mounted) setState(() => _live = now);
    } on MissingPluginException {
      return; // nos testes não há serviço nativo
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    return Column(children: [
      for (final l in _live)
        Middle(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              ListTile(
                leading: Icon(l.paused ? Icons.pause_circle_outline : Icons.play_circle_outline),
                title: Text(_name(lib, l), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text([
                  '${l.paused ? tr('Pausado') : tr('Assistindo agora')} · ${serviceName(l.playing.service)}',
                  if (l.minutes > 0) formatMinutes(l.minutes),
                ].join(' · ')),
              ),
              if (l.fraction != null) LinearProgressIndicator(value: l.fraction, minHeight: 3),
            ]),
          ),
        ),
    ]);
  }

  String _name(Library lib, Live l) {
    final p = l.playing;
    final m = suggest(lib, Detection('', p.service, p.texts, DateTime.now(), l.minutes));
    if (m == null) {
      return parseTexts(p.texts).noShow ? episodeLabel(p.texts) : textsLabel(p.texts);
    }
    if (!m.title.meta.isTv || !m.complete) return m.title.meta.title;
    return tr('{0} · T{1} E{2}', [m.title.meta.title, m.season, m.episode]);
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Category? _category;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final seed = context.select<Session, int>((s) => s.seed);
    final all = lib.titles.toList();
    final category = CategoryBar.valid(all, _category);
    final pending = visiblePending(lib).length;
    final watching = all
        .where((t) =>
            t.status == Status.assistindo &&
            t.next != null &&
            (category == null || t.category == category))
        .toList()
      ..sort((a, b) => recency(b).compareTo(recency(a)));
    final shelves = homeShelves(all, seed, category);

    return CustomScrollView(slivers: [
      const SliverToBoxAdapter(child: _TopBar()),
      if (all.isNotEmpty)
        SliverToBoxAdapter(
            child: CategoryBar(all, category, (c) => setState(() => _category = c))),
      const SliverToBoxAdapter(
          child: Middle(padding: EdgeInsets.symmetric(horizontal: 16), child: RecapCard())),
      const SliverToBoxAdapter(child: LiveCard()),
      if (pending > 0)
        SliverToBoxAdapter(
          child: Middle(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.sensors),
                title: Text(pending == 1
                    ? tr('1 sessão detectada para conferir')
                    : tr('{0} sessões detectadas para conferir', [pending])),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                    context, MaterialPageRoute<void>(builder: (_) => const InboxPage())),
              ),
            ),
          ),
        ),
      if (watching.isNotEmpty) ...[
        SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(child: SectionTitle(tr('Continuar assistindo')))),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 112,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: watching.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => _ContinueCard(watching[i]),
            ),
          ),
        ),
      ],
      if (all.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(Icons.movie_filter_outlined, tr('Sua estante está vazia'),
              tr('Busque um filme ou série acima, em português ou no idioma original, e marque o que já viu.')),
        )
      else ...[
        SliverList.builder(
            itemCount: shelves.length,
            itemBuilder: (_, i) => ShelfRow(shelves[i],
                onOpen: shelves[i].name == tr('Concluídos') ? () => openFinished(context) : null)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                  icon: const Icon(Icons.grid_view),
                  label: Text(tr('Ver a estante completa')),
                  onPressed: () => _openShelf(
                      context,
                      Shelf(tr('Estante completa'), [
                        for (final t in all)
                          if (category == null || t.category == category) t,
                      ]))),
            ),
          ),
        ),
      ],
    ]);
  }
}

void _openShelf(BuildContext context, Shelf shelf) => Navigator.push(
    context, MaterialPageRoute<void>(builder: (_) => ShelfPage(shelf)));

/// Quando você viu pela última vez.
String doneLabel(Work w) => switch (w.lastDone) {
      final DateTime d => shortDate.format(d),
      _ => tr('Sem data'),
    };

/// Um bloco horizontal, com o logo quando é de um serviço.
class ShelfRow extends StatelessWidget {
  const ShelfRow(this.shelf, {super.key, this.onOpen});
  final Shelf shelf;

  /// No lugar da grade com todos os títulos do bloco.
  final VoidCallback? onOpen;
  static const _width = 128.0;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onOpen ?? () => _openShelf(context, shelf),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              if (shelf.logo != null) ...[
                ServiceLogo(shelf.name, shelf.logo, size: 28),
                const SizedBox(width: 10),
              ],
              Flexible(
                  child: Text(shelf.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
              Icon(Icons.chevron_right,
                  semanticLabel: tr('Ver tudo'), color: t.colorScheme.onSurfaceVariant),
            ]),
          ),
        ),
      ),
      SizedBox(
        height: _width * 1.5 + TitleCard.textHeight(context, dated: shelf.dated),
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          scrollDirection: Axis.horizontal,
          itemCount: shelf.items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (_, i) => SizedBox(width: _width, child: TitleCard(shelf.items[i], dated: shelf.dated)),
        ),
      ),
    ]);
  }
}

/// Um bloco aberto inteiro, em grade.
class ShelfPage extends StatefulWidget {
  const ShelfPage(this.shelf, {super.key});
  final Shelf shelf;
  @override
  State<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends State<ShelfPage> {
  Sort _sort = Sort.recente;
  Category? _category;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final all = [
      for (final w in widget.shelf.items)
        ?lib.see(w.id),
    ];
    final category = CategoryBar.valid(all, _category);
    final items = all.where((t) => category == null || t.category == category).toList()
      ..sort((a, b) => switch (_sort) {
            Sort.recente => recency(b).compareTo(recency(a)),
            Sort.nota => (b.score ?? -1).compareTo(a.score ?? -1),
            Sort.alfabetica => normalize(a.meta.title).compareTo(normalize(b.meta.title)),
          });
    return Scaffold(
      appBar: AppBar(title: Text(widget.shelf.name), actions: [
        PopupMenuButton<Sort>(
          tooltip: tr('Ordenar'),
          initialValue: _sort,
          icon: const Icon(Icons.swap_vert),
          onSelected: (s) => setState(() => _sort = s),
          itemBuilder: (_) => [
            for (final s in Sort.values) PopupMenuItem(value: s, child: Text(s.label)),
          ],
        ),
      ]),
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
            child: CategoryBar(all, category, (c) => setState(() => _category = c))),
        TitleGrid(items, dated: widget.shelf.dated),
      ]),
    );
  }
}

class TitleGrid extends StatelessWidget {
  const TitleGrid(this.items, {super.key, this.dated = false});
  final List<Work> items;
  final bool dated;
  @override
  Widget build(BuildContext context) => SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        sliver: SliverLayoutBuilder(builder: (context, box) {
          const gap = 14.0;
          final columns = ((box.crossAxisExtent + gap) / (170 + gap)).ceil();
          final width = (box.crossAxisExtent - gap * (columns - 1)) / columns;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisExtent: width * 1.5 + TitleCard.textHeight(context, dated: dated),
                crossAxisSpacing: gap,
                mainAxisSpacing: 16),
            itemCount: items.length,
            itemBuilder: (_, i) => TitleCard(items[i], dated: dated),
          );
        }),
      );
}

class TitleCard extends StatelessWidget {
  const TitleCard(this.title, {super.key, this.dated = false});
  final Work title;

  /// Mostra quando você viu e, numa série em aberto, as temporadas concluídas.
  final bool dated;

  /// Altura das linhas abaixo da capa 2:3.
  static double textHeight(BuildContext context, {bool dated = false}) =>
      MediaQuery.textScalerOf(context).scale(dated ? 40 : 22) + 32;

  /// "T1", "T1–T3" ou "T1, T4".
  static String seasonsLabel(List<int> s) => s.length > 1 && s.last - s.first == s.length - 1
      ? '${tr('T{0}', [s.first])}–${tr('T{0}', [s.last])}'
      : [for (final n in s) tr('T{0}', [n])].join(', ');

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant);
    final score = title.score;
    final seal = title.worstSeal;
    Widget badge(IconData icon, String tip) => Tooltip(
        message: tip,
        child: CircleAvatar(
            radius: 13,
            backgroundColor: Colors.black87,
            child: Icon(icon, size: 16, color: Colors.white)));
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => openDetail(context, title.meta),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Stack(children: [
            Cover(title.meta),
            if (title.entry.owned)
              Positioned(right: 6, top: 6, child: badge(Icons.album, tr('No seu acervo pessoal'))),
            if (title.entry.hidden)
              Positioned(left: 6, top: 6, child: badge(Icons.lock, tr('Título oculto'))),
            if (title.allAuto)
              const Positioned(right: 6, bottom: 6, child: AutoSeal(size: 30)),
            if (dated && title.meta.isTv && !title.finished)
              Positioned(
                left: 6,
                right: 6,
                bottom: 6,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                        color: Colors.black87, borderRadius: BorderRadius.circular(6)),
                    child: Text(seasonsLabel(title.doneSeasons),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 6),
        Text(title.meta.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        if (dated)
          Row(children: [
            Icon(Icons.history,
                size: 14, color: t.colorScheme.onSurfaceVariant, semanticLabel: tr('Visto')),
            const SizedBox(width: 4),
            Flexible(
                child: Text(doneLabel(title),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: muted)),
          ]),
        const SizedBox(height: 2),
        SizedBox(
          height: 22,
          child: Row(children: [
            if (score != null) ...[ScoreText(score), const SizedBox(width: 6)],
            if (seal != null) SealIcon(seal, size: 17),
            // Nos blocos, a capa é estreita: até três marcadores.
            for (final m in title.markers.take(3))
              Padding(padding: const EdgeInsets.only(left: 4), child: MarkerIcon(m)),
            if (score == null && seal == null)
              Expanded(
                  child: Text(
                      title.status == Status.assistindo && title.meta.isTv
                          ? tr('{0} de {1} eps.', [title.watchedCount, title.airedCount])
                          : '${title.meta.year ?? title.category.label}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted)),
          ]),
        ),
      ]),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard(this.title);
  final Work title;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final (season, ep) = title.next!;
    final file = context.watch<Videos>().fileOf(title.id, season, ep.number);
    return SizedBox(
      width: 310,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openDetail(context, title.meta),
          child: Row(children: [
            Cover(title.meta, width: 74, radius: 0),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TitleText(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(tr('T{0} E{1} · {2}', [season, ep.number, ep.name]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                        value: title.watchedCount / title.airedCount,
                        borderRadius: BorderRadius.circular(4),
                        backgroundColor: t.colorScheme.surfaceContainerHighest),
                  ]),
            ),
            if (file != null)
              IconButton(
                  tooltip: tr('Assistir T{0} E{1}', [season, ep.number]),
                  icon: const Icon(Icons.play_circle_outline),
                  onPressed: () => playVideo(context, file)),
            IconButton(
              tooltip: tr('Marcar T{0} E{1} como visto agora', [season, ep.number]),
              icon: const Icon(Icons.check_circle_outline),
              onPressed: () => context
                  .read<Library>()
                  .watch(title.meta, [(season, ep.number)], DateTime.now()),
            ),
          ]),
        ),
      ),
    );
  }
}

class WishlistPage extends StatefulWidget {
  const WishlistPage({super.key});
  @override
  State<WishlistPage> createState() => _WishlistPageState();
}

class _WishlistPageState extends State<WishlistPage> {
  Category? _category;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final all = lib.wishTitles.toList();
    final category = CategoryBar.valid(all, _category);
    final draw = [
      for (final t in all)
        if (category == null || t.category == category) t,
    ];
    final shelves = wishShelves(all, category);
    return CustomScrollView(slivers: [
      const SliverToBoxAdapter(child: _TopBar()),
      if (all.isNotEmpty)
        SliverToBoxAdapter(
            child: CategoryBar(all, category, (c) => setState(() => _category = c))),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(
          child: SectionTitle(tr('Minha Lista'),
              trailing: draw.length < 2
                  ? null
                  : TextButton.icon(
                      icon: const Icon(Icons.casino_outlined),
                      label: Text(tr('Sortear')),
                      onPressed: () => openDetail(context, (draw..shuffle()).first.meta))),
        ),
      ),
      if (all.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(Icons.bookmark_add_outlined, tr('Nada na lista ainda'),
              tr('Na busca, toque no marcador ao lado de um título para guardá-lo aqui.')),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 28),
          sliver: SliverList.builder(
              itemCount: shelves.length, itemBuilder: (_, i) => ShelfRow(shelves[i])),
        ),
    ]);
  }
}
