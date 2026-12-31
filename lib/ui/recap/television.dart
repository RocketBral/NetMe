import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/recap.dart';
import '../common.dart';
import 'stage.dart';

/// A época da TV em preto e branco: aparelho de madeira, antena e chuvisco.
class TelevisionLook extends Look {
  const TelevisionLook();
  @override
  Color ink(int i) => Colors.white;
  @override
  Back back(Play play, int i, Scene scene, Kit kit) => _Wall(play, i, scene, kit);
  @override
  Widget sheet(Scene s, int i, int total, int year) => _Set(s, i, total);
}

const _white = Color(0xFFEDEDE8);

/// Papel de parede e a luz da TV que pisca na sala.
class _Wall extends Back {
  _Wall(super.play, super.i, super.scene, super.kit);
  @override
  void paint(Canvas canvas, Size z) {
    kit.still(canvas, 'parede', z, (c) {
      c.drawRect(Offset.zero & z, Paint()..color = const Color(0xFF2B2B2A));
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xFF3B3B39);
      const step = 58.0;
      for (var y = 0; y * step * .5 < z.height + step; y++) {
        for (var x = -1; x * step < z.width + step; x++) {
          final p = Offset((x + (y.isOdd ? .5 : 0)) * step, y * step * .5);
          c.drawPath(
              Path()
                ..moveTo(p.dx, p.dy - 24)
                ..quadraticBezierTo(p.dx + 20, p.dy, p.dx, p.dy + 24)
                ..quadraticBezierTo(p.dx - 20, p.dy, p.dx, p.dy - 24),
              line);
          c.drawCircle(p, 3, line);
        }
      }
    });
    final glow = shade('luz', z, const RadialGradient(colors: [Color(0x40FFFFFF), Color(0x00FFFFFF)]),
        Rect.fromCircle(center: Offset.zero, radius: z.longestSide * .6));
    final flick = 1 + .05 * sin(t * 13) * sin(t * 3.1);
    canvas
      ..save()
      ..translate(z.width / 2, z.height * .45)
      ..scale(flick)
      ..drawCircle(Offset.zero, z.longestSide * .6, glow)
      ..restore();
  }
}

/// O contorno abaulado do vidro.
Path _glass(Size z) {
  const c = 34.0, b = 9.0;
  return Path()
    ..moveTo(c, b)
    ..quadraticBezierTo(z.width / 2, -b * .4, z.width - c, b)
    ..quadraticBezierTo(z.width - b * .6, b * 1.2, z.width - b, c)
    ..quadraticBezierTo(z.width + b * .4, z.height / 2, z.width - b, z.height - c)
    ..quadraticBezierTo(z.width - b * .6, z.height - b * 1.2, z.width - c, z.height - b)
    ..quadraticBezierTo(z.width / 2, z.height + b * .4, c, z.height - b)
    ..quadraticBezierTo(b * .6, z.height - b * 1.2, b, z.height - c)
    ..quadraticBezierTo(-b * .4, z.height / 2, b, c)
    ..quadraticBezierTo(b * .6, b * 1.2, c, b)
    ..close();
}

class _GlassClip extends CustomClipper<Path> {
  const _GlassClip();
  @override
  Path getClip(Size size) => _glass(size);
  @override
  bool shouldReclip(_GlassClip old) => false;
}

class _Set extends StatelessWidget {
  const _Set(this.s, this.i, this.total);
  final Scene s;
  final int i;
  final int total;

  @override
  Widget build(BuildContext context) => Stack(children: [
        Positioned.fill(child: LivePaint((canvas, z, play) => _cabinet(canvas, z, play))),
        Positioned(
          left: 32,
          top: 82,
          width: 336,
          height: 462,
          child: ClipPath(
            clipper: const _GlassClip(),
            child: Stack(fit: StackFit.expand, children: [
              const ColoredBox(color: Color(0xFF454542)),
              _picture(),
              IgnorePointer(child: LivePaint(_noise)),
            ]),
          ),
        ),
      ]);

