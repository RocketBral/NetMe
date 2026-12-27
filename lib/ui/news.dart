import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/library.dart';
import '../core/models.dart';
import '../core/tmdb.dart';
import 'common.dart';
import 'detail.dart';

/// Estreias das suas séries e o que entra e sai dos streamings.
class NewsPage extends StatelessWidget {
  const NewsPage({super.key});

  @override
  Widget build(BuildContext context) => const DefaultTabController(
        length: 2,
        child: Column(children: [
          TabBar(tabs: [Tab(text: 'Dos seus títulos'), Tab(text: 'Catálogo geral')]),
          Expanded(child: TabBarView(children: [_Mine(), _General()])),
        ]),
      );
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
      return const EmptyState(Icons.upcoming_outlined, 'Nenhuma novidade por enquanto',
          'Aqui aparecem os próximos episódios das suas séries e quando um título seu entra ou sai de um streaming.');
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 28), children: [
      if (upcoming.isNotEmpty) const SectionTitle('Próximas estreias'),
      for (final (t, s, e) in upcoming.take(30))
        ListTile(
          leading: Cover(t.meta, width: 38, radius: 6),
          title: TitleText(t),
          subtitle: Text('T$s E${e.number} · ${e.name}'),
          trailing: Text(dateFormat.format(e.airDate!)),
          onTap: () => openDetail(context, t.meta),
        ),
      if (events.isNotEmpty) const SectionTitle('Entraram e saíram'),
      for (final (t, e) in events.take(60))
        ListTile(
          leading: Cover(t.meta, width: 38, radius: 6),
          title: TitleText(t),
          subtitle: Row(children: [
            Icon(e.entered ? Icons.login : Icons.logout, size: 16),
            const SizedBox(width: 6),
            Flexible(child: Text(e.entered ? 'Entrou: ${e.service}' : 'Saiu: ${e.service}')),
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

class _GeneralState extends State<_General> with AutomaticKeepAliveClientMixin {
  static const _types = {'new': 'Entraram', 'upcoming': 'Em breve', 'expiring': 'Saindo'};
  String _type = 'new';
  late Set<String> _services;
  Future<List<CatalogChange>>? _future;

  @override
  bool get wantKeepAlive => true;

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
    super.build(context);
    final lib = context.watch<Library>();
    if (lib.catalogKey.isEmpty) {
      return const EmptyState(Icons.vpn_key_outlined, 'Falta a chave do catálogo',
          'Para ver tudo que entra e sai dos streamings no Brasil, cadastre em Ajustes uma chave gratuita do Streaming Availability.');
    }
    if (_future == null) _load();
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              for (final e in _types.entries) ButtonSegment(value: e.key, label: Text(e.value)),
            ],
            selected: {_type},
            onSelectionChanged: (v) => setState(() {
              _type = v.first;
              _load();
            }),
          ),
        ),
        IconButton(
            tooltip: 'Consultar de novo',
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
            return EmptyState(Icons.cloud_off_outlined, 'Não deu para consultar', '${snap.error}');
          }
          final items = [
            for (final c in snap.data!)
              if (c.meta == null || !lib.concealedId(c.meta!.id)) c,
          ];
          if (items.isEmpty) {
            return EmptyState(
                Icons.inbox_outlined,
                'Nada informado',
                _type == 'expiring'
                    ? 'Nem todo serviço divulga o que vai sair.'
                    : 'Tente outros serviços.');
          }
          return Column(children: [
            for (final c in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: c.meta == null ? null : Cover(c.meta!, width: 38, radius: 6),
                title: Text(c.title),
                subtitle: Text('${c.service} · ${c.isTv ? 'Série' : 'Filme'}'),
                trailing: Text(c.at == null ? 'Sem data' : dateFormat.format(c.at!)),
                onTap: c.meta == null ? null : () => openDetail(context, c.meta!),
              ),
          ]);
        },
      ),
    ]);
  }
}
