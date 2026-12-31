import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/lang.dart';
import '../../core/recap.dart';
import '../common.dart';
import 'stage.dart';

// ---- Sessão de cinema: ingresso sobre a cortina ----

class CinemaLook extends Look {
  const CinemaLook();
  @override
  Color ink(int i) => Colors.white;
  @override
  Back back(Play play, int i, Scene scene, Kit kit) => _Curtain(play, i, scene, kit);
  @override
  Widget sheet(Scene s, int i, int total, int year) => _Ticket(s, year, i);
}

class _Curtain extends Back {
  _Curtain(super.play, super.i, super.scene, super.kit);
  @override
  void paint(Canvas canvas, Size z) {
    canvas.drawRect(Offset.zero & z, Paint()..color = const Color(0xFF3B0710));
    const fold = 46.0;
    const r = Rect.fromLTWH(0, 0, fold, 1);
    final cloth = shade('pano', z,
        const LinearGradient(colors: [Color(0xFF7D1020), Color(0xFF54091A), Color(0xFF2A040C)]), r);
    // As dobras abrem e fecham um pouco, como pano com vento.
    double edge(int k) => k * fold + sin(t * .7 + k * .55) * 9 + sin(t * .31 + k * .2) * 6;
    for (var k = -1; k * fold < z.width + fold; k++) {
      final x = edge(k), w = edge(k + 1) - x + .6;
      canvas
        ..save()
        ..translate(x, 0)
        ..scale(w / fold, z.height)
        ..drawRect(r, cloth)
        ..restore();
    }
    // O facho do projetor passeia pela cortina.
    final wide = z.longestSide * .75;
    final light = shade('luz', z,
        const RadialGradient(colors: [Color(0x66FFE2A8), Color(0x22FFD080), Color(0x00FFD080)]),
        Rect.fromCircle(center: Offset.zero, radius: wide));
    final c = Offset(z.width * (.5 + .3 * sin(t * .37)), z.height * (.4 + .18 * sin(t * .53 + 1)));
    canvas
      ..save()
      ..translate(c.dx, c.dy)
      ..drawCircle(Offset.zero, wide, light)
      ..restore();
    // Poeira no facho.
    final dust = Paint();
    for (var k = 0; k < 46; k++) {
      final y = (noise(k, 1) - t * (.008 + .02 * noise(k, 2))) % 1;
      final x = noise(k) + .03 * sin(t * .6 + k);
      final p = Offset(x * z.width, y * z.height);
      final near = 1 - ((p - c).distance / wide).clamp(0, 1);
      dust.color = const Color(0xFFFFEFC9).withValues(alpha: near * (.35 + .3 * sin(t * 1.7 + k)));
      canvas.drawCircle(p, .8 + 1.6 * noise(k, 3), dust);
    }
  }
}

class _Ticket extends StatelessWidget {
  const _Ticket(this.s, this.year, this.i);
  final Scene s;
  final int year;
  final int i;
  static const _ink = Color(0xFF2A0A0F), _red = Color(0xFFA3192E);

