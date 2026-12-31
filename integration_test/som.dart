import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netme/core/player_prefs.dart';
import 'package:netme/core/videos.dart';
import 'package:netme/ui/player/player_page.dart';
import 'package:netme/ui/player/seek_bar.dart';
import 'package:netme/ui/player/sound_reader.dart';

/// Os efeitos da barra com vídeos de verdade. Em `som-aac.mp4` e na segunda trilha de
/// `som-ac3.mkv` há um apito de 1000 Hz aos 10 e aos 40 segundos, e silêncio no resto.
Future<void> checkEffects(
  WidgetTester tester,
  String folder, {
  required PlayerPageState Function() state,
  required Future<void> Function(VideoFile) open,
  required Future<void> Function() close,
  required Future<void> Function(int ms) wait,
  required Future<void> Function(String name) shot,
}) async {
  const whistle = 15 / 23; // faixa do apito
  VideoFile file(String n) => VideoFile('$folder/$n', 1, 1);
  SoundReader sound() => state().sound!;
  var finger = 800;
  Future<void> bar() async {
    if (find.byType(SeekBar).evaluate().isNotEmpty) return;
    // Clicar com o mouse pausaria; o toque só mostra os botões.
    await tester.tapAt(const Offset(200, 200), pointer: finger++);
    await wait(300);
    await tester.pump();
  }

  /// Espera com a barra na tela: escondida, ela não lê o som.
  Future<void> watching(bool Function() ok, String what) async {
    final end = DateTime.now().add(const Duration(seconds: 25));
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('Demorou demais: $what, ${sound().ready}');
      await bar();
      await wait(50);
      await tester.pump();
    }
  }


  /// Quando o apito começa e termina, procurando em volta de [near].
  (double, double) heard(double near) {
    final on = [
      for (var t = near - 3; t < near + 3; t += .02)
        if (sound().at(t, whistle) > .5) t,
    ];
    return on.isEmpty ? (-1, -1) : (on.first, on.last);
  }

  for (final (name, track) in [('som-aac.mp4', 0), ('som-ac3.mkv', 1)]) {
    await open(file(name));
    final s = state();
    await s.chooseAudio(s.tracks.where((t) => t.type == 'audio').elementAt(track));
    final clock = Stopwatch()..start();
    await s.setPrefs(s.prefs.copyWith(bar: BarEffect.espectro, barColor: 0xFFFF1A24));
    await bar();
    await watching(() => state().sound?.ready.contains(0) ?? false, 'primeiro trecho de $name');
    final first = clock.elapsedMilliseconds, a = heard(10);
    await bar();
    clock.reset();
    await s.player.seek(const Duration(seconds: 38));
    await watching(() => sound().ready.contains(1), 'segundo trecho de $name');
    final b = heard(40);
    debugPrint('SOM $name: trecho em $first e ${clock.elapsedMilliseconds} ms, apitos $a $b');
    expect([a.$1, b.$1], [closeTo(10, .07), closeTo(40, .07)]);
    expect([a.$2, b.$2], [closeTo(10.65, .2), closeTo(40.65, .2)]);
    // O apito é visto quando é ouvido.
    await s.player.seek(const Duration(seconds: 39));
    await wait(400);
    var seen = -1.0;
    await watching(() {
      if (sound().level(whistle) > .5) seen = s.player.state.position.inMilliseconds / 1000;
      return seen > 0;
    }, 'apito ao vivo');
    debugPrint('  visto aos $seen');
    expect(seen, closeTo(40.1, .35));
    await close();
  }

  await open(file('som-voz.mkv'));
  final s = state();
  await bar();
  await watching(() => state().sound?.ready.isNotEmpty ?? false, 'som misturado');
  await bar();
  await s.player.seek(const Duration(seconds: 33));
  await watching(() => sound().ready.contains(1), 'trecho seguinte');
  var top = 0.0, low = 1.0;
  for (var i = 0; i < 25; i++) {
    await wait(60);
    final v = sound().level(.2);
    (top, low) = (max(top, v), min(low, v));
  }
  debugPrint('MOVIMENTO $low a $top, som normal em ${await s.mpv.getProperty('current-ao')}');
  expect(top - low, greaterThan(.3));
  for (var i = 1; i <= 4; i++) {
    await wait(330);
    await bar();
    await shot('som-espectro$i');
  }
  await s.player.pause();
  await wait(900);
  expect(sound().level(.2), 0, reason: 'pausado, as barras baixam');
  await s.player.play();
  for (final (e, color) in [
    (BarEffect.pulso, 0xFFFF1A24),
    (BarEffect.impacto, 0xFFFF1A24),
    (BarEffect.onda, 0xFFE8F1FF),
    (BarEffect.sonar, 0xFF1FDDFF),
  ]) {
    await s.setPrefs(s.prefs.copyWith(bar: e, barColor: color));
    await wait(1100);
    await bar();
    expect(state().sound, isNull);
    await shot('som-${e.name}');
    if (e == BarEffect.pulso) {
      // Várias passagens: com batidas, sem batidas e a volta ao começo.
      for (var i = 1; i < 5; i++) {
        await wait(700);
        await bar();
        await shot('som-pulso$i');
      }
    }
  }
  await s.setPrefs(s.prefs.copyWith(bar: BarEffect.sabre, barColor: 0xFFFF1A24));
  await close();
  await wait(800);
  final left = Directory(await Videos.host.cache('som')).listSync();
  debugPrint('SOBROU ${left.length} arquivo');
  expect(left, isEmpty);
}
