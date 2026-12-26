import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import 'library.dart';
import 'models.dart';

/// O que foi possível entender dos textos do player.
class Parsed {
  const Parsed(this.names, this.season, this.episode);

  /// Possíveis nomes, já normalizados.
  final List<String> names;
  final int? season;
  final int? episode;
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
  return Parsed(names, season, episode);
}

class Match {
  const Match(this.title, this.season, this.episode);
  final Work title;
  final int? season;
  final int? episode;
  bool get complete => !title.meta.isTv || (season != null && episode != null);
}

/// Procura na sua biblioteca, pelo título em português ou no original.
Match? matchLibrary(Iterable<Work> titles, Iterable<String> texts) {
  final p = parseTexts(texts);
  for (final name in p.names) {
    for (final t in titles) {
      if (normalize(t.meta.title) != name && normalize(t.meta.originalTitle) != name) continue;
      if (!t.meta.isTv) return Match(t, 0, 0);
      if (p.season != null && t.meta.episode(p.season!, p.episode!) != null) {
        return Match(t, p.season, p.episode);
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
  return null;
}

final _generic = RegExp(r'^(episodio|episode) \d+$');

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

  /// Android: o serviço nativo guarda as sessões mesmo com o app fechado.
  Future<void> drain() async {
    if (!Platform.isAndroid) return;
    final raw = await _channel.invokeMethod<String>('drain');
    for (final j in (jsonDecode(raw ?? '[]') as List).cast<Map>()) {
      await record(
          Playing(j['service'] as String, _clean(RegExp(r'(?!)'), (j['texts'] as List).cast<String>())),
          DateTime.fromMillisecondsSinceEpoch(j['start'] as int),
          (j['played'] as int) ~/ 60000);
    }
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
    if (minutes < minMinutes) return;
    final m = matchLibrary(library.titles, p.texts);
    final d = Detection(const Uuid().v4(), p.service, p.texts, start, minutes);
    var status = 'pendente';
    if (m != null && m.complete) {
      final total = m.title.meta.minutesFor(m.season!, m.episode!);
      if (total > 0 && minutes >= total * 0.6) {
        await library.watch(m.title.meta, [(m.season!, m.episode!)], start,
            minutes: minutes, service: p.service, auto: true);
        status = 'automatico';
      }
    }
    await library.store.put('detect', d.id, {...d.toJson(), 'status': status});
  }
}
