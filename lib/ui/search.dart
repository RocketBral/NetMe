import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/lang.dart';
import '../core/library.dart';
import '../core/models.dart';
import '../core/tmdb.dart';
import 'common.dart';
import 'detail.dart';

class SearchLauncher extends StatelessWidget {
  const SearchLauncher({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: SearchBar(
              hintText: tr('Buscar filme, série, reality...'),
              leading: const Padding(
                  padding: EdgeInsets.only(left: 8, right: 4), child: Icon(Icons.search)),
              elevation: const WidgetStatePropertyAll(0),
              readOnly: true,
              onTap: () => Navigator.push(
                  context, MaterialPageRoute<void>(builder: (_) => const SearchPage())),
            ),
          ),
        ),
      );
}

/// Sugestões enquanto digita. Com [onPick], serve para escolher um título.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.initial = '', this.onPick});
  final String initial;
  final void Function(Meta)? onPick;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  late final _text = TextEditingController(text: widget.initial);
  Timer? _debounce;
  int _turn = 0;
  bool _loading = false;
  String? _error;
  List<Meta> _online = const [];

  @override
  void initState() {
    super.initState();
    if (widget.initial.isNotEmpty) _search(widget.initial);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _typed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(v));
    setState(() {});
  }

  Future<void> _search(String v) async {
    // Respostas de buscas antigas são descartadas.
    final turn = ++_turn;
    if (v.trim().length < 2) {
      setState(() {
        _online = const [];
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() => _loading = true);
    List<Meta> found = const [];
    String? error;
    try {
      found = await context.read<Library>().tmdb.search(v.trim());
    } on ApiException catch (e) {
      error = e.message;
    }
    if (!mounted || turn != _turn) return;
    setState(() {
      _online = found;
      _error = error;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final q = normalize(_text.text);
    final mine = q.length < 2
        ? const <Work>[]
        : lib.titles.where((t) => t.matches(q)).take(widget.onPick == null ? 6 : 20).toList();
    final mineIds = {for (final t in mine) t.id};
    final rest = _online.where((m) => !mineIds.contains(m.id)).toList();
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _text,
          autofocus: true,
          onChanged: _typed,
          onSubmitted: _search,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: tr('Título em português ou original'),
            border: InputBorder.none,
            suffixIcon: _text.text.isEmpty
                ? null
                : IconButton(
                    tooltip: tr('Limpar'),
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _text.clear();
                      _typed('');
                    }),
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: _loading ? const LinearProgressIndicator(minHeight: 3) : const SizedBox(height: 3),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            if (mine.isNotEmpty) SectionTitle(tr('Na sua biblioteca')),
            for (final t in mine) _Row(t.meta, title: t, onPick: widget.onPick),
            if (_error != null)
              EmptyState(Icons.cloud_off_outlined, tr('Não deu para buscar na internet'), _error!)
            else if (rest.isNotEmpty) ...[
              SectionTitle(tr('Sugestões')),
              for (final m in rest) _Row(m, onPick: widget.onPick),
            ] else if (q.length >= 2 && !_loading && mine.isEmpty)
              EmptyState(Icons.search_off, tr('Nenhum título encontrado'),
                  tr('Confira a grafia ou tente o título original.')),
          ]),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.meta, {this.title, this.onPick});
  final Meta meta;
  final Work? title;
  final void Function(Meta)? onPick;

  @override
  Widget build(BuildContext context) {
    final lib = context.read<Library>();
    final original = normalize(meta.originalTitle) == normalize(meta.title);
    final saved = title;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 4),
      leading: Cover(meta, width: 40, radius: 6),
      title: saved == null ? Text(meta.title) : TitleText(saved),
      subtitle: Text([
        if (!original) meta.originalTitle,
        meta.category.label,
        if (meta.year != null) '${meta.year}',
      ].join(' · ')),
      trailing: onPick != null
          ? null
          : saved != null && saved.status != Status.querVer
              ? Text(saved.status.label)
              : IconButton(
                  tooltip: saved == null ? tr('Pôr na Minha Lista') : tr('Tirar da Minha Lista'),
                  icon: Icon(saved == null ? Icons.bookmark_add_outlined : Icons.bookmark),
                  onPressed: () => guard(context, () async {
                    if (saved != null) return lib.edit(meta, (e) => e.copyWith(wish: false));
                    final full = await lib.tmdb.details(meta.isTv, meta.tmdbId);
                    if (!context.mounted) return;
                    await record(context, full, (lib) => lib.edit(full, (e) => e.copyWith(wish: true)));
                  }),
                ),
      onTap: () => onPick != null ? onPick!(meta) : openDetail(context, meta),
    );
  }
}
