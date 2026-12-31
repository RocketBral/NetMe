import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/recap.dart';
import '../common.dart';
import 'stage.dart';

/// Futurista: laboratório claro, malhas em 3D e texto que se decifra.
class FutureLook extends Look {
  const FutureLook();
  @override
  Color ink(int i) => _ink;
  @override
  Back back(Play play, int i, Scene scene, Kit kit) => _Lab(play, i, scene, kit);
  @override
  Widget sheet(Scene s, int i, int total, int year) => _Panel(s, i, total);
}

const _ink = Color(0xFF14181B), _orange = Color(0xFFFF4A1C), _mist = Color(0xFFE6EBEC);

class _Lab extends Back {
  _Lab(super.play, super.i, super.scene, super.kit);

  @override
  void paint(Canvas canvas, Size z) {
    kit.still(canvas, 'sala', z, (c) {
      final r = Offset.zero & z;
      c.drawRect(
          r,
          Paint()
            ..shader = const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFF7F9F9), _mist, Color(0xFFCBD6DA)]).createShader(r));
      final dots = <Offset>[
        for (var y = 14.0; y < z.height; y += 28)
          for (var x = (z.width % 28) / 2; x < z.width; x += 28) Offset(x, y),
      ];
      c.drawPoints(ui.PointMode.points, dots, Paint()..color = const Color(0x55768790)..strokeWidth = 1.6);
    });
    // O globo muda de lugar a cada tela, sem parar de girar.
    Offset place(int k) => Offset(z.width * const [.5, .9, .12, .85, .1][k % 5], z.height * const [.44, .2, .78, .82, .3][k % 5]);
    final c = Offset.lerp(place(max(0, i - 1)), place(i), play.grow(0, 1.4, Curves.easeInOutCubic))!;
    _globe(canvas, c, min(z.width * .62, z.height * .36));
    // Uma leitura laranja passa de cima a baixo.
    final y = (t * .13 % 1.25 - .1) * z.height;
    canvas.drawRect(Rect.fromLTWH(0, y, z.width, 1.5), Paint()..color = _orange.withValues(alpha: .7));
    canvas.drawRect(Rect.fromLTWH(0, y - 34, z.width, 34), Paint()..color = _orange.withValues(alpha: .045));
  }

  void _globe(Canvas canvas, Offset c, double r) {
    final cy = cos(t * .22), sy = sin(t * .22), cx = cos(-.42), sx = sin(-.42);
    // Gira em pé, inclina um pouco e projeta. Escala acima de 1: lado de cá.
    (Offset, double) at(double lat, double lon) {
      final x = cos(lat) * sin(lon) * r, y = sin(lat) * r, z = cos(lat) * cos(lon) * r;
      final deep = z * cy - x * sy;
      return project(x * cy + z * sy, y * cx - deep * sx, -(y * sx + deep * cx), c, r * 4);
    }

    final front = <Offset>[], back = <Offset>[];
    void run(int n, (Offset, double) Function(double) f) {
      var a = f(0);
      for (var k = 1; k <= n; k++) {
        final b = f(k / n);
        (a.$2 + b.$2 > 2 ? front : back)..add(a.$1)..add(b.$1);
        a = b;
      }
    }

    for (var k = 0; k < 12; k++) {
      run(24, (p) => at((p - .5) * pi, k * pi / 6));
    }
    for (var k = 1; k < 8; k++) {
      run(40, (p) => at((k / 8 - .5) * pi, p * 2 * pi));
    }
    final line = Paint()..strokeWidth = 1.1;
    canvas
      ..drawPoints(ui.PointMode.lines, back, line..color = const Color(0x2214181B))
      ..drawPoints(ui.PointMode.lines, front, line..color = const Color(0x6614181B));
    for (var k = 0; k < 9; k++) {
      final (p, s) = at((noise(k, 1) - .5) * 2.2, noise(k, 2) * 2 * pi);
      if (s < 1) continue;
      final beat = (t * .7 + noise(k, 3)) % 1;
      canvas
        ..drawCircle(p, 3.2, Paint()..color = _orange)
        ..drawCircle(p, 3 + 15 * beat, Paint()
          ..style = PaintingStyle.stroke
          ..color = _orange.withValues(alpha: (1 - beat) * .7));
    }
  }
}

