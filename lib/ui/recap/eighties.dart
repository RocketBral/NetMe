import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/recap.dart';
import 'stage.dart';

/// Anos 80: pôr do sol, fita alugada e o vídeo no canto dizendo PLAY.
class EightiesLook extends Look {
  const EightiesLook();
  @override
  Color ink(int i) => Colors.white;
  @override
  Back back(Play play, int i, Scene scene, Kit kit) => _Sunset(play, i, scene, kit);
  @override
  Widget sheet(Scene s, int i, int total, int year) => _Tape(s, i, year);
}

const _stripes = [Color(0xFFFFD23F), Color(0xFFFF8A2A), Color(0xFFF2385A), Color(0xFF9C2BB0), Color(0xFF2FB6C6)];
const _cream = Color(0xFFFFF3D9), _night = Color(0xFF23103A);

class _Sunset extends Back {
  _Sunset(super.play, super.i, super.scene, super.kit);

  @override
  void paint(Canvas canvas, Size z) {
    final sea = z.height * .74, w = z.width;
    final sun = Offset(w / 2, sea - z.height * .02), r = min(w * .42, z.height * .27);
    kit.still(canvas, 'céu', z, (c) {
      final sky = Rect.fromLTWH(0, 0, w, sea);
      c.drawRect(
          sky,
          Paint()
            ..shader = const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF2B1150), Color(0xFF7B1F6E), Color(0xFFE2455B), Color(0xFFFF9A4A)],
                stops: [0, .42, .78, 1]).createShader(sky));
      final water = Rect.fromLTWH(0, sea, w, z.height - sea);
      c.drawRect(
          water,
          Paint()
            ..shader = const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF8E2A6B), Color(0xFF1C0C33)]).createShader(water));
      c.save();
      c.clipRect(sky);
      final disc = Rect.fromCircle(center: sun, radius: r);
      c.drawCircle(
          sun,
          r,
          Paint()
            ..shader = const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFFFE27A), Color(0xFFFF7A4D), Color(0xFFF0307A)]).createShader(disc));
      c.restore();
    });
    // As faixas do sol descem sem parar e engrossam perto da água.
    canvas
      ..save()
      ..clipPath(Path()..addOval(Rect.fromCircle(center: sun, radius: r + 1)))
      ..clipRect(Rect.fromLTWH(0, 0, w, sea));
    final gap = Paint()..color = const Color(0xFFD84263);
    for (var k = 0; k < 7; k++) {
      final p = (k + t * .22) % 7 / 7;
      final y = sea - r * (1 - p);
      canvas.drawRect(Rect.fromLTWH(sun.dx - r, y, r * 2, 1 + 12 * p * p), gap);
    }
    canvas.restore();
    // O reflexo treme na água.
    final glow = Paint()..strokeCap = StrokeCap.round;
    for (var k = 0; k < 15; k++) {
      final y = sea + 7 + k * (z.height - sea) / 15;
      final half = r * (.95 - k * .05) * (.55 + .4 * noise(k)) * (.85 + .15 * sin(t * 1.6 + k * 1.9));
      glow
        ..color = mix(const Color(0xFFFFB35C), const Color(0xFFF0307A), k / 14).withValues(alpha: .75 - k * .04)
        ..strokeWidth = 2 + k * .22;
      final dx = 7 * sin(t * .9 + k * 1.3);
      canvas.drawLine(Offset(sun.dx - half + dx, y), Offset(sun.dx + half + dx, y), glow);
    }
    // Aves ao longe.
    final bird = Paint()
      ..color = _night
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (var k = 0; k < 4; k++) {
      final x = (noise(k, 5) + t * .012 * (1 + k * .2)) % 1.2 * w - w * .1, y = z.height * (.2 + .07 * k);
      final flap = 5 * sin(t * 5 + k * 2);
      canvas.drawPath(
          Path()
            ..moveTo(x - 11, y - flap)
            ..quadraticBezierTo(x - 4, y - 4, x, y)
            ..quadraticBezierTo(x + 4, y - 4, x + 11, y - flap),
          bird);
    }
    _palm(canvas, Offset(w * .02, z.height + 6), z.height * .56, 1);
    _palm(canvas, Offset(w * .99, z.height + 6), z.height * .46, -1);
    // A faixa ruim da fita sobe pela tela.
    final band = z.height * (1.1 - (t * .11) % 1.3);
    final noiseInk = Paint()..color = Colors.white.withValues(alpha: .16);
    canvas.drawRect(Rect.fromLTWH(0, band, w, 26), Paint()..color = Colors.white.withValues(alpha: .05));
    final step = (t * 14).floor();
    for (var k = 0; k < 16; k++) {
      final x = noise(k, step) * w;
      canvas.drawRect(Rect.fromLTWH(x, band + noise(k, step + 1) * 24, 20 + 90 * noise(k, step + 2), 1.5), noiseInk);
    }
  }

  void _palm(Canvas canvas, Offset foot, double h, double side) {
    final ink = Paint()..color = _night;
    final wind = sin(t * .8 + side) * h * .012;
    final top = foot + Offset(side * h * .16 + wind, -h);
    final bend = foot + Offset(side * h * .02, -h * .55);
    canvas.drawPath(
        Path()
          ..moveTo(foot.dx - h * .022, foot.dy)
          ..quadraticBezierTo(bend.dx - h * .014, bend.dy, top.dx - h * .008, top.dy)
          ..lineTo(top.dx + h * .008, top.dy)
          ..quadraticBezierTo(bend.dx + h * .018, bend.dy, foot.dx + h * .022, foot.dy)
          ..close(),
        ink);
    for (var k = 0; k < 9; k++) {
      final a = -pi / 2 + (k - 4) * .52 + .05 * sin(t * 1.3 + k);
      final len = h * (.3 - (k - 4).abs() * .012);
      final tip = top + Offset(cos(a) * len, sin(a) * len * .5 + h * .1 * (1 - sin(-a)).clamp(0, 2));
      final mid = top + Offset(cos(a) * len * .55, sin(a) * len * .75 - h * .02);
      final thick = h * .035;
      canvas.drawPath(
          Path()
            ..moveTo(top.dx, top.dy)
            ..quadraticBezierTo(mid.dx, mid.dy - thick, tip.dx, tip.dy)
            ..quadraticBezierTo(mid.dx, mid.dy + thick, top.dx, top.dy),
          ink);
    }
  }
}

