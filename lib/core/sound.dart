import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Mede a força de cada faixa do som, dos graves aos agudos.
abstract final class SoundScan {
  /// Amostras por segundo, medidas por segundo e faixas.
  static const rate = 8000, frames = 25, bands = 24;
  static const _window = 512, _hop = rate ~/ frames;
  static const _low = 90.0, _high = 3800.0;

  /// Abaixo disso é silêncio ou chiado.
  static const _quiet = -48.0;
  static const _range = 28.0;

  /// Lê o trecho gravado pelo motor (mono, 16 bits) e apaga o arquivo.
  static (Uint8List, List<double>) file((String, List<double>) job) {
    final f = File(job.$1);
    final bytes = f.readAsBytesSync();
    f.deleteSync();
    return measure(bytes.buffer.asInt16List(0, bytes.length ~/ 2), job.$2);
  }

  /// Devolve [bands] valores de 0 a 255 por medida, e o pico de cada faixa. Cada faixa
  /// é comparada com o próprio pico: sem isso, na fala só os graves se mexeriam.
  static (Uint8List, List<double>) measure(Int16List sound, List<double> before) {
    final n = (sound.length / _hop).ceil();
    final db = Float64List(n * bands);
    final re = Float64List(_window), im = Float64List(_window);
    final hann = [for (var i = 0; i < _window; i++) .5 - .5 * cos(2 * pi * i / _window)];
    final edges = [
      for (var b = 0; b <= bands; b++)
        (_low * pow(_high / _low, b / bands) * _window / rate).round(),
    ];
    for (var t = 0; t < n; t++) {
      final from = t * _hop - _window ~/ 2;
      for (var i = 0; i < _window; i++) {
        final at = from + i;
        re[i] = at < 0 || at >= sound.length ? 0 : sound[at] / 32768 * hann[i];
        im[i] = 0;
      }
      _fft(re, im);
      for (var b = 0; b < bands; b++) {
        var top = 0.0;
        for (var k = edges[b]; k < max(edges[b + 1], edges[b] + 1); k++) {
          top = max(top, re[k] * re[k] + im[k] * im[k]);
        }
        // 0 dB é um tom no volume máximo.
        db[t * bands + b] = 10 * log(top * 16 / (_window * _window) + 1e-12) / ln10;
      }
    }
    final peaks = [
      for (var b = 0; b < bands; b++)
        if (n == 0)
          before.isEmpty ? _quiet : before[b]
        else
          [
            ([for (var t = 0; t < n; t++) db[t * bands + b]]..sort())[(n - 1) * 97 ~/ 100],
            if (before.isNotEmpty) before[b] - 6,
            _quiet,
          ].reduce(max),
    ];
    final out = Uint8List(n * bands);
    for (var b = 0; b < bands; b++) {
      var level = 0.0;
      for (var t = 0; t < n; t++) {
        final now = ((db[t * bands + b] - peaks[b] + _range) / _range).clamp(0.0, 1.0);
        // Sobe na hora e desce aos poucos.
        level = max(pow(now, 1.4).toDouble(), level - .09);
        out[t * bands + b] = (max(0, level) * 255).round();
      }
    }
    return (out, peaks);
  }

  static void _fft(Float64List re, Float64List im) {
    final n = re.length;
    for (var i = 1, j = 0; i < n; i++) {
      var bit = n >> 1;
      for (; j & bit != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final a = re[i];
        re[i] = re[j];
        re[j] = a;
      }
    }
    for (var len = 2; len <= n; len <<= 1) {
      final half = len ~/ 2;
      for (var k = 0; k < half; k++) {
        final c = cos(-2 * pi * k / len), s = sin(-2 * pi * k / len);
        for (var i = k; i < n; i += len) {
          final j = i + half;
          final x = re[j] * c - im[j] * s, y = re[j] * s + im[j] * c;
          re[j] = re[i] - x;
          im[j] = im[i] - y;
          re[i] += x;
          im[i] += y;
        }
      }
    }
  }
}
