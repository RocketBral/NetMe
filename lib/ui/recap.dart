import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/lang.dart';
import '../core/library.dart';
import '../core/models.dart';
import '../core/stats.dart';
import 'common.dart';

/// Cinco estilos que se repetem a cada cinco anos.
enum RecapStyle {
  cinema('Sessão de cinema'),
  fliperama('Fliperama'),
  jornal('Primeira página'),
  cosmos('Constelação'),
  album('Álbum de fotos');

  const RecapStyle(this._label);
  final String _label;
  String get label => tr(_label);
  static RecapStyle of(int year) => values[(year - 2026) % 5];
}

/// Uma tela da retrospectiva, sem saber como será desenhada.
class Beat {
  const Beat(this.kicker, this.big, this.body, {this.works = const [], this.rows = const []});
  final String kicker;
  final String big;
  final String body;
  final List<Work> works;
  final List<(String, String)> rows;
}

List<Beat> recapBeats(int year, Stats s) {
  if (s.isEmpty) return const [];
  final top = s.byTime.first;
  final fav = s.favorites;
  final rep = s.repeated;
  final days = s.minutes / 1440;
  final busiest = s.weekdays.indexOf(s.weekdays.reduce(max));
  final (bigDay, bigMinutes) = s.biggestDay!;
  final cat = s.byCategory.entries.reduce((a, b) => b.value > a.value ? b : a);
  final movies = s.movies == 1 ? tr('1 filme') : tr('{0} filmes', [s.movies]);
  final episodes = s.episodes == 1 ? tr('1 episódio') : tr('{0} episódios', [s.episodes]);
  return [
    Beat(tr('Retrospectiva'), '$year', tr('Tudo que você assistiu, em poucos minutos.')),
    Beat(
        tr('Tempo de tela'),
        formatMinutes(s.minutes),
        [
          tr('{0} e {1}.', [movies, episodes]),
          if (days >= 1) tr('São {0} dias inteiros.', [formatDecimal(days, 1)]),
        ].join(' ')),
    Beat(tr('Dono do seu ano'), top.title.meta.title, tr('{0} só nesse título.', [formatMinutes(top.minutes)]),
        works: [top.title]),
    if (s.byTime.length > 1)
      Beat(tr('Mais tempo com você'), tr('Top {0}', [min(5, s.byTime.length)]), '',
          rows: [for (final x in s.byTime.take(5)) (x.title.meta.title, formatMinutes(x.minutes))]),
    if (fav.isNotEmpty)
      Beat(
          tr('Seu favorito'),
          fav.first.title.meta.title,
          [
            if (fav.first.score != null) tr('Nota {0}', [fav.first.score!.round()]),
            ?fav.first.bestSeal?.label,
          ].join(', '),
          works: [for (final x in fav.take(3)) x.title]),
    if (rep.isNotEmpty)
      Beat(tr('Valeu repetir'), rep.first.title.meta.title,
          rep.first.rewatches == 1
              ? tr('Você voltou 1 vez.')
              : tr('Você voltou {0} vezes.', [rep.first.rewatches]),
          works: [rep.first.title]),
    Beat(tr('Seu jeito de assistir'), 
        // 1º de janeiro de 2024 foi uma segunda-feira.
        toBeginningOfSentenceCase(
            dateIn('EEEE').format(DateTime(2024, 1, 1 + busiest)), Lang.now.locale),
        tr('É o seu dia de sofá.'),
        rows: [
          (tr('Maior maratona'), '${dayFormat.format(bigDay)}, ${formatMinutes(bigMinutes)}'),
          (tr('Maior sequência'), s.longestStreak == 1 ? tr('1 dia') : tr('{0} dias', [s.longestStreak])),
          (tr('Categoria do ano'), cat.key.label),
          (tr('Títulos diferentes'), '${s.byTime.length}'),
        ]),
    Beat(tr('Fim'), tr('Até {0}', [year + 1]), tr('Que venham boas histórias.'),
        works: [for (final x in s.byTime.take(3)) x.title]),
  ];
}

class RecapPage extends StatefulWidget {
  const RecapPage(this.year, {super.key, this.style});
  final int year;
  final RecapStyle? style;
  @override
  State<RecapPage> createState() => _RecapPageState();
}

