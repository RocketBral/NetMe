// Servidor de mentira para testar o app sem chave do TMDB.
//   dart run tool/fake_tmdb.dart
//   flutter run -d windows --dart-define=TMDB_BASE=http://localhost:8099/3 --dart-define=TMDB_IMAGES=http://localhost:8099/img
// Obras e dados fictícios.
import 'dart:convert';
import 'dart:io';

String day(int offset) =>
    DateTime.now().add(Duration(days: offset)).toIso8601String().substring(0, 10);

const movies = {
  101: ('O Farol de Vidro', 'The Glass Lighthouse', 118, 18, 'Drama', '2021-05-04'),
  102: ('Receita de Família', 'Ricetta di famiglia', 96, 35, 'Comédia', '2019-02-11'),
  103: ('Abismo Azul', 'Blue Trench', 88, 99, 'Documentário', '2023-08-30'),
};
const shows = {
  201: ('Cidade Submersa', 'Sunken City', 52, 18, 'Drama', 3),
  202: ('Cozinha em Chamas', 'Kitchen Ablaze', 44, 10764, 'Reality', 2),
  203: ('Os Relojoeiros', '時計職人', 24, 16, 'Animação', 1),
};

Map<String, Object?> brief(int id) {
  if (movies[id] case final m?) {
    return {'id': id, 'media_type': 'movie', 'title': m.$1, 'original_title': m.$2,
      'release_date': m.$6, 'genre_ids': [m.$4], 'poster_path': '/$id.png',
      'overview': 'Sinopse fictícia de ${m.$1}, usada só para testar a tela.'};
  }
  final s = shows[id]!;
  return {'id': id, 'media_type': 'tv', 'name': s.$1, 'original_name': s.$2,
    'first_air_date': '2020-03-01', 'genre_ids': [s.$4], 'poster_path': '/$id.png',
    'overview': 'Sinopse fictícia de ${s.$1}, usada só para testar a tela.'};
}

/// A última temporada da Cidade Submersa ainda está saindo.
String air(int id, int season, int ep, int total) =>
    id == 201 && season == total ? day(-10 + ep * 7) : day(-400 * (total - season + 1) + ep * 7);

Map<String, Object?> season(int id, int n) => {
      'season_number': n, 'name': 'Temporada $n', 'air_date': air(id, n, 1, shows[id]!.$6),
      'episodes': [
        for (var e = 1; e <= 6; e++)
          {'episode_number': e, 'name': 'Capítulo $e', 'runtime': shows[id]!.$3 + e % 3,
            'air_date': air(id, n, e, shows[id]!.$6)},
      ],
    };

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.anyIPv4, 8099);
  stdout.writeln('http://localhost:8099');
  await for (final r in server) {
    final path = r.uri.pathSegments;
    if (path.firstOrNull == 'img') {
      final f = File('tool/fake_posters/${path.last}');
      if (f.existsSync()) {
        r.response.headers.contentType = ContentType('image', 'png');
        await r.response.addStream(f.openRead());
      } else {
        r.response.statusCode = 404;
      }
      await r.response.close();
      continue;
    }
    Object? out;
    if (r.uri.path.endsWith('/search/multi')) {
      final q = r.uri.queryParameters['query']!.toLowerCase();
      out = {'results': [
        for (final id in [...movies.keys, ...shows.keys])
          if ('${brief(id)}'.toLowerCase().contains(q)) brief(id),
      ]};
    } else {
      final id = int.tryParse(path.lastOrNull ?? '') ?? 0;
      if (movies[id] == null && shows[id] == null) {
        r.response.statusCode = 404;
        await r.response.close();
        continue;
      }
      final tv = path[path.length - 2] == 'tv';
      final g = tv ? (shows[id]!.$4, shows[id]!.$5) : (movies[id]!.$4, movies[id]!.$5);
      out = {
        ...brief(id),
        'genres': [{'id': g.$1, 'name': g.$2}],
        if (!tv) 'runtime': movies[id]!.$3,
        'status': id == 201 ? 'Returning Series' : 'Ended',
        if (tv) 'seasons': [
          for (var n = 1; n <= shows[id]!.$6; n++)
            {'season_number': n, 'name': 'Temporada $n', 'air_date': air(id, n, 1, shows[id]!.$6)},
        ],
        for (final a in (r.uri.queryParameters['append_to_response'] ?? '').split(','))
          if (a.startsWith('season/')) a: season(id, int.parse(a.split('/').last)),
        'watch/providers': {'results': {'BR': {'link': 'https://www.themoviedb.org/',
          if (id != 103) 'flatrate': id.isEven
              ? [
                  {'provider_name': 'Netflix', 'logo_path': '/logo-netflix.png'},
                  {'provider_name': 'Netflix Standard with Ads', 'logo_path': '/logo-netflix.png'},
                ]
              : [{'provider_name': 'Disney Plus', 'logo_path': '/logo-disney.png'}],
          'rent': [
            {'provider_name': 'Apple TV', 'logo_path': '/logo-apple.png'},
            {'provider_name': 'Google Play Movies', 'logo_path': '/logo-google.png'},
          ],
          'buy': [
            {'provider_name': 'Apple TV', 'logo_path': '/logo-apple.png'},
            {'provider_name': 'Amazon Video', 'logo_path': '/logo-prime.png'},
          ]}}},
      };
    }
    r.response.headers.contentType = ContentType.json;
    r.response.write(jsonEncode(out));
    await r.response.close();
  }
}
