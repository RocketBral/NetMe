import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/lang.dart';
import '../../core/recap.dart';
import 'stage.dart';

/// Aventura de 16 bits: fase que anda, moedas e caixa de diálogo.
class BitsLook extends Look {
  const BitsLook();
  @override
  Color ink(int i) => Colors.white;
  @override
  Back back(Play play, int i, Scene scene, Kit kit) => _Level(play, i, scene, kit);
  @override
  Widget sheet(Scene s, int i, int total, int year) => _Screen(s, i, total);
}

const _gold = Color(0xFFFFD23F), _night = Color(0xFF181433);

/// Cada fase tem a sua hora: céu (de cima para baixo), montanha, morro e chão.
const _hours = [
  ([Color(0xFF3F8EF0), Color(0xFF5CA8F7), Color(0xFF83C4FA), Color(0xFFB4E0FB)], Color(0xFF6E8FD0), Color(0xFF3FA86B), Color(0xFF63C74D)),
  ([Color(0xFF4B2E83), Color(0xFF93407F), Color(0xFFDD5E5E), Color(0xFFF7A15A)], Color(0xFF6B3A78), Color(0xFF8A3B62), Color(0xFFD9793B)),
  ([Color(0xFF12103A), Color(0xFF1C1B55), Color(0xFF2A2C73), Color(0xFF3C4796)], Color(0xFF23265E), Color(0xFF1C4A5E), Color(0xFF2F7A6B)),
  ([Color(0xFF5FA9C9), Color(0xFF87C4D9), Color(0xFFB4DDE8), Color(0xFFE3F3F6)], Color(0xFF94AFC9), Color(0xFFBFD5E3), Color(0xFFEFF7FA)),
];

/// Um desenho em letras: cada letra é uma cor, ponto é vazio.
void sprite(Canvas canvas, List<String> rows, Map<String, Color> colors, Offset at, double u) {
  final by = <String, Path>{};
  for (final (y, row) in rows.indexed) {
    for (var x = 0; x < row.length; x++) {
      if (row[x] != '.') {
        (by[row[x]] ??= Path()).addRect(Rect.fromLTWH(at.dx + x * u, at.dy + y * u, u, u));
      }
    }
  }
  by.forEach((k, p) => canvas.drawPath(p, Paint()
    ..color = colors[k]!
    ..isAntiAlias = false));
}

/// O herói é um balde de pipoca.
const _heroColors = {
  'r': Color(0xFFE43B44), 'k': Color(0xFF181425), 'w': Color(0xFFFFFFFF), 'y': _gold, 'o': Color(0xFFF2E3B3), //
};
const _heroTop = [
  '...ow..wo...',
  '.wwoywwwoy..',
  '.owwwwoywww.',
  'wwyowwwwwoyw',
  '.rrwwrrwwrr.',
  '.rrwwkrwkrr.',
  '.rrwwkrwkrr.',
  '.rrwwrrwwrr.',
  '..rwwkkkwr..',
  '..rwwrrwwr..',
  '..rwwrrwwr..',
];
const _legs = [
  ['..kk...kk...', '.kk.....kk..', '.kkk....kkk.'],
  ['...kk.kk....', '...kk..kk...', '...kkk.kkk..'],
  ['....kkk.....', '...kkkkk....', '....kkkkkk..'],
  ['...kk.kk....', '..kk..kk....', '..kkk.kkk...'],
];
const _coin = [
  ['..yyyy..', '.yywwyy.', 'yywyyyyy', 'yywyyyyy', 'yywyyyyy', 'yywyyyyy', '.yyyyyy.', '..yyyy..'],
  ['...yy...', '..ywyy..', '..ywyy..', '..ywyy..', '..ywyy..', '..ywyy..', '..yyyy..', '...yy...'],
  ['...yy...', '...yy...', '...yy...', '...yy...', '...yy...', '...yy...', '...yy...', '...yy...'],
  ['...yy...', '..yyyy..', '..yywy..', '..yywy..', '..yywy..', '..yywy..', '..yyyy..', '...yy...'],
];

class _Level extends Back {
  _Level(super.play, super.i, super.scene, super.kit);

