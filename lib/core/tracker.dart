import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import 'lang.dart';
import 'library.dart';
import 'look_up.dart';
import 'models.dart';
import 'tmdb.dart';
import 'video_name.dart';

/// O que foi possível entender dos textos do player.
class Parsed {
  const Parsed(this.names, this.season, this.episode, this.episodeName);

  /// Possíveis nomes, já normalizados.
  final List<String> names;
  final int? season;
  final int? episode;

  /// O que veio depois do código: "T1:E7 - Nome".
  final String? episodeName;

  /// O player não disse a série, só o episódio.
  bool get noShow =>
      season != null && names.every((n) => ' ${episodeName ?? ''} '.contains(' $n '));
}

final _seasonEpisode = [
  RegExp(r'\b[st](?:emp)?\.?\s*(\d{1,2})\s*[:.,\-–]?\s*e(?:p)?\.?\s*(\d{1,3})\b', caseSensitive: false),
  RegExp(r'\b(?:temporada|season)\s*(\d{1,2})\W+(?:epis[oó]dio|episode|ep)\.?\s*(\d{1,3})\b',
      caseSensitive: false),
  RegExp(r'\b(\d{1,2})x(\d{2,3})\b', caseSensitive: false),
];
final _fileNoise = RegExp(
    r'\b(19\d\d|20\d\d|480p|720p|1080p|2160p|4k|bluray|brrip|bdrip|web-?dl|webrip|web|hdtv|dvdrip|x264|x265|h264|h265|hevc|dual|dublado|legendado)\b.*$',
    caseSensitive: false);
final _videoFile = RegExp(r'\.(mkv|mp4|avi|mov|m4v|wmv|webm|ts)$', caseSensitive: false);

Parsed parseTexts(Iterable<String> texts) {
  int? season, episode;
  String? episodeName;
  final names = <String>[];
  for (var t in texts) {
    final isFile = _videoFile.hasMatch(t.trim());
    if (isFile) t = t.trim().replaceFirst(_videoFile, '').replaceAll(RegExp(r'[._]'), ' ');
    var cut = t.length;
    for (final re in _seasonEpisode) {
      final m = re.firstMatch(t);
      if (m == null) continue;
      season ??= int.parse(m[1]!);
      episode ??= int.parse(m[2]!);
      cut = m.start;
      final rest = normalize(t.substring(m.end));
      if (!isFile && rest.isNotEmpty && !_generic.hasMatch(rest)) episodeName ??= rest;
      break;
    }
    // "Série S01E02 Nome": o nome da série vem antes do código.
    var head = t.substring(0, cut);
    if (isFile) head = head.replaceFirst(_fileNoise, '');
    for (final n in [head, ...head.split(RegExp(r'\s[-–|]\s|:\s'))]) {
      final v = normalize(n);
      if (v.isNotEmpty && !names.contains(v)) names.add(v);
    }
  }
  return Parsed(names, season, episode, episodeName);
}

/// Os textos do player, sem repetir: "Nome · T1 E7".
String textsLabel(List<String> texts) {
  final p = parseTexts(texts);
  if (p.season == null) return texts.join(' · ');
  final names = texts.where((t) => !_seasonEpisode.any((r) => r.hasMatch(t)));
  if (names.isEmpty) return texts.join(' · ');
  return tr('{0} · T{1} E{2}', [names.join(' · '), p.season, p.episode]);
}

/// Só o episódio, quando o player não diz a série: "T1 E8 · Game Over".
String episodeLabel(List<String> texts) {
  final p = parseTexts(texts);
  var name = '';
  for (final t in texts) {
    final m = _seasonEpisode.map((r) => r.firstMatch(t)).nonNulls.firstOrNull;
    final rest = (m == null ? t : t.substring(m.end))
        .replaceFirst(RegExp(r'^[\s|:.\-–•]+'), '')
        .trim();
    if (rest.length > name.length) name = rest;
  }
  return [tr('T{0} E{1}', [p.season, p.episode]), if (name.isNotEmpty) name].join(' · ');
}

