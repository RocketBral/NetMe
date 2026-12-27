import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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
      appBar: AppBar(title: const Text('Sessões detectadas')),
      body: items.isEmpty
          ? const EmptyState(Icons.done_all, 'Tudo conferido',
              'Depois de 5 minutos assistindo, o que eu não souber registrar sozinho aparece aqui.')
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
    await lib.watch(meta, [(s, e)], d.start, minutes: d.minutes, service: d.service, auto: true);
    await lib.resolve(d, 'confirmado');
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
          Text(guess ?? (d.texts.isEmpty ? 'Título não informado pelo player' : textsLabel(d.texts)),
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
                  final full = await pickTitle(context, d.texts.firstOrNull ?? '');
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