  @override
  void paint(Canvas canvas, Size z) {
    // Doze quadros por segundo e tudo preso à grade, como no console.
    final time = (t * 12).floorToDouble() / 12;
    final u = max(2.0, (z.height / 230).roundToDouble());
    final (sky, far, near, grass) = _hours[i % _hours.length];
    final ground = z.height - 26 * u;
    double snap(double v) => (v / u).floor() * u;
    Paint flat(Color c) => Paint()
      ..color = c
      ..isAntiAlias = false;

    final band = snap(ground / 4) + u;
    for (final (k, c) in sky.indexed) {
      canvas.drawRect(Rect.fromLTWH(0, k * band, z.width, band + u), flat(c));
      // Pontilhado entre uma faixa e outra.
      if (k > 0) {
        final p = Path();
        for (var x = 0.0; x < z.width; x += 4 * u) {
          p
            ..addRect(Rect.fromLTWH(x, k * band - 2 * u, 2 * u, 2 * u))
            ..addRect(Rect.fromLTWH(x + 2 * u, k * band - 6 * u, u, u));
        }
        canvas.drawPath(p, flat(c));
      }
    }
    if (i % 4 == 2) {
      for (var k = 0; k < 50; k++) {
        if ((time * 2 + k * .7) % 5 > .5) {
          canvas.drawRect(Rect.fromLTWH(snap(noise(k) * z.width), snap(noise(k, 1) * ground * .7), u, u), flat(Colors.white));
        }
      }
    }
    // No celular, entre os botões e o placar; na tela larga, ao lado de tudo.
    final wide = z.width > z.height;
    final sun = Offset(snap(z.width * (wide ? .85 : .4)), snap(z.height * (wide ? .24 : .085)));
    _disc(canvas, sun, 11, u, flat(i % 4 == 2 ? const Color(0xFFEAE6D0) : const Color(0xFFFFF3B0)));

    // Nuvens, montanhas e morros, cada um na sua velocidade.
    final cloud = flat(Colors.white.withValues(alpha: i % 4 == 2 ? .18 : .85));
    for (var k = 0; k < 5; k++) {
      final span = z.width + 70 * u;
      final x = snap((noise(k, 2) * span - time * (3 + k) * u) % span) - 50 * u, y = snap(z.height * (.09 + .085 * k));
      final p = Path();
      for (final (dx, dy, w) in const [(6, 0, 14), (2, 3, 26), (12, -3, 12), (0, 6, 34)]) {
        p.addRect(Rect.fromLTWH(x + dx * u, y + dy * u, w * u, 4 * u));
      }
      canvas.drawPath(p, cloud);
    }
    void hills(Color color, double speed, double tall, double wide, int seed) {
      final shift = (time * speed).floorToDouble();
      final p = Path();
      for (var x = 0.0; x < z.width + 4 * u; x += 4 * u) {
        final wx = x / u + shift;
        final h = tall * (.55 + .28 * sin(wx / wide + seed) + .17 * sin(wx / wide * 2.3 + seed * 2));
        final y = ground - (h / 3).floor() * 3 * u;
        p.addRect(Rect.fromLTWH(x, y, 4 * u, z.height - y));
      }
      canvas.drawPath(p, flat(color));
    }

    hills(far, 5, 74, 26, 1);
    hills(near, 13, 40, 19, 4);

    // Chão de blocos.
    final run = (time * 46).floorToDouble();
    canvas
      ..drawRect(Rect.fromLTWH(0, ground, z.width, 26 * u), flat(const Color(0xFF7A4A33)))
      ..drawRect(Rect.fromLTWH(0, ground, z.width, 5 * u), flat(grass))
      ..drawRect(Rect.fromLTWH(0, ground + 5 * u, z.width, u), flat(const Color(0xFF4E2B22)));
    final tufts = Path(), dirt = Path();
    for (var k = (run / 8).floor(); k * 8 * u - run * u < z.width; k++) {
      final x = (k * 8 - run) * u;
      if (k.isEven) tufts.addRect(Rect.fromLTWH(x, ground + 5 * u, 4 * u, 2 * u));
      dirt.addRect(Rect.fromLTWH(x + 3 * u, ground + (10 + 9 * noise(k, 6)).floor() * u, 3 * u, 2 * u));
    }
    canvas
      ..drawPath(tufts, flat(grass))
      ..drawPath(dirt, flat(const Color(0xFF5E3627)));

    // Moedas no caminho; ele pula em cada grupo e leva as que alcança.
    final heroX = snap(z.width * .18);
    const every = 118.0;
    final cycle = (run + heroX / u) % every / every;
    for (var k = -1; k * every * u < z.width + every * u; k++) {
      for (var n = 0; n < 3; n++) {
        final x = (k * every - run % every + 52 + n * 13) * u;
        if (x < heroX + 6 * u && x > heroX - every * u * .6) continue;
        sprite(canvas, _coin[(time * 8).floor() % 4], _heroColors,
            Offset(x, ground - (n == 1 ? 40 : 34) * u), u);
      }
    }
    final jump = ((cycle - .38) / .36).clamp(0.0, 1.0), up = snap(sin(jump * pi) * 25 * u);
    final foot = up > 0 ? 2 : (time * 10).floor() % 4;
    sprite(canvas, [..._heroTop, ..._legs[foot]], _heroColors, Offset(heroX, ground - 14 * u - up), u);
  }