/// Séries suas que podem ser a de uma sessão sem nome: têm esse episódio, e
/// primeiro vêm as que você está vendo.
List<Work> candidates(Library lib, Detection d) {
  final p = parseTexts(d.texts);
  if (!p.noShow) return const [];
  int order(Work t) => switch (t.status) {
        Status.assistindo => 0,
        Status.querVer => 1,
        _ => 2,
      };
  DateTime last(Work t) =>
      t.lastWatched ?? DateTime.fromMillisecondsSinceEpoch(t.entry.addedAt);
  return [
    for (final t in lib.titles)
      if (t.meta.isTv && order(t) < 2 && t.meta.episode(p.season!, p.episode!) != null)
        if (t.timesSeen(p.season!, p.episode!) == 0) t,
  ]..sort((a, b) =>
      order(a) != order(b) ? order(a) - order(b) : last(b).compareTo(last(a)));
}

class Match {
  const Match(this.title, this.season, this.episode);
  final Work title;
  final int? season;
  final int? episode;
  bool get complete => !title.meta.isTv || (season != null && episode != null);
}

/// Sessões para conferir. No acesso normal, ficam de fora as que apontam para
/// um título oculto ou só citam o nome dele.
List<Detection> visiblePending(Library lib) {
  final hidden = _citesHidden(lib);
  return [for (final d in lib.pending) if (!hidden(d.texts)) d];
}

bool Function(List<String>) _citesHidden(Library lib) {
  if (lib.revealHidden) return (_) => false;
  final hidden = lib.hiddenTitles.toList();
  final names = {
    for (final t in hidden)
      for (final n in [t.meta.title, t.meta.originalTitle])
        if (normalize(n).length >= 4) ' ${normalize(n)} ',
  };
  return (texts) =>
      matchLibrary(hidden, texts) != null ||
      texts.any((t) => names.any(' ${normalize(t)} '.contains));
}

/// O palpite para uma sessão: pelo nome ou, se só veio o código do episódio,
/// a série do mesmo serviço em que você está no episódio anterior.
Match? suggest(Library lib, Detection d) {
  final found = lib.foundWorks.values.where((w) => !lib.concealedId(w.id));
  final m = matchLibrary([...lib.titles, ...found], d.texts);
  final p = parseTexts(d.texts);
  if (m != null || !p.noShow) return m;
  (Work, DateTime)? best;
  for (final t in lib.titles) {
    if (!t.meta.isTv || t.meta.episode(p.season!, p.episode!) == null) continue;
    for (final w in t.seen(p.season!, p.episode! - 1)) {
      final at = w.at;
      if (at == null || w.service != d.service || at.isAfter(d.start)) continue;
      if (d.start.difference(at).inDays > 14) continue;
      if (best == null || at.isAfter(best.$2)) best = (t, at);
    }
  }
  return best == null ? null : Match(best.$1, p.season, p.episode);
}

/// Procura na sua biblioteca, pelo título em português ou no original.
Match? matchLibrary(Iterable<Work> titles, Iterable<String> texts) {
  final p = parseTexts(texts);
  for (final name in p.names) {
    for (final t in titles) {
      if (normalize(t.meta.title) != name && normalize(t.meta.originalTitle) != name) continue;
      if (!t.meta.isTv) return Match(t, 0, 0);
      if (p.season != null) {
        final e = t.meta.episode(p.season!, p.episode!);
        // Um nome que é o do episódio pode coincidir com o de outra série.
        if (name == p.episodeName && normalize(e?.name ?? '') != name) continue;
        if (e != null) return Match(t, p.season, p.episode);
      }
      // Sem o código, tenta achar pelo nome do episódio.
      for (final s in t.meta.regular) {
        for (final e in s.episodes) {
          final n = normalize(e.name);
          if (n.isNotEmpty && n != name && p.names.contains(n) && !_generic.hasMatch(n)) {
            return Match(t, s.number, e.number);
          }
        }
      }
      return Match(t, null, null);
    }
  }
  // Alguns apps não dizem a série, só "T1:E7 - Nome do episódio".
  if (!p.noShow || p.episodeName == null) return null;
  final same = {
    for (final t in titles)
      if (t.meta.isTv && normalize(t.meta.episode(p.season!, p.episode!)?.name ?? '') == p.episodeName)
        t.id: t,
  };
  return same.length == 1 ? Match(same.values.single, p.season, p.episode) : null;
}

final _generic = RegExp(r'^(episodio|episode|ep|capitulo|chapter|parte|part|aula|dia|day)? ?\d+$');