class _RecapPageState extends State<RecapPage> {
  int _i = 0;

  @override
  Widget build(BuildContext context) {
    final style = widget.style ?? RecapStyle.of(widget.year);
    final beats = recapBeats(
        widget.year,
        Stats.of(context.read<Library>().titles,
            Period.of(PeriodKind.ano, DateTime(widget.year))));
    void go(int d) {
      final n = _i + d;
      if (n >= beats.length) {
        Navigator.pop(context);
      } else if (n >= 0) {
        setState(() => _i = n);
      }
    }

    if (beats.isEmpty) {
      return Scaffold(
          appBar: AppBar(),
          body: EmptyState(Icons.auto_awesome, tr('Sem registros em {0}', [widget.year]),
              tr('A retrospectiva usa só o que tem data.')));
    }
    final light = style == RecapStyle.jornal || style == RecapStyle.album;
    final ink = light ? Colors.black87 : Colors.white;
    final still = MediaQuery.disableAnimationsOf(context);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => go(1),
        const SingleActivator(LogicalKeyboardKey.space): () => go(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => go(-1),
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: LayoutBuilder(
            builder: (context, box) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => go(d.localPosition.dx < box.maxWidth * .3 ? -1 : 1),
              onHorizontalDragEnd: (d) => go((d.primaryVelocity ?? 0) > 0 ? -1 : 1),
              child: Stack(fit: StackFit.expand, children: [
                CustomPaint(painter: _Backdrop(style)),
                SafeArea(
                  child: Column(children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 4, 0),
                      child: Row(children: [
                        for (var k = 0; k < beats.length; k++)
                          Expanded(
                            child: Container(
                                height: 3,
                                margin: const EdgeInsets.only(right: 4),
                                color: ink.withValues(alpha: k <= _i ? .9 : .25)),
                          ),
                        IconButton(
                            tooltip: tr('Fechar'),
                            color: ink,
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(context)),
                      ]),
                    ),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: Duration(milliseconds: still ? 0 : 350),
                        // Tela de tamanho fixo que encolhe ou cresce junto com a janela.
                        child: FittedBox(
                          key: ValueKey(_i),
                          child: SizedBox(
                            width: 400,
                            height: 680,
                            child: DefaultTextStyle(
                              style: TextStyle(color: ink, fontSize: 18, height: 1.35),
                              child: switch (style) {
                                RecapStyle.cinema => _Cinema(beats[_i], widget.year, _i),
                                RecapStyle.fliperama => _Arcade(beats[_i]),
                                RecapStyle.jornal => _Newspaper(beats[_i], widget.year, _i),
                                RecapStyle.cosmos => _Cosmos(beats[_i]),
                                RecapStyle.album => _Album(beats[_i], _i),
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reduz o texto grande quando o título é comprido.
double _fit(String s, double large) => switch (s.length) {
      <= 8 => large,
      <= 16 => large * .72,
      <= 30 => large * .52,
      _ => large * .4,
    };

class _Backdrop extends CustomPainter {
  const _Backdrop(this.style);
  final RecapStyle style;

  @override
  void paint(Canvas canvas, Size z) {
    final all = Offset.zero & z;
    switch (style) {
      case RecapStyle.cinema:
        canvas.drawRect(all, Paint()..color = const Color(0xFF3B0710));
        const fold = 46.0;
        for (var x = 0.0; x < z.width; x += fold) {
          final r = Rect.fromLTWH(x, 0, fold, z.height);
          canvas.drawRect(
              r,
              Paint()
                ..shader = const LinearGradient(
                        colors: [Color(0xFF7D1020), Color(0xFF54091A), Color(0xFF2A040C)])
                    .createShader(r));
        }
      case RecapStyle.fliperama:
        canvas.drawRect(all, Paint()..color = const Color(0xFF07060F));
        final horizon = z.height * .72;
        final line = Paint()
          ..color = const Color(0xFF00C2D1).withValues(alpha: .4)
          ..strokeWidth = 1.2;
        for (var i = -14; i <= 14; i++) {
          canvas.drawLine(Offset(z.width / 2 + i * z.width / 40, horizon),
              Offset(z.width / 2 + i * z.width / 5, z.height), line);
        }
        for (var i = 0; i < 10; i++) {
          final y = horizon + (z.height - horizon) * pow(i / 9, 2);
          canvas.drawLine(Offset(0, y), Offset(z.width, y), line);
        }
      case RecapStyle.jornal:
        canvas.drawRect(all, Paint()..color = const Color(0xFFEDE8DC));
      case RecapStyle.cosmos:
        canvas.drawRect(all, Paint()..color = const Color(0xFF0A1330));
        final rnd = Random(7);
        final star = Paint();
        for (var i = 0; i < 260; i++) {
          star.color = Colors.white.withValues(alpha: .15 + rnd.nextDouble() * .65);
          canvas.drawCircle(Offset(rnd.nextDouble() * z.width, rnd.nextDouble() * z.height),
              .5 + rnd.nextDouble() * 1.2, star);
        }
      case RecapStyle.album:
        canvas.drawRect(all, Paint()..color = const Color(0xFFCFE0D8));
        final dot = Paint()..color = const Color(0xFFB4CCC1);
        for (var y = 14.0; y < z.height; y += 28) {
          for (var x = 14.0; x < z.width; x += 28) {
            canvas.drawCircle(Offset(x, y), 1.6, dot);
          }
        }
    }
  }

  @override
  bool shouldRepaint(_Backdrop old) => old.style != style;
}

// ---- 1. Cinema: ingresso sobre a cortina ----

class _Cinema extends StatelessWidget {
  const _Cinema(this.b, this.year, this.i);
  final Beat b;
  final int year;
  final int i;
  static const _ink = Color(0xFF2A0A0F);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(20),
        child: ClipPath(
          clipper: const _Ticket(),
          child: Container(
            color: const Color(0xFFF7E6BE),
            padding: const EdgeInsets.fromLTRB(28, 26, 28, 24),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: _ink),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(b.kicker,
                    style: const TextStyle(fontSize: 20, color: Color(0xFFA3192E), fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(b.big,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: 'Impact',
                        fontFamilyFallback: const ['sans-serif-condensed'],
                        // A Impact já é pesada; mais que isso o Windows engrossa à força.
                        fontWeight: Platform.isWindows ? FontWeight.w400 : FontWeight.w900,
                        fontSize: _fit(b.big, 108),
                        height: 1)),
                const SizedBox(height: 14),
                if (b.body.isNotEmpty) Text(b.body, style: const TextStyle(fontSize: 20)),
                Expanded(child: Center(child: _content(context))),
                Row(children: [
                  for (var k = 0; k < 24; k++)
                    Expanded(
                        child: Container(
                            height: 2, margin: const EdgeInsets.symmetric(horizontal: 3), color: _ink)),
                ]),
                const SizedBox(height: 12),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text(tr('Sala {0}', [year]), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(tr('Poltrona {0}{1}', [String.fromCharCode(65 + i), i + 1])),
                ]),
              ]),
            ),
          ),
        ),
      );

  Widget _content(BuildContext context) => b.rows.isNotEmpty
      ? Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (l, v) in b.rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(children: [
                Expanded(child: Text(l, maxLines: 1, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 10),
                Text(v, style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
        ])
      : _Covers(b.works, big: 170, small: 90);
}

class _Ticket extends CustomClipper<Path> {
  const _Ticket();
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
  bool shouldReclip(_Ticket old) => false;
}

class _Covers extends StatelessWidget {
  const _Covers(this.works, {required this.big, required this.small});
  final List<Work> works;
  final double big;
  final double small;
  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final w in works)
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Cover(w.meta, width: works.length == 1 ? big : small, radius: 4)),
      ]);
}

// ---- 2. Fliperama: placar de recordes ----

class _Arcade extends StatelessWidget {
  const _Arcade(this.b);
  final Beat b;
  static const _pink = Color(0xFFFF4FA3);
  static const _cyan = Color(0xFF5CF2FF);
  static const _mono = TextStyle(fontFamily: 'Consolas', fontFamilyFallback: ['monospace']);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(28),
        child: DefaultTextStyle.merge(
          style: _mono,
          textAlign: TextAlign.center,
          child: Column(children: [
            const SizedBox(height: 30),
            Text('> ${b.kicker}', style: const TextStyle(color: _cyan, fontSize: 20)),
            const SizedBox(height: 16),
            Text(b.big,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: _fit(b.big, 88),
                    height: 1.05,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    shadows: const [
                      Shadow(color: _pink, blurRadius: 18),
                      Shadow(color: _pink, blurRadius: 4),
                    ])),
            const SizedBox(height: 18),
            Text(b.body),
            Expanded(
              child: Center(
                child: b.rows.isEmpty
                    ? _Covers(b.works, big: 180, small: 100)
                    : Column(mainAxisSize: MainAxisSize.min, children: [
                        for (final (k, (l, v)) in b.rows.indexed)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(children: [
                              Text('${k + 1} ', style: const TextStyle(color: _pink)),
                              Expanded(
                                  child: Text(l,
                                      textAlign: TextAlign.left,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis)),
                              const SizedBox(width: 8),
                              Text(v, style: const TextStyle(color: _cyan)),
                            ]),
                          ),
                      ]),
              ),
            ),
          ]),
        ),
      );
}

