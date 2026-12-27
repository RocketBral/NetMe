import 'lang.dart';
import 'models.dart';

/// Nomes do JustWatch que são o mesmo serviço para quem assiste.
final _brands = {
  'Netflix': RegExp(r'^netflix'),
  'Prime Video': RegExp(r'^(amazon )?prime video|^amazon (prime )?video'),
  'Disney+': RegExp(r'^disney'),
  'HBO Max': RegExp(r'^(hbo )?max\b'),
  'Globoplay': RegExp(r'^globoplay'),
  'Paramount+': RegExp(r'^paramount'),
  'Apple TV': RegExp(r'^apple'),
  'Crunchyroll': RegExp(r'^crunchyroll'),
  'MUBI': RegExp(r'^mubi'),
  'Claro tv+': RegExp(r'^claro'),
  'Google Play': RegExp(r'^google'),
};

String brandOf(String provider) {
  final n = provider.trim().toLowerCase();
  return _brands.entries.where((b) => b.value.hasMatch(n)).firstOrNull?.key ?? provider.trim();
}

/// Um serviço em que o título está, com a melhor forma de acesso.
class Offer {
  Offer(this.name);
  final String name;
  String? logo;
  int _logoFrom = 1 << 30;
  bool included = false;
  bool rent = false;
  bool buy = false;

  /// Etiqueta só quando não dá para ver pela assinatura.
  String? get tag => included
      ? null
      : rent && buy
          ? r'$$$'
          : rent
              ? tr('ALUGUEL')
              : tr('COMPRA');
}

/// Serviços do título: primeiro os incluídos, depois os pagos à parte.
List<Offer> offersOf(Meta m) {
  final out = <String, Offer>{};
  m.providers.forEach((kind, names) {
    for (final n in names) {
      final o = out.putIfAbsent(brandOf(n), () => Offer(brandOf(n)));
      switch (kind) {
        case 'aluguel':
          o.rent = true;
        case 'compra':
          o.buy = true;
        default:
          o.included = true;
      }
      // O nome mais curto costuma ter o logo principal, sem "com anúncios".
      final logo = m.logos?[n];
      if (logo != null && n.length < o._logoFrom) {
        o
          ..logo = logo
          .._logoFrom = n.length;
      }
    }
  });
  return [...out.values.where((o) => o.included), ...out.values.where((o) => !o.included)];
}

Set<String> includedBrands(Meta m) => {for (final p in m.included) brandOf(p)};
