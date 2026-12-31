import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/recap.dart';
import '../common.dart';
import 'stage.dart';

/// Quadrinhos de herói: raios, retícula, balão e tudo entrando no soco.
class HeroesLook extends Look {
  const HeroesLook();
  @override
  Color ink(int i) => Colors.white;
  @override
  Back back(Play play, int i, Scene scene, Kit kit) => _City(play, i, scene, kit);
  @override
  Widget sheet(Scene s, int i, int total, int year) => _Panel(s, i);
}

const _black = Color(0xFF14110F), _yellow = Color(0xFFFFD60A), _red = Color(0xFFE3202B), _blue = Color(0xFF1557C0);

/// Fundo, raio e retícula de cada tela.
const _palettes = [
  (Color(0xFFE3202B), Color(0xFFF2553B), Color(0xFFB3121C)),
  (Color(0xFF1557C0), Color(0xFF2B79E0), Color(0xFF0C3C8C)),
  (Color(0xFFF28A0F), Color(0xFFFFB12E), Color(0xFFCF6503)),
  (Color(0xFF7A2BB5), Color(0xFF9A4BD6), Color(0xFF561787)),
  (Color(0xFF0E9A6B), Color(0xFF27B987), Color(0xFF07704C)),
];

class _City extends Back {
  _City(super.play, super.i, super.scene, super.kit);

  @override
  void paint(Canvas canvas, Size z) {
    final (base, ray, dot) = _palettes[i % _palettes.length];
    final all = Offset.zero & z;
    canvas.drawRect(all, Paint()..color = base);
    final c = Offset(z.width / 2, z.height * .42), reach = z.longestSide * 1.1;
    final rays = Path();
    for (var k = 0; k < 16; k++) {
      final a = k * pi / 8 + t * .06;
      rays
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + cos(a) * reach, c.dy + sin(a) * reach)
        ..lineTo(c.dx + cos(a + pi / 16) * reach, c.dy + sin(a + pi / 16) * reach)
        ..close();
    }
    canvas.drawPath(rays, Paint()..color = ray);
    // A retícula engorda para o canto de cima.
    kit.still(canvas, 'retícula ${i % _palettes.length}', z, (c) {
      final ink = Paint()..color = dot;
      const step = 15.0;
      for (var y = 0; y * step < z.height * .5; y++) {
        for (var x = 0; x * step < z.width + step; x++) {
          final r = 6.5 * (1 - y * step / (z.height * .5));
          if (r > .7) c.drawCircle(Offset((x + (y.isOdd ? .5 : 0)) * step, y * step), r, ink);
        }
      }
    });
    // Riscos de velocidade quando a tela entra.
    if (at < .5) {
      final p = at / .5, line = Paint()..color = Colors.white.withValues(alpha: 1 - p);
      for (var k = 0; k < 40; k++) {
        final a = k * pi / 20 + noise(k) * .1, d = Offset(cos(a), sin(a)), n = Offset(-d.dy, d.dx);
        final from = z.shortestSide * (.3 + p * .6);
        canvas.drawPath(
            Path()
              ..moveTo(c.dx + d.dx * from, c.dy + d.dy * from)
              ..lineTo(c.dx + d.dx * reach + n.dx * 14, c.dy + d.dy * reach + n.dy * 14)
              ..lineTo(c.dx + d.dx * reach - n.dx * 14, c.dy + d.dy * reach - n.dy * 14)
              ..close(),
            line);
      }
    }
    _hero(canvas, z);
    _skyline(canvas, z, .16, 7, mix(dot, _black, .35), .008);
    _skyline(canvas, z, .10, 31, _black, .02);
  }

  void _skyline(Canvas canvas, Size z, double tall, int seed, Color color, double speed) {
    const w = 62.0;
    final n = (z.width / w).ceil() + 2, shift = t * speed * 600;
    final first = shift ~/ w, ink = Paint()..color = color;
    final lamp = Paint()..color = _yellow.withValues(alpha: .85);
    for (var k = first; k < first + n; k++) {
      final x = k * w - shift - 4;
      final h = z.height * tall * (.45 + .55 * noise(k, seed)) + 24;
      canvas.drawRect(Rect.fromLTWH(x, z.height - h, w - 3, h + 2), ink);
      if (noise(k, seed + 1) > .6) canvas.drawRect(Rect.fromLTWH(x + 26, z.height - h - 22, 4, 22), ink);
      for (var y = 0; y * 17 < h - 24; y++) {
        for (var x2 = 0; x2 < 3; x2++) {
          if (noise(k * 97 + y, seed + 2 + x2) > .68) {
            canvas.drawRect(Rect.fromLTWH(x + 10 + x2 * 15, z.height - h + 12 + y * 17, 7, 9), lamp);
          }
        }
      }
    }
  }

  /// Capa vermelha, punho à frente.
  void _hero(Canvas canvas, Size z) {
    final p = (t * .11 + .35) % 1.35 - .15;
    final at = Offset(p * z.width, z.height * (.105 - .02 * sin(p * 5)) + 5 * sin(t * 3));
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(-.12 + .05 * sin(t * 2))
      ..scale(z.height / 800);
    double wave(double k) => 6 * sin(t * 9 - k);
    canvas.drawPath(
        Path()
          ..moveTo(12, -8)
          ..quadraticBezierTo(-22, -20 + wave(0), -62, -12 + wave(1))
          ..lineTo(-56, 0 + wave(1.6))
          ..lineTo(-66, 12 + wave(2.2))
          ..quadraticBezierTo(-22, 10 + wave(.8), 10, 4)
          ..close(),
        Paint()..color = _red);
    final body = Paint()
      ..color = _black
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 9;
    canvas
      ..drawLine(const Offset(10, -2), const Offset(-24, 4), body..strokeWidth = 13)
      ..drawLine(const Offset(-24, 2), const Offset(-54, 4), body..strokeWidth = 7)
      ..drawLine(const Offset(-24, 5), const Offset(-48, 14), body)
      ..drawLine(const Offset(12, -4), const Offset(44, -12), body..strokeWidth = 7)
      ..drawCircle(const Offset(46, -12.5), 5.5, body)
      ..drawCircle(const Offset(20, -13), 8, body)
      ..restore();
  }
}

