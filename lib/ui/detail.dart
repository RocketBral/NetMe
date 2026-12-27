import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/brands.dart';
import '../core/lang.dart';
import '../core/library.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/tmdb.dart';
import '../core/videos.dart';
import 'auto_seal.dart';
import 'common.dart';
import 'lock_ui.dart';
import 'player/player_page.dart';
import 'rating_sheet.dart';
import 'seasons.dart';

Future<void> openDetail(BuildContext context, Meta meta) => Navigator.push(
    context, MaterialPageRoute<void>(builder: (_) => DetailPage(meta)));

class DetailPage extends StatefulWidget {
  const DetailPage(this.initial, {super.key});
  final Meta initial;
  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  late Meta _meta = widget.initial;
  int? _season;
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
    final saved = lib.see(_meta.id); // um oculto parece não salvo no acesso normal
    final meta = saved != null && saved.meta.fetchedAt >= _meta.fetchedAt ? saved.meta : _meta;
    final title = saved ?? Work(meta, const Entry(), const {}, const [], DateTime.now());
    final ready = meta.fetchedAt > 0;
    final seasons = [...meta.regular, ...meta.seasons.where((s) => s.number == 0)];
    // Fica na que você escolheu ou na que abriu, mesmo depois de terminar.
    if (ready) _season ??= _firstSeason(title);
    final season =
        seasons.where((s) => s.number == _season).firstOrNull ?? seasons.firstOrNull;

