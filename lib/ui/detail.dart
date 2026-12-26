import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/library.dart';
import '../core/models.dart';
import '../core/tmdb.dart';
import 'common.dart';
import 'rating_sheet.dart';

void openDetail(BuildContext context, Meta meta) => Navigator.push(
    context, MaterialPageRoute<void>(builder: (_) => DetailPage(meta)));

class DetailPage extends StatefulWidget {
  const DetailPage(this.initial, {super.key});
  final Meta initial;
  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  late Meta _meta = widget.initial;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_meta.fetchedAt == 0) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final lib = context.read<Library>();
    try {
      final m = await lib.tmdb.details(_meta.isTv, _meta.tmdbId);
      if (lib.find(m.id) != null) await lib.ensure(m);
      if (mounted) setState(() => _meta = m);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final saved = lib.find(_meta.id);
    final meta = saved != null && saved.meta.fetchedAt >= _meta.fetchedAt ? saved.meta : _meta;
    final title = saved ?? Work(meta, const Entry(), const {}, const [], DateTime.now());
    final ready = meta.fetchedAt > 0;

    return Scaffold(
      appBar: AppBar(actions: [
        IconButton(
            tooltip: 'Atualizar dados', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        if (saved != null)
          PopupMenuButton<void>(
            itemBuilder: (_) => [
              PopupMenuItem(
                  onTap: () => _pickCategory(context, title), child: const Text('Mudar categoria')),
              PopupMenuItem(
                  onTap: () async {
                    if (await confirm(context, 'Excluir "${meta.title}"?',
                        'Notas, selos e datas deste título serão apagados em todos os aparelhos da conta.', 'Excluir')) {
                      await lib.delete(title);
                      if (context.mounted) Navigator.pop(context);
                    }
                  },
                  child: const Text('Excluir do NetMe')),
            ],
          ),
      ]),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: [
            _Header(title, meta),
            if (_loading)
              const Padding(padding: EdgeInsets.only(top: 16), child: LinearProgressIndicator()),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Card(
                    child: ListTile(
                        leading: const Icon(Icons.cloud_off_outlined),
                        title: Text(_error!),
                        trailing: TextButton(onPressed: _load, child: const Text('Tentar de novo')))),
              ),
            if (ready) ...[
              const SizedBox(height: 16),
              _Actions(title, meta),
              _Providers(meta),
              if (meta.overview.isNotEmpty) ...[
                const SectionTitle('Sinopse'),
                Text(meta.overview, style: const TextStyle(height: 1.5)),
              ],
              if (meta.isTv) ...[
                const SectionTitle('Temporadas'),
                for (final s in [...meta.regular, ...meta.seasons.where((s) => s.number == 0)])
                  Padding(padding: const EdgeInsets.only(bottom: 10), child: _SeasonCard(title, meta, s)),
              ] else
                _MovieSection(title, meta),
            ],
          ]),
        ),
      ),
    );
  }

  Future<void> _pickCategory(BuildContext context, Work t) async {
    final c = await showDialog<Category>(
        context: context,
        builder: (context) => SimpleDialog(title: const Text('Categoria'), children: [
              for (final c in Category.values)
                ListTile(
                    leading: Icon(c.icon),
                    title: Text(c.label),
                    selected: t.category == c,
                    onTap: () => Navigator.pop(context, c)),
            ]));
    if (c != null && context.mounted) {
      await context.read<Library>().edit(t.meta, (e) => e.copyWith(category: c));
    }
  }
}

class _Header extends StatelessWidget {
  const _Header(this.title, this.meta);
  final Work title;
  final Meta meta;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = TextStyle(color: t.colorScheme.onSurfaceVariant);
    final score = title.score;
    final seal = title.worstSeal;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Cover(meta, width: 130),
      const SizedBox(width: 18),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(meta.title, style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          if (normalize(meta.originalTitle) != normalize(meta.title))
            Text(meta.originalTitle, style: muted.copyWith(fontStyle: FontStyle.italic)),
          const SizedBox(height: 6),
          Text(
              [
                title.category.label,
                if (meta.year != null) '${meta.year}',
                if (!meta.isTv && meta.runtime != null) formatMinutes(meta.runtime!),
                if (meta.isTv && meta.regular.isNotEmpty)
                  '${meta.regular.length} temporada${meta.regular.length == 1 ? '' : 's'}',
                ...meta.genres.take(3),
              ].join(' · '),
              style: muted),
          if (score != null || seal != null) ...[
            const SizedBox(height: 14),
            Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (score != null)
                ScoreText(score, style: TextStyle(fontSize: 34, color: t.colorScheme.primary)),
              if (seal != null)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  SealIcon(seal, size: 22),
                  const SizedBox(width: 6),
                  Flexible(child: Text(seal.label)),
                ]),
              for (final m in title.markers) MarkerIcon(m, size: 20),
            ]),
            if (title.ratings.length > 1)
              Text('Média e pior selo de ${title.ratings.length} temporadas', style: muted),
          ],
        ]),
      ),
    ]);
  }
}