  static final _title = TextStyle(
      fontFamily: 'Impact',
      fontFamilyFallback: const ['sans-serif-condensed'],
      // A Impact já é pesada; mais que isso o Windows engrossa à força.
      fontWeight: Platform.isWindows ? FontWeight.w400 : FontWeight.w900,
      height: 1);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(20),
        child: Enter(
          From.above,
          time: .7,
          child: Sway(
            angle: .012,
            lift: 3,
            child: ClipPath(
              clipper: const _TicketShape(),
              child: Container(
                color: const Color(0xFFF7E6BE),
                padding: const EdgeInsets.fromLTRB(28, 26, 28, 24),
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: _ink),
                  child: Stack(children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(s.kicker,
                          style: const TextStyle(fontSize: 20, color: _red, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Counting(s, (text) => Big(text, style: _title.copyWith(fontSize: 100))),
                      const SizedBox(height: 14),
                      Enter(From.fade, delay: .5, child: Text(s.line, style: const TextStyle(fontSize: 20))),
                      const SizedBox(height: 14),
                      Expanded(child: Center(child: _content(context))),
                      const SizedBox(height: 12),
                      Row(children: [
                        for (var k = 0; k < 24; k++)
                          Expanded(
                              child: Container(
                                  height: 2,
                                  margin: const EdgeInsets.symmetric(horizontal: 3),
                                  color: _ink)),
                      ]),
                      const SizedBox(height: 12),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        Text(tr('Sala {0}', [year]), style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(tr('Poltrona {0}{1}', [String.fromCharCode(65 + i), i + 1])),
                      ]),
                    ]),
                    if (s.stamp != null && s.rows.isEmpty && s.bars.isEmpty)
                      Positioned(
                        right: 0,
                        bottom: 62,
                        child: Transform.rotate(
                          angle: -.2,
                          child: Enter(From.stamp, delay: 1.3, child: _InkStamp(s.stamp!)),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _content(BuildContext context) {
    if (s.bars.isNotEmpty) {
      return LivePaint(size: const Size(320, 190), (canvas, z, play) {
        // Cada barra é uma pilha de pipoca... de luz: lâmpadas de letreiro.
        final step = z.width / s.bars.length;
        for (final (k, v) in s.bars.indexed) {
          final n = max(1, (v * 10 * play.grow(.5 + k * .06, .8)).round());
          for (var y = 0; y < n; y++) {
            final on = k == s.best || (play.t * 3 + y + k).floor() % 5 != 0;
            canvas.drawCircle(Offset(step * (k + .5), z.height - 28 - y * 16), min(6.5, step * .32),
                Paint()..color = k == s.best ? _red : (on ? const Color(0xFFD9A441) : const Color(0xFFE7CB8D)));
          }
          _letter(canvas, s.names[k], Offset(step * (k + .5), z.height - 9), k == s.best ? _red : _ink);
        }
      });
    }
    if (s.rows.isEmpty) {
      final logo = sceneLogo(s, 120);
      if (logo != null) return Enter(From.zoom, delay: .5, child: logo);
      if (s.works.isEmpty) return const _Reel();
      return CoverStrip(s.works, big: 170, small: 92);
    }
    return Fit(Column(mainAxisSize: MainAxisSize.min, children: [
      if (sceneLogo(s, 72) case final logo?)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: Enter(From.zoom, delay: .5, child: logo)),
      for (final (k, r) in s.rows.indexed)
        Enter(
          From.left,
          delay: .6 + k * .15,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              if (r.work != null)
                Padding(
                    padding: const EdgeInsets.only(right: 10), child: Cover(r.work!.meta, width: 30, radius: 3)),
              Expanded(child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 10),
              Text(r.value, style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
    ]));
  }
}

void _letter(Canvas canvas, String text, Offset at, Color color, {double size = 14, String? font}) {
  final p = TextPainter(
      text: TextSpan(
          text: text,
          style: TextStyle(color: color, fontSize: size, fontWeight: FontWeight.w700, fontFamily: font)),
      textDirection: TextDirection.ltr)
    ..layout();
  p.paint(canvas, at - Offset(p.width / 2, p.height / 2));
  p.dispose();
}

class _InkStamp extends StatelessWidget {
  const _InkStamp(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(maxWidth: 190),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
            color: const Color(0xD9F7E6BE),
            border: Border.all(color: _Ticket._red, width: 4),
            borderRadius: BorderRadius.circular(8)),
        child: FittedBox(
          child: Text(text,
              style: const TextStyle(color: _Ticket._red, fontSize: 32, height: 1.1, fontWeight: FontWeight.w900)),
        ),
      );
}

/// O rolo do projetor, girando em pé.
class _Reel extends StatelessWidget {
  const _Reel();
  @override
  Widget build(BuildContext context) => LivePaint(size: const Size(230, 230), (canvas, z, play) {
        canvas
          ..translate(z.width / 2, z.height / 2)
          ..transform((camera(700)..rotateY(.5 * sin(play.t * .7))).storage)
          ..rotate(play.t * .9);
        final r = z.width / 2 * play.grow(.3, .7, Curves.easeOutBack);
        final p = Path()
          ..fillType = PathFillType.evenOdd
          ..addOval(Rect.fromCircle(center: Offset.zero, radius: r))
          ..addOval(Rect.fromCircle(center: Offset.zero, radius: r * .1));
        for (var k = 0; k < 5; k++) {
          final a = k * 2 * pi / 5;
          p.addOval(Rect.fromCircle(center: Offset(cos(a), sin(a)) * r * .56, radius: r * .25));
        }
        canvas
          ..drawPath(p, Paint()..color = _Ticket._red)
          ..drawCircle(Offset.zero, r * .93,
              Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = const Color(0xFFF7E6BE));
      });
}

class _TicketShape extends CustomClipper<Path> {
  const _TicketShape();
  @override
  Path getClip(Size z) {
    final notch = z.height - 73;
    return Path.combine(
        PathOperation.difference,
        Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & z, const Radius.circular(12))),
        Path()
          ..addOval(Rect.fromCircle(center: Offset(0, notch), radius: 15))
          ..addOval(Rect.fromCircle(center: Offset(z.width, notch), radius: 15)));
  }

  @override
  bool shouldReclip(_TicketShape old) => false;
}

// ---- Primeira página: o jornal que roda até parar ----

class NewspaperLook extends Look {
  const NewspaperLook();
  @override
  Color ink(int i) => Colors.black87;
  @override
  Back back(Play play, int i, Scene scene, Kit kit) => _Press(play, i, scene, kit);
  @override
  Widget sheet(Scene s, int i, int total, int year) => _Newspaper(s, year, i);
}

/// As esteiras da gráfica, com as folhas do dia subindo e descendo.
class _Press extends Back {
  _Press(super.play, super.i, super.scene, super.kit);
  static const _w = 210.0, _h = 300.0;
  @override
  void paint(Canvas canvas, Size z) {
    canvas.drawRect(Offset.zero & z, Paint()..color = const Color(0xFFCDC6B6));
    final page = kit.keep('folha', z, () {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      final gray = Paint()..color = const Color(0xFFBDB5A2);
      c.drawRect(const Rect.fromLTWH(0, 0, _w - 14, _h - 14), Paint()..color = const Color(0xFFDDD6C6));
      c.drawRect(const Rect.fromLTWH(14, 14, _w - 42, 26), gray);
      c.drawRect(const Rect.fromLTWH(14, 50, 84, 80), gray);
      for (var col = 0; col < 2; col++) {
        for (var k = 0; k < 24; k++) {
          final y = (col == 0 ? 142.0 : 52.0) + k * 9;
          if (y > _h - 34) break;
          c.drawRect(Rect.fromLTWH(14 + col * 92, y, k % 6 == 5 ? 44 : 78, 4), gray);
        }
      }
      return rec.endRecording();
    });
    for (var col = 0; col * _w < z.width + _w; col++) {
      final y = (t * (col.isEven ? 26 : -20)) % _h;
      for (var row = -1; row * _h < z.height + _h; row++) {
        canvas
          ..save()
          ..translate(col * _w - 60, row * _h + y - _h / 2)
          ..drawPicture(page)
          ..restore();
      }
    }
  }
}

class _Newspaper extends StatelessWidget {
  const _Newspaper(this.s, this.year, this.i);
  final Scene s;
  final int year;
  final int i;
  static const _rule = Divider(color: Colors.black87, thickness: 1, height: 9);
  static const _gray = ColorFilter.matrix([
    .3, .59, .11, 0, 8, .3, .59, .11, 0, 6, .3, .59, .11, 0, 0, 0, 0, 0, 1, 0, //
  ]);

  @override
  Widget build(BuildContext context) => Live(
        (play, child) {
          final Matrix4 m;
          if (i == 0) {
            final p = play.grow(0, 1.3, Curves.easeOutQuad);
            m = Matrix4.identity()
              ..rotateZ((1 - p) * -6 * pi)
              ..scaleByDouble(.05 + .95 * p, .05 + .95 * p, 1, 1);
          } else {
            // A página vira pela dobra da esquerda.
            m = camera(1400)..rotateY((1 - play.grow(0, .7)) * -1.5);
          }
          return Transform(alignment: i == 0 ? Alignment.center : Alignment.centerLeft, transform: m, child: child);
        },
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          decoration: const BoxDecoration(
              color: Color(0xFFF2EEE3),
              boxShadow: [BoxShadow(color: Color(0x55000000), blurRadius: 16, offset: Offset(0, 6))]),
          child: DefaultTextStyle.merge(
            style: const TextStyle(fontFamily: 'Georgia', fontFamilyFallback: ['serif'], color: Colors.black87),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('O Espectador',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontFamily: 'Abril', fontSize: 42, height: 1.15)),
              _rule,
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(tr('Edição de {0}', [year]), style: const TextStyle(fontSize: 13)),
                Text(tr('Página {0}', [i + 1]), style: const TextStyle(fontSize: 13)),
              ]),
              _rule,
              const SizedBox(height: 10),
              Text(s.kicker, style: const TextStyle(fontStyle: FontStyle.italic)),
              Counting(s, (text) => Big(text, style: const TextStyle(fontSize: 80, fontFamily: 'Abril', height: 1.05))),
              const SizedBox(height: 8),
              Enter(From.fade, delay: .7, child: Text(s.line)),
              const SizedBox(height: 14),
              Expanded(child: _content(context)),
            ]),
          ),
        ),
      );

  Widget _content(BuildContext context) {
    if (s.bars.isNotEmpty) {
      return LivePaint((canvas, z, play) {
        final step = z.width / s.bars.length, base = z.height - 24;
        final ink = Paint()..color = Colors.black87;
        for (final (k, v) in s.bars.indexed) {
          final h = (base - 6) * v * play.grow(.7 + k * .05, .7);
          final r = Rect.fromLTRB(step * k + 3, base - h, step * (k + 1) - 3, base);
          if (k == s.best) {
            canvas.drawRect(r, ink);
          } else {
            canvas.drawRect(r, Paint()..color = const Color(0xFFB9B2A2));
            canvas.drawRect(Rect.fromLTRB(r.left, r.top, r.right, min(r.bottom, r.top + 2)), ink);
          }
          _letter(canvas, s.names[k], Offset(step * (k + .5), z.height - 9), Colors.black87);
        }
        canvas.drawRect(Rect.fromLTWH(0, base, z.width, 1.5), ink);
      });
    }
    if (s.rows.isEmpty && s.works.isEmpty && s.service == null) {
      // Riscos de contagem, de cinco em cinco.
      final n = min(60, s.count?.$1 ?? 0);
      return LivePaint((canvas, z, play) {
        final ink = Paint()
          ..color = Colors.black87
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 4;
        const group = 86.0;
        final perLine = max(1, z.width ~/ group), done = play.grow(.8, 2, Curves.linear) * n;
        for (var k = 0; k < done; k++) {
          final g = k ~/ 5, x = g % perLine * group + 6, y = g ~/ perLine * 74.0 + 8;
          if (y + 52 > z.height) break;
          if (k % 5 == 4) {
            canvas.drawLine(Offset(x - 5, y + 42), Offset(x + 59, y + 8), ink);
          } else {
            final dx = x + k % 5 * 17;
            canvas.drawLine(Offset(dx, y + 2 * noise(k)), Offset(dx + 3 * noise(k, 1), y + 50), ink);
          }
        }
      });
    }
    if (s.rows.isEmpty && s.works.length > 1) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ColorFiltered(
            colorFilter: _gray, child: CoverStrip(s.works, big: 176, small: 112, delay: .8, from: From.fade)),
        const SizedBox(height: 8),
        const Expanded(child: _Article()),
      ]);
    }
    if (s.rows.isEmpty) {
      return Align(
          alignment: Alignment.topLeft,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ColorFiltered(
                colorFilter: _gray,
                child: sceneLogo(s, 130) ??
                    CoverStrip(s.works, big: 176, small: 104, delay: .8, from: From.fade)),
            Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 12, top: 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (s.stamp != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: FittedBox(
                            child: Enter(From.slam,
                                delay: 1.2,
                                child: Text(s.stamp!, style: const TextStyle(fontFamily: 'Abril', fontSize: 44)))),
                      ),
                    const Flexible(child: SizedBox(height: 150, child: _Article(columns: 1))),
                  ]),
                ),
              ),
          ]));
    }
    return Column(children: [
      for (final (k, r) in s.rows.indexed) ...[
        _rule,
        Enter(
          From.fade,
          delay: .8 + k * .2,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Text('${k + 1}', style: const TextStyle(fontFamily: 'Abril', fontSize: 24)),
              const SizedBox(width: 10),
              if (r.work != null)
                Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: ColorFiltered(colorFilter: _gray, child: Cover(r.work!.meta, width: 24, radius: 0))),
              Expanded(child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 10),
              Text(r.value, style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      ],
      _rule,
      const Expanded(child: _Article()),
    ]);
  }
}