/// Letra de capa: contorno preto e sombra sólida.
class _Shout extends StatelessWidget {
  const _Shout(this.text, this.style, {this.fill = _yellow});
  final String text;
  final TextStyle style;
  final Color fill;
  @override
  Widget build(BuildContext context) {
    final size = style.fontSize!;
    Widget layer(Paint paint) => Text(text,
        maxLines: 3, overflow: TextOverflow.ellipsis, style: style.copyWith(foreground: paint));
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = size * .17
      ..color = _black;
    return Stack(children: [
      Transform.translate(offset: Offset(size * .07, size * .08), child: layer(outline)),
      layer(outline),
      layer(Paint()..color = fill),
    ]);
  }
}

class _Panel extends StatelessWidget {
  const _Panel(this.s, this.i);
  final Scene s;
  final int i;

  static const _loud = TextStyle(
      fontFamily: 'Franklin', fontWeight: FontWeight.w800, fontStyle: FontStyle.italic, height: 1.05, letterSpacing: 0);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 60),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Enter(
            From.left,
            time: .35,
            child: Transform.rotate(
              angle: -.025,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                    color: _yellow,
                    border: Border.all(color: _black, width: 3),
                    boxShadow: const [BoxShadow(color: _black, offset: Offset(4, 4))]),
                child: Text(s.kicker.toUpperCase(),
                    style: _loud.copyWith(color: _black, fontSize: 17)),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Enter(From.slam,
              delay: .15,
              child: Counting(
                  s,
                  (text) => Big(text,
                      style: _loud.copyWith(fontSize: 76),
                      paint: (style) => _Shout(text, style, fill: i.isEven ? _yellow : Colors.white)))),
          const SizedBox(height: 12),
          Expanded(child: Center(child: _content())),
          const SizedBox(height: 6),
          Enter(From.zoom, delay: .9, time: .7, child: _Balloon(s.line)),
        ]),
      );

  Widget _content() {
    if (s.bars.isNotEmpty) return _towers();
    if (s.rows.isNotEmpty) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        if (sceneLogo(s, 70) case final logo?)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: Enter(From.slam, delay: .3, child: logo)),
        for (final (k, r) in s.rows.indexed)
          Enter(
            k.isEven ? From.left : From.right,
            delay: .3 + k * .14,
            time: .35,
            child: Transform(
              transform: Matrix4.skewX(-.18),
              alignment: Alignment.center,
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 3.5, horizontal: 8),
                height: 46,
                decoration: BoxDecoration(
                    color: k == 0 ? _yellow : Colors.white, border: Border.all(color: _black, width: 3)),
                child: Row(children: [
                  Container(
                      width: 38,
                      alignment: Alignment.center,
                      color: _black,
                      child: Text('${k + 1}', style: _loud.copyWith(color: _yellow, fontSize: 22))),
                  if (r.work != null) ClipRect(child: SizedBox(width: 34, child: OverflowBox(maxHeight: 60, child: Cover(r.work!.meta, width: 38, radius: 0)))),
                  const SizedBox(width: 9),
                  Expanded(
                      child: Text(r.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _black, fontWeight: FontWeight.w800, fontSize: 17))),
                  Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      child: Text(r.value, style: _loud.copyWith(color: _red, fontSize: 17))),
                ]),
              ),
            ),
          ),
      ]);
    }
    final works = s.works.take(3).toList();
    final logo = sceneLogo(s, 150);
    if (works.isEmpty && logo == null) return _Burst(s.stamp ?? '!', size: 230);
    return Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
      if (logo != null)
        Enter(From.slam, delay: .35, child: logo)
      else
        FittedBox(
          child: Row(children: [
            for (final (k, w) in works.indexed)
              Enter(
                From.slam,
                delay: .35 + k * .18,
                child: Sway(
                  angle: .015,
                  phase: k * 2,
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.skewY(k.isEven ? -.05 : .05),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                          border: Border.all(color: _black, width: 5),
                          color: Colors.white,
                          boxShadow: const [BoxShadow(color: _black, offset: Offset(7, 7))]),
                      padding: const EdgeInsets.all(5),
                      child: Cover(w.meta, width: works.length == 1 ? 170 : 130, radius: 0),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      if (s.stamp != null)
        Positioned(right: works.length == 1 ? -58 : 0, top: -14, child: _Burst(s.stamp!, size: 124)),
    ]);
  }

  /// Prédios: o maior é o do mês ou dia campeão.
  Widget _towers() => LivePaint((canvas, z, play) {
        final step = z.width / s.bars.length, base = z.height - 26;
        for (final (k, v) in s.bars.indexed) {
          final h = max(12.0, (base - 34) * v) * play.grow(.3 + k * .06, .6, Curves.easeOutBack);
          final r = Rect.fromLTRB(step * k + 3, base - h, step * (k + 1) - 3, base);
          canvas
            ..drawRect(r.shift(const Offset(4, 4)), Paint()..color = const Color(0x66000000))
            ..drawRect(r, Paint()..color = k == s.best ? _yellow : _blue)
            ..drawRect(r, Paint()..color = _black..style = PaintingStyle.stroke..strokeWidth = 3);
          final cols = max(1, (r.width - 6) ~/ 11);
          for (var y = r.top + 9; y < base - 12; y += 15) {
            for (var x = 0; x < cols; x++) {
              final on = noise(k * 31 + x + (y - r.top).round(), 5) > .4;
              canvas.drawRect(Rect.fromLTWH(r.left + 6 + x * (r.width - 8) / cols, y, 5, 8),
                  Paint()..color = k == s.best ? (on ? _red : _black) : (on ? _yellow : _black));
            }
          }
          if (k == s.best) {
            // Bandeira no topo do campeão.
            final top = r.topCenter, w = 3 * sin(play.t * 6);
            canvas
              ..drawLine(top, top - const Offset(0, 30), Paint()..color = _black..strokeWidth = 3)
              ..drawPath(
                  Path()
                    ..moveTo(top.dx, top.dy - 30)
                    ..quadraticBezierTo(top.dx + 11, top.dy - 32 + w, top.dx + 22, top.dy - 25 - w)
                    ..lineTo(top.dx + 22, top.dy - 14 - w)
                    ..quadraticBezierTo(top.dx + 11, top.dy - 20 + w, top.dx, top.dy - 16)
                    ..close(),
                  Paint()..color = _red);
          }
          final p = TextPainter(
              text: TextSpan(text: s.names[k], style: _loud.copyWith(color: Colors.white, fontSize: 17)),
              textDirection: TextDirection.ltr)
            ..layout();
          p.paint(canvas, Offset(step * (k + .5) - p.width / 2, z.height - 20));
          p.dispose();
        }
      });
}

