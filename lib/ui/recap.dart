import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/lang.dart';
import '../core/library.dart';
import '../core/recap.dart';
import 'common.dart';
import 'recap/bits.dart';
import 'recap/classics.dart';
import 'recap/eighties.dart';
import 'recap/future.dart';
import 'recap/heroes.dart';
import 'recap/music.dart';
import 'recap/pop.dart';
import 'recap/stage.dart';
import 'recap/television.dart';

/// Os temas, que se revezam um por ano. O nome é também o da música.
enum RecapStyle {
  cinema('Sessão de cinema', CinemaLook()),
  oitenta('Anos 80', EightiesLook()),
  herois('Super-heróis', HeroesLook()),
  tv('TV em preto e branco', TelevisionLook()),
  bits('16 bits', BitsLook()),
  futuro('Futurista', FutureLook()),
  pop('Colagem pop', PopLook()),
  jornal('Primeira página', NewspaperLook()),
  cosmos('Constelação', CosmosLook());

  const RecapStyle(this._label, this.look);
  final String _label;
  final Look look;
  String get label => tr(_label);
  static RecapStyle of(int year) => values[(year - 2026) % values.length];
}

class RecapPage extends StatefulWidget {
  const RecapPage(this.year, {super.key, this.style, this.now, this.start = 0});
  final int year;
  final RecapStyle? style;

  /// Telas prontas, para os testes.
  final List<Scene>? now;
  final int start;
  @override
  State<RecapPage> createState() => _RecapPageState();
}

class _RecapPageState extends State<RecapPage> with SingleTickerProviderStateMixin {
  late final _style = widget.style ?? RecapStyle.of(widget.year);
  late final _lib = context.read<Library>();
  late final _scenes = widget.now ?? recapScenes(_lib.titles, widget.year);
  late final RecapMusic? _music =
      _scenes.isEmpty ? null : RecapMusic(_style.name, on: _sound);
  late final Ticker _ticker = createTicker(_tick);
  late bool _sound = _lib.store.local('recapSound') != '0';

  final _clock = ValueNotifier(0.0);
  final _kit = Kit();
  Duration _last = Duration.zero;
  double _since = 0;
  late int _i = widget.start;
  bool _paused = false;
  bool _held = false;
  bool _still = false;