/// Serviços reconhecidos pelo título da janela do navegador.
final webServices = {
  'Netflix': RegExp(r'\bnetflix\b', caseSensitive: false),
  'Disney+': RegExp(r'disney\s*\+|disney plus', caseSensitive: false),
  'Prime Video': RegExp(r'prime\s*video', caseSensitive: false),
  'HBO Max': RegExp(r'\bhbo\s*max\b', caseSensitive: false),
  'Globoplay': RegExp(r'globoplay', caseSensitive: false),
  'Paramount+': RegExp(r'paramount\s*\+|paramount plus', caseSensitive: false),
  'Apple TV': RegExp(r'apple\s*tv', caseSensitive: false),
  'Crunchyroll': RegExp(r'crunchyroll', caseSensitive: false),
  'MUBI': RegExp(r'\bmubi\b', caseSensitive: false),
  'Stremio': RegExp(r'stremio', caseSensitive: false),
  'Plex': RegExp(r'\bplex\b', caseSensitive: false),
};
const _browsers = ['chrome', 'msedge', 'firefox', 'brave', 'opera', 'vivaldi'];
const _players = ['vlc', 'mpc-hc64', 'mpc-hc', 'mpc-be64', 'mpv', 'potplayermini64'];
final _playerSuffix = RegExp(
    r'\s+[-–]\s+(VLC media player|Reprodutor de m[ií]dias VLC|MPC-HC.*|MPC-BE.*|mpv|PotPlayer)$',
    caseSensitive: false);
final _browserSuffix = RegExp(
    r'\s+[-–—]\s+(Google Chrome|Microsoft.{0,2} Edge|Mozilla Firefox|Brave|Opera|Vivaldi).*$');

class Playing {
  const Playing(this.service, this.texts);
  final String service;
  final List<String> texts;
  String get key => '$service|${texts.join('|')}';
}

/// Interpreta a foto do Windows: sessões de mídia e janelas abertas.
/// Só passam streamings conhecidos e players de vídeo. O resto é descartado.
List<Playing> interpretWindows(List<Map> sessions, List<Map> windows) {
  final out = <Playing>[];
  for (final s in sessions.where((s) => s['playing'] == true)) {
    final app = (s['app'] as String).toLowerCase();
    final texts = [
      for (final k in ['title', 'artist', 'album'])
        if ((s[k] as String? ?? '').trim().isNotEmpty) (s[k] as String).trim(),
    ];
    final browser = _browsers.where(app.contains).firstOrNull;
    if (browser != null || app.contains('firefox')) {
      final mediaTitle = normalize(texts.firstOrNull ?? '');
      for (final w in windows.where((w) => _browsers.contains(_exe(w)))) {
        final title = (w['title'] as String).replaceFirst(_browserSuffix, '');
        final service = webServices.entries.where((e) => e.value.hasMatch(title)).firstOrNull;
        if (service == null) continue;
        // Outra aba tocando (música, YouTube) não conta como streaming.
        final generic = mediaTitle.isEmpty || service.value.hasMatch(texts.first);
        final sameTab = normalize(title).contains(mediaTitle);
        // Janela só com o nome do serviço: o título vem do player.
        final bare = _clean(service.value, [title]).isEmpty;
        if (!generic && !sameTab && !bare) continue;
        out.add(Playing(service.key, _clean(service.value, [...texts, title])));
        break;
      }
    } else {
      final service = webServices.entries.where((e) => e.value.hasMatch(app)).firstOrNull;
      if (service != null) {
        out.add(Playing(service.key, _clean(service.value, texts)));
      } else if (app.contains('zunevideo') || app.contains('zunemusic')) {
        // O Media Player também toca música: só aceita se parecer vídeo.
        if (texts.any(_videoFile.hasMatch)) out.add(Playing('Arquivo pessoal', texts));
      }
    }
  }
  for (final w in windows.where((w) => _players.contains(_exe(w)))) {
    final title = (w['title'] as String).replaceFirst(_playerSuffix, '');
    if (_videoFile.hasMatch(title) || _seasonEpisode.any((r) => r.hasMatch(title))) {
      out.add(Playing('Arquivo pessoal', [title]));
    }
  }
  return out;
}

String _exe(Map w) => (w['process'] as String).toLowerCase().replaceFirst('.exe', '');

List<String> _clean(RegExp service, List<String> texts) {
  final out = <String>[];
  for (final t in texts) {
    final v = t
        .replaceAll(service, '')
        .replaceAll(RegExp(r'^[\s|:\-–•]+|[\s|:\-–•]+$'), '')
        .replaceFirst(RegExp(r'^(assistir|watch)\s+', caseSensitive: false), '')
        .trim();
    if (v.length > 1 && !out.contains(v)) out.add(v);
  }
  return out;
}

