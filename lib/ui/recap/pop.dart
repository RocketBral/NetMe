import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/recap.dart';
import '../../core/library.dart';
import '../common.dart';
import 'stage.dart';

/// Colagem pop: cor chapada, letra enorme, fitas que correm e adesivos.
class PopLook extends Look {
  const PopLook();
  @override
  Color ink(int i) => _tones[i % _tones.length].$3;
  @override
  Back back(Play play, int i, Scene scene, Kit kit) => _Collage(play, i, scene, kit);
  @override
  Widget sheet(Scene s, int i, int total, int year) => _Sticker(s, i);
}

const _black = Color(0xFF0B0B0D), _lemon = Color(0xFFE9FF70), _pink = Color(0xFFFF5DA8), _blue = Color(0xFF3345FF);
const _sky = Color(0xFF38C6F4), _coral = Color(0xFFFF6A4D), _green = Color(0xFF3DDC84), _lilac = Color(0xFFC79BFF);
const _white = Color(0xFFFFFFFF);

/// Fundo, desenho e botões de cada tela.
const _tones = [
  (_blue, _white, _white),
  (_lemon, _black, _black),
  (_black, _white, _white),
  (_coral, _pink, _black),
  (_lilac, _lemon, _black),
];
const _ribbons = [_sky, _lemon, _lilac, _coral, _green, _pink];

const _fat = TextStyle(fontFamily: 'Franklin', fontWeight: FontWeight.w800, height: 1, letterSpacing: -1);

class _Collage extends Back {
  _Collage(super.play, super.i, super.scene, super.kit);

  TextPainter _word(String text, double size, Color color) => TextPainter(
      text: TextSpan(text: text, style: _fat.copyWith(fontSize: size, color: color)),
      maxLines: 1,
      textDirection: TextDirection.ltr)
    ..layout();

  @override
  void paint(Canvas canvas, Size z) {
    final (base, mark, _) = _tones[i % _tones.length];
    canvas.drawRect(Offset.zero & z, Paint()..color = base);
    switch (i % 5) {
      case 0:
        _digits(canvas, z, mark);
      case 1:
        _strips(canvas, z);
      case 2:
        _rings(canvas, z, mark);
      case 3:
        _blob(canvas, z, mark);
      case _:
        _checks(canvas, z, mark);
    }
  }

  /// O ano gigante, que estica e encolhe algarismo por algarismo.
  void _digits(Canvas canvas, Size z, Color mark) {
    final text = scene.big.length <= 5 ? scene.big : scene.kicker.toUpperCase();
    final letters = kit.keep(('letras', i), z, () => [for (final c in text.characters) _word(c, 200, mark)]);
    final wide = letters.fold(0.0, (w, p) => w + p.width);
    final fit = z.width / wide, tall = max(z.height / 3.4, 160.0);
    for (var row = -1; row < 5; row++) {
      var x = 0.0;
      for (final (k, p) in letters.indexed) {
        final y = row * tall + (t * 22) % tall + 22 * sin(t * 1.1 + k * 1.2 + row);
        canvas
          ..save()
          ..translate(x, y)
          ..scale(fit, tall / 215 * (1 + .14 * sin(t * .9 + k + row * 2)));
        p.paint(canvas, const Offset(0, -6));
        canvas.restore();
        x += p.width * fit;
      }
    }
  }

  /// Fitas coloridas com nomes, cada uma para um lado.
  void _strips(Canvas canvas, Size z) {
    final names = [
      for (final w in scene.works) w.meta.title.toUpperCase(),
      for (final r in scene.rows) r.name.toUpperCase(),
      if (scene.works.isEmpty && scene.rows.isEmpty) scene.big.toUpperCase(),
      scene.kicker.toUpperCase(),
    ];
    const h = 82.0;
    for (var row = 0; row * h < z.height; row++) {
      final p = kit.keep(('fita', i, row % names.length), z, () => _word(names[row % names.length], 54, _black));
      final color = _ribbons[row % _ribbons.length];
      canvas.drawRect(Rect.fromLTWH(0, row * h, z.width, h + 1), Paint()..color = color);
      final unit = p.width + 130, go = t * (24 + 9 * (row % 3)) * (row.isEven ? 1 : -1);
      for (var x = -unit + go % unit; x < z.width; x += unit) {
        p.paint(canvas, Offset(x + 100, row * h + (h - p.height) / 2));
        final ink = Paint()..color = _black;
        if (row.isEven) {
          for (var k = 0; k < 6; k++) {
            canvas.drawRect(Rect.fromLTWH(x + 40 + (k.isOdd ? h / 6 : 0), row * h + k * h / 6, h / 6, h / 6), ink);
          }
        } else {
          for (var k = 0; k < 9; k++) {
            canvas.drawRect(Rect.fromLTWH(x + 34, row * h + 5 + k * 8.6, 36, 2.4), ink);
          }
        }
      }
    }
  }

