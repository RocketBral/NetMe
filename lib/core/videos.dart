import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'covers.dart' show folderSize;
import 'lang.dart';
import 'library.dart';
import 'look_up.dart';
import 'models.dart';
import 'player_host.dart';
import 'recycle.dart';
import 'subtitles.dart';
import 'tracker.dart';
import 'video_name.dart';

class VideoFile {
  const VideoFile(this.path, this.size, this.modified);
  final String path;
  final int size;
  final int modified;

  String get folder => p.dirname(path);
  String get name => p.basenameWithoutExtension(path);
}

/// O episódio ou filme (0, 0) da biblioteca a que um arquivo corresponde.
class VideoMatch {
  const VideoMatch(this.title, this.season, this.episode);
  final Work title;
  final int season;
  final int episode;

  bool get seen => title.timesSeen(season, episode) > 0;
  String get label =>
      title.meta.isTv ? tr('{0} · T{1} E{2}', [title.meta.title, season, episode]) : title.meta.title;

  /// "T01 E02 (S01 E02)"
  String get code {
    String two(int v) => v.toString().padLeft(2, '0');
    return tr('T{0} E{1} (S{2} E{3})', [two(season), two(episode), two(season), two(episode)]);
  }
}

/// Onde você parou em um arquivo. Em segundos.
class Progress {
  const Progress(this.position, this.duration, this.played, this.at, {this.done = false});
  final int position;
  final int duration;

  /// Quanto do vídeo passou de verdade, sem contar os saltos.
  final int played;
  final int at;

  /// Já entrou no registro como visto.
  final bool done;

  double get fraction => duration <= 0 ? 0 : (position / duration).clamp(0.0, 1.0);
  bool get resumable => !done && position > 10 && fraction < _end;

  /// Daqui em diante, o vídeo conta como concluído.
  static const _end = .95;

  /// Chegou ao fim sem ter pulado mais da metade: arrastar a barra só para
  /// espiar o final não conta.
  bool get finished => duration > 0 && fraction >= _end && played >= duration * .5;

  int get minutes => max(1, (duration / 60).round());

  factory Progress.fromJson(Map j) => Progress(
      j['p'] as int, j['d'] as int, j['w'] as int? ?? 0, j['t'] as int? ?? 0,
      done: j['done'] == true);
  Map<String, dynamic> toJson() =>
      {'p': position, 'd': duration, 'w': played, 't': at, if (done) 'done': true};
}

/// Na raiz de um disco do Windows, o que não tem vídeos seus.
const _system = {
  'windows', 'program files', 'program files (x86)', 'programdata', 'system volume information', //
};

/// Percorre as pastas. Roda fora da tela, porque pode levar segundos.
List<VideoFile> scanVideos(List<String> roots) {
  final out = <VideoFile>[];
  void walk(Directory d) {
    final List<FileSystemEntity> items;
    try {
      items = d.listSync(followLinks: false);
    } on FileSystemException {
      return; // sem acesso a esta pasta
    }
    if (items.any((f) => p.basename(f.path) == '.nomedia')) return;
    for (final f in items) {
      final name = p.basename(f.path);
      if (name.startsWith('.') || name.startsWith(r'$')) continue;
      if (f is Directory) {
        if (p.basename(d.path) == 'Android' && (name == 'data' || name == 'obb')) continue;
        if (d.parent.path == d.path && _system.contains(name.toLowerCase())) continue;
        walk(f);
      } else if (f is File && isVideo(name)) {
        final s = f.statSync();
        if (s.size > 0) out.add(VideoFile(f.path, s.size, s.modified.millisecondsSinceEpoch));
      }
    }
  }

  for (final r in roots) {
    // Uma pasta dentro de outra da lista já será percorrida.
    if (!roots.any((o) => o != r && p.isWithin(o, r))) walk(Directory(r));
  }
  return out..sort((a, b) => naturalCompare(a.path, b.path));
}