/// A explosão com pontas.
class _Burst extends StatelessWidget {
  const _Burst(this.text, {required this.size});
  final String text;
  final double size;
  @override
  Widget build(BuildContext context) => Enter(
        From.stamp,
        delay: 1,
        child: SizedBox.square(
          dimension: size,
          child: LivePaint((canvas, z, play) {
            final c = z.center(Offset.zero), beat = 1 + .035 * sin(play.t * 5);
            Path star(double r) {
              final p = Path();
              for (var k = 0; k < 28; k++) {
                final a = k * pi / 14 - .1, d = r * beat * (k.isOdd ? .70 : .88 + .12 * noise(k, 9));
                final at = c + Offset(cos(a), sin(a) * .86) * d;
                k == 0 ? p.moveTo(at.dx, at.dy) : p.lineTo(at.dx, at.dy);
              }
              return p..close();
            }

            canvas
              ..drawPath(star(z.width * .5), Paint()..color = _black)
              ..drawPath(star(z.width * .455), Paint()..color = _red)
              ..drawPath(star(z.width * .37), Paint()..color = _yellow);
          },
              child: Center(
                child: Transform.rotate(
                  angle: -.12,
                  child: SizedBox(
                      width: size * .5,
                      height: size * .3,
                      child: FittedBox(
                          child: Text(text, style: _Panel._loud.copyWith(color: _black, fontSize: 40)))),
                ),
              )),
        ),
      );
}

class _Balloon extends StatelessWidget {
  const _Balloon(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: const _BalloonShape(),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 34),
          child: Text(text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _black, fontWeight: FontWeight.w700, fontSize: 18, height: 1.25)),
        ),
      );
}

class _BalloonShape extends CustomPainter {
  const _BalloonShape();
  @override
  void paint(Canvas canvas, Size z) {
    final r = RRect.fromLTRBR(0, 0, z.width, z.height - 20, const Radius.circular(26));
    final p = Path.combine(
        PathOperation.union,
        Path()..addRRect(r),
        Path()
          ..moveTo(z.width * .68, z.height - 22)
          ..quadraticBezierTo(z.width * .74, z.height - 8, z.width * .84, z.height)
          ..quadraticBezierTo(z.width * .78, z.height - 12, z.width * .79, z.height - 22)
          ..close());
    canvas
      ..drawPath(p.shift(const Offset(5, 5)), Paint()..color = _black)
      ..drawPath(p, Paint()..color = Colors.white)
      ..drawPath(p, Paint()..color = _black..style = PaintingStyle.stroke..strokeWidth = 3.5);
  }

  @override
  bool shouldRepaint(_BalloonShape old) => false;
}