// ---- 3. Jornal: manchete ----

class _Newspaper extends StatelessWidget {
  const _Newspaper(this.b, this.year, this.i);
  final Beat b;
  final int year;
  final int i;
  static const _rule = Divider(color: Colors.black87, thickness: 1, height: 9);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(22),
        child: DefaultTextStyle.merge(
          style: const TextStyle(fontFamily: 'Georgia', fontFamilyFallback: ['serif']),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('O Espectador',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 42, fontWeight: FontWeight.w700, height: 1.1)),
            _rule,
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(tr('Edição de {0}', [year]), style: const TextStyle(fontSize: 13)),
              Text(tr('Página {0}', [i + 1]), style: const TextStyle(fontSize: 13)),
            ]),
            _rule,
            const SizedBox(height: 14),
            Text(b.kicker, style: const TextStyle(fontStyle: FontStyle.italic)),
            Text(b.big,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: _fit(b.big, 84), fontWeight: FontWeight.w700, height: 1.05)),
            const SizedBox(height: 10),
            if (b.body.isNotEmpty) Text(b.body),
            const SizedBox(height: 14),
            Expanded(
              child: b.rows.isEmpty
                  ? Align(
                      alignment: Alignment.topLeft,
                      child: ColorFiltered(
                          colorFilter: const ColorFilter.matrix([
                            .3, .59, .11, 0, 8, .3, .59, .11, 0, 6, .3, .59, .11, 0, 0, 0, 0, 0, 1, 0, //
                          ]),
                          child: _Covers(b.works, big: 200, small: 108)))
                  : Column(children: [
                      for (final (l, v) in b.rows) ...[
                        _rule,
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(children: [
                            Expanded(child: Text(l, maxLines: 1, overflow: TextOverflow.ellipsis)),
                            const SizedBox(width: 10),
                            Text(v, style: const TextStyle(fontWeight: FontWeight.w700)),
                          ]),
                        ),
                      ],
                      _rule,
                    ]),
            ),
          ]),
        ),
      );
}

