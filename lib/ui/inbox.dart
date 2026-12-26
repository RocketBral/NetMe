import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/library.dart';
import '../core/models.dart';
import '../core/tracker.dart';
import 'common.dart';
import 'search.dart';

/// Sessões que o rastreador viu, mas não teve certeza do que eram.
class InboxPage extends StatelessWidget {
  const InboxPage({super.key});
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final items = lib.pending;
    return Scaffold(
      appBar: AppBar(title: const Text('Sessões detectadas')),
      body: items.isEmpty
          ? const EmptyState(Icons.done_all, 'Tudo conferido',
              'Quando algo tocar e eu não souber o que é, aparece aqui.')
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => _DetectionCard(items[i], matchLibrary(lib.titles, items[i].texts)),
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
    await lib.watch(meta, [(s, e)], d.start, minutes: d.minutes, service: d.service, auto: true);
    await lib.resolve(d, 'confirmado');
  }

  /// Sem o episódio, pergunta qual foi.
  Future<void> _choose(BuildContext context, Meta meta) async {
    if (!meta.isTv) return _save(context, meta, 0, 0);
    final slot = await showModalBottomSheet<(int, int)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _EpisodePicker(meta),
    );
    if (slot != null && context.mounted) await _save(context, meta, slot.$1, slot.$2);
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.read<Library>();
    final m = match;
    final guess = m == null
        ? null
        : !m.title.meta.isTv
            ? m.title.meta.title
            : m.complete
                ? '${m.title.meta.title} · T${m.season} E${m.episode}'
                : '${m.title.meta.title} · qual episódio?';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(guess ?? (d.texts.isEmpty ? 'Título não informado pelo player' : d.texts.join(' · ')),
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Text('${d.service} · ${formatMinutes(d.minutes)} · ${dateTimeFormat.format(d.start)}'),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (m != null)
              FilledButton(
                  onPressed: () => m.complete
                      ? _save(context, m.title.meta, m.season!, m.episode!)
                      : _choose(context, m.title.meta),
                  child: Text(m.complete ? 'Confirmar' : 'Escolher episódio')),
            OutlinedButton(
                onPressed: () async {
                  final picked = await Navigator.push(
                      context,
                      MaterialPageRoute<Meta>(
                          builder: (ctx) => SearchPage(
                              initial: d.texts.firstOrNull ?? '',
                              onPick: (meta) => Navigator.pop(ctx, meta))));
                  if (picked == null || !context.mounted) return;
                  final full = picked.fetchedAt > 0
                      ? picked
                      : await guard(context, () => lib.tmdb.details(picked.isTv, picked.tmdbId));
                  if (full != null && context.mounted) await _choose(context, full);
                },
                child: Text(m == null ? 'Escolher título' : 'É outro título')),
            TextButton(
                onPressed: () => lib.resolve(d, 'ignorado'), child: const Text('Ignorar')),
          ]),
        ]),
      ),
    );
  }
}

class _EpisodePicker extends StatelessWidget {
  const _EpisodePicker(this.meta);
  final Meta meta;
  @override
  Widget build(BuildContext context) => ListView(children: [
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(meta.title, style: Theme.of(context).textTheme.titleMedium)),
        for (final s in meta.seasons)
          ExpansionTile(
              title: Text(s.name.isEmpty ? 'Temporada ${s.number}' : s.name),
              children: [
                for (final e in s.aired(DateTime.now()))
                  ListTile(
                      title: Text('${e.number}. ${e.name}'),
                      onTap: () => Navigator.pop(context, (s.number, e.number))),
              ]),
      ]);
}
