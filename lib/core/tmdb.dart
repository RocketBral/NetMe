import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'lang.dart';
import 'models.dart';

class ApiException implements Exception {
  const ApiException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Busca JSON e traduz as falhas comuns para mensagens legíveis.
Future<Map<String, dynamic>> getJson(http.Client client, Uri uri, Map<String, String> headers,
    {required String service}) async {
  late http.Response r;
  try {
    r = await client.get(uri, headers: headers).timeout(const Duration(seconds: 15));
  } on TimeoutException {
    throw ApiException(tr('O {0} demorou demais para responder.', [service]));
  } on SocketException {
    throw ApiException(tr('Sem conexão com a internet.'));
  } on http.ClientException {
    throw ApiException(tr('Sem conexão com a internet.'));
  }
  switch (r.statusCode) {
    case 200:
      return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    case 401 || 403:
      throw ApiException(tr('O {0} recusou a chave. Confira em Ajustes.', [service]));
    case 404:
      throw ApiException(tr('Título não encontrado no {0}.', [service]));
    case 429:
      throw ApiException(tr('Limite de consultas do {0} atingido. Tente mais tarde.', [service]));
    default:
      throw ApiException(tr('O {0} respondeu com erro {1}.', [service, r.statusCode]));
  }
}

/// Cliente do The Movie Database.
class Tmdb {
  Tmdb(this.key, {http.Client? client}) : client = client ?? http.Client();

  static const base =
      String.fromEnvironment('TMDB_BASE', defaultValue: 'https://api.themoviedb.org/3');
  static const imageBase =
      String.fromEnvironment('TMDB_IMAGES', defaultValue: 'https://image.tmdb.org/t/p');

  final String key;
  final http.Client client;

  static String image(String path, {String size = 'w500'}) => '$imageBase/$size$path';

  Future<Map<String, dynamic>> _get(String path, [Map<String, String> query = const {}]) {
    // Aceita tanto a chave curta (v3) quanto o token de leitura (v4).
    final bearer = key.length > 40;
    final uri = Uri.parse('$base$path').replace(queryParameters: {
      'language': Lang.now.tag,
      ...query,
      if (!bearer) 'api_key': key,
    });
    return getJson(client, uri, {if (bearer) 'Authorization': 'Bearer $key'}, service: 'TMDB');
  }

  Future<List<Meta>> search(String text, {String? language}) async {
    final j = await _get('/search/multi', {'query': text, 'language': ?language});
    return [
      for (final r in (j['results'] as List).cast<Map>())
        if (r['media_type'] == 'movie' || r['media_type'] == 'tv')
          _basic(r, r['media_type'] == 'tv'),
    ];
  }

  Meta _basic(Map r, bool tv) {
    final date = (tv ? r['first_air_date'] : r['release_date']) as String?;
    final title = (tv ? r['name'] : r['title']) as String? ?? '';
    return Meta(
      tmdbId: r['id'] as int,
      isTv: tv,
      title: title,
      originalTitle: (tv ? r['original_name'] : r['original_title']) as String? ?? title,
      overview: r['overview'] as String? ?? '',
      year: parseDate(date)?.year,
      poster: r['poster_path'] as String?,
      genreIds: (r['genre_ids'] as List? ?? []).cast<int>(),
    );
  }

  /// Só o básico, em uma chamada: título em português e capa.
  Future<Meta> brief(bool tv, int id) async =>
      _basic(await _get('/${tv ? 'tv' : 'movie'}/$id'), tv);

