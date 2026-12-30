import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netme/core/player_prefs.dart';
import 'package:netme/ui/player/panels.dart';
import 'package:netme/ui/player/player_page.dart';

/// Segurar a tela para acelerar, e os botões de repetição e de preenchimento.
Future<void> checkHold(
  WidgetTester tester, {
  required PlayerPageState Function() state,
  required Future<void> Function(int ms) wait,
  required Future<void> Function(String name) shot,
}) async {
  var finger = 700;
  final page = tester.getRect(find.byType(PlayerPage));
  final spot = Offset(page.width * .4, page.height * .3);
  Future<void> pause(int ms) async {
    await wait(ms);
    await tester.pump();
  }

  Future<TestGesture> hold() async {
    final g = await tester.startGesture(spot, pointer: finger++, kind: PointerDeviceKind.touch);
    await pause(700);
    return g;
  }

  Future<double> engine() async => double.parse(await state().mpv.getProperty('speed'));

  await state().setPrefs(state().prefs.copyWith(hold: const PlayerPrefs().hold));
  await state().seek(const Duration(seconds: 3));
  await state().player.play();
  await pause(600);
  var g = await hold();
  expect((state().speed, await engine()), (2.0, 2.0));
  expect(find.byType(SpeedStrip), findsOneWidget);
  await shot('gesto-2x');
  // Cada trecho para o lado é uma referência.
  await g.moveBy(const Offset(50, 0));
  await pause(100);
  expect(state().speed, 2.5);
  // Um movimento rápido vale todos os trechos que andou.
  await g.moveBy(const Offset(-100, 0));
  await pause(100);
  expect(state().speed, 1.5);
  await g.up();
  await pause(200);
  expect((state().speed, await engine()), (1.0, 1.0), reason: 'soltar volta ao normal');
  expect(find.byType(SpeedStrip), findsNothing);
  expect(state().playing, isTrue, reason: 'segurar não pausa');

  // A próxima vez começa de onde parou, e para baixo mantém.
  g = await hold();
  expect(state().speed, 1.5);
  await g.moveBy(const Offset(4, 70));
  await pause(150);
  expect(find.text('Velocidade mantida'), findsOneWidget);
  await shot('gesto-mantida');
  await g.moveBy(const Offset(120, 0));
  await g.up();
  await pause(200);
  expect((state().speed, await engine()), (1.5, 1.5), reason: 'continua depois de soltar');
  expect(PlayerPrefs.load(state().store).hold, 1.5);

  // Segurar de novo e soltar devolve a velocidade normal.
  g = await hold();
  await g.up();
  await pause(200);
  expect(state().speed, 1.0);

  // O sistema tomou o toque.
  g = await hold();
  expect(state().speed, 1.5);
  await g.cancel();
  await pause(200);
  expect(state().speed, 1.0, reason: 'toque cancelado não deixa a velocidade presa');
}

/// Os botões precisam estar na tela.
Future<void> checkButtons(
  WidgetTester tester, {
  required PlayerPageState Function() state,
  required Future<void> Function() controls,
  required Future<void> Function(int ms) wait,
  required Future<void> Function(String name) shot,
}) async {
  var finger = 760;
  Future<void> tap(String tip) async {
    await controls();
    await tester.tap(find.byTooltip(tip), pointer: finger++);
    await wait(250);
    await tester.pump();
  }

  await state().setPrefs(state().prefs.copyWith(fit: VideoFit.ajustar, repeat: Repeat.nao));
  for (final f in [...VideoFit.values.skip(1), VideoFit.ajustar]) {
    await tap('Preenchimento');
    expect(state().prefs.fit, f);
    expect(find.text(f.label), findsOneWidget, reason: 'só o aviso, sem o menu');
  }
  await controls();
  final g = await tester.startGesture(tester.getCenter(find.byTooltip('Preenchimento')),
      pointer: finger++);
  await wait(800);
  await tester.pump();
  await g.up();
  await wait(300);
  await tester.pump();
  expect(find.byType(ChoicePanel<VideoFit>), findsOneWidget, reason: 'segurar abre o menu');
  await shot('gesto-preenchimento');
  await tester.tap(find.byTooltip('Fechar'), pointer: finger++);
  await wait(300);
  await tester.pump();

  await tap('Repetição');
  expect(state().prefs.repeat, Repeat.este);
  await shot('gesto-repetir');
  // Termina e recomeça sozinho.
  final player = state().player;
  await player.seek(player.state.duration - const Duration(milliseconds: 1500));
  await player.play();
  final end = DateTime.now().add(const Duration(seconds: 15));
  while (!(player.state.position < const Duration(seconds: 5) &&
      player.state.position > const Duration(milliseconds: 300) &&
      state().playing)) {
    if (DateTime.now().isAfter(end)) fail('não repetiu: ${player.state.position}');
    await wait(100);
    await tester.pump();
  }
  await tap('Repetição');
  expect(state().prefs.repeat, Repeat.todos);
  await tap('Repetição');
  expect(state().prefs.repeat, Repeat.nao);
}
