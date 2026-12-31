import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/recap.dart';
import '../../core/tmdb.dart';
import '../common.dart';

/// O relógio da retrospectiva: quanto passou desde que ela abriu e desde que
/// esta tela entrou.
class Play {
  const Play(this.clock, this.since, {this.still = false});

  /// Sem movimento: tudo já no lugar, para miniaturas e quem desligou animações.
  const Play.still() : this(const AlwaysStoppedAnimation(4), -100, still: true);

  final ValueListenable<double> clock;
  final double since;
  final bool still;

  double get t => clock.value;
  double get at => clock.value - since;
  double grow(double delay, double time, [Curve curve = Curves.easeOutCubic]) =>
      curve.transform(((at - delay) / time).clamp(0, 1));
}

class Stage extends InheritedWidget {
  const Stage(this.play, {super.key, required super.child});
  final Play play;
  static Play of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Stage>()?.play ?? const Play.still();
  @override
  bool updateShouldNotify(Stage old) => old.play != play;
}

/// Redesenha a cada passo do relógio.
class Live extends StatelessWidget {
  const Live(this.builder, {super.key, this.child});
  final Widget Function(Play play, Widget? child) builder;
  final Widget? child;
  @override
  Widget build(BuildContext context) {
    final play = Stage.of(context);
    return ListenableBuilder(
        listenable: play.clock, builder: (_, c) => builder(play, c), child: child);
  }
}

enum From { fade, below, above, left, right, zoom, slam, stamp }

/// A entrada de uma peça, [delay] segundos depois da tela.
class Enter extends StatelessWidget {
  const Enter(this.from, {super.key, this.delay = 0, this.time = .6, required this.child});
  final From from;
  final double delay;
  final double time;
  final Widget child;

  @override
  Widget build(BuildContext context) => Live(
        (play, child) {
          final p = play.grow(delay, time), left = 1 - p;
          final seen = play.grow(delay, time * .5, Curves.linear);
          final m = Matrix4.identity();
          switch (from) {
            case From.fade:
              break;
            case From.below:
              m.translateByDouble(0, 60 * left, 0, 1);
            case From.above:
              m.translateByDouble(0, -90 * left, 0, 1);
            case From.left:
              m.translateByDouble(-240 * left, 0, 0, 1);
            case From.right:
              m.translateByDouble(240 * left, 0, 0, 1);
            case From.zoom:
              final s = play.grow(delay, time * 1.3, Curves.elasticOut);
              m.scaleByDouble(s, s, 1, 1);
            case From.slam:
              final s = 1 + 1.6 * (1 - play.grow(delay, time * .7, Curves.easeInCubic));
              m.scaleByDouble(s, s, 1, 1);
            case From.stamp:
              final s = 1 + 2.2 * (1 - play.grow(delay, time * .5, Curves.easeInQuart));
              m
                ..scaleByDouble(s, s, 1, 1)
                ..rotateZ(.5 * (s - 1) / 2.2);
          }
          return Opacity(
              opacity: seen, child: Transform(alignment: Alignment.center, transform: m, child: child));
        },
        child: child,
      );
}

/// Vai e volta devagar, para nada ficar parado de vez.
class Sway extends StatelessWidget {
  const Sway({super.key, this.angle = 0, this.lift = 0, this.speed = 1, this.phase = 0, required this.child});
  final double angle;
  final double lift;
  final double speed;
  final double phase;
  final Widget child;
  @override
  Widget build(BuildContext context) => Live(
      (play, child) => Transform(
          alignment: Alignment.center,
          transform: Matrix4.translationValues(0, lift * sin(play.t * speed * 1.3 + phase), 0)
            ..rotateZ(angle * sin(play.t * speed + phase)),
          child: child),
      child: RepaintBoundary(child: child));
}

/// O texto grande, que diminui até caber: a palavra mais comprida na linha e
/// tudo em [maxLines].
class Big extends StatelessWidget {
  const Big(this.text, {super.key, this.maxLines = 3, required this.style, this.align, this.paint});
  final String text;
  final int maxLines;
  final TextStyle style;
  final TextAlign? align;

  /// Outro jeito de escrever, já com a letra no tamanho certo.
  final Widget Function(TextStyle style)? paint;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final base = DefaultTextStyle.of(context).style.merge(style);
        final p = TextPainter(
            textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context));
        var size = style.fontSize!;
        final least = size * .3, wide = box.maxWidth * .98;
        for (; size > least; size *= .93) {
          final s = base.copyWith(fontSize: size);
          var fits = true;
          for (final word in text.split(' ')) {
            p
              ..text = TextSpan(text: word, style: s)
              ..layout();
            if (p.width > wide) fits = false;
          }
          p
            ..text = TextSpan(text: text, style: s)
            ..maxLines = null
            ..layout(maxWidth: wide);
          if (fits && p.computeLineMetrics().length <= maxLines) break;
        }
        p.dispose();
        final s = style.copyWith(fontSize: size);
        return paint?.call(s) ??
            Text(text, maxLines: maxLines, overflow: TextOverflow.ellipsis, textAlign: align, style: s);
      });
}

