import 'package:path/path.dart' as p;

import 'models.dart';

const videoExts = {
  '.mkv', '.mp4', '.avi', '.mov', '.m4v', '.wmv', '.webm', '.ts', '.m2ts', '.mts', '.flv', //
  '.f4v', '.3gp', '.3g2', '.mpg', '.mpeg', '.vob', '.ogv', '.ogm', '.rm', '.rmvb', '.asf', '.divx', '.mxf',
};

bool isVideo(String path) => videoExts.contains(p.extension(path).toLowerCase());

/// O que o nome do arquivo e o das pastas dizem sobre o vídeo.
class FileGuess {
  const FileGuess(this.films, this.shows, this.folders, this.season, this.episode, this.sure,
      {this.likely = false});

  /// Nomes possíveis se for um filme, com o ano que veio junto.
  final List<(String, int?)> films;

  /// Nomes possíveis se for um episódio.
  final List<String> shows;

  /// Nomes das pastas, da mais próxima para fora.
  final List<String> folders;
  final int? season;
  final int? episode;

  /// O nome traz um código de episódio, como S01E02.
  final bool sure;

  /// Tem jeito de filme ou episódio, e não de gravação pessoal.
  final bool likely;

  String? get show => shows.firstOrNull ?? folders.firstOrNull;
}

final _codes = [
  RegExp(r'\b[st](?:emp)?\.?\s*(\d{1,2})\s*[:.,\-–]?\s*e(?:p)?\.?\s*(\d{1,3})(?!\d)', caseSensitive: false),
  RegExp(r'\b(?:temporada|season)\s*(\d{1,2})\W+(?:epis[oó]dio|episode|ep|e|cap[ií]tulo)\.?\s*(\d{1,3})\b',
      caseSensitive: false),
  RegExp(r'\b(\d{1,2})x(\d{2,3})\b', caseSensitive: false),
];
final _onlyEpisode = RegExp(
    r'\b(?:epis[oó]dio|episode|ep|e|cap[ií]tulo|cap)\.?\s*(\d{1,3})\b',
    caseSensitive: false);

/// "[Grupo] Nome - 05": o número solto no fim, depois de um traço ou espaço.
final _loose = RegExp(r'(?:^|\s)[-–]?\s*(\d{1,3})(?:\s*v\d)?\s*(?:fim|final|end)?\s*$',
    caseSensitive: false);
final _seasonWord = RegExp(
    r'\b(?:(?:temporada|season|s|t)\s*(\d{1,2})|(\d{1,2})\s*[ªa]?\s*temporada)\b.*$',
    caseSensitive: false);
final _noise = RegExp(
    r'\b(\d{3,4}p|4k|uhd|hdr(10)?|10bits?|blu-?ray|brrip|bdrip|bd|web-?dl|web-?rip|web|hdtv|hdrip|dvdrip|dvd|hdcam|imax|'
    r'x26[45]|h ?26[45]|hevc|avc|av1|aac|e?ac3|ddp?5?|dts|dual|dublad[oa]|legendad[oa]|multi|proper|repack|remux|'
    r'nf|amzn|dsnp|hmax|atvp|extended|unrated|completo|complete)\b.*$',
    caseSensitive: false);
final _year = RegExp(r'\b(?:19|20)\d\d\b');

/// Datas inteiras são de câmera ou gravador de tela, não o ano de uma obra.
final _date = RegExp(r'(?:19|20)\d\d[-_. ]?(?:0\d|1[0-2])[-_. ]?[0-3]\d(?!\d)');
final _site = RegExp(r'^\W*www\.[^\s\]]+\]?\s*[-–_]*\s*', caseSensitive: false);

String _tidy(String s) => s
    .replaceFirst(_site, '')
    .replaceAll(RegExp(r'\[[^\]]*\]|\{[^}]*\}'), ' ')
    .replaceAll(RegExp(r'\((?!\d{4}\))[^)]*\)'), ' ')
    .replaceAll(RegExp(r'[._]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

Iterable<String> _showNames(String raw) sync* {
  final s = raw.replaceFirst(_noise, '').replaceFirst(RegExp(r'[\s\-–|:]+$'), '');
  yield s.replaceFirst(RegExp(r'\(?\b(?:19|20)\d\d\)?\s*$'), '');
  yield s;
  yield* s.split(RegExp(r'\s[-–|]\s'));
}

List<String> _names(Iterable<String> raw) =>
    {for (final n in raw.map(normalize)) if (n.isNotEmpty) n}.toList();

FileGuess parseFile(String path) {
  final base = _tidy(p.basenameWithoutExtension(path));
  int? season, episode;
  var sure = false;
  var head = base;
  for (final re in _codes) {
    final m = re.firstMatch(base);
    if (m == null) continue;
    (season, episode) = (int.parse(m[1]!), int.parse(m[2]!));
    head = base.substring(0, m.start);
    sure = true;
    break;
  }
  final clean = base.replaceFirst(_noise, '');
  if (episode == null) {
    final m = _onlyEpisode.firstMatch(clean) ?? _loose.firstMatch(clean);
    if (m != null) {
      episode = int.parse(m[1]!);
      head = clean.substring(0, m.start);
    }
  }
  final shows = <String>[];
  if (_seasonWord.firstMatch(head) case final RegExpMatch m when m.start > 0) {
    season ??= int.parse(m[1] ?? m[2]!);
    shows.addAll(_showNames(head.substring(0, m.start)));
  }
  shows.addAll(_showNames(head));

  // O ano às vezes é do título ("Blade Runner 2049"): tenta com e sem ele.
  final years = _year.allMatches(clean).where((m) => m.start > 0).toList();
  final films = {
    (normalize(clean), null),
    for (final m in years.reversed) (normalize(clean.substring(0, m.start)), int.parse(m[0]!)),
  }.where((f) => f.$1.isNotEmpty).toList();

  // "Goblin/Temporada 1/05.mkv": o nome e a temporada vêm das pastas.
  final folders = <String>[];
  for (final d in p.split(p.dirname(path)).reversed.take(2)) {
    final t = _tidy(d);
    final m = _seasonWord.firstMatch(t);
    if (m != null) season ??= int.parse(m[1] ?? m[2]!);
    folders.addAll(_showNames(m == null ? t : t.substring(0, m.start)));
  }
  return FileGuess(films, _names(shows), _names(folders), season, episode, sure,
      likely: sure || (!_date.hasMatch(base) && (years.isNotEmpty || clean != base)));
}

/// Ordem que as pessoas esperam: "ep 2" antes de "ep 10".
int naturalCompare(String a, String b) {
  final re = RegExp(r'\d+|\D+');
  final x = re.allMatches(a.toLowerCase()).map((m) => m[0]!).toList();
  final y = re.allMatches(b.toLowerCase()).map((m) => m[0]!).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final nx = BigInt.tryParse(x[i]), ny = BigInt.tryParse(y[i]);
    final c = nx != null && ny != null ? nx.compareTo(ny) : x[i].compareTo(y[i]);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}
