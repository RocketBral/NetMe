import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netme/ui/player/panels.dart';
import 'package:netme/ui/player/player_page.dart';
import 'package:netme/ui/player/subtitle_style.dart';

/// Liga a legenda em inglês, traduz pelo botão do painel e volta ao original.
Future<void> translate(
    WidgetTester tester,
    PlayerPageState s,
    Future<void> Function(int ms) wait,
    Future<void> Function(bool Function() ok, String what, [int seconds]) until,
    Future<void> Function(Finder) tap) async {
  String shown() {
    final f = find.byType(SubtitleText).evaluate();
    return f.isEmpty ? '' : (f.first.widget as SubtitleText).text;
  }

  final keep = s.prefs;
  await s.setPrefs(s.prefs.copyWith(translate: false));
  await s.chooseSubtitle(
      s.tracks.firstWhere((t) => t.type == 'sub' && t.language == 'eng' && !t.isImage));
  await until(() => shown().startsWith('Hello'), 'legenda em inglês');
  if (find.byTooltip('Mais opções').evaluate().isEmpty) {
    await tap(find.byType(PlayerPage));
    await until(() => find.byTooltip('Mais opções').evaluate().isNotEmpty, 'controles');
  }
  final open = TracksPanel.hasChoice(s.tracks) ? 'Áudio e legenda' : 'Legenda';
  await tap(find.byTooltip(open));
  await until(() => find.byType(TracksPanel).evaluate().isNotEmpty, 'painel');
  await wait(400);
  final button = find.descendant(
      of: find.byType(TracksPanel), matching: find.byIcon(Icons.translate));
  expect(button, findsOneWidget);
  final clock = Stopwatch()..start();
  await tap(button);
  await until(() => s.translator != null, 'abrir o tradutor', 20);
  debugPrint('TRADUTOR aberto em ${clock.elapsedMilliseconds} ms');
  await until(() => shown().isNotEmpty && !shown().startsWith('Hello'), 'fala traduzida');
  debugPrint('TRADUZIDA ${shown().replaceAll('\n', ' / ')}');
  clock.reset();
  const lines = [
    'I never thought we would end up here, but I am glad we did.',
    "You don't have to tell me if you're not ready.",
    'We should leave before anyone finds out what happened.',
  ];
  for (final l in lines) {
    await tester.runAsync(() => s.translator!(l));
  }
  debugPrint('TRADUTOR ${clock.elapsedMilliseconds ~/ lines.length} ms por fala');
  for (final l in lines) {
    debugPrint('  ${s.translator!.ready(l)}');
  }
  await wait(200);
  await tap(button);
  await until(() => shown().startsWith('Hello'), 'voltar ao original');
  await tap(button);
  await until(() => shown().isNotEmpty && !shown().startsWith('Hello'), 'traduzir de novo');
  await s.setPrefs(keep.copyWith(translate: true));
  await tap(find.descendant(of: find.byType(TracksPanel), matching: find.byTooltip('Fechar')));
  await until(() => find.byType(TracksPanel).evaluate().isEmpty, 'fechar o painel');
}