/// Vídeos deste aparelho e a ligação deles com os seus títulos.
class Videos extends ChangeNotifier {
  Videos(this.library) {
    library.addListener(_changed);
  }
  final Library library;

  static final host = PlayerHost.instance;
  static final supported = Platform.isAndroid || Platform.isWindows;
  static const service = 'Arquivo pessoal';

  bool access = !Platform.isAndroid;
  bool scanning = false;
  bool scanned = false;
  bool _again = false;
  List<VideoFile> _files = const [];

  /// Abertos pelo explorador de arquivos, fora das pastas procuradas.
  final _loose = <String, VideoFile>{};

  /// No Windows, as pastas em que procuro.
  List<String> roots = const [];

  // Refeitos quando algo muda na biblioteca ou nos arquivos.
  Map<String, VideoMatch>? _matches;
  List<VideoFile>? _visible;
  Map<String, VideoFile>? _bySlot;

  @visibleForTesting
  set files(List<VideoFile> v) {
    _files = v;
    _changed();
  }

  @override
  void dispose() {
    library.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    _matches = null;
    _visible = null;
    _bySlot = null;
    notifyListeners();
  }

  // ---- Procura ----

  /// Também percebe a permissão dada ou tirada nos ajustes do Android.
  Future<void> refresh() async {
    if (!supported) return;
    if (scanning) {
      _again = true;
      return;
    }
    scanning = true;
    try {
      access = await host.hasFiles();
      if (access) {
        roots = await host.roots(library.store);
        _files = await compute(scanVideos, roots);
        scanned = true;
      } else {
        _files = const [];
      }
    } finally {
      scanning = false;
      _changed();
    }
    if (_again) {
      _again = false;
      await refresh();
    }
  }

  Future<void> askAccess() => host.askFiles();

  Future<void> setRoots(List<String> folders) async {
    roots = folders;
    await library.store.setLocal('videoRoots', jsonEncode(folders));
    await refresh();
  }

  /// O nome de um título oculto não aparece nem na lista de pastas.
  List<String> get visibleRoots {
    _all;
    return [
      for (final r in roots)
        if (library.revealHidden || !_hiddenNames.any(' ${normalize(r)} '.contains)) r,
    ];
  }

  VideoFile open(String path) {
    final known = _files.where((f) => p.equals(f.path, path)).firstOrNull;
    if (known != null) return known;
    final s = File(path).statSync();
    final f = VideoFile(path, s.size, s.modified.millisecondsSinceEpoch);
    _loose[path] = f;
    _changed();
    return f;
  }

  /// Pastas escolhidas. Nulo procura em tudo.
  Set<String>? get chosen {
    final raw = library.store.local('videoFolders');
    return raw == null ? null : (jsonDecode(raw) as List).cast<String>().toSet();
  }

  Future<void> choose(Set<String>? folders) => library.store
      .setLocal('videoFolders', folders == null ? null : jsonEncode(folders.toList()..sort()));

  /// Todas as pastas com vídeo, para escolher entre elas.
  Map<String, int> get allFolders => _count(_files.where((f) => !_secret(f)));

  Map<String, int> _count(Iterable<VideoFile> files) {
    final out = <String, int>{};
    for (final f in files) {
      out[f.folder] = (out[f.folder] ?? 0) + 1;
    }
    return out;
  }

  /// O que pode aparecer agora: das pastas escolhidas e sem títulos ocultos.
  List<VideoFile> get files => _visible ??= _see();

  List<VideoFile> _see() {
    final only = chosen;
    return [
      for (final f in _files)
        if (only == null || only.any((d) => f.folder == d || p.isWithin(d, f.folder)))
          if (!_secret(f)) f,
    ];
  }

  Set<String> _hiddenNames = const {};

  /// Ligado a um título oculto, ou só com o nome dele no caminho.
  bool _secret(VideoFile f) {
    if (library.revealHidden) return false;
    final m = _all[f.path];
    if (m != null) return library.concealed(m.title);
    return _hiddenNames.isNotEmpty && _hiddenNames.any(' ${normalize(f.path)} '.contains);
  }