    return Scaffold(
      appBar: AppBar(actions: [
        IconButton(
            tooltip: tr('Atualizar dados'), onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        if (saved != null && saved.entry.hidden)
          IconButton(
              tooltip: tr('Título oculto: tirar o cadeado'),
              icon: const Icon(Icons.lock),
              onPressed: () => _toggleHidden(context, saved)),
        if (saved != null)
          PopupMenuButton<void>(
            itemBuilder: (_) => [
              PopupMenuItem(
                  onTap: () => _pickCategory(context, title), child: Text(tr('Mudar categoria'))),
              PopupMenuItem(
                  onTap: () => _toggleHidden(context, title),
                  child: Text(title.entry.hidden ? tr('Tirar dos ocultos') : tr('Ocultar com cadeado'))),
              PopupMenuItem(
                  onTap: () async {
                    if (await confirm(context, tr('Excluir "{0}"?', [meta.title]),
                        tr('Notas, selos e datas deste título serão apagados em todos os aparelhos da conta.'), tr('Excluir'))) {
                      await lib.delete(title);
                      if (context.mounted) Navigator.pop(context);
                    }
                  },
                  child: Text(tr('Excluir do NetMe'))),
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
                        trailing: TextButton(onPressed: _load, child: Text(tr('Tentar de novo'))))),
              ),
            if (ready) ...[
              const SizedBox(height: 8),
              if (meta.overview.isNotEmpty)
                ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 12),
                    expandedAlignment: Alignment.centerLeft,
                    shape: const Border(),
                    title: Text(tr('Sinopse')),
                    children: [Text(meta.overview, style: const TextStyle(height: 1.5))]),
              const SizedBox(height: 8),
              _Actions(title, meta),
              if (meta.isTv) ...[
                SectionTitle(tr('Temporadas')),
                if (season != null) ...[
                  if (seasons.length > 1)
                    SeasonBar(seasons, season.number, (n) => setState(() => _season = n)),
                  _SeasonHeader(title, meta, season),
                  for (final e in season.episodes)
                    _EpisodeTile(title, meta, season.number, e,
                        key: ValueKey((season.number, e.number))),
                ],
              ] else
                _MovieSection(title, meta),
              const SizedBox(height: 24),
              Align(alignment: Alignment.centerLeft, child: _Credit(meta.providersLink)),
            ],
          ]),
        ),
      ),
    );
  }

  Future<void> _toggleHidden(BuildContext context, Work t) async {
    final lib = context.read<Library>();
    final session = context.read<Session>();
    final messenger = ScaffoldMessenger.of(context);
    if (t.entry.hidden) {
      if (await confirm(context, tr('Tirar o cadeado?'),
          tr('"{0}" volta a aparecer no acesso normal, nos relatórios e na retrospectiva.', [t.meta.title]), tr('Tirar'))) {
        await lib.hide([t], false);
      }
      return;
    }
    if (lib.locks.get(lib.vaultId) == null && !await setLock(context, lib.vaultId)) return;
    await lib.hide([t], true);
    if (lib.revealHidden) return;
    session.navigator.currentState?.popUntil((r) => r.isFirst);
    messenger.showSnackBar(SnackBar(
        duration: Duration(seconds: 7),
        content: Text(
            tr('Título oculto. Para ver, segure seu perfil na tela inicial e arraste até o cadeado.'))));
  }

  /// A do próximo episódio. Com tudo visto, a mais nova que já estreou.
  static int? _firstSeason(Work t) {
    final now = DateTime.now();
    return t.next?.$1 ??
        t.meta.regular.where((s) => s.aired(now).isNotEmpty).lastOrNull?.number ??
        t.meta.regular.firstOrNull?.number;
  }

  Future<void> _pickCategory(BuildContext context, Work t) async {
    final c = await showDialog<Category>(
        context: context,
        builder: (context) => SimpleDialog(title: Text(tr('Categoria')), children: [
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
                  meta.regular.length == 1
                      ? tr('1 temporada')
                      : tr('{0} temporadas', [meta.regular.length]),
                ...meta.genres.take(3),
              ].join(' · '),
              style: muted),
          if (score != null || seal != null || title.allAuto) ...[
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
              if (title.allAuto) const AutoSeal(size: 38),
            ]),
            if (title.ratings.length > 1)
              Text(tr('Média e pior selo de {0} temporadas', [title.ratings.length]), style: muted),
          ],
          if (meta.fetchedAt > 0) ...[const SizedBox(height: 14), _Services(title, meta)],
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
    final e = title.entry;
    final next = meta.isTv ? title.next : null;
    // No acesso normal, um oculto parece não salvo: nada aponta para o arquivo.
    final saved = context.read<Library>().see(meta.id) != null;
    final (s, n) = next == null ? (0, 0) : (next.$1, next.$2.number);
    final file = !saved || (meta.isTv && next == null)
        ? null
        : context.watch<Videos>().fileOf(meta.id, s, n);
    return Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (file != null)
        FilledButton.icon(
            icon: const Icon(Icons.play_arrow),
            label: Text(meta.isTv ? tr('Assistir T{0} E{1}', [s, n]) : tr('Assistir')),
            onPressed: () => playVideo(context, file)),
      if (title.watches.isEmpty)
        FilterChip(
            avatar: Icon(e.wish ? Icons.bookmark : Icons.bookmark_add_outlined, size: 18),
            showCheckmark: false,
            label: Text(tr('Minha Lista')),
            selected: e.wish,
            onSelected: (v) =>
                record(context, meta, (lib) => lib.edit(meta, (e) => e.copyWith(wish: v)))),
      if (e.dropped || title.watches.isNotEmpty)
        FilterChip(
            avatar: const Icon(Icons.do_not_disturb_on_outlined, size: 18),
            showCheckmark: false,
            label: Text(tr('Abandonei')),
            selected: e.dropped,
            onSelected: (v) =>
                record(context, meta, (lib) => lib.edit(meta, (e) => e.copyWith(dropped: v)))),
    ]);
  }
}