class _Tape extends StatelessWidget {
  const _Tape(this.s, this.i, this.year);
  final Scene s;
  final int i;
  final int year;

  static const _osd = TextStyle(
      fontFamily: 'Consolas',
      fontFamilyFallback: ['monospace'],
      fontWeight: FontWeight.w700,
      fontSize: 19,
      color: Colors.white,
      height: 1.2,
      shadows: [Shadow(offset: Offset(2, 0), color: Color(0xAAF2385A)), Shadow(offset: Offset(-1, 0), color: Color(0xAA2FB6C6))]);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Text('PLAY', style: _osd),
            const SizedBox(width: 6),
            Live((play, _) => Opacity(
                opacity: play.still || play.t % 1 < .6 ? 1 : 0,
                child: const Icon(Icons.play_arrow, color: Colors.white, size: 24))),
            const Spacer(),
            Live((play, _) {
              final n = i * 9 + play.at.clamp(0, 99).floor();
              return Text('SP  0:${'${n ~/ 60}'.padLeft(2, '0')}:${'${n % 60}'.padLeft(2, '0')}', style: _osd);
            }),
          ]),
          Expanded(child: Center(child: _content())),
          Enter(
            From.left,
            child: Container(
                color: _stripes[i % _stripes.length],
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                child: Text(s.kicker,
                    style: TextStyle(
                        color: i % 5 < 2 ? _night : Colors.white, fontWeight: FontWeight.w800, fontSize: 17))),
          ),
          const SizedBox(height: 8),
          Counting(
              s,
              (text) => Big(text,
                  style: const TextStyle(
                      fontFamily: 'Franklin',
                      fontWeight: FontWeight.w800,
                      fontStyle: FontStyle.italic,
                      fontSize: 64,
                      height: 1.02,
                      letterSpacing: -1),
                  paint: (style) => _Ribbed(text, style))),
          const SizedBox(height: 10),
          Enter(From.fade,
              delay: .6,
              child: Text(s.line,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      shadows: [Shadow(color: Color(0xCC1C0C33), blurRadius: 6), Shadow(color: Color(0x991C0C33), blurRadius: 2)]))),
        ]),
      );

  Widget _content() {
    if (s.bars.isNotEmpty) return _equalizer();
    if (s.rows.isNotEmpty) return _shelf();
    if (s.works.isEmpty) {
      return Enter(From.zoom, delay: .2, child: sceneLogo(s, 170) ?? const _Reels());
    }
    return Art(
        s.works.take(1).toList(),
        (images) => LivePaint((canvas, z, play) {
              // A caixa da fita chega girando e depois balança.
              final p = play.grow(0, 1.5, Curves.easeOutBack);
              final h = min(z.height * .8, 290.0), box = Size(h * .6, h);
              final view = Matrix4.translationValues(z.width / 2, z.height / 2 + 5 * sin(play.t * 1.2), 0)
                ..multiply(camera(900))
                ..rotateX(-.10 + .05 * sin(play.t * .8))
                ..rotateY(-.55 + .30 * sin(play.t * .7) + (1 - p) * 6)
                ..scaleByDouble(.5 + .5 * p, .5 + .5 * p, .5 + .5 * p, 1);
              drawBox(canvas, view, box, h * .16, (c, side, r, light) => _side(c, side, r, light, images.first));
            }));
  }

  void _side(Canvas c, int side, Rect r, double light, image) {
    c.drawRect(r, Paint()..color = _night);
    if (side == 0) {
      drawCover(c, image, r.deflate(5), name: s.works.first.meta.title, blank: const Color(0xFF7B1F6E));
    } else if (side.isOdd && side < 4) {
      // Lombada: listras e o nome de pé.
      final w = r.width / _stripes.length;
      for (final (k, color) in _stripes.indexed) {
        c.drawRect(Rect.fromLTWH(r.left + k * w, r.top, w + .3, r.height * .2), Paint()..color = color);
        c.drawRect(Rect.fromLTWH(r.left + k * w, r.bottom - r.height * .06, w + .3, r.height * .06), Paint()..color = color);
      }
      final p = TextPainter(
          text: TextSpan(
              text: s.works.first.meta.title,
              style: TextStyle(color: _cream, fontFamily: 'Franklin', fontWeight: FontWeight.w800, fontSize: r.width * .42)),
          maxLines: 1,
          ellipsis: '…',
          textDirection: TextDirection.ltr)
        ..layout(maxWidth: r.height * .66);
      c
        ..save()
        ..translate(r.center.dx, r.top + r.height * .24)
        ..rotate(pi / 2);
      p.paint(c, Offset(0, -p.height / 2));
      c.restore();
      p.dispose();
    } else if (side == 2) {
      for (final (k, color) in _stripes.indexed) {
        c.drawRect(Rect.fromLTWH(r.left, r.top + r.height * (.3 + k * .07), r.width, r.height * .07), Paint()..color = color);
      }
    }
    if (light < 1) c.drawRect(r, Paint()..color = Colors.black.withValues(alpha: (1 - light) * .55));
  }

  /// As lombadas empilhadas, uma por linha.
  Widget _shelf() => Column(mainAxisSize: MainAxisSize.min, children: [
        if (sceneLogo(s, 76) case final logo?)
          Padding(padding: const EdgeInsets.only(bottom: 14), child: Enter(From.zoom, delay: .2, child: logo)),
        for (final (k, r) in s.rows.indexed)
          Enter(
            k.isEven ? From.left : From.right,
            delay: .2 + k * .16,
            child: Container(
              height: 50,
              margin: EdgeInsets.only(bottom: 5, left: 10 * noise(k, 3), right: 10 * noise(k, 6)),
              decoration: BoxDecoration(
                  color: const Color(0xFF191021),
                  borderRadius: BorderRadius.circular(4),
                  boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 3))]),
              child: Row(children: [
                for (final color in _stripes) Container(width: 6, color: color),
                Expanded(
                  child: Container(
                    color: _cream,
                    margin: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(children: [
                      Text('${k + 1} ',
                          style: const TextStyle(color: Color(0xFFF2385A), fontFamily: 'Franklin', fontWeight: FontWeight.w800)),
                      Expanded(
                          child: Text(r.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: _night, fontWeight: FontWeight.w700, fontSize: 16))),
                      const SizedBox(width: 6),
                      Text(r.value, style: const TextStyle(color: _night, fontSize: 15, fontWeight: FontWeight.w800)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
      ]);

  /// Luzes do aparelho de som, uma coluna por mês ou dia.
  Widget _equalizer() => Container(
        height: 250,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: const Color(0xE6140A20), borderRadius: BorderRadius.circular(8)),
        child: LivePaint((canvas, z, play) {
          const leds = 14;
          final step = z.width / s.bars.length, cell = (z.height - 26) / leds;
          for (final (k, v) in s.bars.indexed) {
            final jump = play.still ? 0 : .06 * sin(play.t * (5 + k % 3) + k * 2);
            final lit = (v + (v > .05 ? jump : 0)).clamp(0, 1) * play.grow(.2 + k * .05, .7) * leds;
            for (var y = 0; y < leds; y++) {
              final color = y > 10 ? _stripes[2] : (y > 7 ? _stripes[0] : _stripes[4]);
              canvas.drawRect(
                  Rect.fromLTWH(step * k + 2, z.height - 26 - (y + 1) * cell, step - 4, cell - 3),
                  Paint()..color = color.withValues(alpha: y < lit ? 1 : .13));
            }
            final p = TextPainter(
                text: TextSpan(
                    text: s.names[k],
                    style: _osd.copyWith(fontSize: 15, color: k == s.best ? _stripes[0] : Colors.white70, shadows: const [])),
                textDirection: TextDirection.ltr)
              ..layout();
            p.paint(canvas, Offset(step * (k + .5) - p.width / 2, z.height - 18));
            p.dispose();
          }
        }),
      );
}

/// Letra com as listras saindo por baixo.
class _Ribbed extends StatelessWidget {
  const _Ribbed(this.text, this.style);
  final String text;
  final TextStyle style;
  @override
  Widget build(BuildContext context) => Text(text,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: style.copyWith(color: _cream, shadows: [
        for (final (k, color) in _stripes.reversed.indexed)
          Shadow(color: color, offset: Offset(2.0 * (5 - k), 2.0 * (5 - k))),
      ]));
}

/// Uma fita com os rolos girando.
class _Reels extends StatelessWidget {
  const _Reels();
  @override
  Widget build(BuildContext context) => LivePaint(size: const Size(300, 176), (canvas, z, play) {
        final body = RRect.fromRectAndRadius(Offset.zero & z, const Radius.circular(10));
        canvas.drawRRect(body, Paint()..color = const Color(0xFF191021));
        canvas.drawRect(Rect.fromLTWH(16, 14, z.width - 32, 50), Paint()..color = _cream);
        for (final (k, color) in _stripes.indexed) {
          canvas.drawRect(Rect.fromLTWH(16, 50.0 + k * 3, z.width - 32, 3), Paint()..color = color);
        }
        final window = RRect.fromRectAndRadius(Rect.fromLTWH(40, 80, z.width - 80, 76), const Radius.circular(6));
        canvas.drawRRect(window, Paint()..color = const Color(0xFF3A2A47));
        for (final (k, x) in [88.0, z.width - 88].indexed) {
          final c = Offset(x, 118);
          canvas
            ..drawCircle(c, k == 0 ? 36 : 26, Paint()..color = const Color(0xFF120A19))
            ..drawCircle(c, 17, Paint()..color = _cream);
          for (var n = 0; n < 6; n++) {
            final a = play.t * 1.6 + n * pi / 3;
            canvas.drawLine(c + Offset(cos(a), sin(a)) * 9, c + Offset(cos(a), sin(a)) * 16,
                Paint()..color = const Color(0xFF191021)..strokeWidth = 4);
          }
        }
      });
}