  // ---- Ligação com a biblioteca ----

  Map<String, VideoMatch> get _all => _matches ??= _match();

  VideoMatch? matchOf(VideoFile f) => _all[f.path];

  Map<String, VideoMatch> _match() {
    _hiddenNames = {
      for (final t in library.hiddenTitles)
        for (final n in [t.meta.title, t.meta.originalTitle])
          if (normalize(n).length >= 4) ' ${normalize(n)} ',
    };
    final files = {for (final f in _files) f.path: f, ..._loose}.values;
    if (files.isEmpty) return {};
    final films = <String, List<Work>>{}, shows = <String, List<Work>>{};
    for (final t in library.allTitles) {
      for (final n in {nameKey(t.meta.title), nameKey(t.meta.originalTitle)}) {
        if (n.isNotEmpty) (t.meta.isTv ? shows : films).putIfAbsent(n, () => []).add(t);
      }
    }
    final perFolder = _count(files);
    final links = _links, found = library.foundWorks;
    return {
      for (final f in files)
        f.path: ?_matchOne(f, links, found, films, shows, perFolder[f.folder] == 1),
    };
  }

  VideoMatch? _matchOne(VideoFile f, Map<String, dynamic> links, Map<String, Work> found,
      Map<String, List<Work>> films, Map<String, List<Work>> shows, bool alone) {
    VideoMatch? slot(String id, int s, int e) {
      final t = library.find(id) ?? found[id];
      if (t == null) return null;
      if (!t.meta.isTv) return VideoMatch(t, 0, 0);
      return t.meta.episode(s, e) == null ? null : VideoMatch(t, s, e);
    }

    final g = parseFile(f.path);
    if (links[f.path] case final Map l) {
      return l['t'] == null ? null : slot(l['t'] as String, l['s'] as int, l['e'] as int);
    }
    final season = g.season ?? 1;
    if (links[_rule(f, g)] case final Map l when g.episode != null) {
      final sameSeason = season == l['ps'];
      final m = slot(l['t'] as String, sameSeason ? l['s'] as int : season,
          g.episode! + (sameSeason ? (l['e'] as int) - (l['pe'] as int) : 0));
      if (m != null) return m;
    }
    if (g.episode != null) {
      for (final n in [...g.shows, ...g.folders]) {
        for (final t in shows[nameKey(n)] ?? const <Work>[]) {
          final m = slot(t.id, season, g.episode!);
          if (m != null) return m;
        }
      }
    }
    if (g.sure) return null;
    for (final (name, year) in [
      ...g.films,
      if (alone) for (final n in g.folders) (n, null),
    ]) {
      for (final t in films[nameKey(name)] ?? const <Work>[]) {
        final y = t.meta.year;
        if (year == null || y == null || (y - year).abs() <= 1) return VideoMatch(t, 0, 0);
      }
    }
    return null;
  }

  /// O arquivo de um filme (0, 0) ou episódio, se estiver no aparelho.
  VideoFile? fileOf(String titleId, int season, int episode) {
    final index = _bySlot ??= {
      for (final f in files.reversed)
        if (_all[f.path] case final VideoMatch m) '${m.title.id}:${m.season}:${m.episode}': f,
    };
    return index['$titleId:$season:$episode'];
  }

  String _rule(VideoFile f, FileGuess g) => 'serie:${f.folder}|${g.show}';

  final _parsed = <String, (String, Map<String, dynamic>)>{};

  /// Uma cópia do que está guardado para o perfil em uso.
  Map<String, dynamic> _map(String key) {
    final slot = '$key:${library.profile.id}';
    final raw = library.store.local(slot) ?? '{}';
    if (_parsed[slot]?.$1 != raw) {
      _parsed[slot] = (raw, (jsonDecode(raw) as Map).cast<String, dynamic>());
    }
    return {..._parsed[slot]!.$2};
  }
  Map<String, dynamic> get _links => _map('links');