// ---- 4. Cosmos: títulos em órbita ----

class _Cosmos extends StatelessWidget {
  const _Cosmos(this.b);
  final Beat b;
  static const _gold = Color(0xFFFFD98A);

  @override
  Widget build(BuildContext context) => Column(children: [
        SizedBox(
          height: 330,
          width: 400,
          child: CustomPaint(
            painter: _Orbits(b.rows.length),
            child: Stack(children: [
              for (final (k, w) in b.works.take(3).indexed)
                Align(
                  alignment: const [Alignment(0, .1), Alignment(-.82, -.55), Alignment(.85, .75)][k],
                  child: SizedBox.square(
                    dimension: k == 0 ? 170 : 84,
                    child: ClipOval(
                        child: OverflowBox(
                            maxHeight: double.infinity,
                            alignment: Alignment.topCenter,
                            child: Cover(w.meta, radius: 0))),
                  ),
                ),
            ]),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30),
            child: DefaultTextStyle.merge(
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w300),
              child: Column(children: [
                Text(b.kicker, style: const TextStyle(color: _gold, fontSize: 18)),
                const SizedBox(height: 4),
                Text(b.big,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: _fit(b.big, 72), fontWeight: FontWeight.w200, height: 1.1)),
                const SizedBox(height: 8),
                if (b.body.isNotEmpty) Text(b.body),
                for (final (l, v) in b.rows)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(children: [
                      const Icon(Icons.star, size: 12, color: _gold),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(l,
                              textAlign: TextAlign.left, maxLines: 1, overflow: TextOverflow.ellipsis)),
                      Text(v, style: const TextStyle(fontSize: 16, color: _gold)),
                    ]),
                  ),
              ]),
            ),
          ),
        ),
      ]);
}

