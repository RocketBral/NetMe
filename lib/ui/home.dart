import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/library.dart';
import '../core/models.dart';
import 'common.dart';
import 'detail.dart';
import 'inbox.dart';
import 'search.dart';

enum Sort {
  recente('Mais recentes'),
  nota('Maior nota'),
  alfabetica('A a Z');

  const Sort(this.label);
  final String label;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Category? _category;
  Status? _status;
  bool _owned = false;
  Sort _sort = Sort.recente;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final pending = lib.pending.length;
    final watching = lib.titles
        .where((t) => t.status == Status.assistindo && t.next != null)
        .toList()
      ..sort((a, b) => _recency(b).compareTo(_recency(a)));
    final shelf = lib.titles.where((t) => t.status != Status.querVer).toList();
    final items = shelf
        .where((t) =>
            (_category == null || t.category == _category) &&
            (_status == null || t.status == _status) &&
            (!_owned || t.entry.owned))
        .toList()
      ..sort((a, b) => switch (_sort) {
            Sort.recente => _recency(b).compareTo(_recency(a)),
            Sort.nota => (b.score ?? -1).compareTo(a.score ?? -1),
            Sort.alfabetica => normalize(a.meta.title).compareTo(normalize(b.meta.title)),
          });

    return CustomScrollView(slivers: [
      const SliverToBoxAdapter(child: SearchLauncher()),
      if (pending > 0)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.sensors),
                title: Text(pending == 1
                    ? '1 sessão detectada para conferir'
                    : '$pending sessões detectadas para conferir'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                    context, MaterialPageRoute<void>(builder: (_) => const InboxPage())),
              ),
            ),
          ),
        ),
      if (watching.isNotEmpty) ...[
        const SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(child: SectionTitle('Continuar assistindo'))),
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
      if (shelf.isEmpty)
        const SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(Icons.movie_filter_outlined, 'Sua estante está vazia',
              'Busque um filme ou série acima, em português ou no idioma original, e marque o que já viu.'),
        )
      else ...[
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: SectionTitle('Sua estante',
                trailing: PopupMenuButton<Sort>(
                  tooltip: 'Ordenar',
                  initialValue: _sort,
                  onSelected: (s) => setState(() => _sort = s),
                  itemBuilder: (_) => [
                    for (final s in Sort.values) PopupMenuItem(value: s, child: Text(s.label)),
                  ],
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.swap_vert, size: 18),
                    const SizedBox(width: 4),
                    Text(_sort.label),
                  ]),
                )),
          ),
        ),
        SliverToBoxAdapter(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, children: [
              for (final s in [Status.assistindo, Status.visto, Status.abandonado])
                FilterChip(
                    label: Text(s.label),
                    selected: _status == s,
                    onSelected: (v) => setState(() => _status = v ? s : null)),
              FilterChip(
                  avatar: const Icon(Icons.album, size: 18),
                  label: const Text('Meu arquivo'),
                  selected: _owned,
                  onSelected: (v) => setState(() => _owned = v)),
              for (final c in Category.values)
                if (shelf.any((t) => t.category == c))
                  FilterChip(
                      label: Text(c.plural),
                      selected: _category == c,
                      onSelected: (v) => setState(() => _category = v ? c : null)),
            ]),
          ),
        ),
        if (items.isEmpty)
          const SliverToBoxAdapter(
              child: EmptyState(Icons.filter_alt_off_outlined, 'Nada com esses filtros',
                  'Tire algum filtro para ver mais títulos.'))
        else
          TitleGrid(items),
      ],
    ]);
  }

  static DateTime _recency(Work t) =>
      t.lastWatched ?? DateTime.fromMillisecondsSinceEpoch(t.entry.addedAt);
}

class TitleGrid extends StatelessWidget {
  const TitleGrid(this.items, {super.key});
  final List<Work> items;
  @override
  Widget build(BuildContext context) => SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        sliver: SliverLayoutBuilder(builder: (context, box) {
          const gap = 14.0;
          final columns = ((box.crossAxisExtent + gap) / (170 + gap)).ceil();
          final width = (box.crossAxisExtent - gap * (columns - 1)) / columns;
          // Altura exata da capa 2:3 mais as duas linhas de texto.
          final text = MediaQuery.textScalerOf(context).scale(22) + 32;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisExtent: width * 1.5 + text,
                crossAxisSpacing: gap,
                mainAxisSpacing: 16),
            itemCount: items.length,
            itemBuilder: (_, i) => TitleCard(items[i]),
          );
        }),
      );
}

class TitleCard extends StatelessWidget {
  const TitleCard(this.title, {super.key});
  final Work title;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant);
    final score = title.score;
    final seal = title.worstSeal;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => openDetail(context, title.meta),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Stack(children: [
            Cover(title.meta),
            if (title.entry.owned)
              const Positioned(
                right: 6,
                top: 6,
                child: Tooltip(
                  message: 'No seu arquivo pessoal',
                  child: CircleAvatar(
                      radius: 13,
                      backgroundColor: Colors.black87,
                      child: Icon(Icons.album, size: 17, color: Colors.white)),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 6),
        Text(title.meta.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        SizedBox(
          height: 22,
          child: Row(children: [
            if (score != null) ...[ScoreText(score), const SizedBox(width: 6)],
            if (seal != null) SealIcon(seal, size: 17),
            for (final m in title.markers)
              Padding(padding: const EdgeInsets.only(left: 4), child: MarkerIcon(m)),
            if (score == null && seal == null)
              Expanded(
                  child: Text(
                      title.status == Status.assistindo && title.meta.isTv
                          ? '${title.watchedCount} de ${title.airedCount} eps.'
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
                    Text(title.meta.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text('T$season E${ep.number} · ${ep.name}',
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
            IconButton(
              tooltip: 'Marcar T$season E${ep.number} como visto agora',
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

class WishlistPage extends StatelessWidget {
  const WishlistPage({super.key});
  @override
  Widget build(BuildContext context) {
    final items = context.watch<Library>().titles.where((t) => t.status == Status.querVer).toList()
      ..sort((a, b) => b.entry.addedAt.compareTo(a.entry.addedAt));
    return CustomScrollView(slivers: [
      const SliverToBoxAdapter(child: SearchLauncher()),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(
          child: SectionTitle('Quero ver',
              trailing: items.length < 2
                  ? null
                  : TextButton.icon(
                      icon: const Icon(Icons.casino_outlined),
                      label: const Text('Sortear'),
                      onPressed: () => openDetail(context, (items.toList()..shuffle()).first.meta))),
        ),
      ),
      if (items.isEmpty)
        const SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(Icons.bookmark_add_outlined, 'Nada na lista ainda',
              'Na busca, toque no marcador ao lado de um título para guardá-lo aqui.'),
        )
      else
        TitleGrid(items),
    ]);
  }
}