  /// Círculos que nascem no meio e saem pela borda.
  void _rings(Canvas canvas, Size z, Color mark) {
    const gap = 62.0;
    final c = Offset(z.width / 2, z.height * .40), far = z.longestSide * .8;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = mark;
    for (var r = (t * 30) % gap; r < far; r += gap) {
      canvas.drawOval(
          Rect.fromCenter(center: c, width: r * 2, height: r * 2 * (1 + .04 * sin(t + r * .01))), line..strokeWidth = min(24, r * .3));
    }
  }

  /// Mancha de tinta em pontos, que se mexe devagar.
  void _blob(Canvas canvas, Size z, Color mark) {
    const step = 11.0;
    final p = Path();
    for (var y = 0; y * step < z.height + step; y++) {
      for (var x = 0; x * step < z.width + step; x++) {
        final u = x * step / 130, v = y * step / 130;
        final n = sin(u * 1.7 + t * .35) + sin(v * 1.4 - t * .27) + sin((u + v) * 1.1 + t * .2);
        final s = ((n + .5) * 3.6).clamp(0.0, step / 2 + .5);
        if (s > 1) p.addRect(Rect.fromCircle(center: Offset(x * step, y * step), radius: s));
      }
    }
    canvas.drawPath(p, Paint()
      ..color = mark
      ..isAntiAlias = false);
  }

  /// Xadrez que ondula, com estrelas.
  void _checks(Canvas canvas, Size z, Color mark) {
    const side = 54.0;
    final p = Path();
    for (var y = -1; y * side < z.height; y++) {
      for (var x = -1; x * side < z.width; x++) {
        if ((x + y).isOdd) continue;
        final dx = (t * 14) % (side * 2) - side;
        final s = side * (.62 + .30 * sin(t * 1.2 + (x + y) * .45));
        p.addRect(Rect.fromCenter(center: Offset((x + .5) * side + dx, (y + .5) * side), width: s, height: s));
      }
    }
    canvas.drawPath(p, Paint()..color = mix(_tones[4].$1, _white, .3));
    for (var k = 0; k < 7; k++) {
      final c = Offset(noise(k, 1) * z.width, noise(k, 2) * z.height), r = 10 + 22 * sin(t * 1.3 + k * 2).abs();
      canvas.drawPath(star(c, r, 4, .16), Paint()..color = mark);
    }
  }
}

Path star(Offset c, double r, int points, double inner, [double turn = 0]) {
  final p = Path();
  for (var k = 0; k < points * 2; k++) {
    final a = k * pi / points - pi / 2 + turn, d = k.isEven ? r : r * inner;
    final at = c + Offset(cos(a), sin(a)) * d;
    k == 0 ? p.moveTo(at.dx, at.dy) : p.lineTo(at.dx, at.dy);
  }
  return p..close();
}

