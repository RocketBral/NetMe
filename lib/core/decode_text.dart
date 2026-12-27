import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Texto de uma legenda antiga, no Windows. O mesmo critério do PlayerBridge.kt.
String decodeText(Uint8List b) {
  int at(int i) => i < b.length ? b[i] : -1;
  if (at(0) == 0xEF && at(1) == 0xBB && at(2) == 0xBF) {
    return utf8.decode(Uint8List.sublistView(b, 3), allowMalformed: true);
  }
  if ((at(0) == 0xFF && at(1) == 0xFE) || (at(0) == 0xFE && at(1) == 0xFF)) {
    final order = at(0) == 0xFF ? Endian.little : Endian.big;
    final d = ByteData.sublistView(b);
    return String.fromCharCodes(
        [for (var i = 2; i + 1 < b.length; i += 2) d.getUint16(i, order)]);
  }
  try {
    return utf8.decode(b);
  } on FormatException {
    return _fromCodePage(b, codePageOf(b));
  }
}

/// Nos idiomas asiáticos os bytes altos vêm em pares e em sequência; nos
/// latinos, quase sempre isolados. A faixa de cada par diz o idioma.
int codePageOf(Uint8List b) {
  var pairs = 0, single = 0, runs = 0, end = -1, hangul = 0, kana = 0, i = 0;
  while (i < b.length) {
    final c = b[i], n = i + 1 < b.length ? b[i + 1] : -1;
    if (c < 0x80) {
      i++;
    } else if (n < 0x40 || (n < 0x80 && (c < 0x81 || c > 0x9F))) {
      single++;
      i++;
    } else {
      pairs++;
      if (i != end) runs++;
      if (c >= 0xB0 && c <= 0xC8 && n >= 0xA1) hangul++;
      if ((c == 0x82 && n >= 0x9F && n <= 0xF1) || (c == 0x83 && n >= 0x40 && n <= 0x96)) kana++;
      i += 2;
      end = i;
    }
  }
  if (pairs <= single * 2 || pairs <= runs * 1.3) return 1252;
  if (kana > pairs * .2) return 932;
  return hangul > pairs * .75 ? 949 : 54936;
}

String _fromCodePage(Uint8List b, int page) {
  final convert = DynamicLibrary.open('kernel32.dll').lookupFunction<
      Int32 Function(Uint32, Uint32, Pointer<Uint8>, Int32, Pointer<Uint16>, Int32),
      int Function(int, int, Pointer<Uint8>, int, Pointer<Uint16>, int)>('MultiByteToWideChar');
  return using((a) {
    final from = a<Uint8>(b.length);
    from.asTypedList(b.length).setAll(0, b);
    final size = convert(page, 0, from, b.length, nullptr, 0);
    final to = a<Uint16>(size + 1);
    convert(page, 0, from, b.length, to, size);
    return String.fromCharCodes(to.asTypedList(size));
  });
}