  Future<void> _saveLinks(Map<String, dynamic> l) =>
      library.store.setLocal('links:${library.profile.id}', jsonEncode(l));

  /// Liga o arquivo a um título. Num episódio, os irmãos da pasta vão juntos.
  Future<void> link(VideoFile f, Meta meta, int season, int episode) async {
    await library.ensure(meta);
    await _link(f, meta, season, episode);
    await _recordDone(meta.id, linked: true);
  }

  Future<void> _link(VideoFile f, Meta meta, int season, int episode) async {
    final l = _links, g = parseFile(f.path);
    final to = {'t': meta.id, 's': season, 'e': episode};
    l[f.path] = to;
    if (meta.isTv && g.episode != null) {
      l[_rule(f, g)] = {...to, 'ps': g.season ?? 1, 'pe': g.episode};
    }
    await _saveLinks(l);
  }

  Future<void> unlink(VideoFile f) async {
    final l = _links;
    l[f.path] = {'t': null};
    l.remove(_rule(f, parseFile(f.path)));
    await _saveLinks(l);
  }

  // ---- Identificação pela internet ----

  bool get canIdentify => library.tmdbKey.isNotEmpty;

  /// Você disse que este arquivo não é o título encontrado.
  bool _refused(VideoFile f) => switch (_links[f.path]) {
        final Map l => l['t'] == null,
        _ => false,
      };

  /// Procura no TMDB pelo nome do arquivo. Só aceita quando o nome é o mesmo.
  Future<VideoMatch?> identify(VideoFile f) async {
    final known = matchOf(f);
    if (known != null || !canIdentify || _refused(f)) return known;
    final meta = await lookUp(library.tmdb, parseFile(f.path));
    if (meta == null || library.concealedId(meta.$1.id)) return null;
    await library.rememberFound(meta.$1);
    await _link(f, meta.$1, meta.$2, meta.$3);
    await _recordDone(meta.$1.id, linked: false);
    return matchOf(f);
  }

  // ---- Onde parou ----

  Progress? progressOf(VideoFile f) => switch (_map('progress')[f.path]) {
        final Map j => Progress.fromJson(j),
        _ => null,
      };

  /// Clipes curtos não entram em "Continuar".
  static const worthResuming = Duration(minutes: 5);

  /// Começados e não terminados, do mais recente ao mais antigo.
  List<(VideoFile, Progress)> get started {
    final all = _map('progress');
    return [
      for (final f in files)
        if (all[f.path] case final Map j)
          if (Progress.fromJson(j) case final Progress x 
              when x.resumable && x.duration >= worthResuming.inSeconds) (f, x),
    ]..sort((a, b) => b.$2.at.compareTo(a.$2.at));
  }

  /// Durante a reprodução, grava sem redesenhar o app.
  Future<void> saveProgress(VideoFile f, Progress? x, {bool quiet = false}) async {
    final all = _map('progress')..remove(f.path);
    if (x != null) all[f.path] = x.toJson();
    while (all.length > 300) {
      all.remove(all.keys.first); // os mais antigos ficam no começo
    }
    await library.store
        .setLocal('progress:${library.profile.id}', jsonEncode(all), quiet: quiet);
  }

  /// Você disse que terminou. Sem título ligado, só sai de "Continuar".
  Future<String> complete(VideoFile f) async {
    final m = matchOf(f), x = progressOf(f), now = DateTime.now();
    await saveProgress(f, Progress(x?.position ?? 0, x?.duration ?? 0, x?.played ?? 0,
        now.millisecondsSinceEpoch, done: true));
    if (m == null) return tr('Saiu de Continuar.');
    final concealed = library.concealed(m.title);
    await library.watch(m.title.meta, [(m.season, m.episode)], now,
        minutes: (x?.duration ?? 0) > 0 ? x!.minutes : null, service: service);
    return concealed ? tr('Salvo.') : tr('{0} marcado como visto.', [m.label]);
  }