class _Actions extends StatelessWidget {
  const _Actions(this.title, this.meta);
  final Work title;
  final Meta meta;
  @override
  Widget build(BuildContext context) {
    final lib = context.read<Library>();
    final e = title.entry;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      if (title.watches.isEmpty)
        FilterChip(
            avatar: Icon(e.wish ? Icons.bookmark : Icons.bookmark_add_outlined, size: 18),
            showCheckmark: false,
            label: const Text('Quero ver'),
            selected: e.wish,
            onSelected: (v) => lib.edit(meta, (e) => e.copyWith(wish: v))),
      FilterChip(
          avatar: const Icon(Icons.album, size: 18),
          showCheckmark: false,
          label: const Text('Tenho no meu arquivo'),
          selected: e.owned,
          onSelected: (v) => lib.edit(meta, (e) => e.copyWith(owned: v))),
      if (e.dropped || title.watches.isNotEmpty)
        FilterChip(
            avatar: const Icon(Icons.do_not_disturb_on_outlined, size: 18),
            showCheckmark: false,
            label: const Text('Abandonei'),
            selected: e.dropped,
            onSelected: (v) => lib.edit(meta, (e) => e.copyWith(dropped: v))),
    ]);
  }
}

class _Providers extends StatelessWidget {
  const _Providers(this.meta);
  final Meta meta;
  static const _labels = {
    'assinatura': 'Assinatura',
    'gratis': 'Grátis',
    'aluguel': 'Aluguel',
    'compra': 'Compra',
  };
  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionTitle('Onde assistir no Brasil'),
      if (meta.providers.isEmpty) Text('Nenhum serviço informado no momento.', style: muted),
      for (final e in _labels.entries)
        if (meta.providers[e.key] case final List<String> names)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 84, child: Text(e.value, style: muted)),
              Expanded(child: Text(names.join(', '))),
            ]),
          ),
      Row(children: [
        Text('Dados: JustWatch', style: muted.copyWith(fontSize: 12)),
        if (meta.providersLink != null)
          TextButton(
              onPressed: () =>
                  launchUrl(Uri.parse(meta.providersLink!), mode: LaunchMode.externalApplication),
              child: const Text('Ver ofertas')),
      ]),
    ]);
  }
}

class _MovieSection extends StatelessWidget {
  const _MovieSection(this.title, this.meta);
  final Work title;
  final Meta meta;
  @override
  Widget build(BuildContext context) {
    final lib = context.read<Library>();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionTitle('Seu registro'),
      Wrap(spacing: 10, runSpacing: 10, children: [
        FilledButton.icon(
            icon: const Icon(Icons.check),
            label: Text(title.watches.isEmpty ? 'Já assisti' : 'Assisti de novo'),
            onPressed: () async {
              final when = await askWhen(context);
              if (when != null) await lib.watch(meta, [(0, 0)], when.$1);
            }),
        OutlinedButton.icon(
            icon: const Icon(Icons.star_outline),
            label: Text(title.ratings.isEmpty ? 'Avaliar' : 'Editar avaliação'),
            onPressed: () => showRatingSheet(context, meta, 0, title.ratings[0])),
      ]),
      if (title.ratings[0]?.comment case final String c when c.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 12), child: Text('"$c"')),
      const SizedBox(height: 12),
      WatchHistory(title.watches),
    ]);
  }
}

class WatchHistory extends StatelessWidget {
  const WatchHistory(this.watches, {super.key});
  final List<Watch> watches;
  @override
  Widget build(BuildContext context) {
    final lib = context.read<Library>();
    return Column(children: [
      for (final w in watches.reversed)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(w.auto ? Icons.sensors : Icons.event_available),
          title: Text(w.at == null ? 'Data não informada' : dateTimeFormat.format(w.at!)),
          subtitle: Text([formatMinutes(w.minutes), ?w.service].join(' · ')),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
                tooltip: 'Editar',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _edit(context, w)),
            IconButton(
                tooltip: 'Apagar este registro',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => lib.unwatch([w])),
          ]),
        ),
    ]);
  }

  Future<void> _edit(BuildContext context, Watch w) async {
    final minutes = TextEditingController(text: '${w.minutes}');
    var at = w.at;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: const Text('Editar registro'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(at == null ? 'Sem data' : dateTimeFormat.format(at!)),
                onTap: () async {
                  final d = await pickDateTime(context, at ?? DateTime.now());
                  if (d != null) set(() => at = d);
                }),
            TextField(
                controller: minutes,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Minutos assistidos')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Salvar')),
          ],
        ),
      ),
    );
    final m = int.tryParse(minutes.text);
    if (ok == true && m != null && m >= 0 && context.mounted) {
      await context.read<Library>().updateWatch(w, at: at, minutes: m);
    }
  }
}

