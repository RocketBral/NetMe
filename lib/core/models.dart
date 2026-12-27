import 'package:flutter/material.dart';

import 'lang.dart';

/// Selos em ordem, do melhor para o pior. O índice é a posição na escala.
enum Seal {
  vida('Favoritei pra vida', 'Acima da média, impacto profundo.', Color(0xFFE0245E)),
  excelente('Excelente', 'Fiquei engajado e curioso com o que vinha depois.', Color(0xFFE53935)),
  boa('Gostosinho de ver', 'Boa experiência. Não é primoroso, mas eu veria de novo.', Color(0xFFA77BD8)),
  bom('Bom, mas não amei', 'Entendo o hype, mas alguns trechos cansaram.', Color(0xFFF08C00)),
  ok('Só ok', 'Não fede nem cheira.', Color(0xFF4AA3E8)),
  ruim('Ruim', 'Perda de tempo.', Color(0xFF5FA046));

  const Seal(this._label, this._description, this.color);
  final String _label;
  final String _description;
  String get label => tr(_label);
  String get description => tr(_description);
  final Color color;

  static Seal? parse(Object? name) =>
      Seal.values.where((s) => s.name == name).firstOrNull;
}

/// Marcadores extras, que combinam com qualquer selo.
enum Marker {
  decepcionante('Decepcionante', Icons.heart_broken),
  chato('Chato demais', Icons.bedtime);

  const Marker(this._label, this.icon);
  final String _label;
  String get label => tr(_label);
  final IconData icon;
}

enum Category {
  filme('Filme', 'Filmes', Icons.movie_outlined),
  serie('Série', 'Séries', Icons.live_tv_outlined),
  documentario('Documentário', 'Documentários', Icons.public),
  reality('Reality show', 'Reality shows', Icons.groups_outlined),
  animacao('Animação', 'Animações', Icons.auto_awesome_outlined),
  outro('Outro', 'Outros', Icons.category_outlined);

  const Category(this._label, this._plural, this.icon);
  final String _label;
  final String _plural;
  String get label => tr(_label);
  String get plural => tr(_plural);
  final IconData icon;

  static Category? parse(Object? name) =>
      Category.values.where((c) => c.name == name).firstOrNull;

  static Category fromGenres(bool isTv, Iterable<int> genres) {
    if (genres.contains(99)) return documentario;
    if (genres.contains(10764)) return reality;
    if (genres.contains(16)) return animacao;
    if (genres.contains(10767) || genres.contains(10763)) return outro;
    return isTv ? serie : filme;
  }
}

DateTime? parseDate(Object? v) =>
    v is String && v.isNotEmpty ? DateTime.tryParse(v) : null;

class Episode {
  const Episode(this.number, this.name, this.runtime, this.airDate);
  final int number;
  final String name;
  final int? runtime;
  final DateTime? airDate;

  bool airedBy(DateTime now) => airDate != null && !airDate!.isAfter(now);

  factory Episode.fromJson(Map j) => Episode(
        j['n'] as int,
        j['name'] as String? ?? '',
        j['min'] as int?,
        parseDate(j['air']),
      );
  Map<String, dynamic> toJson() => {
        'n': number,
        'name': name,
        'min': runtime,
        'air': airDate?.toIso8601String().substring(0, 10),
      };
}

class Season {
  const Season(this.number, this.name, this.airDate, this.episodes);
  final int number;
  final String name;
  final DateTime? airDate;
  final List<Episode> episodes;

  Iterable<Episode> aired(DateTime now) => episodes.where((e) => e.airedBy(now));

  factory Season.fromJson(Map j) => Season(
        j['n'] as int,
        j['name'] as String? ?? '',
        parseDate(j['air']),
        [for (final e in (j['eps'] as List? ?? [])) Episode.fromJson(e as Map)],
      );
  Map<String, dynamic> toJson() => {
        'n': number,
        'name': name,
        'air': airDate?.toIso8601String().substring(0, 10),
        'eps': [for (final e in episodes) e.toJson()],
      };
}

/// Informações públicas da obra, vindas do TMDB. Nada pessoal fica aqui.
class Meta {
  Meta({
    required this.tmdbId,
    required this.isTv,
    required this.title,
    required this.originalTitle,
    this.overview = '',
    this.year,
    this.poster,
    this.genreIds = const [],
    this.genres = const [],
    this.runtime,
    this.ended = false,
    this.seasons = const [],
    this.providers = const {},
    this.logos,
    this.providersLink,
    this.fetchedAt = 0,
  });

  final int tmdbId;
  final bool isTv;
  final String title;
  final String originalTitle;
  final String overview;
  final int? year;
  final String? poster;
  final List<int> genreIds;
  final List<String> genres;
  final int? runtime;
  final bool ended;
  final List<Season> seasons;