/// As letras passam embaralhadas antes de assentar.
class _Decode extends StatelessWidget {
  const _Decode(this.text, this.style, {this.delay = .1, this.time = 1, this.maxLines = 3});
  final String text;
  final TextStyle style;
  final double delay;
  final double time;
  final int maxLines;
  static const _glyphs = 'ABCDEFGHKLMNPRSTUVXYZ0123456789/#+=';
  @override
  Widget build(BuildContext context) => Live((play, _) {
        final p = play.grow(delay, time, Curves.linear), sure = (text.length * p).floor();
        final step = (play.t * 18).floor();
        return Text(
            p == 1
                ? text
                : String.fromCharCodes([
                    for (final (k, c) in text.runes.indexed)
                      if (k < sure || c == 32) c else _glyphs.codeUnitAt((noise(k, step) * _glyphs.length).floor()),
                  ]),
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: style);
      });
}

class _Panel extends StatelessWidget {
  const _Panel(this.s, this.i, this.total);
  final Scene s;
  final int i;
  final int total;

  static const _code = TextStyle(
      fontFamily: 'Consolas', fontFamilyFallback: ['monospace'], fontSize: 13, color: _ink, height: 1.3);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(26, 14, 26, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(width: 10, height: 10, color: _orange),
            const SizedBox(width: 10),
            Expanded(child: _Decode(s.kicker, _code.copyWith(fontSize: 17, fontWeight: FontWeight.w700), time: .5, maxLines: 1)),
            Text('${'${i + 1}'.padLeft(2, '0')}/${'$total'.padLeft(2, '0')}', style: _code),
          ]),
          const SizedBox(height: 14),
          Expanded(child: _content()),
          const SizedBox(height: 14),
          if (s.stamp != null && s.count == null && s.rows.isEmpty)
            Enter(From.left,
                delay: .8,
                child: Container(
                    color: _orange,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                    child: Text(s.stamp!, style: _code.copyWith(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w700)))),
          Counting(
              s,
              (text) => Big(text,
                  style: const TextStyle(fontSize: 62, fontWeight: FontWeight.w300, height: 1.04, letterSpacing: -1.5, color: _ink),
                  paint: (style) => s.count == null ? _Decode(text, style, delay: .2) : Text(text, style: style, maxLines: 3))),
          const SizedBox(height: 12),
          Live((play, _) => Container(height: 1.5, width: 348 * play.grow(.4, .9), color: _ink)),
          const SizedBox(height: 10),
          Enter(From.fade, delay: .8, child: Text(s.line, style: const TextStyle(fontSize: 18, color: _ink))),
        ]),
      );

  Widget _content() {
    if (s.bars.isNotEmpty) return _blocks();
    if (s.rows.isNotEmpty) return _readings();
    final logo = sceneLogo(s, 150);
    if (logo != null) return Center(child: Enter(From.zoom, delay: .3, child: Sway(lift: 6, child: logo)));
    if (s.works.isEmpty) return _rings();
    return Art(
        s.works.take(4).toList(),
        (images) => LivePaint((canvas, z, play) {
              // Um prisma de capas suspenso, com sombra no chão.
              final p = play.grow(.1, 1.2, Curves.easeOutBack), h = min(z.height * .78, 300.0), w = h / 1.5;
              final c = Offset(z.width / 2, z.height * .46 + 6 * sin(play.t));
              canvas.drawOval(
                  Rect.fromCenter(center: Offset(c.dx, z.height * .97), width: w * 1.25 * p, height: 18),
                  Paint()..color = const Color(0x2214181B));
              final view = Matrix4.translationValues(c.dx, c.dy, 0)
                ..multiply(camera(1000))
                ..rotateX(-.16 + .04 * sin(play.t * .7))
                ..rotateY(-play.t * .55 + (1 - p) * 4)
                ..scaleByDouble(p * .86, p * .86, p * .86, 1);
              drawBox(canvas, view, Size(w, h), w, (cv, side, r, light) {
                if (side > 3) {
                  cv.drawRect(r, Paint()..color = _ink);
                  return;
                }
                final k = side % images.length;
                drawCover(cv, images[k], r, name: s.works[k].meta.title, blank: const Color(0xFF6E7F88));
                cv
                  ..drawRect(r, Paint()..color = Colors.black.withValues(alpha: (1 - light) * .35))
                  ..drawRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = Colors.white);
              });
              // Cantos de mira em volta.
              final aim = Paint()..color = _ink..strokeWidth = 2;
              for (final sx in [-1.0, 1.0]) {
                for (final sy in [-1.0, 1.0]) {
                  final q = Offset(z.width / 2 + sx * (z.width / 2 - 8), z.height / 2 + sy * (z.height / 2 - 4));
                  canvas
                    ..drawLine(q, q - Offset(sx * 18 * p, 0), aim)
                    ..drawLine(q, q - Offset(0, sy * 18 * p), aim);
                }
              }
            }));
  }

  /// Anéis de medição em volta do nada.
  Widget _rings() => LivePaint((canvas, z, play) {
        final c = z.center(Offset.zero), r = z.shortestSide * .42;
        for (var k = 0; k < 4; k++) {
          final arc = Rect.fromCircle(center: c, radius: r * (1 - k * .2));
          canvas.drawArc(arc, play.t * (.5 + k * .3) * (k.isEven ? 1 : -1), (1.2 + k) * play.grow(.2 + k * .15, 1), false,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = k == 1 ? 9 : 3
                ..color = k == 1 ? _orange : _ink);
        }
      });

  Widget _readings() {
    final most = s.rows.length;
    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      if (sceneLogo(s, 84) case final logo?)
        Padding(padding: const EdgeInsets.only(bottom: 16), child: Enter(From.zoom, delay: .2, child: Sway(lift: 4, child: logo))),
      for (final (k, r) in s.rows.indexed)
        Enter(
          From.fade,
          delay: .3 + k * .15,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              if (r.work != null)
                Padding(padding: const EdgeInsets.only(right: 10), child: Cover(r.work!.meta, width: 28, radius: 2)),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                        child: Text(r.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _ink, fontSize: 17, fontWeight: FontWeight.w500))),
                    Text(r.value, style: _code.copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 4),
                  Live((play, _) => Row(children: [
                        for (var n = 0; n < 40; n++)
                          Expanded(
                              child: Container(
                                  height: 5,
                                  margin: const EdgeInsets.only(right: 2),
                                  color: n < 40 * (1 - k / (most + 1)) * play.grow(.5 + k * .15, .9)
                                      ? (k == 0 ? _orange : _ink)
                                      : const Color(0x2214181B))),
                      ])),
                ]),
              ),
            ]),
          ),
        ),
    ]);
  }

  /// Blocos em 3D, girando de leve sobre a mesa.
  Widget _blocks() => LivePaint((canvas, z, play) {
        final n = s.bars.length, step = z.width * .86 / n, w = step * .66, tall = z.height * .62;
        final yaw = -.5 + .22 * sin(play.t * .5);
        // De trás para a frente, para as caixas se cobrirem direito.
        final order = [for (var k = 0; k < n; k++) k]
          ..sort((a, b) => yaw < 0 ? b.compareTo(a) : a.compareTo(b));
        for (final k in order) {
          final h = max(4.0, tall * s.bars[k] * play.grow(.3 + k * .06, .9, Curves.easeOutBack));
          final view = Matrix4.translationValues(z.width / 2, z.height * .52, 0)
            ..multiply(camera(1100))
            ..rotateX(-.42)
            ..rotateY(yaw)
            ..translateByDouble((k - (n - 1) / 2) * step, tall / 2 - h / 2, 0, 1);
          drawBox(canvas, view, Size(w, h), w, (c, side, r, light) {
            final base = k == s.best ? _orange : const Color(0xFF3B464C);
            c.drawRect(r, Paint()..color = side == 4 ? mix(base, Colors.white, .35) : mix(base, Colors.black, (1 - light) * .45));
          });
          final floor = Matrix4.translationValues(z.width / 2, z.height * .52, 0)
            ..multiply(camera(1100))
            ..rotateX(-.42)
            ..rotateY(yaw);
          final at = MatrixUtils.transformPoint(
              floor..translateByDouble((k - (n - 1) / 2) * step, tall / 2 + 6, w, 1), Offset.zero);
          final p = TextPainter(
              text: TextSpan(text: s.names[k], style: _code.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: k == s.best ? _orange : _ink)),
              textDirection: TextDirection.ltr)
            ..layout();
          p.paint(canvas, at - Offset(p.width / 2, 0));
          p.dispose();
        }
      });
}
