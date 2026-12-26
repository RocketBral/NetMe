import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/library.dart';
import '../core/models.dart';
import 'common.dart';

Future<void> showRatingSheet(BuildContext context, Meta meta, int season, Rating? current) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 620),
      builder: (_) => _RatingSheet(meta, season, current),
    );

class _RatingSheet extends StatefulWidget {
  const _RatingSheet(this.meta, this.season, this.current);
  final Meta meta;
  final int season;
  final Rating? current;
  @override
  State<_RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends State<_RatingSheet> {
  late int? _score = widget.current?.score;
  late Seal? _seal = widget.current?.seal;
  late final Set<Marker> _markers = {...?widget.current?.markers};
  late final _comment = TextEditingController(text: widget.current?.comment);

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _save(Rating r) async {
    await context.read<Library>().rate(widget.meta, r);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final where = widget.meta.isTv
        ? '${widget.meta.title}, temporada ${widget.season}'
        : widget.meta.title;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(where, style: t.textTheme.titleMedium),
        const SizedBox(height: 12),
        Row(children: [
          SizedBox(
            width: 72,
            child: Text(_score?.toString() ?? '--',
                style: t.textTheme.displaySmall
                    ?.copyWith(fontWeight: FontWeight.w700, color: t.colorScheme.primary)),
          ),
          Expanded(
            child: Slider(
              value: (_score ?? 50).toDouble(),
              max: 100,
              divisions: 100,
              label: '${_score ?? 50}',
              semanticFormatterCallback: (v) => 'Nota ${v.round()} de 100',
              // Tocar no ponto em que ele já está não dispara o onChanged.
              onChangeStart: (v) => setState(() => _score ??= v.round()),
              onChanged: (v) => setState(() => _score = v.round()),
            ),
          ),
          for (final (d, icon, tip) in const [
            (-1, Icons.remove, 'Diminuir 1 ponto'),
            (1, Icons.add, 'Aumentar 1 ponto'),
          ])
            IconButton(
                tooltip: tip,
                icon: Icon(icon),
                onPressed: () => setState(() => _score = ((_score ?? 50) + d).clamp(0, 100))),
        ]),
        const SizedBox(height: 8),
        for (final s in Seal.values)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            selected: _seal == s,
            selectedTileColor: t.colorScheme.surfaceContainerHighest,
            selectedColor: t.colorScheme.onSurface,
            leading: SizedBox(width: 36, child: Center(child: SealIcon(s, size: 22))),
            title: Text(s.label, style: const TextStyle(fontSize: 15)),
            subtitle: Text(s.description),
            trailing: _seal == s ? const Icon(Icons.check) : null,
            onTap: () => setState(() => _seal = _seal == s ? null : s),
          ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          for (final m in Marker.values)
            FilterChip(
              avatar: Icon(m.icon, size: 18),
              showCheckmark: false,
              label: Text(m.label),
              selected: _markers.contains(m),
              onSelected: (v) => setState(() => v ? _markers.add(m) : _markers.remove(m)),
            ),
        ]),
        const SizedBox(height: 12),
        TextField(
          controller: _comment,
          maxLines: 3,
          minLines: 1,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
              labelText: 'Comentário (opcional)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          if (widget.current != null)
            TextButton(
                onPressed: () => _save(Rating(widget.meta.id, widget.season)),
                child: const Text('Remover avaliação')),
          const SizedBox(width: 8),
          FilledButton(
              onPressed: () => _save(Rating(widget.meta.id, widget.season,
                  score: _score,
                  seal: _seal,
                  markers: _markers,
                  comment: _comment.text.trim())),
              child: const Text('Salvar')),
        ]),
      ]),
    );
  }
}