class _Sticker extends StatelessWidget {
  const _Sticker(this.s, this.i);
  final Scene s;
  final int i;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(children: [
          Enter(From.zoom, child: Sway(angle: .03, speed: 1.4, child: _Oval(s.kicker))),
          const SizedBox(height: 10),
          Expanded(child: Center(child: _content())),
          const SizedBox(height: 10),
          Enter(
            From.below,
            delay: .25,
            child: Transform.rotate(
              angle: i.isEven ? -.02 : .02,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                decoration: BoxDecoration(color: _white, border: Border.all(color: _black, width: 4)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Counting(s, (text) => Big(text, style: _fat.copyWith(fontSize: 58, color: _black))),
                  const SizedBox(height: 9),
                  Text(s.line, style: const TextStyle(color: _black, fontSize: 18, height: 1.3, fontWeight: FontWeight.w500)),
                ]),
              ),
            ),
          ),
        ]),
      );

  Widget _content() {
    if (s.bars.isNotEmpty) return _climb();
    if (s.rows.isNotEmpty) return _ranking();
    final logo = sceneLogo(s, 150);
    if (logo == null && s.works.isEmpty) return _Spark(s.stamp ?? '!', size: 220);
    final works = s.works.take(3).toList();
    return Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
      if (logo != null)
        Enter(From.zoom, delay: .2, child: Sway(angle: .05, child: logo))
      else if (works.length == 1)
        Enter(From.zoom, delay: .2, child: _Dotted(works.first, 250))
      else
        SizedBox(
          width: 360,
          height: 290,
          child: Stack(children: [
            for (final (k, w) in works.indexed)
              Align(
                alignment: const [Alignment(0, -.9), Alignment(-1, .95), Alignment(1, .95)][k],
                child: Enter(From.zoom, delay: .2 + k * .18, child: Sway(lift: 5, phase: k * 2, child: _Dotted(w, k == 0 ? 178 : 142))),
              ),
          ]),
        ),
      if (s.stamp != null) Positioned(right: works.length == 1 ? -44 : 0, bottom: works.length == 1 ? -6 : 100, child: _Spark(s.stamp!, size: 118)),
    ]);
  }

  Widget _ranking() => Column(mainAxisSize: MainAxisSize.min, children: [
        if (sceneLogo(s, 72) case final logo?)
          Padding(padding: const EdgeInsets.only(bottom: 10), child: Enter(From.zoom, delay: .1, child: Sway(angle: .05, child: logo))),
        for (final (k, r) in s.rows.indexed)
          Enter(
            From.right,
            delay: .2 + k * .14,
            child: Container(
              height: 52,
              margin: const EdgeInsets.symmetric(vertical: 3),
              decoration: BoxDecoration(color: _white, border: Border.all(color: _black, width: 3)),
              child: Row(children: [
                Container(
                  width: 52,
                  color: _black,
                  alignment: Alignment.center,
                  child: Transform(
                      transform: Matrix4.skewX(-.2),
                      alignment: Alignment.center,
                      child: Text('${k + 1}', style: _fat.copyWith(fontSize: 38, color: _ribbons[k % _ribbons.length]))),
                ),
                if (r.work != null) ClipRect(child: SizedBox(width: 44, child: OverflowBox(maxHeight: 70, child: Cover(r.work!.meta, width: 46, radius: 0)))),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(r.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _black, fontWeight: FontWeight.w700, fontSize: 17))),
                const SizedBox(width: 8),
                Text(r.value, style: _fat.copyWith(color: _black, fontSize: 16, letterSpacing: 0)),
                const SizedBox(width: 10),
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (var n = 0; n < 7; n++) Container(width: 18, height: 2, margin: const EdgeInsets.symmetric(vertical: 2), color: _black),
                ]),
                const SizedBox(width: 8),
              ]),
            ),
          ),
      ]);

  /// Bolas que sobem deixando o contorno para trás.
  Widget _climb() => Container(
        color: _black,
        padding: const EdgeInsets.all(14),
        height: 290,
        child: LivePaint((canvas, z, play) {
          final step = z.width / s.bars.length, r = min(step * .46, 19.0), base = z.height - 24 - r;
          for (final (k, v) in s.bars.indexed) {
            final color = k == s.best ? _lemon : _ribbons[k % _ribbons.length];
            final h = (base - r) * v * play.grow(.3 + k * .06, 1.3, Curves.easeInOutCubic), x = step * (k + .5);
            final line = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6..color = color;
            for (var y = 0.0; y < h; y += 9) {
              canvas.drawCircle(Offset(x, base - y), r * (.55 + .45 * (h == 0 ? 1 : y / h)), line);
            }
            final bob = v > .05 ? 2.5 * sin(play.t * 3 + k) : 0.0;
            canvas.drawCircle(Offset(x, base - h + bob), r, Paint()..color = color);
            final p = TextPainter(text: TextSpan(text: s.names[k], style: _fat.copyWith(fontSize: 17, color: color)), textDirection: TextDirection.ltr)..layout();
            p.paint(canvas, Offset(x - p.width / 2, z.height - 17));
            p.dispose();
          }
        }),
      );
}

/// Etiqueta oval de contorno grosso.
class _Oval extends StatelessWidget {
  const _Oval(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 38, vertical: 17),
        decoration: const ShapeDecoration(color: _white, shape: OvalBorder(side: BorderSide(color: _black, width: 4))),
        child: Text(text.toUpperCase(),
            textAlign: TextAlign.center, style: _fat.copyWith(fontSize: 21, color: _black, letterSpacing: -.3)),
      );
}

/// A capa em círculo, com pontos girando em volta.
class _Dotted extends StatelessWidget {
  const _Dotted(this.work, this.size);
  final Work work;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: Stack(alignment: Alignment.center, children: [
          Positioned.fill(
              child: LivePaint((canvas, z, play) {
            final c = z.center(Offset.zero), r = z.width / 2, n = (r * .42).round();
            canvas.drawCircle(c, r, Paint()..color = _white);
            for (var k = 0; k < n; k++) {
              final a = k * 2 * pi / n + play.t * .3;
              canvas.drawCircle(c + Offset(cos(a), sin(a)) * (r - 7), 2.8, Paint()..color = _black);
            }
          })),
          ClipOval(
            child: SizedBox.square(
              dimension: size - 28,
              child: OverflowBox(
                  maxHeight: double.infinity,
                  alignment: const Alignment(0, -.4),
                  child: Cover(work.meta, width: size - 28, radius: 0)),
            ),
          ),
        ]),
      );
}

/// Estrela de promoção, girando devagar.
class _Spark extends StatelessWidget {
  const _Spark(this.text, {required this.size});
  final String text;
  final double size;
  @override
  Widget build(BuildContext context) => Enter(
        From.stamp,
        delay: .9,
        child: SizedBox.square(
          dimension: size,
          child: LivePaint((canvas, z, play) {
            final c = z.center(Offset.zero);
            canvas
              ..drawPath(star(c, z.width / 2, 16, .78, play.t * .25), Paint()..color = _black)
              ..drawPath(star(c, z.width / 2 - 5, 16, .78, play.t * .25), Paint()..color = _pink);
          },
              child: Center(
                child: Transform.rotate(
                  angle: -.14,
                  child: SizedBox(
                      width: size * .62,
                      height: size * .32,
                      child: FittedBox(child: Text(text, style: _fat.copyWith(color: _black, fontSize: 40)))),
                ),
              )),
        ),
      );
}