  @override
  void initState() {
    super.initState();
    if (_scenes.isNotEmpty) {
      _music;
      _ticker.start();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _music?.dispose();
    _clock.dispose();
    super.dispose();
  }

  /// Tempo de ler a tela, em segundos.
  double get _length {
    final s = _scenes[_i];
    return 7.5 + s.line.length * .035 + s.rows.length * .6;
  }

  void _tick(Duration now) {
    // Um engasgo longo não pode pular uma tela inteira.
    final step = min(.1, (now - _last).inMicroseconds / 1e6);
    _last = now;
    if (_paused || _held || _still) return;
    _clock.value += step;
    if (_clock.value - _since >= _length && _i < _scenes.length - 1) _go(1);
  }

  void _go(int d) {
    final n = _i + d;
    if (n >= _scenes.length) {
      Navigator.pop(context);
    } else if (n >= 0) {
      setState(() {
        _i = n;
        _since = _clock.value;
      });
    }
  }

  void _pause() => setState(() => _paused = !_paused);

  void _mute() {
    setState(() => _sound = !_sound);
    _music?.on = _sound;
    _lib.store.setLocal('recapSound', _sound ? '1' : '0');
  }

  @override
  Widget build(BuildContext context) {
    if (_scenes.isEmpty) {
      return Scaffold(
          appBar: AppBar(),
          body: EmptyState(Icons.auto_awesome, tr('Sem registros em {0}', [widget.year]),
              tr('A retrospectiva usa só o que tem data.')));
    }
    final look = _style.look, ink = look.ink(_i);
    // Os botões ficam sobre desenhos em movimento: levam um fundo que contrasta.
    final light = ink.computeLuminance() > .5;
    final button = IconButton.styleFrom(
        foregroundColor: ink,
        backgroundColor: light ? Colors.black38 : Colors.white60,
        minimumSize: const Size.square(36),
        padding: EdgeInsets.zero);
    final play = _still ? const Play.still() : Play(_clock, _since);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.space): _pause,
        const SingleActivator(LogicalKeyboardKey.keyM): _mute,
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context),
      },
      child: Focus(
        autofocus: true,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: light ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
          child: Scaffold(
            body: LayoutBuilder(
              builder: (context, box) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => _go(d.localPosition.dx < box.maxWidth * .3 ? -1 : 1),
                onHorizontalDragEnd: (d) => _go((d.primaryVelocity ?? 0) > 0 ? -1 : 1),
                // Segurar congela a tela, para ler com calma.
                onLongPressStart: (_) => _held = true,
                onLongPressEnd: (_) => _held = false,
                onLongPressCancel: () => _held = false,
                child: Stack(fit: StackFit.expand, children: [
                  RepaintBoundary(child: CustomPaint(painter: look.back(play, _i, _scenes[_i], _kit))),
                  SafeArea(
                    child: Column(children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                        child: _Steps(play, _i, _scenes.length, _length, ink),
                      ),
                      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                        if (!_still)
                          IconButton(
                              tooltip: _paused ? tr('Continuar') : tr('Pausar'),
                              style: button,
                              icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
                              onPressed: _pause),
                        IconButton(
                            tooltip: _sound ? tr('Tirar o som') : tr('Ligar o som'),
                            style: button,
                            icon: Icon(_sound ? Icons.volume_up : Icons.volume_off),
                            onPressed: _mute),
                        IconButton(
                            tooltip: tr('Fechar'),
                            style: button,
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(context)),
                        const SizedBox(width: 4),
                      ]),
                      Expanded(
                        child: ClipRect(
                          child: AnimatedSwitcher(
                            duration: Duration(milliseconds: _still ? 0 : 260),
                            child: Stage(play,
                                key: ValueKey(_i),
                                child: _Sheet(_style, _scenes, _i, widget.year)),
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
      ),
    );
  }
}

/// Um traço por tela; o da vez enche com o tempo.
class _Steps extends StatelessWidget {
  const _Steps(this.play, this.i, this.total, this.length, this.ink);
  final Play play;
  final int i;
  final int total;
  final double length;
  final Color ink;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 3,
        child: Row(children: [
          for (var k = 0; k < total; k++)
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                color: k < i ? ink : (ink.computeLuminance() > .5 ? Colors.black38 : Colors.white60),
                child: k == i
                    ? ListenableBuilder(
                        listenable: play.clock,
                        builder: (_, _) => FractionallySizedBox(
                            alignment: AlignmentDirectional.centerStart,
                            widthFactor: (play.at / length).clamp(0, 1),
                            child: ColoredBox(color: ink)))
                    : null,
              ),
            ),
        ]),
      );
}

/// Uma tela parada, em miniatura, com o fundo dela.
class RecapFace extends StatelessWidget {
  const RecapFace(this.style, this.scenes, this.i, this.year, {super.key, this.play = const Play.still()});
  final RecapStyle style;
  final List<Scene> scenes;
  final int i;
  final int year;
  final Play play;
  @override
  Widget build(BuildContext context) => Stage(play,
      child: CustomPaint(
          painter: style.look.back(play, i, scenes[i], Kit()), child: _Sheet(style, scenes, i, year)));
}

/// O conteúdo de uma tela, no desenho do tema.
class _Sheet extends StatelessWidget {
  const _Sheet(this.style, this.scenes, this.i, this.year);
  final RecapStyle style;
  final List<Scene> scenes;
  final int i;
  final int year;
  @override
  Widget build(BuildContext context) => FittedBox(
        child: SizedBox(
          width: 400,
          height: 680,
          // A folha tem tamanho fixo: a letra grande do aparelho cresce só até caber.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.15,
            child: DefaultTextStyle(
              style: TextStyle(
                  color: style.look.ink(i),
                  fontSize: 18,
                  height: 1.35,
                  fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily),
              child: style.look.sheet(scenes[i], i, scenes.length, year),
            ),
          ),
        ),
      );
}
