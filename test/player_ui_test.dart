import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netme/core/player_prefs.dart';
import 'package:netme/core/subtitles.dart';
import 'package:netme/ui/common.dart';
import 'package:netme/ui/player/panels.dart';
import 'package:netme/ui/player/seek_bar.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child, {double width = 344}) =>
      tester.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
              body: Center(
                  child: SizedBox(width: width, height: 420, child: Center(child: child))))));

  test('a velocidade vai e volta pela posição na barra', () {
    for (final (v, _) in SpeedStrip.marks) {
      expect(SpeedStrip.speedAt(SpeedStrip.place(v)), v);
    }
    for (final v in [.6, .85, 1.25, 1.7, 2.8]) {
      expect(SpeedStrip.speedAt(SpeedStrip.place(v)), closeTo(v, .001));
    }
    expect(SpeedStrip.speedAt(6), 3);
    expect([for (final v in [1.0, .5, 1.25, 2.0]) speedLabel(v)], ['Normal', '0.5x', '1.25x', '2.0x']);
  });

  testWidgets('referências da velocidade são clicáveis e cabem em pé', (tester) async {
    var speed = 1.0;
    await pump(tester,
        StatefulBuilder(builder: (_, set) => SpeedStrip(speed, (v) => set(() => speed = v))));
    for (final (value, label) in SpeedStrip.marks) {
      await tester.tap(find.widgetWithText(TextButton, label));
      await tester.pump();
      expect(speed, value);
      // A bolinha fica em cima do texto da referência.
      final bar = tester.getRect(find.byType(Slider));
      final x = bar.left + bar.width * SpeedStrip.place(value) / 6;
      expect(tester.getCenter(find.widgetWithText(TextButton, label)).dx, closeTo(x, 1));
    }
  });

  testWidgets('sincronia: valor no meio e reinício', (tester) async {
    double? step;
    var reset = false;
    Widget nudger(bool moved) => Nudger('Sincronia', '+0,5 s',
        hint: 'mais tarde',
        small: .1,
        big: 1,
        format: (v) => '$v s',
        onStep: (d) => step = d,
        onReset: moved ? () => reset = true : null);
    await pump(tester, nudger(true));
    final middle = tester.getCenter(find.text('+0,5 s')).dx;
    expect(middle, closeTo(tester.getCenter(find.byType(Nudger)).dx, 1));
    await tester.tap(find.text('−1.0 s'));
    expect(step, -1);
    await tester.tap(find.byIcon(Icons.restart_alt));
    expect(reset, isTrue);
    expect(find.byType(Pill), findsNWidgets(4));
    // Sem ajuste, não há o que reiniciar.
    reset = false;
    await pump(tester, nudger(false));
    await tester.tap(find.byIcon(Icons.restart_alt));
    expect(reset, isFalse);
  });

  testWidgets('voltar e avançar são escolhidos separados', (tester) async {
    var prefs = const PlayerPrefs();
    await pump(tester,
        StatefulBuilder(builder: (_, set) => StepPanel(prefs, (p) => set(() => prefs = p))));
    await tester.tap(find.bySemanticsLabel('Voltar 5 segundos'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Avançar 30 segundos'));
    await tester.pump();
    expect((prefs.back, prefs.step), (5, 30));
  });

  testWidgets('trilhas em duas colunas, com o arquivo em primeiro', (tester) async {
    MediaTrack? audio, sub;
    const tracks = [
      MediaTrack(1, 'audio', language: 'por', codec: 'aac', selected: true),
      MediaTrack(2, 'audio', language: 'eng', codec: 'aac'),
      MediaTrack(1, 'sub', language: 'por', codec: 'subrip'),
      MediaTrack(2, 'sub', language: 'kor', codec: 'subrip', selected: true),
    ];
    var browse = false;
    await pump(
        tester,
        TracksPanel(tracks,
            onAudio: (t) => audio = t,
            onSubtitle: (t) => sub = t,
            onBrowse: () => browse = true,
            onClose: () {}));
    expect(tester.getTopLeft(find.text('Áudio')).dx,
        lessThan(tester.getTopLeft(find.text('Legenda')).dx));
    final file = tester.getTopLeft(find.text('Escolher um arquivo'));
    expect(file.dy, lessThan(tester.getTopLeft(find.text('Sem legenda')).dy));
    await tester.tap(find.text('Escolher um arquivo'));
    await tester.tap(find.byType(ListTile).at(1));
    await tester.tap(find.byType(ListTile).at(4));
    expect((browse, audio?.id, sub?.id), (true, 2, 1));
  });

  testWidgets('a barra arrasta, toca e troca o tempo em todos os efeitos', (tester) async {
    for (final effect in BarEffect.values) {
      final moves = <Duration>[];
      var ends = 0, swaps = 0;
      await pump(
          tester,
          SeekBar(
              at: const Duration(minutes: 10),
              total: const Duration(minutes: 40),
              prefs: PlayerPrefs(bar: effect, remaining: true),
              onStart: () {},
              onMove: moves.add,
              onEnd: () => ends++,
              onSkip: (_) {},
              onSwapTime: () => swaps++));
      await tester.pump(const Duration(milliseconds: 500));
      final bar = tester.getRect(find.byType(GlowBar));
      final from = bar.left + BarPainter.start(effect);
      await tester.tapAt(Offset(from + (bar.right - from) / 2, bar.center.dy));
      expect(moves.single.inSeconds, closeTo(1200, 5));
      await tester.dragFrom(Offset(from + 5, bar.center.dy), Offset(bar.width, 0));
      expect(moves.last, const Duration(minutes: 40));
      expect(ends, greaterThanOrEqualTo(2));
      await tester.tap(find.text('-30:00'));
      expect(swaps, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('o quadro segue o mouse em cima da barra e some fora dela', (tester) async {
    await pump(
        tester,
        SeekBar(
            at: Duration.zero,
            total: const Duration(minutes: 40),
            prefs: const PlayerPrefs(bar: BarEffect.simples),
            onStart: () {},
            onMove: (_) {},
            onEnd: () {},
            onSkip: (_) {},
            onSwapTime: () {},
            peek: (at) => SizedBox(width: 208, height: 117, child: Text('quadro ${clock(at)}'))),
        width: 700);
    final bar = tester.getRect(find.byType(GlowBar));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(bar.center);
    await tester.pump();
    final card = tester.getRect(find.text('quadro 20:00'));
    expect(card.center.dx, closeTo(bar.center.dx, 1));
    expect(card.bottom, lessThan(bar.center.dy));
    await mouse.moveTo(Offset(bar.right - 2, bar.center.dy));
    await tester.pump();
    expect(tester.getRect(find.textContaining('quadro')).right, lessThanOrEqualTo(bar.right + .1));
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(find.textContaining('quadro'), findsNothing);
  });
}