  void _cabinet(Canvas canvas, Size z, Play play) {
    final metal = Paint()
      ..color = const Color(0xFFB9B9B5)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4;
    // A antena procura o sinal quando o canal muda.
    final look = play.at < 1.2 ? .10 * sin(play.at * 16) * (1.2 - play.at) : 0.0;
    for (final side in [-1.0, 1.0]) {
      final a = -pi / 2 + side * (.62 + look), tip = Offset(200 + cos(a) * 74, 62 + sin(a) * 74);
      canvas
        ..drawLine(const Offset(200, 60), tip, metal)
        ..drawCircle(tip, 5, metal);
    }
    canvas.drawOval(const Rect.fromLTWH(168, 48, 64, 26), Paint()..color = const Color(0xFF151515));
    for (final x in [66.0, 334.0]) {
      canvas.drawPath(
          Path()
            ..moveTo(x - 12, 636)
            ..lineTo(x + 12, 636)
            ..lineTo(x + (x < 200 ? -16 : 24) - 4, 678)
            ..lineTo(x + (x < 200 ? -24 : 16) - 4, 678)
            ..close(),
          Paint()..color = const Color(0xFF111111));
    }
    final body = RRect.fromRectAndRadius(const Rect.fromLTWH(10, 60, 380, 582), const Radius.circular(26));
    canvas.drawRRect(body, Paint()..color = const Color(0xFF5B5B58));
    canvas.save();
    canvas.clipRRect(body);
    final grain = Paint()
      ..color = const Color(0xFF4C4C49)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (var k = 0; k < 20; k++) {
      final y = 66.0 + k * 31;
      canvas.drawPath(
          Path()
            ..moveTo(0, y)
            ..cubicTo(120, y + 16 * (noise(k) - .3), 260, y - 18 * noise(k, 1), 400, y + 8), grain);
    }
    canvas.restore();
    canvas
      ..drawRRect(body.deflate(2), Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = const Color(0xFF8B8B86))
      ..drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(22, 72, 356, 482), const Radius.circular(40)),
          Paint()..color = const Color(0xFF161616));
    // Alto-falante e botões.
    for (var k = 0; k < 7; k++) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(36, 570.0 + k * 8, 190, 4), const Radius.circular(2)),
          Paint()..color = const Color(0xFF232322));
    }
    for (final (k, x) in [278.0, 338.0].indexed) {
      final c = Offset(x, 597), a = -pi / 2 + (k == 0 ? (i - 1 + play.grow(0, .35)) * .52 : .8);
      canvas
        ..drawCircle(c, 25, Paint()..color = const Color(0xFF1C1C1B))
        ..drawCircle(c, 19, Paint()..color = const Color(0xFFC9C9C4))
        ..drawLine(c, c + Offset(cos(a), sin(a)) * 17, Paint()..color = const Color(0xFF1C1C1B)..strokeWidth = 5);
    }
  }

  static const _title = TextStyle(fontFamily: 'Abril', fontSize: 46, height: 1.05, color: _white);

  Widget _picture() => Live(
        (play, child) {
          // Ligar: um risco que abre. Depois, a imagem rola uma vez ao trocar.
          if (i == 0 && play.at < 3) {
            return play.at < .5
                ? Center(
                    child: Container(
                        width: 336 * play.grow(0, .25), height: 2 + 460 * play.grow(.25, .25), color: Colors.white))
                : _Leader(play.at - .5);
          }
          final roll = (1 - play.grow(.25, .55, Curves.easeOutBack)) * (i == 0 ? 0 : 1);
          final shake = play.still ? 0.0 : (sin(play.t * 1.7) > .985 ? 4.0 : 0.0);
          return Transform.translate(offset: Offset(shake, -462 * roll), child: child);
        },
        child: Padding(
              padding: const EdgeInsets.fromLTRB(26, 26, 26, 22),
              child: Column(children: [
                Text(s.kicker.toUpperCase(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: _white, fontSize: 14, letterSpacing: 3, fontFamily: 'Georgia', fontFamilyFallback: ['serif'])),
                const _Flourish(),
                Counting(s, delay: i == 0 ? 3 : .8, (text) => SizedBox(width: 284, child: Big(text, maxLines: 2, align: TextAlign.center, style: _title))),
                const SizedBox(height: 10),
                Expanded(child: Center(child: _content())),
                const SizedBox(height: 8),
                Text(s.line,
                    textAlign: TextAlign.center,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: _white, fontSize: 17, height: 1.25, fontFamily: 'Georgia', fontFamilyFallback: ['serif'])),
              ]),
            ),
      );

  Widget _content() {
    const gray = ColorFilter.matrix([
      .32, .62, .12, 0, 4, .32, .62, .12, 0, 4, .32, .62, .12, 0, 2, 0, 0, 0, 1, 0, //
    ]);
    if (s.bars.isNotEmpty) {
      return LivePaint((canvas, z, play) {
        // A mira de ajuste vira gráfico: barras do preto ao branco.
        final step = z.width / s.bars.length, base = z.height - 22;
        for (final (k, v) in s.bars.indexed) {
          final h = max(2.0, (base - 4) * v * play.grow(.9 + k * .05, .6));
          canvas.drawRect(Rect.fromLTRB(step * k + 2, base - h, step * (k + 1) - 2, base),
              Paint()..color = k == s.best ? Colors.white : mix(const Color(0xFF1C1C1C), const Color(0xFFA5A5A0), v));
          final p = TextPainter(
              text: TextSpan(
                  text: s.names[k],
                  style: TextStyle(color: k == s.best ? Colors.white : const Color(0xFFC9C9C4), fontSize: 14, fontWeight: FontWeight.w700)),
              textDirection: TextDirection.ltr)
            ..layout();
          p.paint(canvas, Offset(step * (k + .5) - p.width / 2, z.height - 18));
          p.dispose();
        }
      });
    }
    if (s.rows.isNotEmpty) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: 284,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (sceneLogo(s, 54) case final logo?)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: ColorFiltered(colorFilter: gray, child: logo)),
            for (final (k, r) in s.rows.indexed)
              Enter(
                From.fade,
                delay: 1 + k * .22,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(
                        child: Text(r.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _white, fontSize: 17, fontFamily: 'Georgia', fontFamilyFallback: ['serif']))),
                    const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Text('· · ·', style: TextStyle(color: Color(0xFFA5A5A0), fontSize: 15))),
                    Text(r.value, style: const TextStyle(color: _white, fontFamily: 'Abril', fontSize: 18)),
                  ]),
                ),
              ),
          ]),
        ),
      );
    }
    if (sceneLogo(s, 110) case final logo?) return ColorFiltered(colorFilter: gray, child: logo);
    if (s.works.isEmpty) return const _TestCard();
    return FittedBox(
      child: ColorFiltered(
        colorFilter: gray,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final w in s.works.take(3))
            Container(
                margin: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(border: Border.all(color: _white, width: 3)),
                child: Cover(w.meta, width: 130, radius: 0)),
        ]),
      ),
    );
  }

  /// Linhas, chuvisco e a troca de canal, por cima de tudo que está na tela.
  void _noise(Canvas canvas, Size z, Play play) {
    if (!play.still) {
      final step = (play.t * 15).floor();
      final change = i == 0 ? 0.0 : 1 - ((play.at - .12) / .3).clamp(0.0, 1.0);
      final rnd = Random(step);
      if (change > 0) {
        for (var y = 0.0; y < z.height; y += 7) {
          for (var x = 0.0; x < z.width; x += 9) {
            canvas.drawRect(Rect.fromLTWH(x, y, 9, 7),
                Paint()..color = Color.fromRGBO(rnd.nextInt(255), 0, 0, 1).withValues(alpha: change).gray());
          }
        }
      }
      for (final color in [Colors.white, Colors.black]) {
        canvas.drawPoints(
            ui.PointMode.points,
            [for (var k = 0; k < 130; k++) Offset(rnd.nextDouble() * z.width, rnd.nextDouble() * z.height)],
            Paint()
              ..color = color.withValues(alpha: .22)
              ..strokeWidth = 2);
      }
      // Risco de filme e a barra que sobe.
      if (step % 37 < 5) {
        final x = noise(step ~/ 37, 3) * z.width;
        canvas.drawLine(Offset(x, 0), Offset(x + 3, z.height),
            Paint()..color = Colors.white.withValues(alpha: .25)..strokeWidth = 1);
      }
      final band = z.height * (1.2 - play.t * .16 % 1.5);
      canvas.drawRect(Rect.fromLTWH(0, band, z.width, 60), Paint()..color = Colors.white.withValues(alpha: .05));
    }
    final line = Paint()..color = Colors.black.withValues(alpha: .11);
    for (var y = 0.0; y < z.height; y += 4) {
      canvas.drawRect(Rect.fromLTWH(0, y, z.width, 1.4), line);
    }
    final r = Offset.zero & z;
    canvas.drawRect(r, _vignette ??= Paint()
      ..shader = const RadialGradient(radius: .85, colors: [Color(0x00000000), Color(0x00000000), Color(0x80000000)], stops: [0, .72, 1])
          .createShader(const Rect.fromLTWH(0, 0, 336, 462)));
  }

  static Paint? _vignette;
}