  void _disc(Canvas canvas, Offset c, int r, double u, Paint paint) {
    final p = Path();
    for (var y = -r; y <= r; y++) {
      final w = sqrt(r * r - y * y).floor();
      p.addRect(Rect.fromLTWH(c.dx - w * u, c.dy + y * u, (2 * w + 1) * u, u));
    }
    canvas.drawPath(p, paint);
  }
}

/// Texto desenhado pequeno e ampliado sem suavizar, para virar pontos.
class Pixels extends StatefulWidget {
  const Pixels(this.text, {super.key, this.dot = 2, this.size = 12, this.color = Colors.white, this.shadow, this.maxLines, this.align = TextAlign.left, this.shown});
  final String text;

  /// Quanto cada ponto mede, e a letra em pontos.
  final double dot;
  final double size;
  final Color color;
  final Color? shadow;
  final int? maxLines;
  final TextAlign align;

  /// Quantas letras já apareceram; nulo mostra todas.
  final int? shown;
  @override
  State<Pixels> createState() => _PixelsState();
}

class _PixelsState extends State<Pixels> {
  ui.Image? _image;
  Object? _key;

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  TextPainter _painter(double width, {int? shown, Color? color}) {
    // Letra gorda só no título; pequena, ela vira borrão.
    final fat = widget.dot > 2;
    final style = TextStyle(
        fontFamily: fat ? 'Franklin' : Theme.of(context).textTheme.bodyMedium?.fontFamily,
        fontWeight: fat ? FontWeight.w800 : FontWeight.w700,
        fontSize: widget.size,
        letterSpacing: fat ? 0 : .4,
        height: 1.22,
        color: color ?? widget.color);
    final n = shown ?? widget.text.length;
    return TextPainter(
        // As letras que faltam ficam transparentes, para as linhas não mudarem.
        text: TextSpan(style: style, children: [
          TextSpan(text: widget.text.substring(0, n)),
          TextSpan(text: widget.text.substring(n), style: const TextStyle(color: Color(0x00000000))),
        ]),
        textDirection: TextDirection.ltr,
        textAlign: widget.align,
        maxLines: widget.maxLines,
        ellipsis: widget.maxLines == null ? null : '...')
      ..layout(minWidth: widget.align == TextAlign.left ? 0 : width, maxWidth: width);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final width = (min(box.maxWidth, 420) / widget.dot).floorToDouble() - 2;
        final shown = widget.shown?.clamp(0, widget.text.length);
        final key = (widget.text, width, widget.size, widget.color, shown);
        if (key != _key) {
          _key = key;
          final p = _painter(width, shown: shown);
          final rec = ui.PictureRecorder(), c = Canvas(rec);
          if (widget.shadow != null) {
            final s = _painter(width, shown: shown, color: widget.shadow);
            // Contorno de um ponto em toda a volta.
            for (var k = 0; k < 9; k++) {
              if (k != 4) s.paint(c, Offset(k % 3, (k ~/ 3).toDouble()));
            }
            s.dispose();
          }
          p.paint(c, widget.shadow == null ? Offset.zero : const Offset(1, 1));
          final pic = rec.endRecording();
          _image?.dispose();
          _image = pic.toImageSync(max(1, p.width.ceil() + 2), max(1, p.height.ceil() + 2));
          pic.dispose();
          p.dispose();
        }
        final image = _image!;
        return Semantics(
          label: widget.text,
          child: Align(
            alignment: widget.align == TextAlign.right ? Alignment.topRight : Alignment.topLeft,
            widthFactor: 1,
            heightFactor: 1,
            child: CustomPaint(
                size: Size(image.width * widget.dot, image.height * widget.dot), painter: _Blow(image)),
          ),
        );
      });
}