/// O número da tela sobe do zero; sem número, só o texto.
class Counting extends StatelessWidget {
  const Counting(this.scene, this.builder, {super.key, this.delay = .3, this.time = 1.8});
  final Scene scene;
  final Widget Function(String text) builder;
  final double delay;
  final double time;
  @override
  Widget build(BuildContext context) {
    final count = scene.count;
    if (count == null) return builder(scene.big);
    final (n, format) = count;
    // A largura é a do valor final, para o texto não dançar enquanto sobe.
    return Stack(children: [
      Opacity(opacity: 0, child: builder(scene.big)),
      Positioned.fill(
          child: Live((play, _) {
        final p = play.grow(delay, time, Curves.easeOutQuart);
        return builder(p == 1 ? scene.big : format((n * p).round()));
      })),
    ]);
  }
}

/// As imagens das capas, para desenhar em 3D ou em pontos. Nulas até chegarem.
class Art extends StatefulWidget {
  const Art(this.works, this.builder, {super.key, this.width});
  final List<Work> works;
  final Widget Function(List<ui.Image?> images) builder;

  /// Largura em pontos; pequena, dá a capa quadriculada.
  final int? width;
  @override
  State<Art> createState() => _ArtState();
}

class _ArtState extends State<Art> {
  late final List<ui.Image?> _images = List.filled(widget.works.length, null);
  final List<(ImageStream, ImageStreamListener)> _streams = [];
  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    final covers = context.read<Library>().covers;
    for (final (i, w) in widget.works.indexed) {
      final file = covers.file(w.meta.id);
      final poster = w.meta.poster;
      ImageProvider? from = file.existsSync()
          ? FileImage(file)
          : poster == null
              ? null
              : NetworkImage(Tmdb.image(poster, size: 'w342')) as ImageProvider;
      if (from == null) continue;
      if (widget.width case final n?) from = ResizeImage(from, width: n);
      final stream = from.resolve(createLocalImageConfiguration(context));
      final listener = ImageStreamListener((info, _) {
        if (mounted) setState(() => _images[i] = info.image.clone());
        info.dispose();
      }, onError: (_, _) {});
      stream.addListener(listener);
      _streams.add((stream, listener));
    }
  }

  @override
  void dispose() {
    for (final (s, l) in _streams) {
      s.removeListener(l);
    }
    for (final x in _images) {
      x?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_images);
}

/// Guarda sombras e desenhos prontos: refazer um degradê a cada quadro pesa.
class Kit {
  Size? _size;
  final _kept = <Object, Object>{};
  T keep<T extends Object>(Object key, Size z, T Function() make) {
    if (z != _size) {
      _size = z;
      _kept.clear();
    }
    return (_kept[key] ??= make()) as T;
  }

  /// Um desenho que não muda, feito uma vez só.
  void still(Canvas canvas, Object key, Size z, void Function(Canvas) draw) => canvas.drawPicture(keep(key, z, () {
        final r = ui.PictureRecorder();
        draw(Canvas(r));
        return r.endRecording();
      }));
}

/// O fundo de um tema, em movimento.
abstract class Back extends CustomPainter {
  Back(this.play, this.i, this.scene, this.kit) : super(repaint: play.clock);
  final Play play;
  final int i;
  final Scene scene;
  final Kit kit;

  double get t => play.t;
  double get at => play.at;

  Paint shade(Object key, Size z, Gradient g, Rect r) =>
      kit.keep(key, z, () => Paint()..shader = g.createShader(r));

  @override
  bool shouldRepaint(Back old) => true;
}

/// Pintura solta que segue o relógio.
class LivePaint extends StatelessWidget {
  const LivePaint(this.draw, {super.key, this.size = Size.infinite, this.child});
  final void Function(Canvas canvas, Size size, Play play) draw;
  final Size size;
  final Widget? child;
  @override
  Widget build(BuildContext context) {
    final play = Stage.of(context);
    return RepaintBoundary(child: CustomPaint(size: size, painter: _LivePainter(play, draw), child: child));
  }
}

class _LivePainter extends CustomPainter {
  _LivePainter(this.play, this.draw) : super(repaint: play.clock);
  final Play play;
  final void Function(Canvas, Size, Play) draw;
  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size, play);
  @override
  bool shouldRepaint(_LivePainter old) => true;
}

// ---- Três dimensões ----