extension on Color {
  Color gray() => Color.from(alpha: a, red: r, green: r, blue: r);
}

/// A contagem de rolo de filme: 3, 2, 1.
class _Leader extends StatelessWidget {
  const _Leader(this.at);
  final double at;
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _LeaderPainter(at));
}

class _LeaderPainter extends CustomPainter {
  _LeaderPainter(this.at);
  final double at;
  @override
  void paint(Canvas canvas, Size z) {
    final p = at / .83, c = z.center(Offset.zero);
    canvas.drawRect(Offset.zero & z, Paint()..color = const Color(0xFFB5B5B0));
    canvas.drawArc(Rect.fromCircle(center: c, radius: 400), -pi / 2, 2 * pi * (p % 1), true, Paint()..color = const Color(0xFF8D8D88));
    final ink = Paint()
      ..color = const Color(0xFF1A1A1A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas
      ..drawLine(Offset(0, c.dy), Offset(z.width, c.dy), ink)
      ..drawLine(Offset(c.dx, 0), Offset(c.dx, z.height), ink)
      ..drawCircle(c, 128, ink)
      ..drawCircle(c, 112, ink);
    final text = TextPainter(
        text: TextSpan(
            text: '${max(1, 3 - p.floor())}',
            style: const TextStyle(fontFamily: 'Franklin', fontWeight: FontWeight.w800, fontSize: 170, color: Color(0xFF1A1A1A), height: 1)),
        textDirection: TextDirection.ltr)
      ..layout();
    text.paint(canvas, c - Offset(text.width / 2, text.height / 2));
    text.dispose();
  }

  @override
  bool shouldRepaint(_LeaderPainter old) => old.at != at;
}

class _Flourish extends StatelessWidget {
  const _Flourish();
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 5),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(width: 60, child: Divider(color: _white, height: 1)),
          Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.star, size: 11, color: _white)),
          SizedBox(width: 60, child: Divider(color: _white, height: 1)),
        ]),
      );
}

/// O círculo de quando a programação acabava.
class _TestCard extends StatelessWidget {
  const _TestCard();
  @override
  Widget build(BuildContext context) => FittedBox(
        child: LivePaint(size: const Size(220, 220), (canvas, z, play) {
          final c = z.center(Offset.zero);
          for (var k = 0; k < 24; k++) {
            canvas.drawArc(Rect.fromCircle(center: c, radius: 106), k * pi / 12 + play.t * .1, pi / 24, true,
                Paint()..color = k % 3 == 0 ? _white : const Color(0xFF9A9A95));
          }
          canvas.drawCircle(c, 66, Paint()..color = const Color(0xFF2A2A2A));
          for (var k = 0; k < 7; k++) {
            canvas.drawRect(Rect.fromLTWH(c.dx - 46 + k * 13.2, c.dy - 34, 13.4, 68),
                Paint()..color = mix(Colors.white, Colors.black, k / 6));
          }
          canvas.drawCircle(c, 106, Paint()..style = PaintingStyle.stroke..strokeWidth = 4..color = _white);
        }),
      );
}