class _Session {
  _Session(this.playing, this.start) : last = start;
  final Playing playing;
  final DateTime start;
  DateTime last;
  Duration played = Duration.zero;
}

/// O que está aberto agora em um streaming, tocando ou pausado.
class Live {
  const Live(this.playing, this.minutes, {required this.paused, this.fraction});
  final Playing playing;
  final int minutes;
  final bool paused;

  /// Em que ponto do episódio você está, se o app informa.
  final double? fraction;
}

/// Junta o que o sistema vê tocando e transforma em registros.
class Tracker {
  Tracker(this.library);
  final Library library;

  static const _channel = MethodChannel('netme/media');
  static const minMinutes = 5;
  static const _tick = Duration(seconds: 15);
  static const _gap = Duration(minutes: 10);

  final Map<String, _Session> _open = {};
  Timer? _timer;

  bool get enabled => library.store.local('tracking') == '1';

  /// No Android, abre a tela do sistema em que você autoriza a leitura.
  Future<void> setEnabled(bool on) async {
    await library.store.setLocal('tracking', on ? '1' : '0');
    if (Platform.isAndroid) await _channel.invokeMethod('setTracking', on);
    on ? start() : await stop();
  }

  /// No Android, só a versão instalada pelo cabo traz a detecção.
  Future<bool> available() async =>
      !Platform.isAndroid || await _channel.invokeMethod<bool>('canDetect') == true;
  Future<bool> hasAccess() async =>
      !Platform.isAndroid || await _channel.invokeMethod<bool>('hasAccess') == true;
  Future<void> openAccessSettings() => _channel.invokeMethod('openAccessSettings');

  void start() {
    if (!enabled || _timer != null) return;
    if (Platform.isWindows) _timer = Timer.periodic(_tick, (_) => _poll());
    if (Platform.isAndroid) drain();
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    for (final s in _open.values.toList()) {
      await _finish(s);
    }
    _open.clear();
  }

  // Uma gravação por vez: abrir e voltar ao app podem chamar juntos.
  Future<void> _queue = Future.value();
  Future<void> _inTurn(Future<void> Function() work) =>
      _queue = _queue.catchError((_) {}).then((_) => work());

  /// Android: o serviço nativo guarda as sessões mesmo com o app fechado.
  /// Com [again], tenta de novo identificar o que ficou para conferir.
  Future<void> drain({bool again = true}) => _inTurn(() async {
        if (Platform.isAndroid) {
          final raw = await _channel.invokeMethod<String>('drain');
          for (final j in (jsonDecode(raw ?? '[]') as List).cast<Map>()) {
            await record(_native(j), DateTime.fromMillisecondsSinceEpoch(j['start'] as int),
                (j['played'] as int) ~/ 60000);
          }
        }
        if (!again) return;
        // O título pode ter entrado na biblioteca, ou a internet ter voltado.
        for (final d in library.pending) {
          await _settle(d);
        }
      });

  Playing _native(Map j) => Playing(
      j['service'] as String, _clean(RegExp(r'(?!)'), (j['texts'] as List).cast<String>()));

  /// Em andamento agora, sem o que aponta para um oculto.
  Future<List<Live>> live() async {
    if (!enabled) return const [];
    final hidden = _citesHidden(library);
    final List<Live> all;
    if (Platform.isAndroid) {
      final raw = await _channel.invokeMethod<String>('live');
      all = [
        for (final j in (jsonDecode(raw ?? '[]') as List).cast<Map>())
          Live(_native(j), (j['played'] as int) ~/ 60000,
              paused: j['playing'] != true,
              fraction: (j['duration'] as int) > 0
                  ? ((j['position'] as int) / (j['duration'] as int)).clamp(0.0, 1.0)
                  : null),
      ];
    } else {
      final now = DateTime.now();
      all = [
        for (final s in _open.values)
          Live(s.playing, s.played.inMinutes, paused: now.difference(s.last) > _tick * 2),
      ];
    }
    return [
      for (final l in all)
        if (l.playing.texts.isNotEmpty && !hidden(l.playing.texts)) l,
    ];
  }

  Future<void> _poll() async {
    final snap = await _channel.invokeMapMethod<String, dynamic>('snapshot');
    if (snap == null) return;
    await observe(
        interpretWindows((snap['sessions'] as List).cast<Map>(), (snap['windows'] as List).cast<Map>()),
        DateTime.now());
  }