  Future<Meta> details(bool tv, int id) async {
    final path = '/${tv ? 'tv' : 'movie'}/$id';
    final j = await _get(path, {'append_to_response': 'watch/providers'});
    final b = _basic(j, tv);
    final genres = (j['genres'] as List? ?? []).cast<Map>();

    var seasons = <Season>[];
    int? typical;
    if (tv) {
      final list = (j['seasons'] as List? ?? []).cast<Map>();
      final numbers = [for (final s in list) s['season_number'] as int];
      final full = <int, Map>{};
      // O TMDB aceita até 20 anexos por chamada.
      for (var i = 0; i < numbers.length; i += 20) {
        final part = numbers.skip(i).take(20);
        final r = await _get(path, {'append_to_response': part.map((n) => 'season/$n').join(',')});
        for (final n in part) {
          if (r['season/$n'] case final Map s) full[n] = s;
        }
      }
      final known = [
        for (final s in full.values)
          for (final e in (s['episodes'] as List? ?? []).cast<Map>())
            if ((e['runtime'] as int? ?? 0) > 0) e['runtime'] as int,
      ]..sort();
      typical = known.isNotEmpty
          ? known[known.length ~/ 2]
          : (j['episode_run_time'] as List? ?? []).cast<int>().firstOrNull;
      seasons = [
        for (final s in list)
          Season(
            s['season_number'] as int,
            s['name'] as String? ?? '',
            parseDate(s['air_date']),
            [
              for (final e in (full[s['season_number']]?['episodes'] as List? ?? []).cast<Map>())
                Episode(e['episode_number'] as int, e['name'] as String? ?? '',
                    (e['runtime'] as int? ?? 0) > 0 ? e['runtime'] as int : null,
                    parseDate(e['air_date'])),
            ],
          ),
      ]..sort((a, b) => a.number.compareTo(b.number));
    }

    final br = (j['watch/providers'] as Map?)?['results']?['BR'] as Map?;
    List<String> names(List<String> kinds) => {
          for (final k in kinds)
            for (final p in (br?[k] as List? ?? []).cast<Map>()) p['provider_name'] as String,
        }.toList();

    final runtime = j['runtime'] as int? ?? 0;
    return Meta(
      tmdbId: id,
      isTv: tv,
      title: b.title,
      originalTitle: b.originalTitle,
      overview: b.overview,
      year: b.year,
      poster: b.poster,
      genreIds: [for (final g in genres) g['id'] as int],
      genres: [for (final g in genres) g['name'] as String],
      runtime: tv ? typical : (runtime > 0 ? runtime : null),
      ended: const {'Ended', 'Canceled'}.contains(j['status']),
      seasons: seasons,
      providers: {
        'assinatura': names(['flatrate']),
        'gratis': names(['free', 'ads']),
        'aluguel': names(['rent']),
        'compra': names(['buy']),
      }..removeWhere((_, v) => v.isEmpty),
      logos: {
        for (final kind in ['flatrate', 'free', 'ads', 'rent', 'buy'])
          for (final p in (br?[kind] as List? ?? []).cast<Map>())
            if (p['logo_path'] case final String logo) p['provider_name'] as String: logo,
      },
      providersLink: br?['link'] as String?,
      fetchedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }
}

/// Uma linha do catálogo geral de entradas e saídas.
class CatalogChange {
  const CatalogChange(this.title, this.original, this.isTv, this.tmdbId, this.service, this.at,
      [this.poster]);
  final String title;
  final String original;
  final bool isTv;
  final int? tmdbId;
  final String service;
  final DateTime? at;
  final String? poster;

  Meta? get meta => tmdbId == null
      ? null
      : Meta(tmdbId: tmdbId!, isTv: isTv, title: title, originalTitle: original, poster: poster);

  CatalogChange localized(Meta m) =>
      CatalogChange(m.title, m.originalTitle, isTv, tmdbId, service, at, m.poster);

  factory CatalogChange.fromJson(Map j) => CatalogChange(
      j['t'] as String, j['o'] as String, j['tv'] as bool, j['id'] as int?, j['s'] as String,
      j['at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
      j['p'] as String?);
  Map<String, dynamic> toJson() => {
        't': title,
        'p': poster,
        'o': original,
        'tv': isTv,
        'id': tmdbId,
        's': service,
        'at': at?.millisecondsSinceEpoch,
      };
}

/// Streaming Availability API: o que entra e sai no Brasil.
class Catalog {
  Catalog(this.key, {http.Client? client}) : client = client ?? http.Client();
  final String key;
  final http.Client client;

  static const base = String.fromEnvironment('CATALOG_BASE',
      defaultValue: 'https://api.movieofthenight.com/v4');

  static const services = {
    'netflix': 'Netflix',
    'prime': 'Prime Video',
    'disney': 'Disney+',
    'hbo': 'HBO Max',
    'globoplay': 'Globoplay',
    'apple': 'Apple TV',
    'paramount': 'Paramount+',
    'crunchyroll': 'Crunchyroll',
    'mubi': 'MUBI',
  };

  /// [type]: new, expiring, upcoming ou removed.
  Future<List<CatalogChange>> changes(String type, Iterable<String> serviceIds) async {
    final uri = Uri.parse('$base/changes').replace(queryParameters: {
      'country': 'br',
      'change_type': type,
      'item_type': 'show',
      'catalogs': serviceIds.map((s) => '$s.subscription').join(','),
    });
    final j = await getJson(client, uri, {'X-API-Key': key}, service: 'Streaming Availability');
    final shows = j['shows'] as Map? ?? {};
    return [
      for (final c in (j['changes'] as List? ?? []).cast<Map>())
        if (shows[c['showId']] case final Map show)
          CatalogChange(
            show['title'] as String? ?? '',
            show['originalTitle'] as String? ?? '',
            c['showType'] == 'series',
            int.tryParse('${show['tmdbId'] ?? ''}'.split('/').last),
            (c['service'] as Map?)?['name'] as String? ?? '',
            c['timestamp'] is int
                ? DateTime.fromMillisecondsSinceEpoch((c['timestamp'] as int) * 1000)
                : null,
          ),
    ];
  }
}
