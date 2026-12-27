import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/lang.dart';
import '../../core/player_prefs.dart';

String clock(Duration d) {
  final s = max(0, d.inSeconds);
  String two(int v) => v.toString().padLeft(2, '0');
  final h = s ~/ 3600;
  return h > 0 ? '$h:${two(s ~/ 60 % 60)}:${two(s % 60)}' : '${two(s ~/ 60)}:${two(s % 60)}';
}

/// Barra de reprodução com os tempos dos lados.
class SeekBar extends StatelessWidget {
  const SeekBar({
    super.key,
    required this.at,
    required this.total,
    required this.prefs,
    required this.onStart,
    required this.onMove,
    required this.onEnd,
    required this.onSkip,
    required this.onSwapTime,
  });
  final Duration at;
  final Duration total;
  final PlayerPrefs prefs;
  final VoidCallback onStart;
  final ValueChanged<Duration> onMove;
  final VoidCallback onEnd;
  final ValueChanged<int> onSkip;
  final VoidCallback onSwapTime;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(color: Colors.white, fontFeatures: [FontFeature.tabularFigures()]);
    final fraction =
        total <= Duration.zero ? 0.0 : (at.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    final left = prefs.remaining ? '-${clock(total - at)}' : clock(at);
    return Row(children: [
      Tooltip(
        message: prefs.remaining ? tr('Mostrar o tempo corrido') : tr('Mostrar o tempo restante'),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onSwapTime,
          child: Container(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 56),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(left, style: style)),
        ),
      ),
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          Duration spot(double x) =>
              total * ((x - BarPainter.start(prefs.bar)) /
                      (box.maxWidth - BarPainter.start(prefs.bar)))
                  .clamp(0.0, 1.0);
          return Semantics(
            slider: true,
            label: tr('Posição do vídeo'),
            value: tr('{0} de {1}', [clock(at), clock(total)]),
            increasedValue: clock(at + Duration(seconds: prefs.step)),
            decreasedValue: clock(at - Duration(seconds: prefs.back)),
            onIncrease: () => onSkip(prefs.step),
            onDecrease: () => onSkip(-prefs.back),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                onStart();
                onMove(spot(d.localPosition.dx));
                onEnd();
              },
              onHorizontalDragStart: (d) {
                onStart();
                onMove(spot(d.localPosition.dx));
              },
              onHorizontalDragUpdate: (d) => onMove(spot(d.localPosition.dx)),
              onHorizontalDragEnd: (_) => onEnd(),
              onHorizontalDragCancel: onEnd,
              child: SizedBox(
                  height: 48,
                  width: double.infinity,
                  child: GlowBar(prefs.bar, prefs.barColor, fraction)),
            ),
          );
        }),
      ),
      Container(
          constraints: const BoxConstraints(minWidth: 56),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(clock(total), style: style)),
    ]);
  }
}

/// A barra desenhada, sem a bolinha na ponta.
class GlowBar extends StatefulWidget {
  const GlowBar(this.effect, this.color, this.fraction, {super.key});
  final BarEffect effect;
  final int color;
  final double fraction;
  @override
  State<GlowBar> createState() => _GlowBarState();
}

class _GlowBarState extends State<GlowBar> with TickerProviderStateMixin {
  late final _time = AnimationController(vsync: this, duration: const Duration(seconds: 4));

  /// A lâmina acende ao aparecer.
  static bool _blade(BarEffect e) => e == BarEffect.sabre || e == BarEffect.laser;
  late final _light = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));

  bool get _still => MediaQuery.disableAnimationsOf(context);

  void _run() {
    final on = widget.effect != BarEffect.simples && !_still;
    if (on == _time.isAnimating) return;
    on ? _time.repeat() : _time.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_light.value == 0) {
      !_blade(widget.effect) || _still ? _light.value = 1 : _light.forward();
    }
    _run();
  }

  @override
  void didUpdateWidget(GlowBar old) {
    super.didUpdateWidget(old);
    if (_blade(widget.effect) && old.effect != widget.effect && !_still) {
      _light.forward(from: 0);
    }
    _run();
  }

  @override
  void dispose() {
    _time.dispose();
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
      child: CustomPaint(
          painter: BarPainter(
              widget.effect, Color(widget.color), widget.fraction, _time, _light)));
}

class BarPainter extends CustomPainter {
  BarPainter(this.effect, this.color, this.fraction, this.time, this.light)
      : super(repaint: Listenable.merge([time, light]));
  final BarEffect effect;
  final Color color;
  final double fraction;
  final Animation<double> time;
  final Animation<double> light;

