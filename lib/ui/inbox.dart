import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/lang.dart';
import '../core/library.dart';
import '../core/models.dart';
import '../core/tracker.dart';
import 'common.dart';
import 'pick.dart';

/// Sessões que o rastreador viu, mas não teve certeza do que eram.
class InboxPage extends StatelessWidget {
  const InboxPage({super.key});
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final items = visiblePending(lib);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Sessões detectadas'))),
      body: items.isEmpty
          ? EmptyState(Icons.done_all, tr('Tudo conferido'),
              tr('Depois de 5 minutos assistindo, o que eu não souber registrar sozinho aparece aqui.'))
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => _DetectionCard(items[i], suggest(lib, items[i])),
                ),
              ),
            ),
    );
  }
}

class _DetectionCard extends StatelessWidget {
  const _DetectionCard(this.d, this.match);
  final Detection d;
  final Match? match;

  Future<void> _save(BuildContext context, Meta meta, int s, int e) async {
    final lib = context.read<Library>();
    final tracker = context.read<Tracker>();
    final messenger = ScaffoldMessenger.of(context);
    await lib.watch(meta, [(s, e)], d.start, minutes: d.minutes, service: d.service, auto: true);
    await lib.resolve(d, 'confirmado');
    // Sabendo a série, dá para reconhecer as outras sessões dela.
    final left = visiblePending(lib).length;
    await tracker.drain();
    final more = left - visiblePending(lib).length;
    if (more > 0) {
      messenger.showSnackBar(SnackBar(
          content: Text(more == 1
              ? tr('Reconheci e registrei mais 1 sessão.')
              : tr('Reconheci e registrei mais {0} sessões.', [more]))));
    }
  }

  /// A sessão sai da lista e nada é marcado como visto.
  Future<void> _ignore(BuildContext context) async {
    final lib = context.read<Library>();
    final messenger = ScaffoldMessenger.of(context);
    await lib.resolve(d, 'ignorado');
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          persist: false,
          content: Text(tr('Sessão descartada. Nada foi marcado como visto.')),
          action: SnackBarAction(
              label: tr('Desfazer'), onPressed: () => lib.resolve(d, 'pendente'))));
  }

  /// Se o player não disse o episódio, pergunta qual foi.
  Future<void> _choose(BuildContext context, Meta meta) async {
    final p = parseTexts(d.texts);
    if (meta.isTv && p.season != null && meta.episode(p.season!, p.episode!) != null) {
      return _save(context, meta, p.season!, p.episode!);
    }
    final slot = await pickEpisode(context, meta);
    if (slot != null && context.mounted) await _save(context, meta, slot.$1, slot.$2);
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.read<Library>();
    final m = match;
    final t = Theme.of(context);
    final noShow = parseTexts(d.texts).noShow;
    final maybe = m == null ? candidates(lib, d).take(3).toList() : const <Work>[];
    final guess = m == null
        ? null
        : !m.title.meta.isTv
            ? m.title.meta.title
            : m.complete
                ? tr('{0} · T{1} E{2}', [m.title.meta.title, m.season, m.episode])
                : tr('{0} · qual episódio?', [m.title.meta.title]);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              guess ??
                  (d.texts.isEmpty
                      ? tr('Título não informado pelo player')
                      : noShow
                          ? tr('Série não informada')
                          : textsLabel(d.texts)),
              style: t.textTheme.titleMedium),
          const SizedBox(height: 4),
          if (noShow) Text(episodeLabel(d.texts), style: t.textTheme.bodyLarge),
          Text('${serviceName(d.service)} · ${formatMinutes(d.minutes)} · ${dateTimeFormat.format(d.start)}'),
          if (noShow && m == null) ...[
            const SizedBox(height: 8),
            Text(
                tr('Este app só informa o episódio. Diga qual é a série uma vez, e os próximos episódios já aparecem com o nome dela.'),
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ],
          const SizedBox(height: 12),
          if (maybe.isNotEmpty) ...[
            Text(tr('É uma destas?')),
            const SizedBox(height: 6),
            for (final w in maybe)
              ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Cover(w.meta, width: 32, radius: 5),
                  title: Text(w.meta.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: const Icon(Icons.check_circle_outline),
                  onTap: () => _choose(context, w.meta)),
            const SizedBox(height: 6),
          ],
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (m != null)
              FilledButton(
                  onPressed: () => m.complete
                      ? _save(context, m.title.meta, m.season!, m.episode!)
                      : _choose(context, m.title.meta),
                  child: Text(m.complete ? tr('Confirmar') : tr('Escolher episódio'))),
            OutlinedButton(
                onPressed: () async {
                  final full = await pickTitle(
                      context, noShow ? '' : d.texts.firstOrNull ?? '');
                  if (full != null && context.mounted) await _choose(context, full);
                },
                child: Text(m != null
                    ? tr('É outro título')
                    : noShow
                        ? tr('Escolher a série')
                        : tr('Escolher título'))),
            TextButton(
                onPressed: () => _ignore(context), child: Text(tr('Ignorar'))),
          ]),
        ]),
      ),
    );
  }
}
