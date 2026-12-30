import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/lang.dart';
import '../../core/player_prefs.dart';
import 'frame_peek.dart';
import 'sound_reader.dart';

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
    this.sound,
    this.peek,
  });
  final Duration at;
  final Duration total;
  final PlayerPrefs prefs;
  final VoidCallback onStart;
  final ValueChanged<Duration> onMove;
  final VoidCallback onEnd;
  final ValueChanged<int> onSkip;
  final VoidCallback onSwapTime;
  final SoundReader? sound;

  /// O que mostrar acima do mouse. Só no computador.
  final Widget Function(Duration at)? peek;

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
            child: _Hover(
              width: box.maxWidth,
              card: peek == null || total <= Duration.zero ? null : (x) => peek!(spot(x)),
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
                  child: GlowBar(prefs.bar, prefs.barColor, fraction, sound: sound)),
            )),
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

/// Mostra um cartão logo acima do mouse, sem sair da largura da barra.
class _Hover extends StatefulWidget {
  const _Hover({required this.width, required this.card, required this.child});
  final double width;
  final Widget Function(double x)? card;
  final Widget child;
  @override
  State<_Hover> createState() => _HoverState();
}

class _HoverState extends State<_Hover> {
  double? _x;

  @override
  Widget build(BuildContext context) {
    final card = widget.card, x = _x;
    if (card == null) return widget.child;
    const wide = FrameCard.width;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onHover: (e) => setState(() => _x = e.localPosition.dx),
      onExit: (_) => setState(() => _x = null),
      child: Stack(clipBehavior: Clip.none, children: [
        widget.child,
        if (x != null)
          Positioned(
              left: (x - wide / 2).clamp(0.0, max(0.0, widget.width - wide)),
              bottom: 42,
              child: IgnorePointer(child: card(x))),
      ]),
    );
  }
}

/// A barra desenhada. Só a onda, o espectro e o sonar têm uma peça na ponta.
class GlowBar extends StatefulWidget {
  const GlowBar(this.effect, this.color, this.fraction, {super.key, this.sound});
  final BarEffect effect;
  final int color;
  final double fraction;

  /// Sem ele, o espectro mostra um som de exemplo.
  final SoundReader? sound;
  @override
  State<GlowBar> createState() => _GlowBarState();
}

class _GlowBarState extends State<GlowBar> with TickerProviderStateMixin {
  /// Segundos passados. Volta ao zero onde todos os efeitos também voltam.
  late final _time = AnimationController(
      vsync: this,
      upperBound: BarPainter.loop,
      duration: Duration(seconds: BarPainter.loop.toInt()));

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
              widget.effect, Color(widget.color), widget.fraction, _time, _light,
              sound: widget.sound)));
}

class BarPainter extends CustomPainter {
  BarPainter(this.effect, this.color, this.fraction, this.time, this.light, {this.sound})
      : super(repaint: Listenable.merge([time, light]));
  final BarEffect effect;
  final Color color;
  final double fraction;
  final Animation<double> time;
  final Animation<double> light;
  final SoundReader? sound;

  static const loop = 120.0;

  static const _hilt = 30.0;