  static const _hilt = 30.0;

  /// Onde fica o começo do vídeo: no sabre, depois do cabo.
  static double start(BarEffect e) => e == BarEffect.sabre ? _hilt : 0;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2, from = start(effect);
    final to = from + (size.width - from) * fraction * Curves.easeOut.transform(light.value);
    RRect bar(double a, double b, double h) =>
        RRect.fromLTRBR(a, y - h / 2, b, y + h / 2, Radius.circular(h / 2));
    void glow(double h, double blur, double alpha) => canvas.drawRRect(
        bar(from, to, h),
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur));

    // Cores que correm pela barra. Alguns aparelhos deixam um risco em cada troca:
    // a camada de baixo, um pouco ao lado, cobre os riscos da de cima.
    void flow(LinearGradient g, double width, int laps) {
      for (final shift in const [3.0, 0.0]) {
        canvas.drawRRect(
            bar(from, to, 6),
            Paint()
              ..shader = g.createShader(
                  Rect.fromLTWH(from + time.value * width * laps + shift, y - 3, width, 6)));
      }
    }

    canvas.drawRRect(bar(from, size.width, 3), Paint()..color = Colors.white30);
    final on = to - from > .5;
    final t = time.value * 2 * pi;
    switch (effect) {
      case BarEffect.sabre || BarEffect.laser:
        if (on) {
          // Treme de leve, como a lâmina do filme.
          final hum = 1 + .1 * sin(t * 23) * sin(t * 7);
          glow(18 * hum, 9, .5);
          glow(11, 4, .85 * hum.clamp(0, 1));
          canvas.drawRRect(bar(from, to, 7), Paint()..color = Color.lerp(color, Colors.white, .35)!);
          canvas.drawRRect(bar(from, to, 4), Paint()..color = Colors.white);
        }
        if (effect == BarEffect.sabre) _paintHilt(canvas, y);
      case BarEffect.energia:
        if (!on) break;
        glow(10, 5, .6);
        flow(
            LinearGradient(
              colors: [color, Color.lerp(color, Colors.white, .85)!, color],
              stops: const [.35, .5, .65],
              tileMode: TileMode.repeated,
            ),
            160,
            3);
      case BarEffect.raio:
        if (!on) break;
        glow(12, 6, .9);
        // Cada desenho do raio dura um instante e segue a mesma semente.
        final seed = (time.value * 48).floor();
        for (final (n, width, tint) in [(0, 1.4, color), (1, 2.2, Colors.white)]) {
          final random = Random(seed * 2 + n);
          final path = Path()..moveTo(from, y);
          for (var x = from + 9; x < to - 4; x += 9) {
            path.lineTo(x, y + (random.nextDouble() - .5) * (n == 0 ? 15 : 9));
          }
          path.lineTo(to, y);
          canvas.drawPath(
              path,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeJoin = StrokeJoin.round
                ..strokeCap = StrokeCap.round
                ..strokeWidth = width
                ..color = tint);
        }
      case BarEffect.arcoIris:
        if (!on) break;
        flow(
            LinearGradient(
              colors: [
                for (var h = 0; h <= 360; h += 45) HSVColor.fromAHSV(1, h % 360, .8, 1).toColor(),
              ],
              tileMode: TileMode.repeated,
            ),
            300,
            1);
      case BarEffect.simples:
        if (on) canvas.drawRRect(bar(from, to, 5), Paint()..color = color);
    }
  }

  void _paintHilt(Canvas canvas, double y) {
    void part(double a, double b, double h, List<Color> colors) {
      final r = Rect.fromLTRB(a, y - h / 2, b, y + h / 2);
      canvas.drawRRect(
          RRect.fromRectAndRadius(r, const Radius.circular(1.5)),
          Paint()
            ..shader = LinearGradient(
                    begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors)
                .createShader(r));
    }

    const steel = [Color(0xFFF5F7FA), Color(0xFF9AA3AD), Color(0xFF4A5159)];
    const grip = [Color(0xFF5A5F66), Color(0xFF1C1E21), Color(0xFF0D0E10)];
    part(0, 4, 9, steel);
    part(4, 21, 10, grip);
    for (var x = 6.5; x < 20; x += 4) {
      part(x, x + 1.6, 10, steel);
    }
    part(21, _hilt - 3, 10, steel);
    part(_hilt - 3, _hilt + 1, 13, steel);
  }

  @override
  bool shouldRepaint(BarPainter old) =>
      old.fraction != fraction || old.effect != effect || old.color != color;
}