/// O resto da página: a matéria que ninguém lê.
class _Article extends StatelessWidget {
  const _Article({this.columns = 3});
  final int columns;
  @override
  Widget build(BuildContext context) => LivePaint((canvas, z, _) {
        final gray = Paint()..color = const Color(0xFFCFC8B8);
        for (var col = 0; col < columns; col++) {
          final w = (z.width - 12 * (columns - 1)) / columns, x = col * (w + 12);
          for (var y = 10.0, k = 0; y < z.height - 3; y += 10, k++) {
            canvas.drawRect(Rect.fromLTWH(x, y, k % 7 == 6 ? w * .6 : w, 3), gray);
          }
        }
      });
}

// ---- Constelação: títulos em órbita ----

class CosmosLook extends Look {
  const CosmosLook();
  @override
  Color ink(int i) => Colors.white;
  @override
  Back back(Play play, int i, Scene scene, Kit kit) => _Stars(play, i, scene, kit);
  @override
  Widget sheet(Scene s, int i, int total, int year) => _Cosmos(s);
}

const _gold = Color(0xFFFFD98A);

/// Uma viagem para a frente entre as estrelas.
class _Stars extends Back {
  _Stars(super.play, super.i, super.scene, super.kit);
  @override
  void paint(Canvas canvas, Size z) {
    kit.still(canvas, 'céu', z, (c) {
      c.drawRect(Offset.zero & z, Paint()..color = const Color(0xFF070D24));
      for (final (x, y, r, color) in const [
        (.15, .2, .8, Color(0x553A4FBF)),
        (.9, .55, .7, Color(0x44A03A8C)),
        (.3, .95, .8, Color(0x44206F8C)),
      ]) {
        final circle = Rect.fromCircle(
            center: Offset(x * z.width, y * z.height), radius: r * z.shortestSide.clamp(300, 900));
        c.drawOval(circle,
            Paint()..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)]).createShader(circle));
      }
    });
    final center = z.center(Offset.zero), reach = z.longestSide;
    final layers = List.generate(4, (_) => <Offset>[]);
    for (var k = 0; k < 340; k++) {
      final depth = (noise(k, 2) - t * .035) % 1;
      final (p, s) = project((noise(k) - .5) * reach * 2.2, (noise(k, 1) - .5) * reach * 2.2,
          depth * 1500, center, 320);
      if ((Offset.zero & z).contains(p)) layers[(s * 3.99).floor().clamp(0, 3)].add(p);
    }
    for (final (k, points) in layers.indexed) {
      canvas.drawPoints(
          ui.PointMode.points,
          points,
          Paint()
            ..color = Colors.white.withValues(alpha: .35 + .2 * k)
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 1.2 + k * .8);
    }
    // De vez em quando, uma cadente.
    final fall = (t + 3) % 7;
    if (fall < .8) {
      final k = (t + 3) ~/ 7;
      final from = Offset(noise(k, 8) * z.width, noise(k, 9) * z.height * .4);
      final head = from + Offset(260, 150) * fall;
      canvas.drawLine(
          head - const Offset(70, 40),
          head,
          Paint()
            ..color = Colors.white.withValues(alpha: .8 * (1 - fall / .8))
            ..strokeWidth = 2);
    }
  }
}