class _Blow extends CustomPainter {
  _Blow(this.image);
  final ui.Image image;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()
        ..filterQuality = FilterQuality.none
        // Sem meio-termo: cada ponto acende ou não.
        ..colorFilter = const ColorFilter.matrix([
          1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 5, -420, //
        ]));
  @override
  bool shouldRepaint(_Blow old) => old.image != image;
}

/// Moldura de janela de jogo.
class _Frame extends StatelessWidget {
  const _Frame({required this.child, this.padding = const EdgeInsets.all(14)});
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => CustomPaint(
      painter: const _FramePainter(), child: Padding(padding: const EdgeInsets.all(9) + padding, child: child));
}

class _FramePainter extends CustomPainter {
  const _FramePainter();
  @override
  void paint(Canvas canvas, Size z) {
    const u = 3.0;
    void box(double inset, Color c) {
      final r = (Offset.zero & z).deflate(inset);
      final p = Paint()
        ..color = c
        ..isAntiAlias = false;
      canvas
        ..drawRect(Rect.fromLTRB(r.left + u, r.top, r.right - u, r.bottom), p)
        ..drawRect(Rect.fromLTRB(r.left, r.top + u, r.right, r.bottom - u), p);
    }

    box(0, _night);
    box(u, Colors.white);
    box(u * 2, const Color(0xFF8B9BB4));
    box(u * 3, const Color(0xF22A2F6E));
  }

  @override
  bool shouldRepaint(_FramePainter old) => false;
}

class _Screen extends StatelessWidget {
  const _Screen(this.s, this.i, this.total);
  final Scene s;
  final int i;
  final int total;

