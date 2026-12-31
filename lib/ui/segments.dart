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

/// Largura das buscas e dos seletores, que ficam no meio nas telas grandes.
const barWidth = 640.0;

/// Ocupa a largura toda no celular e fica no meio nas telas grandes.
class Middle extends StatelessWidget {
  const Middle({super.key, required this.child, this.padding = EdgeInsets.zero});
  final EdgeInsets padding;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: barWidth), child: child),
        ),
      );
}

/// Opções lado a lado em uma faixa, com a escolhida em destaque.
/// Quando não cabem todas, rola e ganha setas nas pontas, menos na linha,
/// que usa a largura inteira.
class Segments<T> extends StatefulWidget {
  const Segments(this.items, this.selected, this.onSelected,
      {super.key, this.before, this.after})
      : line = false;

  /// Só os nomes sobre uma linha, com um traço embaixo do escolhido.
  const Segments.line(this.items, this.selected, this.onSelected, {super.key})
      : line = true,
        before = null,
        after = null;
  final bool line;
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
          padding: widget.line ? EdgeInsets.zero : const EdgeInsets.all(4),
          decoration: widget.line
              ? BoxDecoration(
                  border: Border(
                      bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)))
              : BoxDecoration(
                  // Translúcida, para aparecer também sobre janelas.
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(12)),
          child: fits
              ? Row(children: [
                  for (final (i, s) in widget.items.indexed)
                    Expanded(
                        // Na linha, espaços iguais, se todos os nomes couberem neles.
                        flex: widget.line && width.every((w) => w * width.length <= box.maxWidth)
                            ? 1
                            : width[i].round(),
                        child: _segment(s, long)),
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
        if (fits || widget.line) return track;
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
    final name = Text(long ? s.label : s.short ?? s.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: 14,
            fontWeight: on
                ? FontWeight.w800
                : widget.line
                    ? FontWeight.w600
                    : FontWeight.w500,
            color: on ? linkColor(t.brightness) : t.colorScheme.onSurfaceVariant));
    return Semantics(
      key: on ? _current : null,
      button: true,
      selected: on,
      label: s.label,
      excludeSemantics: true,
      onTap: () => widget.onSelected(s.value),
      child: Material(
        color: on && !widget.line
            ? (dark ? t.colorScheme.surfaceContainerHighest : Colors.white)
            : Colors.transparent,
        elevation: on && !widget.line ? 1 : 0,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => widget.onSelected(s.value),
          child: Center(
            child: !widget.line
                ? name
                // O traço tem a largura do nome.
                : IntrinsicWidth(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(child: Center(child: name)),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        height: 4,
                        decoration: BoxDecoration(
                            color: linkColor(t.brightness).withValues(alpha: on ? 1 : 0),
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
                      ),
                    ]),
                  ),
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