class _Cosmos extends StatelessWidget {
  const _Cosmos(this.s);
  final Scene s;

  @override
  Widget build(BuildContext context) => Column(children: [
        SizedBox(height: 330, width: 400, child: _sky()),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30),
            child: DefaultTextStyle.merge(
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w300),
              child: Column(children: [
                Text(s.kicker, style: const TextStyle(color: _gold, fontSize: 18)),
                const SizedBox(height: 4),
                Counting(
                    s,
                    (text) => Big(text,
                        maxLines: s.rows.isEmpty ? 3 : 2,
                        align: TextAlign.center,
                        style: TextStyle(
                            fontSize: s.rows.isEmpty ? 68 : 44, fontWeight: FontWeight.w200, height: 1.1))),
                const SizedBox(height: 8),
                Enter(From.fade, delay: .6, time: 1, child: Text(s.line)),
                const SizedBox(height: 4),
                for (final (k, r) in s.rows.indexed)
                  Enter(
                    From.fade,
                    delay: 1 + k * .25,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(children: [
                        const Icon(Icons.star, size: 12, color: _gold),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(r.name,
                                textAlign: TextAlign.left, maxLines: 1, overflow: TextOverflow.ellipsis)),
                        Text(r.value, style: const TextStyle(fontSize: 16, color: _gold)),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ]);

  Widget _sky() {
    if (s.bars.isNotEmpty || s.works.isEmpty) {
      // Cada valor é uma estrela, ligada à próxima quando a linha chega.
      final values = s.bars.isNotEmpty
          ? s.bars
          : [for (var k = 0; k < max(5, s.rows.length); k++) .25 + .7 * noise(k, 4)];
      final star = LivePaint((canvas, z, play) {
        final points = [
          for (final (k, v) in values.indexed)
            Offset(36 + (z.width - 72) * k / max(1, values.length - 1), 280 - 210 * v),
        ];
        final gone = play.grow(.3, 2, Curves.easeInOut) * (points.length - 1);
        final line = Paint()
          ..color = Colors.white54
          ..strokeWidth = 1.2;
        for (var k = 1; k < points.length; k++) {
          final part = (gone - k + 1).clamp(0.0, 1.0);
          if (part > 0) canvas.drawLine(points[k - 1], Offset.lerp(points[k - 1], points[k], part)!, line);
        }
        for (final (k, p) in points.indexed) {
          final on = (gone - k + 1).clamp(0.0, 1.0);
          final best = s.bars.isNotEmpty && k == s.best;
          final beat = 1 + .12 * sin(play.t * 2.4 + k * 1.3);
          canvas.drawCircle(p, (best ? 22 : 11) * on * beat, Paint()..color = _gold.withValues(alpha: .18));
          canvas.drawCircle(p, (best ? 11 : 5) * on, Paint()..color = best ? _gold : Colors.white);
          if (s.names.isNotEmpty) {
            _letter(canvas, s.names[k], Offset(p.dx, 312), best ? _gold : Colors.white70);
          }
        }
      });
      final logo = sceneLogo(s, 96);
      return logo == null
          ? star
          : Stack(alignment: Alignment.center, children: [
              Opacity(opacity: .55, child: star),
              Enter(From.zoom, delay: .4, child: Sway(lift: 6, child: logo)),
            ]);
    }
    return Art(
      s.works,
      (images) => LivePaint((canvas, z, play) {
        final c = Offset(z.width / 2, z.height * .54), n = images.length;
        final tilt = .34 + .06 * sin(play.t * .4);
        final ring = Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.white30;
        // Uma obra fica no centro; as outras dão a volta em perspectiva.
        final around = n > 3 ? n : n - 1;
        final open = play.grow(.1, 1.4);
        final bodies = <(double, void Function())>[];
        void disc(Offset p, double r, int k) {
          canvas
            ..drawCircle(p, r + 7, Paint()..color = _gold.withValues(alpha: .16))
            ..save()
            ..clipPath(Path()..addOval(Rect.fromCircle(center: p, radius: r)));
          drawCover(canvas, images[k], Rect.fromCenter(center: p + Offset(0, r * .2), width: r * 2, height: r * 3),
              name: s.works[k].meta.title, blank: const Color(0xFF26345F));
          canvas.restore();
        }

        for (var k = 0; k < 3; k++) {
          final r = (116.0 + k * 34) * open;
          canvas.drawOval(Rect.fromCenter(center: c, width: r * 2, height: r * 2 * tilt), ring);
        }
        if (n <= 3) {
          bodies.add((0, () => disc(c + Offset(0, 5 * sin(play.t)), (n == 1 ? 94 : 66) * play.grow(.1, .9, Curves.easeOutBack), 0)));
        } else {
          bodies.add((0, () => canvas.drawCircle(c, 26 + 2 * sin(play.t * 2), Paint()..color = _gold)));
        }
        for (var k = 0; k < around; k++) {
          final a = play.t * .55 + k * 2 * pi / max(1, around), y = sin(a);
          final r = 158.0 * open;
          bodies.add((
            y,
            () => disc(c + Offset(cos(a) * r, y * r * tilt), (n > 3 ? 34 : 38) * (1 + .28 * y) * open,
                n > 3 ? k : k + 1)
          ));
        }
        if (n == 1) {
          for (var k = 0; k < 3; k++) {
            final a = play.t * (.8 - k * .2) + k * 2.2, r = (116.0 + k * 34) * open;
            bodies.add((sin(a), () => canvas.drawCircle(c + Offset(cos(a) * r, sin(a) * r * tilt),
                (5.0 + k) * (1 + .3 * sin(a)), Paint()..color = k == 1 ? Colors.white : _gold)));
          }
        }
        bodies.sort((a, b) => a.$1.compareTo(b.$1));
        for (final (_, draw) in bodies) {
          draw();
        }
      }),
    );
  }
}