  static const _heart = ['.kk.kk.', 'krwkrrk', 'krrrrrk', 'krrrrrk', '.krrrk.', '..krk..', '...k...'];

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 104),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 26,
            child: Row(children: [
              LivePaint(size: const Size(84, 22), (canvas, z, play) {
                for (var k = 0; k < 3; k++) {
                  final beat = k == 2 && (play.t * 2).floor().isOdd && !play.still ? 1.0 : 0.0;
                  sprite(canvas, _heart, _heroColors, Offset(k * 27, 1 + beat), 3);
                }
              }),
              const Spacer(),
              SizedBox(width: 170, child: Pixels(tr('Fase {0}-{1}', [i ~/ 4 + 1, i % 4 + 1]), align: TextAlign.right, shadow: _night)),
            ]),
          ),
          const SizedBox(height: 12),
          Pixels(s.kicker, color: _gold, shadow: _night),
          const SizedBox(height: 4),
          _headline(),
          const SizedBox(height: 10),
          Expanded(child: Center(child: _content())),
          const SizedBox(height: 10),
          Enter(
            From.below,
            delay: .3,
            time: .3,
            child: _Frame(
              child: SizedBox(
                width: double.infinity,
                child: Stack(clipBehavior: Clip.none, children: [
                  Live((play, _) => Pixels(s.line, size: 12, dot: s.line.length > 120 ? 1.5 : 2, shown: play.still ? null : ((play.at - .7) * 38).floor().clamp(0, 999))),
                  Positioned(
                    right: -8,
                    bottom: -12,
                    child: Live((play, _) => Opacity(
                        opacity: (play.t * 2).floor().isEven ? 1 : 0,
                        child: const Icon(Icons.arrow_drop_down, color: Colors.white, size: 26))),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      );

  Widget _headline() {
    final n = s.big.length;
    final (dot, size) = n <= 9 ? (5.0, 13.0) : (n <= 18 ? (4.0, 12.0) : (n <= 40 ? (3.0, 12.0) : (2.0, 13.0)));
    return Counting(
        s, (text) => Pixels(text, dot: dot, size: size, shadow: _night, maxLines: 3));
  }

  Widget _content() {
    if (s.bars.isNotEmpty) return _bricks();
    if (s.rows.isNotEmpty) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: 364,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (sceneLogo(s, 56) case final logo?)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Enter(From.zoom, delay: .2, child: logo)),
            _Frame(
              padding: const EdgeInsets.fromLTRB(6, 6, 8, 4),
              child: Column(children: [
                for (final (k, r) in s.rows.indexed)
                  Enter(
                    From.fade,
                    delay: .4 + k * .2,
                    time: .1,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        SizedBox(
                          width: 24,
                          child: k > 0
                              ? null
                              : Live((play, _) => Transform.translate(
                                  offset: Offset((play.t * 3).floor().isEven ? 0 : 3, 0),
                                  child: const Icon(Icons.arrow_right, color: _gold, size: 28))),
                        ),
                        Expanded(child: Pixels(r.name, size: 12, maxLines: 1)),
                        const SizedBox(width: 8),
                        Pixels(r.value, color: _gold, maxLines: 1),
                      ]),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      );
    }
    final logo = sceneLogo(s, 130);
    if (logo != null) return Enter(From.zoom, delay: .3, child: _Frame(padding: const EdgeInsets.all(4), child: logo));
    if (s.works.isEmpty) {
      return FittedBox(
        child: LivePaint(size: const Size(160, 160), (canvas, z, play) =>
            sprite(canvas, _coin[(play.t * 8).floor() % 4], _heroColors, const Offset(16, 16), 16)),
      );
    }
    final works = s.works.take(3).toList();
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Art(works, width: 14, (tiny) => Art(works, width: 60, (images) => Row(mainAxisSize: MainAxisSize.min, children: [
            for (var k = 0; k < works.length; k++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Enter(
                  From.zoom,
                  delay: .3 + k * .2,
                  child: _Frame(
                    padding: const EdgeInsets.all(3),
                    child: LivePaint(
                        size: works.length == 1 ? const Size(150, 225) : const Size(88, 132),
                        // Primeiro em pontos enormes; depois, a capa.
                        (canvas, z, play) => drawCover(
                            canvas, play.at < 1.1 + k * .2 ? tiny[k] ?? images[k] : images[k], Offset.zero & z,
                            name: works[k].meta.title,
                            blank: const Color(0xFF3A4466),
                            paint: Paint()..filterQuality = FilterQuality.none)),
                  ),
                ),
              ),
          ]))),
    );
  }

  /// Torres de blocos que caem um a um.
  Widget _bricks() => LivePaint((canvas, z, play) {
        final step = (z.width / s.bars.length).floorToDouble(), side = min(step - 3, 22.0);
        final levels = max(3, (z.height - 30) ~/ side), base = z.height - 26;
        for (final (k, v) in s.bars.indexed) {
          final n = max(1, (v * levels).round()), x = step * k + (step - side) / 2;
          for (var y = 0; y < n; y++) {
            final p = play.grow(.3 + k * .05 + y * .07, .22, Curves.easeIn);
            if (p == 0) continue;
            final top = base - (y + 1) * side - (1 - p) * 120;
            final color = k == s.best ? _gold : const Color(0xFFE07A3F);
            final paint = Paint()..isAntiAlias = false;
            canvas
              ..drawRect(Rect.fromLTWH(x, top, side, side), paint..color = _night)
              ..drawRect(Rect.fromLTWH(x + 2, top + 2, side - 4, side - 4), paint..color = color)
              ..drawRect(Rect.fromLTWH(x + 2, top + 2, side - 4, 3), paint..color = mix(color, Colors.white, .5))
              ..drawRect(Rect.fromLTWH(x + 2, top + side - 5, side - 4, 3), paint..color = mix(color, Colors.black, .35));
          }
          final t = TextPainter(
              text: TextSpan(
                  text: s.names[k],
                  style: TextStyle(
                      color: k == s.best ? _gold : Colors.white,
                      fontSize: 17,
                      fontFamily: 'Franklin',
                      fontWeight: FontWeight.w800,
                      shadows: const [Shadow(color: _night, offset: Offset(2, 2))])),
              textDirection: TextDirection.ltr)
            ..layout();
          t.paint(canvas, Offset(step * (k + .5) - t.width / 2, z.height - 23));
          t.dispose();
        }
      });
}
