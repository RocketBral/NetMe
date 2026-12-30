import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:netme/core/sound.dart';

/// Um segundo de silêncio, um de tom e mais um de silêncio.
Int16List tone(double hz, [double volume = .5]) => Int16List.fromList([
      for (var i = 0; i < 3 * SoundScan.rate; i++)
        i ~/ SoundScan.rate == 1
            ? (sin(2 * pi * hz * i / SoundScan.rate) * volume * 32767).round()
            : 0,
    ]);

int at(Uint8List x, double second, int band) =>
    x[(second * SoundScan.frames).round() * SoundScan.bands + band];

void main() {
  test('cada tom acende a sua faixa, na hora certa', () {
    for (final (hz, band) in [(200.0, 5), (1000.0, 15), (3000.0, 22)]) {
      final (x, _) = SoundScan.measure(tone(hz), const []);
      expect(x.length, 3 * SoundScan.frames * SoundScan.bands);
      final row = [for (var b = 0; b < SoundScan.bands; b++) at(x, 1.5, b)];
      expect(row.reduce(max), greaterThan(240));
      expect(row.sublist(band - 1, band + 2).reduce(max), row.reduce(max), reason: '$hz: $row');
      for (var b = 0; b < SoundScan.bands; b++) {
        expect((at(x, .8, b), at(x, 2.8, b)), (0, 0), reason: 'silêncio fica parado');
      }
    }
  });

  test('chiado muito baixo não conta como som', () {
    final (x, _) = SoundScan.measure(tone(1000, .0005), const []);
    expect(x.reduce(max), lessThan(90));
  });

  test('trecho baixo é medido pelo pico do trecho anterior', () {
    final (_, peaks) = SoundScan.measure(tone(1000), const []);
    final (alone, _) = SoundScan.measure(tone(1000, .05), const []);
    final (after, _) = SoundScan.measure(tone(1000, .05), peaks);
    expect(at(after, 1.5, 15), lessThan(at(alone, 1.5, 15)));
    expect(SoundScan.measure(Int16List(0), peaks).$2, peaks);
  });
}
