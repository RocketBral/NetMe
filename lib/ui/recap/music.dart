import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';

/// A música do tema, em volta contínua. Se o som falhar, a retrospectiva segue muda.
class RecapMusic with WidgetsBindingObserver {
  RecapMusic(this.name, {required bool on}) : _on = on {
    WidgetsBinding.instance.addObserver(this);
    if (_on) unawaited(_start());
  }

  /// O arquivo em assets/recap, sem a extensão.
  final String name;
  static const _full = 72.0;
  Player? _player;

  @visibleForTesting
  Player? get player => _player;
  Timer? _fade;
  double _volume = 0;
  bool _on;
  bool _away = false;
  bool _closed = false;

  set on(bool v) {
    _on = v;
    if (v && _player == null) {
      unawaited(_start());
    } else {
      _follow();
    }
  }

  Future<void> _start() async {
    // Nos testes de tela não há motor de som.
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      MediaKit.ensureInitialized();
      final p = _player = Player(configuration: const PlayerConfiguration(title: 'NetMe'));
      await p.setVolume(0);
      await p.setPlaylistMode(PlaylistMode.single);
      if (_closed) return;
      await p.open(Media('asset:///assets/recap/$name.ogg'), play: false);
      _follow();
    } on Object catch (e) {
      debugPrint('Música da retrospectiva: $e');
    }
  }

  /// Leva o volume até onde deve estar, aos poucos, e só então pausa.
  void _follow() {
    final p = _player;
    if (p == null || _closed) return;
    final want = _on && !_away ? _full : 0.0;
    if (want > 0) unawaited(p.play());
    _fade?.cancel();
    _fade = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      final step = want > 0 ? 4.0 : 12.0;
      _volume = _volume < want ? min(want, _volume + step) : max(want, _volume - step);
      unawaited(p.setVolume(_volume));
      if (_volume != want) return;
      timer.cancel();
      if (want == 0) unawaited(p.pause());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away = state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
    if (away == _away) return;
    _away = away;
    if (away) {
      // Com o app fora da tela, o relógio pode parar: silencia já.
      _fade?.cancel();
      _volume = 0;
      final p = _player;
      if (p != null) unawaited(p.pause());
    } else {
      _follow();
    }
  }

  void dispose() {
    _closed = true;
    _fade?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    final p = _player;
    if (p != null) unawaited(p.dispose());
  }
}
