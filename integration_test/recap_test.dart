// A retrospectiva no aparelho: cada música toca, dá a volta e silencia; cada tema anda liso.
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:netme/core/covers.dart';
import 'package:netme/core/lang.dart';
import 'package:netme/core/library.dart';
import 'package:netme/core/models.dart';
import 'package:netme/core/recap.dart';
import 'package:netme/core/store.dart';
import 'package:netme/ui/recap.dart';
import 'package:netme/ui/recap/music.dart';
import 'package:provider/provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  testWidgets('músicas', (tester) async {
    await tester.runAsync(() => Future.wait([
          for (final s in RecapStyle.values)
            () async {
              final m = RecapMusic(s.name, on: true);
              for (var k = 0; k < 100 && (m.player?.state.duration ?? Duration.zero) == Duration.zero; k++) {
                await wait(100);
              }
              final p = m.player!;
              await wait(2500);
              final d = p.state.duration, at = p.state.position;
              debugPrint('MUSICA ${s.name} dura ${d.inMilliseconds} em ${at.inMilliseconds} vol ${p.state.volume}');
              expect(d.inSeconds, greaterThan(25), reason: s.name);
              expect(at.inMilliseconds, greaterThan(500), reason: s.name);
              expect(p.state.volume, greaterThan(50), reason: s.name);
              await p.seek(d - const Duration(milliseconds: 1500));
              await wait(3500);
              expect(p.state.position.inSeconds, lessThan(10), reason: '${s.name} volta ao começo');
              expect(p.state.playing, isTrue, reason: s.name);
              m.on = false;
              await wait(1500);
              expect(p.state.playing, isFalse, reason: '${s.name} silencia');
              m.dispose();
            }(),
        ]));
  });

  testWidgets('temas', (tester) async {
    late Library lib;
    final dir = Directory.systemTemp.createTempSync('netme_recap');
    await tester.runAsync(() async {
      await Lang.prepare();
      lib = Library(await Store.open('${dir.path}/a.db'), Covers(Directory('${dir.path}/c')));
      for (var k = 1; k <= 6; k++) {
        final m = Meta(tmdbId: k, isTv: false, title: 'Filme número $k', originalTitle: '', year: 1990 + k * 6, runtime: 90 + k, genres: ['Gênero $k', 'Drama'], fetchedAt: 1);
        for (var n = 0; n < 1 + k % 3; n++) {
          await lib.watch(m, [(0, 0)], DateTime(2026, k + n, 3 * k), service: k.isEven ? 'Netflix' : 'Max');
        }
        await lib.rate(m, Rating(m.id, 0, score: k * 16));
      }
    });
    final times = <FrameTiming>[];
    void take(List<FrameTiming> t) => times.addAll(t);
    WidgetsBinding.instance.addTimingsCallback(take);
    for (final s in RecapStyle.values) {
      times.clear();
      for (final start in [0, 3, 6]) {
        await tester.pumpWidget(ChangeNotifierProvider.value(
            value: lib,
            child: MaterialApp(
                debugShowCheckedModeBanner: false,
                home: RecapPage(2026, key: UniqueKey(), style: s, now: recapScenes(lib.titles, 2026, all: true), start: start))));
        await tester.runAsync(() => wait(1500));
        await tester.pump();
      }
      await tester.runAsync(() => wait(1100));
      expect(tester.takeException(), isNull, reason: s.name);
      String ms(int Function(FrameTiming) f) {
        final v = times.map(f).toList()..sort();
        return '${(v[v.length ~/ 2] / 1000).toStringAsFixed(1)}/${(v[v.length * 95 ~/ 100] / 1000).toStringAsFixed(1)}';
      }
      debugPrint('TEMA ${s.name}: ${times.length} quadros; monta ${ms((t) => t.buildDuration.inMicroseconds)} desenha ${ms((t) => t.rasterDuration.inMicroseconds)} ms');
    }
    WidgetsBinding.instance.removeTimingsCallback(take);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(lib.store.close);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
