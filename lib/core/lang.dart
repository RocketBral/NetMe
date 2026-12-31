import 'dart:io';

import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import 'store.dart';
import 'words.dart';

/// Idiomas do app. O português é o de origem: os textos são escritos nele.
enum Lang {
  pt('Português', 'pt', 'BR'),
  en('English', 'en', 'US'),
  es('Español', 'es', 'ES');

  const Lang(this.label, this.code, this.country);
  final String label;
  final String code;
  final String country;

  /// Como o TMDB e as datas chamam o idioma.
  String get tag => '$code-$country';
  String get locale => '${code}_$country';

  static Lang now = pt;

  static Future<void> prepare() async {
    for (final l in values) {
      await initializeDateFormatting(l.locale);
    }
  }

  static Lang get system {
    final code = Platform.localeName.split(RegExp('[_.-]')).first.toLowerCase();
    // Quem usa o aparelho em outro idioma entende melhor o inglês.
    return values.asNameMap()[code] ?? en;
  }

  /// Vale o escolhido nos ajustes; sem escolha, o do aparelho.
  static Lang of(Store store) => values.asNameMap()[store.local('lang')] ?? system;
}

/// O texto no idioma em uso. {0}, {1}... recebem os [values], na ordem.
String tr(String text, [List<Object?> values = const []]) {
  final found = Lang.now == Lang.pt ? null : words[text];
  var out = found == null ? text : (Lang.now == Lang.en ? found.$1 : found.$2);
  for (var i = 0; i < values.length; i++) {
    out = out.replaceAll('{$i}', '${values[i]}');
  }
  return out;
}

DateFormat _format(String pt, String en) =>
    DateFormat(Lang.now == Lang.en ? en : pt, Lang.now.locale);

DateFormat get dateFormat => _format("d 'de' MMM 'de' y", 'MMM d, y');
DateFormat get dateTimeFormat => _format('d MMM y, HH:mm', 'MMM d, y, HH:mm');
DateFormat get dayFormat => _format("d 'de' MMM", 'MMM d');
DateFormat get fullDay => _format("d 'de' MMMM", 'MMMM d');
DateFormat get shortDay => _format('d MMM', 'MMM d');
DateFormat get shortDate => _format('d MMM y', 'MMM d, y');
DateFormat get monthFormat => _format("MMMM 'de' y", 'MMMM y');
DateFormat get longDay => _format("EEEE, d 'de' MMMM", 'EEEE, MMMM d');
DateFormat dateIn(String pattern) => DateFormat(pattern, Lang.now.locale);

/// Com vírgula, menos em inglês.
String formatDecimal(num v, int digits) {
  final t = v.toStringAsFixed(digits);
  return Lang.now == Lang.en ? t : t.replaceAll('.', ',');
}

String formatBytes(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).ceil()} KB';
  final mb = bytes / (1024 * 1024);
  return mb < 1024
      ? '${formatDecimal(mb, mb < 100 ? 1 : 0)} MB'
      : '${formatDecimal(mb / 1024, 2)} GB';
}