  Future<void> observe(List<Playing> now, DateTime at) async {
    for (final p in now) {
      final s = _open.putIfAbsent(p.key, () => _Session(p, at));
      final delta = at.difference(s.last);
      // Um salto grande é o PC que dormiu, não tempo assistido.
      if (delta <= _tick * 3) s.played += delta;
      s.last = at;
    }
    for (final e in _open.entries.toList()) {
      if (at.difference(e.value.last) > _gap) {
        _open.remove(e.key);
        await _finish(e.value);
      }
    }
  }

  Future<void> _finish(_Session s) => record(s.playing, s.start, s.played.inMinutes);

  /// Registra sozinho se tiver certeza. Na dúvida, deixa para você confirmar.
  Future<void> record(Playing p, DateTime start, int minutes) async {
    // Parou e continuou depois: é a mesma sessão, em pedaços.
    final coded = parseTexts(p.texts).season != null;
    final before = library.pending
        .where((d) =>
            d.service == p.service &&
            Playing(d.service, d.texts).key == p.key &&
            (coded || matchLibrary(library.allTitles, d.texts)?.title.meta.isTv == false) &&
            start.difference(d.start).abs() < _sameSitting)
        .firstOrNull;
    if (before != null) {
      final first = start.isBefore(before.start) ? start : before.start;
      final d = Detection(before.id, p.service, p.texts, first, before.minutes + minutes);
      await library.addDetection(d);
      await _settle(d);
      return;
    }
    if (minutes < minMinutes) return;
    final m = matchLibrary(library.allTitles, p.texts);
    // Voltou só para os créditos de algo que acabou de ser registrado.
    if (m != null && m.complete && !_enough(m, minutes)) {
      final again = m.title.seen(m.season!, m.episode!).any((w) =>
          w.auto && w.at != null && start.difference(w.at!).abs() < _sameSitting);
      if (again) return;
    }
    final d = Detection(const Uuid().v4(), p.service, p.texts, start, minutes);
    if (!await _settle(d)) await library.addDetection(d);
  }

  static const _sameSitting = Duration(hours: 24);

  bool _enough(Match m, int minutes) {
    final total = m.title.meta.minutesFor(m.season!, m.episode!);
    return total > 0 && minutes >= total * .6;
  }

  /// Marca como visto se souber o que é e você viu o bastante.
  Future<bool> _settle(Detection d) async {
    final m = matchLibrary(library.allTitles, d.texts) ??
        matchLibrary(library.foundWorks.values, d.texts) ??
        await _online(d);
    if (m == null || !m.complete || !_enough(m, d.minutes)) return false;
    await library.watch(m.title.meta, [(m.season!, m.episode!)], d.start,
        minutes: d.minutes, service: d.service, auto: true);
    await library.addDetection(
        Detection(d.id, d.service, d.texts, d.start, d.minutes, status: 'automatico'));
    return true;
  }

  final _asked = <String>{};

  /// O título não precisa estar salvo: procura no TMDB pelo nome exato.
  Future<Match?> _online(Detection d) async {
    if (library.tmdbKey.isEmpty || d.service == 'Arquivo pessoal') return null;
    final p = parseTexts(d.texts);
    if (p.names.isEmpty || !_asked.add(d.id)) return null;
    try {
      final (Meta, int, int)? hit;
      if (p.season != null) {
        hit = await lookUp(library.tmdb,
            FileGuess(const [], p.names, const [], p.season, p.episode, true),
            episodeName: p.episodeName);
      } else {
        hit = await _onlineFilm(p.names.first);
      }
      if (hit == null) return null;
      await library.rememberFound(hit.$1);
      return Match(
          library.find(hit.$1.id) ?? library.foundWorks[hit.$1.id]!, hit.$2, hit.$3);
    } on ApiException {
      _asked.remove(d.id); // sem internet agora: tenta na próxima vez
      return null;
    }
  }

  /// Sem código de episódio, só serve se uma única obra tem esse nome.
  Future<(Meta, int, int)?> _onlineFilm(String name) async {
    final same = [
      for (final m in await library.tmdb.search(name))
        if (nameKey(m.title) == nameKey(name) || nameKey(m.originalTitle) == nameKey(name)) m,
    ];
    if (same.length != 1 || same.single.isTv) return null;
    return (await library.tmdb.details(false, same.single.tmdbId), 0, 0);
  }
}
