import 'package:flutter/material.dart';

import '../../core/lang.dart';
import '../../core/player_prefs.dart';

/// A legenda como aparece sobre o vídeo.
class SubtitleText extends StatelessWidget {
  const SubtitleText(this.text, this.prefs, {super.key, this.scale = 1});
  final String text;
  final PlayerPrefs prefs;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final color = Color(prefs.color);
    final size = 20 * prefs.size * scale;
    final base = TextStyle(fontSize: size, height: 1.3, fontWeight: FontWeight.w600);
    final line = Text(text, textAlign: TextAlign.center, style: base.copyWith(color: color));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: prefs.background),
          borderRadius: BorderRadius.circular(4)),
      child: MediaQuery.withNoTextScaling(
        child: !prefs.outline
            ? line
            : Stack(children: [
                ExcludeSemantics(
                  child: Text(text,
                      textAlign: TextAlign.center,
                      style: base.copyWith(
                          foreground: Paint()
                            ..style = PaintingStyle.stroke
                            ..strokeJoin = StrokeJoin.round
                            ..strokeWidth = size * .16
                            // Letra preta pede contorno claro.
                            ..color = color.computeLuminance() < .2 ? Colors.white : Colors.black)),
                ),
                line,
              ]),
      ),
    );
  }
}

/// Cor, tamanho, fundo e posição. Usado no reprodutor e nos ajustes.
class SubtitleStyleEditor extends StatelessWidget {
  const SubtitleStyleEditor(this.prefs, this.onChanged, {super.key});
  final PlayerPrefs prefs;
  final ValueChanged<PlayerPrefs> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget slider(String label, String value, double v, double min, double max, int steps,
            ValueChanged<double> set) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(children: [Expanded(child: Text(label)), Text(value)]),
          ),
          Slider(
              label: value,
              value: v.clamp(min, max),
              min: min,
              max: max,
              divisions: steps,
              semanticFormatterCallback: (_) => '$label: $value',
              onChanged: set),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text(tr('Cor da letra'))),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: ColorPicks(PlayerPrefs.colors, prefs.color,
            (v) => onChanged(prefs.copyWith(color: v))),
      ),
      slider(tr('Tamanho'), '${(prefs.size * 100).round()}%', prefs.size, .5, 2.5, 20,
          (v) => onChanged(prefs.copyWith(size: v))),
      slider(
          tr('Fundo'),
          prefs.background == 0 ? tr('Sem fundo') : '${(prefs.background * 100).round()}%',
          prefs.background,
          0,
          1,
          10,
          (v) => onChanged(prefs.copyWith(background: v))),
      slider(tr('Altura na tela'), '${(prefs.bottom * 100).round()}%', prefs.bottom, 0, .5, 25,
          (v) => onChanged(prefs.copyWith(bottom: v))),
      SwitchListTile(
          title: Text(tr('Contorno')),
          value: prefs.outline,
          onChanged: (v) => onChanged(prefs.copyWith(outline: v))),
      SwitchListTile(
          title: Text(tr('Estilo original em legendas ASS')),
          subtitle: Text(tr('Usa as cores e posições do arquivo no lugar das suas.')),
          value: prefs.original,
          onChanged: (v) => onChanged(prefs.copyWith(original: v))),
    ]);
  }
}

/// Bolinhas de cor para escolher uma.
class ColorPicks extends StatelessWidget {
  const ColorPicks(this.colors, this.selected, this.onPick, {super.key});
  final List<(int, String)> colors;
  final int selected;
  final ValueChanged<int> onPick;
  @override
  Widget build(BuildContext context) => Wrap(children: [
        for (final (value, name) in colors)
          Semantics(
            button: true,
            selected: selected == value,
            label: tr(name),
            child: InkResponse(
              radius: 24,
              onTap: () => onPick(value),
              child: SizedBox.square(
                dimension: 44,
                child: Center(
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                        color: Color(value),
                        shape: BoxShape.circle,
                        border: Border.all(color: Theme.of(context).colorScheme.outline)),
                    child: selected == value
                        ? Icon(Icons.check,
                            size: 20,
                            color: Color(value).computeLuminance() > .4
                                ? Colors.black
                                : Colors.white)
                        : null,
                  ),
                ),
              ),
            ),
          ),
      ]);
}
