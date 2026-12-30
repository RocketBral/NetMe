import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/player_prefs.dart';
import 'player_page.dart';
import 'seek_bar.dart';

/// O quadro debaixo do mouse, na barra de reprodução.
///
/// Um segundo motor, parado e sem som, anda pelo mesmo arquivo: o vídeo que está
/// tocando não é interrompido.
class FramePeek {
  FramePeek(this._decoder);
  final Decoder _decoder;
  late final _player = Player();
  late final view = VideoController(_player,
      configuration: VideoControllerConfiguration(hwdec: _decoder.mpv));
  NativePlayer get _mpv => _player.platform as NativePlayer;

  /// Já há uma imagem deste vídeo para mostrar.
  final ready = ValueNotifier(false);
  String? _path;
  Duration? _want;
  bool _busy = false;
  bool _closed = false;

  void show(String path, Duration at) {
    _want = at;
    if (path != _path) {
      _path = path;
      ready.value = false;
    }
    if (!_busy) unawaited(_run());
  }

  Future<void> _run() async {
    _busy = true;
    String? open;
    Duration? shown, rough;
    var cost = 0;
    if (ready.value) open = _path;
    try {
      while (!_closed && (_want != shown || open != _path)) {
        if (open != _path) {
          open = _path;
          shown = null;
          for (final (k, v) in [('aid', 'no'), ('sid', 'no'), ('sub-auto', 'no'), ('ao', 'null')]) {
            await _mpv.setProperty(k, v);
          }
          await _player.open(Media(open!), play: false);
          if (!await _until(() async =>
              (double.tryParse(await _mpv.getProperty('duration')) ?? 0) > 0)) {
            return;
          }
        }
        final to = _want!;
        // Vídeo pesado: quadros próximos enquanto o mouse anda, o exato quando ele para.
        final exact = cost < 250 || to == rough;
        final clock = Stopwatch()..start();
        await _mpv.command([
          'seek',
          (to.inMilliseconds / 1000).toStringAsFixed(3),
          exact ? 'absolute+exact' : 'absolute+keyframes',
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await _until(() async => await _mpv.getProperty('seeking') != 'yes');
        if (exact) {
          cost = clock.elapsedMilliseconds;
          shown = to;
        } else {
          rough = to;
        }
        if (!_closed && open == _path) ready.value = true;
      }
    } finally {
      _busy = false;
    }
  }

  Future<bool> _until(Future<bool> Function() ok) async {
    for (final clock = Stopwatch()..start(); !_closed && clock.elapsedMilliseconds < 4000;) {
      if (await ok()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return false;
  }

  Future<void> close() async {
    _closed = true;
    await _player.dispose();
  }
}

/// A janelinha com o quadro e o tempo.
class FrameCard extends StatefulWidget {
  const FrameCard(this.peek, this.path, this.at, {super.key});
  final FramePeek peek;
  final String path;
  final Duration at;

  static const width = 208.0;

  @override
  State<FrameCard> createState() => _FrameCardState();
}

class _FrameCardState extends State<FrameCard> {
  @override
  void initState() {
    super.initState();
    widget.peek.show(widget.path, widget.at);
  }

  @override
  void didUpdateWidget(FrameCard old) {
    super.didUpdateWidget(old);
    if (old.at != widget.at || old.path != widget.path) widget.peek.show(widget.path, widget.at);
  }

  @override
  Widget build(BuildContext context) => Container(
        width: FrameCard.width,
        height: FrameCard.width * 9 / 16,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(6)),
        foregroundDecoration: BoxDecoration(
            border: Border.all(color: Colors.white), borderRadius: BorderRadius.circular(6)),
        child: Stack(fit: StackFit.expand, children: [
          ValueListenableBuilder(
            valueListenable: widget.peek.ready,
            builder: (_, ready, _) => Opacity(
                opacity: ready ? 1 : 0,
                child: VideoPicture(widget.peek.view, VideoFit.ajustar)),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration:
                  BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
              child: Text(clock(widget.at),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()])),
            ),
          ),
        ]),
      );
}
