import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import '../../core/sound.dart';

/// O som que está tocando, para o efeito Espectro.
///
/// Um segundo motor, mudo, decodifica trechos curtos um pouco antes de tocarem. O som
/// que você ouve não passa por aqui.
class SoundReader {
  SoundReader(this.folder);

  /// Pasta temporária dos trechos.
  final Future<String> Function() folder;

  static const _length = 30; // segundos de cada trecho
  final _parts = <int, Uint8List>{};
  List<double> _peaks = const [];
  Player? _player;
  String _path = '';
  int _track = 0;
  int _turn = 0;
  bool _busy = false;
  bool _closed = false;

  // Entre um aviso e outro do motor, a posição segue o relógio.
  double _at = 0;
  double _speed = 1;
  bool _playing = false;
  final _since = Stopwatch()..start();
  final _changed = Stopwatch()..start();

  // Sem aviso por um tempo, o vídeo está parado (depois de um pulo, por exemplo): espera.
  double get _now =>
      _at + (_playing ? min(.3, _since.elapsedMicroseconds / 1e6) * _speed : 0);

  @visibleForTesting
  Set<int> get ready => {for (final e in _parts.entries) if (e.value.isNotEmpty) e.key};

  void sync(String path, int track, Duration at, Duration total, bool playing, double speed) {
    if (_closed) return;
    if (path != _path || track != _track) {
      _path = path;
      _track = track;
      _turn++;
      _parts.clear();
      _peaks = const [];
    }
    final seconds = at.inMilliseconds / 1000, off = seconds - _now;
    _at = playing && _playing && off.abs() < .2 ? _now + off * .2 : seconds;
    _since.reset();
    _speed = speed;
    if (playing != _playing) {
      _playing = playing;
      _changed.reset();
    }
    final part = seconds ~/ _length;
    _parts.removeWhere((k, _) => k < part - 1 || k > part + 1);
    if (!_parts.containsKey(part)) {
      _load(part);
    } else if (seconds % _length > _length / 3 &&
        (part + 1) * _length < total.inSeconds &&
        !_parts.containsKey(part + 1)) {
      _load(part + 1);
    }
  }

  /// Força do som agora, de 0 a 1. [x] vai dos graves (0) aos agudos (1).
  double level(double x) {
    // Na pausa, as barras baixam sem pressa.
    final ms = _changed.elapsedMilliseconds;
    return at(_now, x) * (_playing ? min(1, ms / 250) : max(0, 1 - ms / 500));
  }

  /// O mesmo, num segundo qualquer do vídeo.
  double at(double second, double x) {
    final part = _parts[second ~/ _length];
    if (part == null || part.isEmpty) return 0;
    final t = second % _length * SoundScan.frames, b = x * (SoundScan.bands - 1);
    final t0 = t.floor(), b0 = b.floor();
    double cell(int t, int b) {
      final i = t * SoundScan.bands + min<int>(b, SoundScan.bands - 1);
      return i < part.length ? part[i] / 255 : 0;
    }

    double row(int t) => cell(t, b0) + (cell(t, b0 + 1) - cell(t, b0)) * (b - b0);
    return row(t0) + (row(t0 + 1) - row(t0)) * (t - t0);
  }

  Future<void> _load(int part) async {
    if (_busy) return;
    _busy = true;
    final turn = _turn;
    var got = (Uint8List(0), _peaks);
    try {
      final file = await _decode(_path, _track, part);
      if (file != null) got = await compute(SoundScan.file, (file, _peaks));
    } on Exception catch (e) {
      debugPrint('som: $e');
    }
    _busy = false;
    if (_closed || turn != _turn) return;
    // Um trecho que não abriu fica vazio, para não tentar de novo sem parar.
    _parts[part] = got.$1;
    _peaks = got.$2;
  }

  Future<String?> _decode(String path, int track, int part) async {
    final dir = await Directory(await folder()).create(recursive: true);
    if (_closed) return null;
    final out = File('${dir.path}${Platform.pathSeparator}trecho-${identityHashCode(this)}.pcm');
    final player = _player ??= Player();
    final mpv = player.platform as NativePlayer;
    for (final (k, v) in [
      ('ao', 'pcm'),
      ('ao-pcm-file', out.path),
      ('ao-pcm-waveheader', 'no'),
      ('audio-format', 's16'),
      ('audio-channels', 'mono'),
      ('audio-samplerate', '${SoundScan.rate}'),
      ('sub-auto', 'no'),
      ('sid', 'no'),
      ('aid', '$track'),
    ]) {
      await mpv.setProperty(k, v);
    }
    final from = Duration(seconds: part * _length);
    await player.open(
        Media(path, start: from, end: from + const Duration(seconds: _length)));
    final limit = DateTime.now().add(const Duration(seconds: 20));
    var done = false;
    while (!done && !_closed && DateTime.now().isBefore(limit)) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      if (_closed) break;
      done = await mpv.getProperty('eof-reached') == 'yes';
    }
    if (_closed) return null;
    // Parar fecha o arquivo.
    await player.stop();
    for (var i = 0; i < 50 && !_closed; i++) {
      if ((await mpv.getProperty('current-ao')).isEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    return done && !_closed && out.existsSync() ? out.path : null;
  }

  Future<void> close() async {
    _closed = true;
    _parts.clear();
    await _player?.dispose();
    try {
      final f = File('${await folder()}${Platform.pathSeparator}trecho-${identityHashCode(this)}.pcm');
      if (f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // Fica na pasta temporária, que o aparelho limpa.
    }
  }
}