/// Símbolos dos serviços e, no fim, o disco do acervo pessoal.
class _Services extends StatelessWidget {
  const _Services(this.title, this.meta);
  final Work title;
  final Meta meta;
  static const _size = 40.0;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final owned = title.entry.owned;
    return Wrap(spacing: 10, runSpacing: 10, children: [
      for (final o in offersOf(meta))
        if (o.tag case final String tag)
          Semantics(
            label: '${o.name}, $tag',
            excludeSemantics: true,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Opacity(opacity: .4, child: ServiceLogo(o.name, o.logo, size: _size)),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                    color: c.surfaceContainerHighest, borderRadius: BorderRadius.circular(4)),
                child: Text(tag,
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
              ),
            ]),
          )
        else
          Semantics(
              label: o.name,
              excludeSemantics: true,
              child: ServiceLogo(o.name, o.logo, size: _size)),
      Tooltip(
        message: owned ? tr('Tirar do acervo pessoal') : tr('Tenho no acervo pessoal'),
        child: Material(
          color: owned ? c.primary : Colors.transparent,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(_size * .22),
              side: owned ? BorderSide.none : BorderSide(color: c.outline)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => record(
                context, meta, (lib) => lib.edit(meta, (e) => e.copyWith(owned: !owned))),
            child: SizedBox.square(
                dimension: _size,
                child: Icon(owned ? Icons.album : Icons.add,
                    color: owned ? c.onPrimary : c.onSurfaceVariant)),
          ),
        ),
      ),
    ]);
  }
}