class _Orbits extends CustomPainter {
  const _Orbits(this.stars);

  /// Quantidade de linhas da tela; cada uma vira uma estrela ligada à próxima.
  final int stars;
  @override
  void paint(Canvas canvas, Size z) {
    final c = Offset(z.width / 2, z.height * .53);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white24;
    if (stars == 0) {
      for (final r in [105.0, 145.0, 185.0]) {
        canvas.drawCircle(c, r, ring);
      }
      canvas.drawCircle(c, 26, Paint()..color = _Cosmos._gold);
      return;
    }
    final points = [
      for (var i = 0; i < stars; i++)
        Offset(60 + (z.width - 120) * i / max(1, stars - 1), z.height * (i.isEven ? .62 : .3) + i * 6),
    ];
    for (var i = 1; i < points.length; i++) {
      canvas.drawLine(points[i - 1], points[i], ring);
    }
    for (final (i, p) in points.indexed) {
      canvas.drawCircle(p, 15.0 - i * 2, Paint()..color = _Cosmos._gold);
    }
  }

  @override
  bool shouldRepaint(_Orbits old) => old.stars != stars;
}

// ---- 5. Álbum: fotos coladas ----

class _Album extends StatelessWidget {
  const _Album(this.b, this.i);
  final Beat b;
  final int i;
  static const _hand = TextStyle(
      fontFamily: 'Segoe Print', fontFamilyFallback: ['casual', 'cursive'], color: Color(0xFF25363A));

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: DefaultTextStyle.merge(
          style: _hand,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 12),
            Transform.rotate(
              angle: -.03,
              child: Container(
                  color: const Color(0xFFF6D55C),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  child: Text(b.kicker)),
            ),
            const SizedBox(height: 16),
            Text(b.big,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: _fit(b.big, 74), fontWeight: FontWeight.w700, height: 1.25)),
            if (b.body.isNotEmpty) Text(b.body),
            Expanded(
              child: b.rows.isEmpty
                  ? Stack(children: [
                      for (final (k, w) in b.works.take(3).toList().reversed.indexed)
                        Align(
                            alignment: b.works.length == 1
                                ? Alignment.center
                                : const [Alignment(.9, -.7), Alignment(-.9, -.1), Alignment(.4, .9)][k],
                            child: _Polaroid(w.meta, (k.isEven ? 1 : -1) * .07,
                                b.works.length == 1 ? 170 : 104)),
                    ])
                  : Center(
                      child: Transform.rotate(
                        angle: .015,
                        child: Container(
                          color: const Color(0xFFFFFDF5),
                          padding: const EdgeInsets.all(18),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            for (final (l, v) in b.rows)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 5),
                                child: Row(children: [
                                  Expanded(
                                      child: Text(l,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 15))),
                                  const SizedBox(width: 8),
                                  Text(v,
                                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                                ]),
                              ),
                          ]),
                        ),
                      ),
                    ),
            ),
          ]),
        ),
      );
}

class _Polaroid extends StatelessWidget {
  const _Polaroid(this.meta, this.angle, this.width);
  final Meta meta;
  final double angle;
  final double width;
  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: angle,
        child: Container(
          padding: const EdgeInsets.fromLTRB(9, 9, 9, 28),
          decoration: const BoxDecoration(
              color: Colors.white,
              boxShadow: [BoxShadow(color: Color(0x44000000), blurRadius: 10, offset: Offset(0, 4))]),
          child: Cover(meta, width: width, radius: 0),
        ),
      );
}