  /// O que terminou antes de o app saber qual obra era entra no registro agora.
  /// Sem você ter ligado, só o que ainda espera na lista de sessões detectadas.
  Future<void> _recordDone(String titleId, {required bool linked}) async {
    for (final f in {for (final f in _files) f.path: f, ..._loose}.values.toList()) {
      final x = progressOf(f), m = matchOf(f);
      if (x == null || !x.done || m == null || m.title.id != titleId || m.seen) continue;
      final waiting = [
        for (final d in library.pending)
          if (d.service == service && d.texts.firstOrNull == p.basename(f.path)) d,
      ];
      if (!linked && waiting.isEmpty) continue;
      await library.watch(m.title.meta, [(m.season, m.episode)],
          waiting.firstOrNull?.start ?? DateTime.fromMillisecondsSinceEpoch(x.at),
          minutes: x.duration > 0 ? x.minutes : null, service: service, auto: true);
      for (final d in waiting) {
        await library.resolve(d, 'confirmado');
      }
    }
  }

  /// Registra o que terminou de tocar e devolve a mensagem para mostrar.
  Future<String?> finished(VideoFile f, DateTime start, int minutes) async {
    final m = matchOf(f);
    if (m == null) {
      if (_refused(f) || minutes < Tracker.minMinutes) return null;
      await library.addDetection(
          Detection(const Uuid().v4(), service, [p.basename(f.path)], start, minutes));
      return tr('Guardado para você dizer qual título é.');
    }
    final concealed = library.concealed(m.title);
    await library.watch(m.title.meta, [(m.season, m.episode)], start,
        minutes: minutes, service: service, auto: true);
    return concealed ? tr('Salvo.') : tr('{0} marcado como visto.', [m.label]);
  }

  // ---- Renomear e apagar ----

  /// As legendas com o nome deste vídeo, que devem ir junto com ele.
  static List<String> subtitlesOf(VideoFile f) => [
        for (final s in sidecars(f.path))
          if (p.basename(s.path).toLowerCase().startsWith('${f.name.toLowerCase()}.')) s.path,
      ];

  static final _forbidden = RegExp(r'[\\/:*?"<>|\x00-\x1f]');

  /// Muda o nome no aparelho, sem mexer na extensão, e leva junto as legendas,
  /// onde você parou e a ligação com o título.
  Future<VideoFile> rename(VideoFile f, String name) async {
    name = name.trim();
    if (name.isEmpty || name.startsWith('.') || name.endsWith('.')) {
      throw FormatException(tr('Dê um nome ao arquivo.'));
    }
    if (_forbidden.hasMatch(name)) {
      throw FormatException(tr('O nome não pode ter estes sinais: {0}', [r'\ / : * ? " < > |']));
    }
    if (name == f.name) return f;
    String under(String path, String base) => p.join(
        p.dirname(path), base + p.basename(path).substring(f.name.length));
    final to = under(f.path, name);
    // No Windows, só trocar maiúsculas é o mesmo arquivo.
    if (!p.equals(f.path, to) && await File(to).exists()) {
      throw FormatException(tr('Já existe um arquivo com esse nome.'));
    }
    final before = matchOf(f), subs = subtitlesOf(f);
    final preview = await _previewFiles(f);
    try {
      await File(f.path).rename(to);
      for (final s in subs) {
        final next = under(s, name);
        if (!await File(next).exists()) await File(s).rename(next);
      }
    } on FileSystemException {
      throw FormatException(tr('Não deu para renomear. O arquivo pode estar em uso.'));
    }
    final now = VideoFile(to, f.size, f.modified);
    await _forget(f, now);
    for (final (i, next) in (await _previewFiles(now)).indexed) {
      if (await preview[i].exists()) await preview[i].rename(next.path);
    }
    // Se o nome novo não diz mais o que é, continua valendo o que já se sabia.
    if (before != null && matchOf(now) == null) {
      await _saveLinks(_links
        ..[now.path] = {'t': before.title.id, 's': before.season, 'e': before.episode});
    }
    return now;
  }

