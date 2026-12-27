import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../core/lang.dart';
import 'common.dart';

class Segment<T> {
  const Segment(this.value, this.label, {this.short, this.width, this.shortWidth});
  final T value;
  final String label;

  /// Quando os nomes inteiros não cabem lado a lado.
  final String? short;

  /// Largura com o nome inteiro e com o curto. Sem isso, a do próprio texto.
  final double? width;
  final double? shortWidth;
}

/// Opções lado a lado em uma faixa, com a escolhida em destaque.
/// Quando não cabem todas, rola e ganha setas nas pontas.
class Segments<T> extends StatefulWidget {
  const Segments(this.items, this.selected, this.onSelected,
      {super.key, this.before, this.after});
  final List<Segment<T>> items;
  final T selected;
  final ValueChanged<T> onSelected;
  final String? before;
  final String? after;
  @override
  State<Segments<T>> createState() => _SegmentsState<T>();
}

class _SegmentsState<T> extends State<Segments<T>> {
  final _scroll = ScrollController();
  final _current = GlobalKey();

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(Segments<T> old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _reveal();
  }

  /// Traz a escolhida para o meio, sem mexer na rolagem da página.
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

  static const _style = TextStyle(fontSize: 14, fontWeight: FontWeight.w800);

  double _height(BuildContext context) => 38 * MediaQuery.textScalerOf(context).scale(1) + 10;

  double _measure(String text, TextScaler scaler) {
    final p = TextPainter(
        text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(_style)),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1)
      ..layout();
    final w = p.width + 26;
    p.dispose();
    return w < 56 ? 56 : w;
  }

  @override
  Widget build(BuildContext context) => _KnownSize(_height(context), LayoutBuilder(builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        final scale = scaler.scale(1);
        List<double> widths(bool long) => [
              for (final s in widget.items)
                switch (long ? s.width : s.shortWidth ?? s.width) {
                  final double w => w * scale,
                  _ => _measure(long ? s.label : s.short ?? s.label, scaler),
                },
            ];
        double total(List<double> w) => w.fold(8, (a, b) => a + b);
        final full = widths(true), long = total(full) <= box.maxWidth;
        final width = long ? full : widths(false);
        final fits = long || total(width) <= box.maxWidth;

        final track = Container(
          height: _height(context),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
              // Translúcida, para aparecer também sobre janelas.
              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(12)),
          child: fits
              ? Row(children: [
                  for (final (i, s) in widget.items.indexed)
                    Expanded(flex: width[i].round(), child: _segment(s, long)),
                ])
              : SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final (i, s) in widget.items.indexed)
                      SizedBox(width: width[i], child: _segment(s, false)),
                  ]),
                ),
        );
        if (fits) return track;
        return Row(children: [
          _arrow(Icons.chevron_left, widget.before ?? tr('Opções anteriores'), -1),
          Expanded(child: track),
          _arrow(Icons.chevron_right, widget.after ?? tr('Próximas opções'), 1),
        ]);
      }));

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

  Widget _segment(Segment<T> s, bool long) {
    final t = Theme.of(context);
    final dark = t.brightness == Brightness.dark;
    final on = s.value == widget.selected;
    return Semantics(
      key: on ? _current : null,
      button: true,
      selected: on,
      label: s.label,
      excludeSemantics: true,
      onTap: () => widget.onSelected(s.value),
      child: Material(
        color: on
            ? (dark ? t.colorScheme.surfaceContainerHighest : Colors.white)
            : Colors.transparent,
        elevation: on ? 1 : 0,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => widget.onSelected(s.value),
          child: Center(
            child: Text(long ? s.label : s.short ?? s.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: on ? FontWeight.w800 : FontWeight.w500,
                    color: on ? linkColor(t.brightness) : t.colorScheme.onSurfaceVariant)),
          ),
        ),
      ),
    );
  }
}

/// Janelas perguntam o tamanho antes de montar, e o LayoutBuilder não sabe
/// responder: a altura é sempre a mesma, e a largura é a que houver.
class _KnownSize extends SingleChildRenderObjectWidget {
  const _KnownSize(this.height, Widget child) : super(child: child);
  final double height;
  @override
  RenderObject createRenderObject(BuildContext context) => _KnownSizeBox(height);
  @override
  void updateRenderObject(BuildContext context, _KnownSizeBox box) => box.height = height;
}

class _KnownSizeBox extends RenderProxyBox {
  _KnownSizeBox(this.height);
  double height;
  @override
  double computeMinIntrinsicWidth(double height) => 0;
  @override
  double computeMaxIntrinsicWidth(double height) => 0;
  @override
  double computeMinIntrinsicHeight(double width) => height;
  @override
  double computeMaxIntrinsicHeight(double width) => height;
  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(Size(constraints.maxWidth, height));
}