  /// Onde fica o começo do vídeo: no sabre, depois do cabo.
  static double start(BarEffect e) => e == BarEffect.sabre ? _hilt : 0;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2, from = start(effect);
    final cycle = time.value / 4 % 1;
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
                  Rect.fromLTWH(from + cycle * width * laps + shift, y - 3, width, 6)));
      }
    }

    canvas.drawRRect(
        bar(from, size.width, effect == BarEffect.onda ? 5 : 3), Paint()..color = Colors.white30);
    final on = to - from > .5;
    final t = cycle * 2 * pi;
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
      case BarEffect.onda:
        _paintWave(canvas, y, to, cycle);
      case BarEffect.espectro:
        _paintSpectrum(canvas, size, y, to);
      case BarEffect.pulso:
        if (on) _paintPulse(canvas, size, y, to);
      case BarEffect.sonar:
        if (on) glow(8, 5, .7);
        if (on) canvas.drawRRect(bar(from, to, 3.5), Paint()..color = color);
        _paintSonar(canvas, size, y, to);
      case BarEffect.impacto:
        if (on) _paintImpact(canvas, size, y, to);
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
        final seed = (cycle * 48).floor();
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

  /// Camadas da onda, de trás para a frente: altura, comprimento, começo e cor.
  /// Todas dão três voltas por ciclo; o comprimento diferente faz cada uma correr
  /// numa velocidade, e as cristas se juntam e se separam.
  List<(double, double, double, Color)> get _waves {
    final hsl = HSLColor.fromColor(color);
    final warm = hsl.withHue((hsl.hue + 8) % 360).toColor();
    Color pale(double v) => Color.lerp(color, Colors.white, v)!;
    return [
      (.95, 1.25, .42, color.withValues(alpha: .22)),
      (.70, .80, .72, warm.withValues(alpha: .95)),
      (1.0, 1.0, 0, pale(.08).withValues(alpha: .98)),
      (.72, .92, .90, pale(.42).withValues(alpha: .97)),
      (.42, .70, .70, pale(.58).withValues(alpha: .8)),
    ];
  }

  /// O miolo da peça na ponta: escuro quando a cor se confunde com a borda branca.
  Color get _core =>
      HSVColor.fromColor(color).saturation < .2 ? const Color(0xFF26292E) : color;

  Paint _blur(double alpha, double blur) => Paint()
    ..color = color.withValues(alpha: alpha)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);

  void _paintWave(Canvas canvas, double y, double to, double cycle) {
    const thick = 5.0, thumb = 7.5;
    if (to > thick) {
      // Em barras largas, como no computador, a onda cresce junto.
      final scale = sqrt(to / 175);
      final height = 10 * min(1.5, sqrt(scale)) * min(1, to / 60);
      final base = y - thick / 2 + .5;
      for (final (tall, long, start, tint) in _waves) {
        final path = Path()..moveTo(0, base);
        for (var x = 3.0; x < to; x += 3) {
          final swell = pow(sin(pi * x / to), 1.3);
          final phase = x / (105 * scale * long) - cycle * 3 - start;
          path.lineTo(x, base - height * tall * swell * (.5 + .5 * sin(phase * 2 * pi)));
        }
        path
          ..lineTo(to, base)
          ..close();
        canvas.drawPath(path, Paint()..color = tint);
      }
      canvas.drawRRect(
          RRect.fromLTRBR(
              0, y - thick / 2, to, y + thick / 2, const Radius.circular(thick / 2)),
          Paint()..color = color);
    }
    final center = Offset(to, y);
    canvas.drawCircle(center, thumb + 1, _blur(.7, 5));
    canvas.drawCircle(center, thumb, Paint()..color = Colors.white);
    canvas.drawCircle(center, thumb - 1.8, Paint()..color = _core);
  }

  /// Uma barrinha por faixa do som, dos graves (à esquerda) aos agudos.
  void _paintSpectrum(Canvas canvas, Size size, double y, double to) {
    const pitch = 9.0, wide = 6.4, last = 9.0;
    final tall = size.height * .74, s = time.value;
    double level(double x, double at) {
      // Um balanço leve, para não parar de todo no silêncio e na pausa.
      final rest = .07 + .06 * sin(at / 26 - s * 2 * pi / 2.5);
      if (sound case final sound?) return max(rest, sound.level(x));
      return max(
          rest, (.55 + .45 * sin(x * 9 + s * 2 * pi * .8)) * (.5 + .5 * sin(x * 31 - s * 2 * pi * 1.7)));
    }

    RRect pill(double x, double w, double h) => RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x, y), width: w, height: max(h, w)), Radius.circular(w / 2));

    final room = to - last / 2 - 2;
    if (to > 1) {
      canvas.drawRRect(
          RRect.fromLTRBR(0, y - 1.5, to, y + 1.5, const Radius.circular(1.5)),
          Paint()..color = Color.lerp(color, Colors.white, .4)!.withValues(alpha: .75));
    }
    final glow = Path(), bars = Path(), shine = Path();
    final count = max(1, (room / pitch).ceil());
    for (var i = 0; i < count; i++) {
      final x = pitch * i + wide / 2;
      // A barrinha nova cresce conforme a ponta abre espaço.
      final open = ((room - pitch * i) / pitch).clamp(0.0, 1.0);
      if (open <= 0) break;
      final v = level(count == 1 ? 0 : i / (count - 1), x);
      final h = (wide + (tall - wide) * v) * open;
      bars.addRRect(pill(x, wide * open, h));
      glow.addRRect(pill(x, (wide + 2) * open, h + 2 + 4 * v));
      shine.addRRect(pill(x, wide * .34 * open, h * .62));
    }
    canvas.drawPath(glow, _blur(.85, 5));
    canvas.drawPath(bars, Paint()..color = color);
    canvas.drawPath(shine, Paint()..color = Colors.white.withValues(alpha: .55));

    final v = level(.35, to);
    final h = size.height * (.44 + .2 * v);
    canvas.drawRRect(pill(to, last + 3, h + 3), _blur(.9, 6));
    canvas.drawRRect(pill(to, last, h), Paint()..color = Colors.white);
    canvas.drawRRect(pill(to, last - 3, h - 3), Paint()..color = _core);
  }

  /// Quando sai cada batida, a cada 1 a 3 segundos, e o tamanho dela.
  static final List<(double, double)> _beats = () {
    final random = Random(11);
    final all = <(double, double)>[];
    for (var at = 0.0; at < loop - 1; at += 1 + 2 * random.nextDouble()) {
      all.add((at, const [.4, .6, .8, 1.0][random.nextInt(4)]));
    }
    return all;
  }();

  /// O desenho de uma batida no monitor: [u] vai de -1 a 1.
  static double _heart(double u) {
    double bump(double at, double wide) => exp(-pow((u - at) / wide, 2).toDouble());
    return .16 * bump(-.52, .11) -
        .16 * bump(-.13, .045) +
        bump(0, .055) -
        .34 * bump(.13, .05) +
        .27 * bump(.55, .14);
  }

  void _paintPulse(Canvas canvas, Size size, double y, double to) {
    final half = min(32.0, to * .24), speed = 140 + to * .25;
    final tall = size.height / 2 - 5;
    final line = Path()..moveTo(0, y), hot = Path();
    // As mais antigas estão mais à frente: desenha da esquerda para a direita.
    final live = [
      for (final (at, size) in _beats)
        if (((time.value - at) % loop) * speed - half case final x when x < to + half) (x, size),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final heads = <(Offset, double)>[];
    for (final (x, size) in live) {
      var drawing = false;
      for (var d = -half; d <= half; d += .6) {
        final at = x + d;
        if (at <= 0 || at >= to) continue;
        // Nasce e termina na linha.
        final fade = min(1.0, min(at / 14, (to - at) / 10));
        final p = Offset(at, y - tall * size * fade * _heart(d / half));
        line.lineTo(p.dx, p.dy);
        drawing ? hot.lineTo(p.dx, p.dy) : hot.moveTo(p.dx, p.dy);
        drawing = true;
      }
      if (x > 0 && x < to) heads.add((Offset(x, y), size * min(1, (to - x) / 24)));
    }
    line.lineTo(to, y);
    Paint stroke(Paint p, double w) => p
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    for (final (at, size) in heads) {
      canvas.drawOval(
          Rect.fromCenter(center: at, width: half * 1.5, height: tall * 1.3 * size),
          _blur(.45 * size, 9));
    }
    canvas.drawPath(line, stroke(_blur(.9, 4), 6));
    canvas.drawPath(line, stroke(Paint()..color = color, 3));
    canvas.drawPath(hot, stroke(Paint()..color = Colors.white, 1.5));
  }

  void _paintSonar(Canvas canvas, Size size, double y, double to) {
    final center = Offset(to, y), radius = min(11.5, size.height / 2 - 5);
    final edge = size.height / 2 - 6, s = time.value;
    // O alcance dos ecos cresce com a barra.
    final reach = to.clamp(70.0, 300.0);
    const every = 3.0, rings = 3;
    for (var k = 0; k < rings; k++) {
      final age = (s / every + k / rings) % 1;
      final r = radius + reach * age, force = pow(1 - age, 1.4).toDouble();
      // Longe do centro sobra só o arco que cabe na altura da barra.
      final open = r <= edge ? pi / 2 : asin(edge / r);
      for (final side in const [0.0, pi]) {
        if (side == 0 ? to + r > size.width : to - r < 0) continue;
        final arc = Path()
          ..addArc(Rect.fromCircle(center: center, radius: r), side - open, open * 2);
        canvas.drawPath(
            arc,
            _blur(.7 * force, 3)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 4);
        canvas.drawPath(
            arc,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeWidth = 1.7
              ..color = Color.lerp(color, Colors.white, .35)!.withValues(alpha: force));
      }
    }
    // Pontos que só aparecem quando um eco passa por eles.
    for (var i = 0; 30.0 + i * 38 < reach; i++) {
      final far = 30.0 + i * 38 + 13 * sin(i * 2.4), x = to - far;
      if (x < 4) break;
      var lit = 0.0;
      for (var k = 0; k < rings; k++) {
        final age = (s / every + k / rings) % 1, past = radius + reach * age - far;
        if (past >= 0) lit = max(lit, exp(-past / (reach * .13)) * (1 - far / reach * .6));
      }
      if (lit < .03) continue;
      final at = Offset(x, y + edge * .62 * (i.isEven ? -1 : 1) * (.75 + .25 * cos(i * 1.7)));
      canvas.drawCircle(at, 5, _blur(lit, 3));
      canvas.drawCircle(at, 1.3 + 1.2 * lit,
          Paint()..color = Color.lerp(color, Colors.white, .6)!.withValues(alpha: lit));
    }

    // A tela do radar, na ponta.
    final face = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(center, radius + 1, _blur(.9, 6));
    canvas.drawCircle(center, radius, Paint()..color = Color.lerp(Colors.black, color, .16)!);
    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..color = color.withValues(alpha: .5);
    canvas.drawCircle(center, radius * .52, grid);
    canvas.drawLine(face.centerLeft, face.centerRight, grid);
    canvas.drawLine(face.topCenter, face.bottomCenter, grid);
    final angle = s / 2 % 1 * 2 * pi;
    // O rastro do ponteiro são fatias empilhadas. Um degradê giratório daria o mesmo
    // desenho, mas fechou o emulador do Android em todos os testes.
    const slices = 14;
    for (var i = 1; i <= slices; i++) {
      final open = pi * 1.3 * i / slices;
      canvas.drawArc(face, angle - open, open, true, Paint()..color = color.withValues(alpha: .13));
    }
    canvas.drawLine(
        center,
        center + Offset.fromDirection(angle, radius),
        Paint()
          ..strokeWidth = 1.5
          ..color = Colors.white);
    canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = Color.lerp(color, Colors.white, .3)!);
  }

  /// Um volume que corre pela linha, um por vez, e bate na ponta.
  void _paintImpact(Canvas canvas, Size size, double y, double to) {
    const every = 2.0, travel = .74;
    final t = time.value / every % 1;
    final half = min(38.0, to * .3), tall = min(8.5, size.height / 2 - 8);
    // Ganha velocidade até o fim.
    final go = min(1.0, t / travel), x = to * (.35 * go + .65 * go * go);
    final hit = t < travel ? 0.0 : (t - travel) / (1 - travel);
    // Entra crescendo e se espreme na ponta.
    final force = min(1.0, go * 5) * (t < travel ? 1 : pow(1 - hit, 2));

    Path body(double extra) {
      final up = <Offset>[], down = <Offset>[];
      double thick(double at) {
        final d = (at - x) / (at < x ? half : half * .55);
        return 2.5 + extra + (tall + extra) * force * exp(-d * d * 3);
      }

      for (var at = 0.0;; at = min(at + (at < 4 || at > to - 6 ? .5 : 2), to)) {
        // Pontas redondas.
        final edge = 1 - min(1.0, min(at, to - at) / 3);
        final h = thick(at) * sqrt(1 - edge * edge * .9);
        up.add(Offset(at, y - h));
        down.add(Offset(at, y + h));
        if (at >= to) break;
      }
      return Path()..addPolygon([...up, ...down.reversed], true);
    }

    canvas.drawPath(body(1.5), _blur(.85, 6));
    canvas.drawPath(body(0), Paint()..color = color);
    // O miolo branco vai junto com o volume.
    final core = Rect.fromLTRB(max(0, x - half * 1.1), y - (1.2 + tall * .5 * force),
        min(to, x + half * .5), y + (1.2 + tall * .5 * force));
    if (force > .02 && core.width > 1) {
      canvas.drawOval(
          core,
          Paint()
            ..color = Colors.white.withValues(alpha: .9 * force)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2));
    }
    if (hit > 0) {
      final center = Offset(to, y), left = pow(1 - hit, 1.6).toDouble();
      final r = 3 + (size.height / 2 - 6) * Curves.easeOutCubic.transform(hit);
      canvas.drawCircle(center, 9 * left + 1, _blur(left, 6));
      canvas.drawCircle(center, r, _blur(.8 * left, 3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5 * left);
      canvas.drawCircle(
          center,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = .6 + 2 * left
            ..color = Color.lerp(color, Colors.white, .5)!.withValues(alpha: left));
      canvas.drawCircle(center, 4.5 * left, Paint()..color = Colors.white.withValues(alpha: left));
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
      old.fraction != fraction || old.effect != effect || old.color != color || old.sound != sound;
}
