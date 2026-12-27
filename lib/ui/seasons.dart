import 'package:flutter/material.dart';

import '../core/models.dart';
import 'common.dart';

/// Faixa com as temporadas lado a lado e a escolhida em destaque.
/// Quando não cabem todas, rola e ganha setas nas pontas.
class SeasonBar extends StatefulWidget {
  const SeasonBar(this.seasons, this.selected, this.onSelected, {super.key});
  final List<Season> seasons;
  final int selected;
  final ValueChanged<int> onSelected;
  @override
  State<SeasonBar> createState() => _SeasonBarState();
}

class _SeasonBarState extends State<SeasonBar> {
  final _scroll = ScrollController();
  final _current = GlobalKey();

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(SeasonBar old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _reveal();
  }

  /// Traz a temporada escolhida para o meio, sem mexer na rolagem da página.
  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final box = _current.currentContext?.findRenderObject();
        if (box == null || !_scroll.hasClients) return;
        _scroll.position.ensureVisible(box, alignment: .5);
        setState(() {}); // agora dá para saber quais setas valem
      });

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _page(int way) => _scroll.animateTo(
      (_scroll.offset + way * _scroll.position.viewportDimension * .8)
          .clamp(0, _scroll.position.maxScrollExtent)
          .toDouble(),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        double width(Season s, bool long) => (s.number == 0 ? 96 : long ? 124 : 64) * scale;
        double total(bool long) => widget.seasons.fold(8, (w, s) => w + width(s, long));
        final long = total(true) <= box.maxWidth;
        final fits = long || total(false) <= box.maxWidth;

        final track = Container(
          height: 38 * scale + 10,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12)),
          child: fits
              ? Row(children: [
                  for (final s in widget.seasons)
                    Expanded(flex: width(s, long).round(), child: _segment(s, long)),
                ])
              : SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final s in widget.seasons)
                      SizedBox(width: width(s, false), child: _segment(s, false)),
                  ]),
                ),
        );
        if (fits) return track;
        return Row(children: [
          _arrow(Icons.chevron_left, 'Temporadas anteriores', -1),
          Expanded(child: track),
          _arrow(Icons.chevron_right, 'Próximas temporadas', 1),
        ]);
      });

  Widget _arrow(IconData icon, String tip, int way) => ListenableBuilder(
        listenable: _scroll,
        builder: (_, _) {
          // Antes do primeiro desenho ainda não se sabe o tamanho da faixa.
          final ready = _scroll.hasClients && _scroll.position.hasContentDimensions;
          final more = !ready ||
              (way < 0
                  ? _scroll.offset > 0
                  : _scroll.offset < _scroll.position.maxScrollExtent);
          return IconButton(
              tooltip: tip, icon: Icon(icon), onPressed: more ? () => _page(way) : null);
        },
      );

  Widget _segment(Season s, bool long) {
    final t = Theme.of(context);
    final dark = t.brightness == Brightness.dark;
    final on = s.number == widget.selected;
    final name = s.number == 0 ? 'Especiais' : 'Temporada ${s.number}';
    return Semantics(
      key: on ? _current : null,
      button: true,
      selected: on,
      label: name,
      excludeSemantics: true,
      onTap: () => widget.onSelected(s.number),
      child: Material(
        color: on
            ? (dark ? t.colorScheme.surfaceContainerHighest : Colors.white)
            : Colors.transparent,
        elevation: on ? 1 : 0,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => widget.onSelected(s.number),
          child: Center(
            child: Text(long || s.number == 0 ? name : 'T${s.number}',
                maxLines: 1,
                style: TextStyle(
                    fontWeight: on ? FontWeight.w800 : FontWeight.w500,
                    color: on ? linkColor(t.brightness) : t.colorScheme.onSurfaceVariant)),
          ),
        ),
      ),
    );
  }
}