  /// Apaga o arquivo e, se pedido, as legendas dele. O que você já viu continua
  /// registrado.
  Future<void> delete(VideoFile f, {bool subtitles = false}) async {
    final subs = subtitles ? subtitlesOf(f) : const <String>[];
    try {
      await discard(f.path);
    } on FileSystemException {
      throw FormatException(tr('Não deu para apagar. O arquivo pode estar em uso.'));
    }
    for (final path in subs) {
      await discard(path).catchError((_) {}); // sobra só uma legenda sem vídeo
    }
    for (final x in await _previewFiles(f)) {
      if (await x.exists()) await x.delete();
    }
    await _forget(f, null);
  }

  /// Troca [f] por [now] em tudo que está guardado, ou só tira, de todos os perfis.
  Future<void> _forget(VideoFile f, VideoFile? now) async {
    for (final u in library.profiles) {
      for (final kind in ['links', 'progress']) {
        final key = '$kind:${u.id}', raw = library.store.local('$kind:${u.id}');
        final all = jsonDecode(raw ?? '{}') as Map<String, dynamic>;
        if (!all.containsKey(f.path)) continue;
        final v = all.remove(f.path);
        if (now != null) all[now.path] = v;
        await library.store.setLocal(key, jsonEncode(all), quiet: true);
      }
    }
    _files = [
      for (final x in _files)
        if (x.path != f.path) x else ?now,
    ]..sort((a, b) => naturalCompare(a.path, b.path));
    if (_loose.remove(f.path) != null && now != null) _loose[now.path] = now;
    _changed();
  }

  // ---- Trilhas lembradas por pasta ----

  Map<String, dynamic> get _tracks =>
      (jsonDecode(library.store.local('videoTracks') ?? '{}') as Map).cast<String, dynamic>();

  String? remembered(VideoFile f, String type) => (_tracks[f.folder] as Map?)?[type] as String?;

  Future<void> remember(VideoFile f, String type, String track) async {
    final all = _tracks;
    all[f.folder] = {...?all[f.folder] as Map?, type: track};
    await library.store.setLocal('videoTracks', jsonEncode(all), quiet: true);
  }

  // ---- Miniaturas ----

  /// FNV-1a: nome curto e igual em todas as vezes que o app abre.
  static String _hash(String s) => utf8
      .encode(s)
      .fold(0xcbf29ce484222325, (h, b) => (h ^ b) * 0x100000001b3)
      .toUnsigned(63)
      .toRadixString(36);

  Future<List<File>> _previewFiles(VideoFile f) async {
    final base = p.join(await host.cache('previews'), _hash(_previewKey(f)));
    return [File('$base.jpg'), File('$base.len')];
  }

  Future<int> previewsSize() async => folderSize(await host.cache('previews'));

  Future<void> clearPreviews() async {
    final dir = Directory(await host.cache('previews'));
    if (await dir.exists()) await dir.delete(recursive: true);
    _previews.clear();
    _ready.clear();
    notifyListeners();
  }

  final _previews = <String, Future<(File?, int)>>{};
  final _ready = <String, (File?, int)>{};

  (File?, int)? readyPreview(VideoFile f) => _ready[_previewKey(f)];
  String _previewKey(VideoFile f) => '${f.path}|${f.size}|${f.modified}';

  /// Imagem e duração em segundos. A imagem falta se o Android não abrir o formato.
  Future<(File?, int)> preview(VideoFile f) => _previews[_previewKey(f)] ??= () async {
        final key = _previewKey(f);
        final [to, len] = await _previewFiles(f);
        var ms = 0;
        try {
          if (await len.exists()) {
            ms = int.tryParse(await len.readAsString()) ?? 0;
          } else {
            ms = await host.preview(f.path, to.path);
            await len.create(recursive: true);
            await len.writeAsString('$ms');
          }
        } on PlatformException {
          // Formato que o Android não lê. O reprodutor lê; só falta a miniatura.
        }
        return _ready[key] = (await to.exists() ? to : null, ms ~/ 1000);
      }();
}