  /// Tipo de oferta (assinatura, grátis, aluguel, compra) -> serviços.
  final Map<String, List<String>> providers;
  /// Serviço -> logo no TMDB. Nulo em dados salvos antes da versão 1.1.
  final Map<String, String>? logos;
  final String? providersLink;

  /// Zero quando veio só de um resultado de busca, sem os detalhes.
  final int fetchedAt;

  String get id => '${isTv ? 'tv' : 'movie'}:$tmdbId';
  Category get category => Category.fromGenres(isTv, genreIds);

  /// Temporadas regulares. Os especiais (0) não contam para "terminei".
  Iterable<Season> get regular => seasons.where((s) => s.number > 0);

  Season? season(int n) => seasons.where((s) => s.number == n).firstOrNull;
  Episode? episode(int s, int e) =>
      season(s)?.episodes.where((x) => x.number == e).firstOrNull;

  int minutesFor(int s, int e) => (isTv ? episode(s, e)?.runtime : null) ?? runtime ?? 0;

  /// Incluídos na assinatura ou grátis, que é o que "entrou/saiu" compara.
  Set<String> get included => {
        ...?providers['assinatura'],
        ...?providers['gratis'],
      };

  factory Meta.fromJson(Map j) => Meta(
        tmdbId: j['tmdb'] as int,
        isTv: j['tv'] as bool,
        title: j['title'] as String,
        originalTitle: j['orig'] as String? ?? j['title'] as String,
        overview: j['over'] as String? ?? '',
        year: j['year'] as int?,
        poster: j['poster'] as String?,
        genreIds: (j['gids'] as List? ?? []).cast<int>(),
        genres: (j['genres'] as List? ?? []).cast<String>(),
        runtime: j['min'] as int?,
        ended: j['ended'] as bool? ?? false,
        seasons: [for (final s in (j['seasons'] as List? ?? [])) Season.fromJson(s as Map)],
        providers: {
          for (final e in (j['prov'] as Map? ?? {}).entries)
            e.key as String: (e.value as List).cast<String>(),
        },
        logos: (j['logos'] as Map?)?.cast<String, String>(),
        providersLink: j['link'] as String?,
        fetchedAt: j['at'] as int? ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'tmdb': tmdbId,
        'tv': isTv,
        'title': title,
        'orig': originalTitle,
        'over': overview,
        'year': year,
        'poster': poster,
        'gids': genreIds,
        'genres': genres,
        'min': runtime,
        'ended': ended,
        'seasons': [for (final s in seasons) s.toJson()],
        'prov': providers,
        'logos': logos,
        'link': providersLink,
        'at': fetchedAt,
      };
}

/// O que é seu sobre um título, fora notas e datas.
class Entry {
  const Entry({
    this.wish = false,
    this.owned = false,
    this.dropped = false,
    this.hidden = false,
    this.category,
    this.note = '',
    this.addedAt = 0,
  });
  final bool wish;
  final bool owned;
  final bool dropped;

  /// Protegido por cadeado.
  final bool hidden;
  final Category? category;
  final String note;
  final int addedAt;

  Entry copyWith(
          {bool? wish, bool? owned, bool? dropped, bool? hidden, Category? category, String? note}) =>
      Entry(
        wish: wish ?? this.wish,
        owned: owned ?? this.owned,
        dropped: dropped ?? this.dropped,
        hidden: hidden ?? this.hidden,
        category: category ?? this.category,
        note: note ?? this.note,
        addedAt: addedAt,
      );

  factory Entry.fromJson(Map j) => Entry(
        wish: j['wish'] == true,
        owned: j['owned'] == true,
        dropped: j['dropped'] == true,
        hidden: j['hidden'] == true,
        category: Category.parse(j['cat']),
        note: j['note'] as String? ?? '',
        addedAt: j['added'] as int? ?? 0,
      );
  Map<String, dynamic> toJson() => {
        'wish': wish,
        'owned': owned,
        'dropped': dropped,
        'hidden': hidden,
        'cat': category?.name,
        'note': note,
        'added': addedAt,
      };
}

/// Avaliação de um filme (temporada 0) ou de uma temporada.
class Rating {
  const Rating(this.titleId, this.season,
      {this.score, this.seal, this.markers = const {}, this.comment = ''});
  final String titleId;
  final int season;
  final int? score;
  final Seal? seal;
  final Set<Marker> markers;
  final String comment;

  String get id => '$titleId:$season';
  bool get isEmpty => score == null && seal == null && markers.isEmpty && comment.isEmpty;