/// Uma câmera a [distance] do centro, olhando para ele.
Matrix4 camera(double distance) => Matrix4.identity()..setEntry(3, 2, -1 / distance);

/// Uma caixa de três medidas, com cada lado pintado por [face]. Os lados de
/// trás não aparecem; numa caixa, isso basta para nada ficar trocado.
/// [face] recebe o lado (0 frente, 1 direita, 2 trás, 3 esquerda, 4 topo,
/// 5 fundo), a medida dele e quanta luz recebe.
void drawBox(Canvas canvas, Matrix4 view, Size front, double depth,
    void Function(Canvas canvas, int side, Rect r, double light) face) {
  final w = front.width, h = front.height;
  for (var side = 0; side < 6; side++) {
    final m = view.clone();
    final double fw, fh;
    if (side < 4) {
      m.rotateY(side * pi / 2);
      fw = side.isEven ? w : depth;
      fh = h;
      m.translateByDouble(0, 0, (side.isEven ? depth : w) / 2, 1);
    } else {
      m.rotateX(side == 4 ? pi / 2 : -pi / 2);
      fw = w;
      fh = depth;
      m.translateByDouble(0, 0, h / 2, 1);
    }
    final r = Rect.fromCenter(center: Offset.zero, width: fw, height: fh);
    final a = MatrixUtils.transformPoint(m, r.topLeft);
    final b = MatrixUtils.transformPoint(m, r.topRight) - a;
    final c = MatrixUtils.transformPoint(m, r.bottomLeft) - a;
    if (b.dx * c.dy - b.dy * c.dx <= .5) continue;
    canvas
      ..save()
      ..transform(m.storage);
    face(canvas, side, r, m.getNormalMatrix().entry(2, 2).abs().clamp(0, 1).toDouble());
    canvas.restore();
  }
}

/// A capa no retângulo, ou uma cor com a inicial enquanto ela não vem.
void drawCover(Canvas canvas, ui.Image? image, Rect r, {String name = '', Color blank = const Color(0xFF555555), Paint? paint}) {
  if (image != null) {
    final z = Size(image.width.toDouble(), image.height.toDouble());
    final fit = applyBoxFit(BoxFit.cover, z, r.size);
    canvas.drawImageRect(image, Alignment.center.inscribe(fit.source, Offset.zero & z), r,
        paint ?? (Paint()..filterQuality = FilterQuality.medium));
    return;
  }
  canvas.drawRect(r, Paint()..color = blank);
  if (name.isEmpty) return;
  final p = TextPainter(
      text: TextSpan(
          text: name.characters.first.toUpperCase(),
          style: TextStyle(color: Colors.white70, fontSize: r.shortestSide * .5, fontWeight: FontWeight.w800)),
      textDirection: TextDirection.ltr)
    ..layout();
  p.paint(canvas, r.center - Offset(p.width / 2, p.height / 2));
  p.dispose();
}

/// Um ponto do espaço na tela, com a escala que a distância dá.
(Offset, double) project(double x, double y, double z, Offset center, double distance) {
  final s = distance / max(1, distance + z);
  return (center + Offset(x * s, y * s), s);
}

/// As capas de uma tela, no tamanho que couber.
class CoverStrip extends StatelessWidget {
  const CoverStrip(this.works, {super.key, required this.big, required this.small, this.wrap, this.delay = .5, this.from = From.below});
  final List<Work> works;
  final double big;
  final double small;
  final double delay;
  final From from;
  final Widget Function(int i, Widget cover)? wrap;
  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (k, w) in works.take(3).indexed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Enter(from, delay: delay + k * .18, child: () {
                final c = Cover(w.meta, width: works.length == 1 ? big : small, radius: 4);
                return wrap?.call(k, c) ?? c;
              }()),
            ),
        ]),
      );
}

/// Mantém a largura e encolhe o conteúdo quando falta altura.
class Fit extends StatelessWidget {
  const Fit(this.child, {super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, box) =>
          FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: box.maxWidth, child: child)));
}

/// Sorteio fixo por posição, para enfeites que não podem tremer.
double noise(int a, [int b = 0]) => Random(a * 7919 + b * 104729).nextDouble();

/// O símbolo do serviço, na tela do streaming.
Widget? sceneLogo(Scene s, double size) =>
    s.service == null || s.logo == null ? null : ServiceLogo(s.service!, s.logo, size: size);

Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

/// Um tema: o fundo, que ocupa tudo, e a folha de 400 por 680 por cima dele.
abstract class Look {
  const Look();

  /// A cor dos botões e da barra de cima na tela [i].
  Color ink(int i);
  Back back(Play play, int i, Scene scene, Kit kit);
  Widget sheet(Scene s, int i, int total, int year);
}