/// O TMDB exige citar o JustWatch onde usa os dados dele.
class _Credit extends StatelessWidget {
  const _Credit(this.link);
  final String? link;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: link == null
            ? null
            : () => launchUrl(Uri.parse(link!), mode: LaunchMode.externalApplication),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(tr('Dados: JustWatch'),
              style: TextStyle(
                  fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
      );
}

class _MovieSection extends StatelessWidget {
  const _MovieSection(this.title, this.meta);
  final Work title;
  final Meta meta;
  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle(tr('Seu registro')),
      Wrap(spacing: 10, runSpacing: 10, children: [
        FilledButton.icon(
            icon: const Icon(Icons.check),
            label: Text(title.watches.isEmpty ? tr('Já assisti') : tr('Assisti de novo')),
            onPressed: () async {
              final when = await askWhen(context);
              if (when == null || !context.mounted) return;
              await record(context, meta, (lib) => lib.watch(meta, [(0, 0)], when.$1));
            }),
        OutlinedButton.icon(
            icon: const Icon(Icons.star_outline),
            label: Text(title.ratings.isEmpty ? tr('Avaliar') : tr('Editar avaliação')),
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
          leading: SizedBox.square(
              dimension: 30,
              child: w.auto ? const AutoSeal(size: 30) : const Icon(Icons.event_available)),
          title: Text(w.at == null ? tr('Data não informada') : dateTimeFormat.format(w.at!)),
          subtitle: Text([formatMinutes(w.minutes), if (w.service case final String s) serviceName(s)].join(' · ')),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
                tooltip: tr('Editar'),
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _edit(context, w)),
            IconButton(
                tooltip: tr('Apagar este registro'),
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
          title: Text(tr('Editar registro')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(at == null ? tr('Sem data') : dateTimeFormat.format(at!)),
                onTap: () async {
                  final d = await pickDateTime(context, at ?? DateTime.now());
                  if (d != null) set(() => at = d);
                }),
            TextField(
                controller: minutes,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: tr('Minutos assistidos'))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancelar'))),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Salvar'))),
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

/// Resumo e ações da temporada escolhida.
class _SeasonHeader extends StatelessWidget {
  const _SeasonHeader(this.title, this.meta, this.season);
  final Work title;
  final Meta meta;
  final Season season;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final n = season.number;
    final aired = season.aired(DateTime.now()).toList();
    final unseen = [
      for (final e in aired)
        if (title.timesSeen(n, e.number) == 0) (n, e.number),
    ];
    final rating = title.ratings[n];
    final total = aired.fold(0, (s, e) => s + meta.minutesFor(n, e.number));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(season.name.isEmpty ? tr('Temporada {0}', [n]) : season.name,
                  style: t.textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(
                  aired.isEmpty
                      ? (season.airDate == null
                          ? tr('Sem data de estreia')
                          : tr('Estreia em {0}', [dateFormat.format(season.airDate!)]))
                      : tr('{0} de {1} episódios · {2}', [aired.length - unseen.length, aired.length, formatMinutes(total)]),
                  style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
            ]),
          ),
          if (rating?.score != null)
            ScoreText(rating!.score!.toDouble(), style: const TextStyle(fontSize: 20)),
          if (rating?.seal != null)
            Padding(padding: const EdgeInsets.only(left: 6), child: SealIcon(rating!.seal!)),
          for (final m in rating?.markers ?? const <Marker>{})
            Padding(padding: const EdgeInsets.only(left: 4), child: MarkerIcon(m)),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
              icon: const Icon(Icons.star_outline),
              label: Text(rating == null ? tr('Avaliar temporada') : tr('Editar avaliação')),
              onPressed: () => showRatingSheet(context, meta, n, rating)),
          if (aired.isNotEmpty)
            TextButton.icon(
                icon: const Icon(Icons.done_all),
                label: Text(unseen.isEmpty ? tr('Vi tudo de novo') : tr('Marcar o que falta')),
                onPressed: () async {
                  final when = await askWhen(context);
                  if (when == null || !context.mounted) return;
                  final slots = unseen.isEmpty ? [for (final e in aired) (n, e.number)] : unseen;
                  await record(context, meta, (lib) => lib.watch(meta, slots, when.$1));
                }),
        ]),
        if (rating != null && rating.comment.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 10), child: Text('"${rating.comment}"')),
      ]),
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile(this.title, this.meta, this.season, this.ep, {super.key});
  final Work title;
  final Meta meta;
  final int season;
  final Episode ep;

  @override
  Widget build(BuildContext context) {
    final aired = ep.airedBy(DateTime.now());
    final seen = title.seen(season, ep.number);
    final slot = [(season, ep.number)];
    final file = context.read<Library>().see(meta.id) == null
        ? null
        : context.watch<Videos>().fileOf(meta.id, season, ep.number);
    final menu = PopupMenuButton<void>(
      tooltip: tr('Opções do episódio'),
      itemBuilder: (_) => [
        PopupMenuItem(
            onTap: () async {
              final when = await askWhen(context);
              if (when == null || !context.mounted) return;
              await record(context, meta, (lib) => lib.watch(meta, slot, when.$1));
            },
            child: Text(seen.isEmpty ? tr('Marcar com data') : tr('Assisti de novo'))),
        if (seen.isNotEmpty)
          PopupMenuItem(onTap: () => _history(context), child: Text(tr('Ver registros'))),
      ],
    );
    return ListTile(
      enabled: aired,
      contentPadding: EdgeInsets.zero,
      leading: Checkbox(
        value: seen.isNotEmpty,
        semanticLabel: tr('Episódio {0} visto', [ep.number]),
        onChanged: !aired
            ? null
            : (v) async {
                if (v == true) {
                  return record(context, meta, (lib) => lib.watch(meta, slot, DateTime.now()));
                }
                final lib = context.read<Library>();
                if (seen.length == 1 ||
                    await confirm(context, tr('Desmarcar episódio?'),
                        tr('Você tem {0} registros dele. Todos serão apagados.', [seen.length]), tr('Apagar'))) {
                  await lib.unwatch(seen);
                }
              },
      ),
      title: Text('${ep.number}. ${ep.name}'),
      subtitle: Text([
        if (ep.runtime != null) formatMinutes(ep.runtime!),
        if (!aired)
          ep.airDate == null ? tr('Sem data') : tr('Estreia em {0}', [dateFormat.format(ep.airDate!)])
        else if (seen.isNotEmpty)
          seen.last.at == null ? tr('Visto') : tr('Visto em {0}', [dateFormat.format(seen.last.at!)]),
        if (seen.length > 1) tr('{0} vezes', [seen.length]),
      ].join(' · ')),
      trailing: !aired
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
                if (title.autoSeen(season, ep.number)) const AutoSeal(),
                if (file != null)
                  IconButton(
                      tooltip: tr('Assistir episódio {0}', [ep.number]),
                      icon: const Icon(Icons.play_circle_outline),
                      onPressed: () => playVideo(context, file)),
                  menu,
                ]),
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
                Text(tr('T{0} E{1} · {2}', [season, ep.number, ep.name]), style: Theme.of(context).textTheme.titleMedium),
                WatchHistory(lib.see(meta.id)?.seen(season, ep.number) ?? const []),
              ]),
        ),
      );
}
