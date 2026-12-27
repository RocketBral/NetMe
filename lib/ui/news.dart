import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/lang.dart';
import '../core/library.dart';
import '../core/models.dart';
import '../core/tmdb.dart';
import 'common.dart';
import 'detail.dart';
import 'segments.dart';

/// Estreias das suas séries e o que entra e sai dos streamings.
class NewsPage extends StatefulWidget {
  const NewsPage({super.key});
  @override
  State<NewsPage> createState() => _NewsPageState();
}

class _NewsPageState extends State<NewsPage> {
  bool _general = false;

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Segments([
              Segment(false, tr('Dos seus títulos')),
              Segment(true, tr('Catálogo geral')),
            ], _general, (v) => setState(() => _general = v)),
          ),
        ),
        Expanded(child: _general ? const _General() : const _Mine()),
      ]);
}

class _Mine extends StatelessWidget {
  const _Mine();
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final now = DateTime.now();
    final upcoming = <(Work, int, Episode)>[
      for (final t in lib.titles)
        if (t.meta.isTv && !t.entry.dropped)
          for (final s in t.meta.regular)
            for (final e in s.episodes)
              if (e.airDate != null && e.airDate!.isAfter(now)) (t, s.number, e),
    ]..sort((a, b) => a.$3.airDate!.compareTo(b.$3.airDate!));
    final events = lib.providerEvents;
    if (upcoming.isEmpty && events.isEmpty) {
      return EmptyState(Icons.upcoming_outlined, tr('Nenhuma novidade por enquanto'),
          tr('Aqui aparecem os próximos episódios das suas séries e quando um título seu entra ou sai de um streaming.'));
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 28), children: [
      if (upcoming.isNotEmpty) SectionTitle(tr('Próximas estreias')),
      for (final (t, s, e) in upcoming.take(30))
        ListTile(
          leading: Cover(t.meta, width: 38, radius: 6),
          title: TitleText(t),
          subtitle: Text(tr('T{0} E{1} · {2}', [s, e.number, e.name])),
          trailing: Text(dateFormat.format(e.airDate!)),
          onTap: () => openDetail(context, t.meta),
        ),
      if (events.isNotEmpty) SectionTitle(tr('Entraram e saíram')),
      for (final (t, e) in events.take(60))
        ListTile(
          leading: Cover(t.meta, width: 38, radius: 6),
          title: TitleText(t),
          subtitle: Row(children: [
            Icon(e.entered ? Icons.login : Icons.logout, size: 16),
            const SizedBox(width: 6),
            Flexible(child: Text(e.entered ? tr('Entrou: {0}', [e.service]) : tr('Saiu: {0}', [e.service]))),
          ]),
          trailing: Text(dateFormat.format(e.at)),
          onTap: () => openDetail(context, t.meta),
        ),
    ]);
  }
}

class _General extends StatefulWidget {
  const _General();
  @override
  State<_General> createState() => _GeneralState();
}

class _GeneralState extends State<_General> {
  static const _types = {'new': 'Entraram', 'upcoming': 'Em breve', 'expiring': 'Saindo'};
  String _type = 'new';
  late Set<String> _services;
  Future<List<CatalogChange>>? _future;

  @override
  void initState() {
    super.initState();
    final saved = context.read<Library>().store.local('services');
    _services = saved == null || saved.isEmpty
        ? {'netflix', 'prime', 'disney', 'hbo'}
        : saved.split(',').toSet();
    _load();
  }

  void _load({bool force = false}) {
    final lib = context.read<Library>();
    if (lib.catalogKey.isEmpty) return;
    _future = lib.catalog(_type, _services, force: force);
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    if (lib.catalogKey.isEmpty) {
      return EmptyState(Icons.vpn_key_outlined, tr('Falta a chave do catálogo'),
          tr('Para ver tudo que entra e sai dos streamings no Brasil, cadastre em Ajustes uma chave gratuita do Streaming Availability.'));
    }
    if (_future == null) _load();
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(
          child: Segments([
            for (final e in _types.entries) Segment(e.key, tr(e.value)),
          ], _type, (v) => setState(() {
                _type = v;
                _load();
              })),
        ),
        IconButton(
            tooltip: tr('Consultar de novo'),
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _load(force: true))),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final e in Catalog.services.entries)
          FilterChip(
            label: Text(e.value),
            selected: _services.contains(e.key),
            onSelected: (v) {
              // Pelo menos um serviço, para não consultar o catálogo inteiro.
              if (!v && _services.length == 1) return;
              setState(() {
                v ? _services.add(e.key) : _services.remove(e.key);
                _load();
              });
              lib.store.setLocal('services', _services.join(','));
            },
          ),
      ]),
      const SizedBox(height: 8),
      FutureBuilder(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Padding(
                padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
          }
          if (snap.hasError) {
            return EmptyState(Icons.cloud_off_outlined, tr('Não deu para consultar'), '${snap.error}');
          }
          final items = [
            for (final c in snap.data!)
              if (c.meta == null || !lib.concealedId(c.meta!.id)) c,
          ];
          if (items.isEmpty) {
            return EmptyState(
                Icons.inbox_outlined,
                tr('Nada informado'),
                _type == 'expiring'
                    ? tr('Nem todo serviço divulga o que vai sair.')
                    : tr('Tente outros serviços.'));
          }
          return Column(children: [
            for (final c in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: c.meta == null ? null : Cover(c.meta!, width: 38, radius: 6),
                title: Text(c.title),
                subtitle: Text('${c.service} · ${c.isTv ? tr('Série') : tr('Filme')}'),
                trailing: Text(c.at == null ? tr('Sem data') : dateFormat.format(c.at!)),
                onTap: c.meta == null ? null : () => openDetail(context, c.meta!),
              ),
          ]);
        },
      ),
    ]);
  }
}