  /// Esta avaliação, com o que ficou em branco vindo de [old].
  Rating over(Rating? old) => old == null
      ? this
      : Rating(titleId, season,
          score: score ?? old.score,
          seal: seal ?? old.seal,
          markers: {...old.markers, ...markers},
          comment: comment.isEmpty ? old.comment : comment);

  factory Rating.fromJson(Map j) => Rating(
        j['title'] as String,
        j['season'] as int,
        score: j['score'] as int?,
        seal: Seal.parse(j['seal']),
        markers: {
          for (final m in Marker.values)
            if ((j['marks'] as List? ?? []).contains(m.name)) m,
        },
        comment: j['comment'] as String? ?? '',
      );
  Map<String, dynamic> toJson() => {
        'title': titleId,
        'season': season,
        'score': score,
        'seal': seal?.name,
        'marks': [for (final m in markers) m.name],
        'comment': comment,
      };
}

/// Quem usa o app. Cada perfil tem a própria lista, notas e datas.
class Profile {
  const Profile(this.id, this.name, this.avatar, [this.color]);
  final String id;
  final String name;
  final int avatar;

  /// Cor ARGB. Sem escolha, vale a do próprio ícone.
  final int? color;

  /// Dono de tudo que já existia antes dos perfis.
  static const main = 'main';

  factory Profile.fromJson(String id, Map j) =>
      Profile(id, j['name'] as String? ?? tr('Perfil'), j['avatar'] as int? ?? 0, j['color'] as int?);
  Map<String, dynamic> toJson() => {'name': name, 'avatar': avatar, 'color': ?color};
}

/// Uma vez que você assistiu a um filme ou episódio.
class Watch {
  const Watch(this.id, this.titleId, this.season, this.episode, this.at, this.minutes,
      {this.service, this.auto = false});
  final String id;
  final String titleId;
  final int season;
  final int episode;

  /// Nulo quando você não lembra a data. Fica fora dos relatórios.
  final DateTime? at;
  final int minutes;
  final String? service;
  final bool auto;

  String get slot => '$season:$episode';

  factory Watch.fromJson(String id, Map j) => Watch(
        id,
        j['title'] as String,
        j['season'] as int? ?? 0,
        j['ep'] as int? ?? 0,
        j['at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
        j['min'] as int? ?? 0,
        service: j['service'] as String?,
        auto: j['auto'] == true,
      );
  Map<String, dynamic> toJson() => {
        'title': titleId,
        'season': season,
        'ep': episode,
        'at': at?.millisecondsSinceEpoch,
        'min': minutes,
        'service': service,
        'auto': auto,
      };
}

/// Algo que o rastreador viu tocando.
class Detection {
  const Detection(this.id, this.service, this.texts, this.start, this.minutes,
      {this.status = 'pendente'});
  final String id;
  final String service;

  /// Textos crus informados pelo player: título, artista, álbum.
  final List<String> texts;
  final DateTime start;
  final int minutes;
  final String status;

  factory Detection.fromJson(String id, Map j) => Detection(
        id,
        j['service'] as String,
        (j['texts'] as List).cast<String>(),
        DateTime.fromMillisecondsSinceEpoch(j['start'] as int),
        j['min'] as int,
        status: j['status'] as String? ?? 'pendente',
      );
  Map<String, dynamic> toJson() => {
        'service': service,
        'texts': texts,
        'start': start.millisecondsSinceEpoch,
        'min': minutes,
        'status': status,
      };
}

/// Entrada ou saída de um título salvo em um streaming.
class ProviderEvent {
  const ProviderEvent(this.titleId, this.service, this.entered, this.at);
  final String titleId;
  final String service;
  final bool entered;
  final DateTime at;

  factory ProviderEvent.fromJson(Map j) => ProviderEvent(
        j['title'] as String,
        j['service'] as String,
        j['in'] as bool,
        DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
      );
  Map<String, dynamic> toJson() => {
        'title': titleId,
        'service': service,
        'in': entered,
        'at': at.millisecondsSinceEpoch,
      };
}

const _accents = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'ç': 'c', 'ñ': 'n',
};

/// Minúsculas, sem acento nem pontuação, preservando outros alfabetos.
String normalize(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    b.write(_accents[c] ?? c);
  }
  return b
      .toString()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();
}

/// Compara nomes sem depender de espaços: "Greys Anatomy" e "Grey's Anatomy".
String nameKey(String s) => normalize(s).replaceAll(' ', '');

String formatMinutes(int m) {
  if (m < 60) return '$m min';
  final h = m ~/ 60, r = m % 60;
  return r == 0 ? '${h}h' : '${h}h ${r.toString().padLeft(2, '0')}min';
}