class _SeasonCard extends StatelessWidget {
  const _SeasonCard(this.title, this.meta, this.season);
  final Work title;
  final Meta meta;
  final Season season;

  @override
  Widget build(BuildContext context) {
    final lib = context.read<Library>();
    final t = Theme.of(context);
    final now = DateTime.now();
    final n = season.number;
    final aired = season.aired(now).toList();
    final seen = aired.where((e) => title.timesSeen(n, e.number) > 0).length;
    final rating = title.ratings[n];
    final total = aired.fold(0, (s, e) => s + meta.minutesFor(n, e.number));
    final unseen = [
      for (final e in aired)
        if (title.timesSeen(n, e.number) == 0) (n, e.number),
    ];

    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        initiallyExpanded: title.next?.$1 == n && seen > 0,
        title: Text(season.name.isEmpty ? 'Temporada $n' : season.name),
        subtitle: Text(aired.isEmpty
            ? (season.airDate == null
                ? 'Sem data de estreia'
                : 'Estreia em ${dateFormat.format(season.airDate!)}')
            : '$seen de ${aired.length} episódios · ${formatMinutes(total)}'),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (rating?.score != null) ScoreText(rating!.score!.toDouble()),
          if (rating?.seal != null)
            Padding(padding: const EdgeInsets.only(left: 6), child: SealIcon(rating!.seal!)),
          for (final m in rating?.markers ?? const <Marker>{})
            Padding(padding: const EdgeInsets.only(left: 4), child: MarkerIcon(m)),
          const Icon(Icons.expand_more),
        ]),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                    icon: const Icon(Icons.star_outline),
                    label: Text(rating == null ? 'Avaliar temporada' : 'Editar avaliação'),
                    onPressed: () => showRatingSheet(context, meta, n, rating)),
                if (aired.isNotEmpty)
                  TextButton.icon(
                      icon: const Icon(Icons.done_all),
                      label: Text(unseen.isEmpty ? 'Vi tudo de novo' : 'Marcar o que falta'),
                      onPressed: () async {
                        final when = await askWhen(context);
                        if (when == null) return;
                        await lib.watch(meta,
                            unseen.isEmpty ? [for (final e in aired) (n, e.number)] : unseen, when.$1);
                      }),
              ]),
            ),
          ),
          if (rating != null && rating.comment.isNotEmpty)
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Align(alignment: Alignment.centerLeft, child: Text('"${rating.comment}"'))),
          for (final e in season.episodes)
            _EpisodeTile(title, meta, n, e, e.airedBy(now), t),
        ],
      ),
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile(this.title, this.meta, this.season, this.ep, this.aired, this.theme);
  final Work title;
  final Meta meta;
  final int season;
  final Episode ep;
  final bool aired;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final lib = context.read<Library>();
    final seen = title.seen(season, ep.number);
    final slot = [(season, ep.number)];
    return ListTile(
      enabled: aired,
      leading: Checkbox(
        value: seen.isNotEmpty,
        semanticLabel: 'Episódio ${ep.number} visto',
        onChanged: !aired
            ? null
            : (v) async {
                if (v == true) return lib.watch(meta, slot, DateTime.now());
                if (seen.length == 1 ||
                    await confirm(context, 'Desmarcar episódio?',
                        'Você tem ${seen.length} registros dele. Todos serão apagados.', 'Apagar')) {
                  await lib.unwatch(seen);
                }
              },
      ),
      title: Text('${ep.number}. ${ep.name}'),
      subtitle: Text([
        if (ep.runtime != null) formatMinutes(ep.runtime!),
        if (!aired)
          ep.airDate == null ? 'Sem data' : 'Estreia em ${dateFormat.format(ep.airDate!)}'
        else if (seen.isNotEmpty)
          seen.last.at == null ? 'Visto' : 'Visto em ${dateFormat.format(seen.last.at!)}',
        if (seen.length > 1) '${seen.length} vezes',
      ].join(' · ')),
      trailing: !aired
          ? null
          : PopupMenuButton<void>(
              tooltip: 'Opções do episódio',
              itemBuilder: (_) => [
                PopupMenuItem(
                    onTap: () async {
                      final when = await askWhen(context);
                      if (when != null) await lib.watch(meta, slot, when.$1);
                    },
                    child: Text(seen.isEmpty ? 'Marcar com data' : 'Assisti de novo')),
                if (seen.isNotEmpty)
                  PopupMenuItem(onTap: () => _history(context), child: const Text('Ver registros')),
              ],
            ),
    );
  }

  void _history(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (context) => Consumer<Library>(
          builder: (_, lib, _) => ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              children: [
                Text('T$season E${ep.number} · ${ep.name}', style: theme.textTheme.titleMedium),
                WatchHistory(lib.find(meta.id)?.seen(season, ep.number) ?? const []),
              ]),
        ),
      );
}
