import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/lang.dart';
import '../../core/library.dart';
import '../../core/media_info.dart';
import '../../core/player_host.dart';
import '../../core/player_prefs.dart';
import '../../core/store.dart';
import '../../core/subtitles.dart';
import '../../core/tmdb.dart';
import '../../core/translator.dart';
import '../../core/videos.dart';
import '../../core/video_name.dart';
import '../common.dart';
import '../pick.dart';
import 'media_info_view.dart';
import 'frame_peek.dart';
import 'panels.dart';
import 'seek_bar.dart';
import 'sound_reader.dart';
import 'subtitle_style.dart';
import 'translated.dart';

/// Abre o vídeo com os outros da mesma pasta na sequência.
Future<void> playVideo(BuildContext context, VideoFile file, {bool fromStart = false}) {
  final list = context.read<Videos>().files.where((f) => f.folder == file.folder).toList();
  final at = list.indexWhere((f) => f.path == file.path);
  return Navigator.push(
      context,
      MaterialPageRoute<void>(
          builder: (_) => PlayerPage(at < 0 ? [file] : list, max(0, at), fromStart: fromStart)));
}

enum _Panel { tracks, browser, speed, work, fit, menu, subtitle, step, decoder, bar, about, keys }

class PlayerPage extends StatefulWidget {
  const PlayerPage(this.playlist, this.index, {super.key, this.fromStart = false});
  final List<VideoFile> playlist;
  final int index;
  final bool fromStart;
  @override
  State<PlayerPage> createState() => PlayerPageState();
}

class PlayerPageState extends State<PlayerPage> with WidgetsBindingObserver {
  static final _host = Videos.host;
  static final _desktop = PlayerHost.desktop;
  late final _videos = context.read<Videos>();
  late final _library = context.read<Library>();
  late final _store = _library.store;
  @visibleForTesting
  Store get store => _store;
  late PlayerPrefs prefs = PlayerPrefs.load(_store);
  late final player = Player(configuration: const PlayerConfiguration(title: 'NetMe'));
  late final _view = VideoController(player,
      configuration: VideoControllerConfiguration(hwdec: prefs.decoder.mpv));
  NativePlayer get mpv => player.platform as NativePlayer;

  late int _index = widget.index;
  VideoFile get file => widget.playlist[_index];
  final _subs = <StreamSubscription<void>>[];

  /// Muda a cada vídeo aberto: o que chega atrasado do anterior é ignorado.
  int _turn = 0;
  int _refresh = 0;
  bool ready = false;
  String? _fonts;
  bool _fontsReady = false;
  String? error;
  List<MediaTrack> tracks = const [];
  Future<void>? _opening;
  @visibleForTesting
  Translator? translator;
  double subtitleDelay = 0;
  double subtitleSpeed = 1;
  double speed = 1;
  bool playing = false;

  // Registro do que foi assistido.
  DateTime _startedAt = DateTime.now();
  double _played = 0;
  double _last = 0;
  DateTime _savedAt = DateTime.now();
  bool _done = false;
  bool _recording = false;

  // Controles.
  bool _controls = true;
  bool _locked = false;
  /// Vídeo em pé, e a posição que você escolheu no botão de girar.
  bool _vertical = false;
  bool? _portrait;
  _Panel? _panel;

  /// Fala de exemplo, depois de mexer na aparência sem legenda na tela.
  bool _sample = false;

  // Obra.
  bool _finding = false;
  String? _findError;
  String _folder = '';
  Timer? _hide;
  Timer? _toastTimer;
  (IconData, String)? _toast;
  Timer? _nextTimer;
  int? _nextIn;

  // Gestos.
  /// Para onde o dedo aponta enquanto arrasta. A imagem acompanha.
  Duration? _seekTo;
  bool _showing = false;
  bool _resume = false;
  int _scrub = 0;
  double _dragFrom = 0;
  double _dragX = 0;
  double _level = 0;
  bool _dragVolume = false;
  Offset _tapAt = Offset.zero;
  int _skipped = 0;
  Timer? _skipTimer;

  // Computador.
  final _keys = FocusScopeNode(debugLabel: 'reprodutor');
  PointerDeviceKind? _tapKind;
  bool _full = false;

  /// Só existe enquanto o efeito da barra reage ao som.
  SoundReader? _sound;
  @visibleForTesting
  SoundReader? get sound => _sound;

  /// Quadros debaixo do mouse. Só nasce quando ele passa pela barra.
  FramePeek? _peek;

  // Segurar a tela para acelerar.
  bool _holding = false;
  bool _kept = false;
  Offset _holdFrom = Offset.zero;

  /// Volume do reprodutor, só no computador. No Android vale o do aparelho.
  late double _volume = double.tryParse(_store.local('playerVolume') ?? '') ?? 1;
  bool _muted = false;

  MediaTrack? _selected(String type) =>
      tracks.where((t) => t.type == type && t.selected).firstOrNull;

  @override
  void initState() {
    super.initState();
    MediaKit.ensureInitialized();
    WidgetsBinding.instance.addObserver(this);
    _host.onPause(player.pause);
    if (_desktop) player.setVolume(_volume * 100);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _subs.addAll([
      player.stream.playing.listen((v) {
        _host.playing(v);
        if (!v && ready) _save(quiet: true);
        setState(() => playing = v);
        if (ready) _listen(player.state.position);
        if (v) _autoHide();
      }),
      player.stream.position.listen(_tick),
      player.stream.completed.listen((v) {
        if (v && ready && _seekTo == null) _ended();
      }),
      player.stream.tracks.listen((_) {
        if (ready) _readTracks();
      }),
      player.stream.error.listen((e) => debugPrint('mpv: $e')),
    ]);
    _open(_index, fromStart: widget.fromStart);
  }

  @override
  void dispose() {
    _turn++;
    WidgetsBinding.instance.removeObserver(this);
    for (final t in [_hide, _toastTimer, _nextTimer, _skipTimer]) {
      t?.cancel();
    }
    for (final s in _subs) {
      s.cancel();
    }
    _host.onPause(null);
    _host.close();
    _sound?.close();
    _peek?.close();
    translator?.close();
    _keys.dispose();
    if (_full) windowManager.setFullScreen(false);
    SystemChrome.setPreferredOrientations(const []);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (ready) {
      // Depois do quadro atual: quem escuta não pode redesenhar durante o fechamento.
      final x = _progress();
      final f = file;
      Future.microtask(() => _videos.saveProgress(f, x));
    }
    player.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) player.pause();
  }

  // ---- Abrir ----

  Future<void> _open(int i, {bool fromStart = false}) async {
    if (ready) await _save(quiet: true);
    final turn = ++_turn;
    bool stale() => !mounted || turn != _turn;
    _nextTimer?.cancel();
    setState(() {
      _index = i;
      ready = false;
      error = null;
      tracks = const [];
      subtitleDelay = 0;
      subtitleSpeed = 1;
      _nextIn = null;
      _seekTo = null;
      _finding = false;
      _findError = null;
    });
    final f = file;
    final old = _videos.progressOf(f);
    final resume = !fromStart && old != null && old.resumable;
    _startedAt = DateTime.now();
    _played = resume ? old.played.toDouble() : 0;
    _last = resume ? old.position.toDouble() : 0;
    _done = false;

    // O motor lê estas opções ao preparar a trilha, antes de saber qual será usada.
    _fonts ??= await _host.cache('fontes');
    if (stale()) return;
    await mpv.setProperty('sub-fonts-dir', _fonts!);
    await mpv.setProperty('sub-font', _host.subtitleFont);
    await mpv.setProperty('sub-ass', 'yes');
    // As legendas da pasta são incluídas aqui embaixo, já com os acentos certos.
    await mpv.setProperty('sub-auto', 'no');
    await mpv.setProperty('sub-delay', '0');
    await mpv.setProperty('sub-speed', '1');
    await player.open(Media(f.path, start: resume ? Duration(seconds: old.position) : null),
        play: false);
    final ok = await _loaded(f.path, stale);
    if (stale()) return;
    if (!ok) {
      setState(() => error = File(f.path).existsSync()
          ? tr('Este arquivo não abriu. Ele pode estar incompleto ou danificado.')
          : tr('O arquivo não está mais nesta pasta.'));
      return;
    }
    for (final s in await compute(sidecars, f.path)) {
      if (stale()) return;
      await _addSubtitle(s.path, s.language, 'auto');
    }
    await _readTracks();
    if (stale()) return;
    final audio = pickAudio(tracks, _videos.remembered(f, 'audio'));
    if (audio != null) await mpv.setProperty('aid', '${audio.id}');
    await _useSubtitle(pickSubtitle(tracks, _videos.remembered(f, 'sub'), audio?.language));
    if (stale()) return;
    _orient();
    setState(() => ready = true);
    if (resume) _say(Icons.history, tr('Continuando de {0}', [clock(Duration(seconds: old.position))]));
    await player.play();
    // Gravações pessoais não têm o nome enviado: só o que parece filme ou episódio.
    if (parseFile(f.path).likely) unawaited(_identify());
    await Future<void>.delayed(const Duration(seconds: 3));
    if (stale() || !tracks.any((t) => t.type == 'video')) return;
    if ((await mpv.getProperty('video-codec')).isEmpty && !stale()) {
      _say(Icons.error_outline, tr('A imagem deste vídeo usa um formato que o reprodutor não abre.'), 8);
    }
    await _checkSound(stale);
  }

  /// Se o motor não abre o som escolhido, usa outra trilha do mesmo vídeo.
  Future<void> _checkSound(bool Function() stale) async {
    Future<bool> silent() async => (await mpv.getProperty('audio-codec-name')).isEmpty;
    final all = tracks.where((t) => t.type == 'audio').toList();
    if (all.isEmpty || !await silent() || stale()) return;
    final wanted = pickAudio(tracks, _videos.remembered(file, 'audio')) ?? all.first;
    final others = all.where((t) => t.id != wanted.id).toList()
      ..sort((a, b) => (a.language == wanted.language ? 0 : 1) - (b.language == wanted.language ? 0 : 1));
    for (final t in others) {
      await mpv.setProperty('aid', '${t.id}');
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (stale()) return;
      if (await silent()) continue;
      await _readTracks();
      return _say(Icons.audiotrack, tr('O som escolhido não abre aqui. Usando outra trilha.'), 6);
    }
    _say(Icons.error_outline, tr('O som deste vídeo usa um formato que o reprodutor não abre.'), 8);
  }

  /// Espera o motor reconhecer o arquivo e listar as trilhas.
  Future<bool> _loaded(String path, bool Function() stale) async {
    final limit = DateTime.now().add(const Duration(seconds: 15));
    while (!stale() && DateTime.now().isBefore(limit)) {
      if (plainPath(await mpv.getProperty('path')) == path) {
        final n = int.tryParse(await mpv.getProperty('track-list/count')) ?? 0;
        final length = double.tryParse(await mpv.getProperty('duration')) ?? 0;
        if (n > 0 && length > 0) return true;
        // Falhou ao abrir: volta a ficar parado.
      } else if (await mpv.getProperty('idle-active') == 'yes' &&
          DateTime.now().isAfter(limit.subtract(const Duration(seconds: 12)))) {
        return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    // Alguns arquivos não dizem a duração, mas tocam.
    return !stale() && (int.tryParse(await mpv.getProperty('track-list/count')) ?? 0) > 0;
  }

  Future<void> _readTracks() async {
    final raw = await mpv.getProperty('track-list');
    if (!mounted || raw.isEmpty) return;
    final all = [
      for (final t in jsonDecode(raw) as List)
        if ((t as Map)['albumart'] != true) t,
    ];
    final video = all.where((t) => t['type'] == 'video').firstOrNull;
    final w = video?['demux-w'] as num? ?? 16, h = video?['demux-h'] as num? ?? 9;
    final sideways = (video?['demux-rotation'] as num? ?? 0) % 180 != 0;
    _vertical = sideways ? w > h : h > w;
    setState(() => tracks = [for (final t in all) MediaTrack.fromJson(t)]);
  }

  // ---- Obra ----

  /// Um título oculto não é mostrado fora do cadeado.
  VideoMatch? _matchOf(VideoFile f) => switch (_videos.matchOf(f)) {
        final VideoMatch m when !_library.concealed(m.title) => m,
        _ => null,
      };

  Future<void> _identify() async {
    if (_finding || !_videos.canIdentify || _videos.matchOf(file) != null) return;
    final turn = _turn;
    setState(() {
      _finding = true;
      _findError = null;
    });
    String? error;
    try {
      await _videos.identify(file);
    } on ApiException catch (e) {
      error = e.message;
    }
    if (!mounted || turn != _turn) return;
    setState(() {
      _finding = false;
      _findError = error;
    });
  }

  Future<void> _linkWork() async {
    final again = playing;
    await player.pause();
    if (!mounted) return;
    await linkVideo(context, file);
    if (!mounted) return;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    setState(() {});
    if (again) await player.play();
  }

  // ---- Trilhas ----

  Future<void> _addSubtitle(String path, String? language, String mode) async {
    final name = p.basename(path);
    var from = path;
    if (!const {'.idx', '.sub', '.sup'}.contains(p.extension(path).toLowerCase())) {
      // Arquivos antigos vêm em outra codificação: converte para não perder os acentos.
      var text = await _host.readText(path);
      var ext = p.extension(path).toLowerCase();
      if (_desktop && ext == '.smi') {
        // O motor do Windows não lê este formato.
        text = smiToSrt(text);
        ext = '.srt';
      }
      final dir = await Directory(await _host.cache('legendas')).create(recursive: true);
      from = p.join(dir.path, '${path.hashCode}$ext');
      await File(from).writeAsString(text);
    }
    await mpv.command(['sub-add', from, mode, name, language ?? '']);
  }

  /// Com o vídeo pausado, o motor só troca a fala na tela quando é consultado.
  Future<void> _refreshPaused() async {
    final turn = ++_refresh;
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (!mounted || turn != _refresh) return;
      await mpv.getProperty('sub-text');
    }
  }

  Future<void> _useSubtitle(MediaTrack? t) async {
    await mpv.setProperty('sid', t == null ? 'no' : '${t.id}');
    await _applyDrawing(t);
    await _readTracks();
    _refreshPaused();
  }

  /// Texto é desenhado pelo app. Imagem e estilo original, pelo motor.
  Future<void> _applyDrawing(MediaTrack? t) async {
    if (_translates(t)) unawaited(_openTranslator());
    final own = _engineDraws(t);
    if (own && t!.isStyled && !_fontsReady) {
      await _host.fonts(_fonts!);
      _fontsReady = true;
      // Religa a trilha para o motor enxergar as fontes que acabaram de chegar.
      await mpv.setProperty('sid', 'no');
      await mpv.setProperty('sid', '${t.id}');
    }
    await mpv.setProperty('sub-visibility', own ? 'yes' : 'no');
  }

  bool _engineDraws(MediaTrack? t) =>
      t != null && (t.isImage || (t.isStyled && prefs.original && !_translates(t)));

  bool _translates(MediaTrack? t) =>
      prefs.translate && Lang.now == Lang.pt && (t?.maybeEnglish ?? false);

  /// O modelo só vai para a memória quando alguém pede uma tradução.
  Future<void> _openTranslator() => _opening ??= () async {
        try {
          final t = await Translator.start();
          if (!mounted) return t.close();
          setState(() => translator = t);
        } catch (e) {
          debugPrint('Tradutor: $e');
          _opening = null;
          if (!mounted) return;
          _say(Icons.error_outline, tr('Não deu para abrir o tradutor.'));
          await setPrefs(prefs.copyWith(translate: false));
        }
      }();

  Future<void> chooseSubtitle(MediaTrack? t) async {
    await _useSubtitle(t);
    await _videos.remember(file, 'sub', t?.memory ?? subtitlesOff);
  }

  Future<void> chooseAudio(MediaTrack? t) async {
    if (t == null) return;
    await mpv.setProperty('aid', '${t.id}');
    await _readTracks();
    await _videos.remember(file, 'audio', t.memory);
  }

  Future<void> openSubtitle(String path) async {
    final before = tracks.length;
    try {
      await _addSubtitle(path, null, 'select');
    } on PlatformException catch (e) {
      _say(Icons.error_outline, tr(e.message ?? '') == '' ? tr('Não deu para ler a legenda.') : tr(e.message!));
      return;
    }
    await _readTracks();
    if (tracks.length == before) {
      return _say(Icons.error_outline, tr('O reprodutor não abre este formato de legenda.'));
    }
    await _applyDrawing(_selected('sub'));
    _say(Icons.subtitles_outlined, p.basename(path));
  }

  Future<void> setSubtitleDelay(double v) async {
    setState(() => subtitleDelay = (v * 10).round() / 10);
    await mpv.setProperty('sub-delay', '$subtitleDelay');
    _refreshPaused();
  }

  Future<void> setSubtitleSpeed(double v) async {
    setState(() => subtitleSpeed = ((v * 1000).round() / 1000).clamp(.5, 2));
    await mpv.setProperty('sub-speed', '$subtitleSpeed');
    _refreshPaused();
  }

  Future<void> setSpeed(double v) async {
    setState(() => speed = (v * 20).round() / 20);
    await player.setRate(speed);
  }

  Future<void> setPrefs(PlayerPrefs v) async {
    final was = prefs;
    setState(() => prefs = v);
    if (v.decoder != was.decoder) await mpv.setProperty('hwdec', v.decoder.mpv);
    if (ready && v.bar != was.bar) _listen(player.state.position);
    if (v.original != was.original || v.translate != was.translate) {
      await _applyDrawing(_selected('sub'));
      unawaited(_refreshPaused());
    }
    await v.save(_store);
  }

  /// Liga e desliga a leitura do som conforme o efeito da barra.
  void _listen(Duration at) {
    if (prefs.bar != BarEffect.espectro) {
      if (_sound case final old?) {
        setState(() => _sound = null);
        unawaited(old.close());
      }
      return;
    }
    // Com a barra escondida, não há por que ler o vídeo duas vezes.
    if (!_controls && _panel != _Panel.bar && _seekTo == null) return;
    final track = _selected('audio');
    if (track == null) return;
    if (_sound == null) setState(() => _sound = SoundReader(() => _host.cache('som')));
    _sound!.sync(file.path, track.id, at, player.state.duration, playing, speed);
  }

  // ---- Registro ----

  void _tick(Duration at) {
    if (!ready) return;
    _listen(at);
    final now = at.inMilliseconds / 1000, step = now - _last;
    _last = now;
    if (_seekTo != null) return; // arrastar não conta como assistir
    if (step > 0 && step < 2 * max(1, speed)) _played += step;
    if (DateTime.now().difference(_savedAt) > const Duration(seconds: 10)) _save(quiet: true);
    if (!_done && !_recording && _progress().finished) _record();
  }

  Progress _progress() => Progress(_last.round(), player.state.duration.inSeconds,
      _played.round(), DateTime.now().millisecondsSinceEpoch,
      done: _done);

  Future<void> _save({bool quiet = false}) {
    _savedAt = DateTime.now();
    return _videos.saveProgress(file, _progress(), quiet: quiet);
  }

  Future<void> _record() async {
    _recording = true;
    final x = _progress();
    final minutes = max(1, (min(x.played, x.duration) / 60).round());
    final message = await _videos.finished(file, _startedAt, minutes);
    _recording = false;
    _done = true;
    if (!mounted) return;
    await _save(quiet: true);
    if (message != null) _say(Icons.check_circle_outline, message);
  }

  /// O vídeo que vem depois deste.
  int? get _following => _index + 1 < widget.playlist.length
      ? _index + 1
      : prefs.repeat == Repeat.todos && widget.playlist.length > 1
          ? 0
          : null;

  Future<void> _again() async {
    // Continua marcado como visto: repetir não enche o registro.
    final turn = _turn;
    await player.seek(Duration.zero);
    if (mounted && turn == _turn) await player.play();
  }

  void _ended() {
    _holdStop();
    if (prefs.repeat == Repeat.este ||
        prefs.repeat == Repeat.todos && widget.playlist.length == 1) {
      unawaited(_again());
      return;
    }
    if (_following == null || !prefs.autoNext && prefs.repeat != Repeat.todos) {
      return setState(() => _controls = true);
    }
    setState(() {
      _nextIn = 8;
      _controls = true;
      _panel = null;
    });
    _nextTimer?.cancel();
    _nextTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_nextIn == 1) return unawaited(_open(_following ?? _index, fromStart: _following == 0));
      setState(() => _nextIn = _nextIn! - 1);
    });
  }

  // ---- Controles ----

  void _say(IconData icon, String text, [int seconds = 3]) {
    if (!mounted) return;
    _toastTimer?.cancel();
    _toastTimer = Timer(Duration(seconds: seconds), () => setState(() => _toast = null));
    setState(() => _toast = (icon, text));
  }

  void _autoHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && playing && _panel == null && _seekTo == null) {
        setState(() => _controls = false);
      }
    });
  }

  void _tap() {
    // Com o mouse, clicar no vídeo pausa; os botões aparecem ao mexer nele.
    if (_tapKind == PointerDeviceKind.mouse && _desktop && _panel == null) {
      if (!ready) return;
      setState(() => _controls = true);
      return _toggle();
    }
    setState(() {
      if (_panel != null) {
        _panel = null;
      } else {
        _controls = !_controls;
      }
    });
    _autoHide();
  }

  void _show(_Panel? panel) {
    setState(() {
      _panel = panel;
      _sample = false;
      if (panel == _Panel.browser) _folder = file.folder;
    });
    if (panel == null) _autoHide();
    if (panel == _Panel.work) _identify();
  }

  /// O que o botão voltar mostra depois deste painel.
  _Panel? _before(_Panel? panel) => switch (panel) {
        _Panel.browser => _Panel.tracks,
        _Panel.subtitle || _Panel.step || _Panel.decoder || _Panel.bar || _Panel.about || _Panel.keys =>
          _Panel.menu,
        _ => null,
      };

  void _toggle() {
    _nextTimer?.cancel();
    setState(() => _nextIn = null);
    player.playOrPause();
    _autoHide();
  }

  Duration _bound(Duration d) => d < Duration.zero
      ? Duration.zero
      : d > player.state.duration
          ? player.state.duration
          : d;

  Future<void> seek(Duration to) async {
    _nextTimer?.cancel();
    if (_nextIn != null) setState(() => _nextIn = null);
    await player.seek(_bound(to));
    _refreshPaused();
  }

  // Arrastar, na tela ou na barra: pausa, mostra cada quadro e continua de onde soltou.

  void _scrubStart() {
    _hide?.cancel();
    _nextTimer?.cancel();
    if (_seekTo == null) _resume = playing;
    _scrub++;
    setState(() {
      _nextIn = null;
      _seekTo = player.state.position;
    });
    if (playing) player.pause();
  }

  void _scrubTo(Duration to) {
    // No último segundo o vídeo terminaria debaixo do dedo.
    final end = player.state.duration - const Duration(seconds: 1);
    final d = _bound(to);
    setState(() => _seekTo = d > end && end > Duration.zero ? end : d);
    _showFrames();
  }

  Future<void> _scrubEnd() async {
    final mine = _scrub, to = _seekTo;
    if (to == null) return;
    await _showFrames();
    while (_showing && mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    // Outro dedo já pode ter recomeçado, ou o vídeo pode ter mudado.
    if (!mounted || mine != _scrub || _seekTo != to) return;
    _last = to.inMilliseconds / 1000;
    setState(() => _seekTo = null);
    // Depois do fim, só esta chamada tira o motor do estado de terminado.
    if (player.state.completed) await player.seek(to);
    if (_resume) await player.play();
    _refreshPaused();
    _autoHide();
  }

  /// Um quadro por vez, sempre o do ponto mais recente do dedo.
  Future<void> _showFrames() async {
    if (_showing) return;
    _showing = true;
    final turn = _turn;
    var cost = 0;
    Duration? shown, rough;
    while (mounted && turn == _turn && _seekTo != null && _seekTo != shown) {
      final to = _seekTo!;
      // Vídeo pesado: quadros próximos enquanto o dedo anda, o exato quando ele para.
      final exact = cost < 300 || to == rough;
      final clock = Stopwatch()..start();
      await mpv.command([
        'seek',
        (to.inMilliseconds / 1000).toStringAsFixed(3),
        exact ? 'absolute+exact' : 'absolute+keyframes',
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 25));
      while (mounted && turn == _turn && clock.elapsedMilliseconds < 1500 &&
          await mpv.getProperty('seeking') == 'yes') {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      if (exact) {
        cost = clock.elapsedMilliseconds;
        shown = to;
      } else {
        rough = to;
      }
    }
    _showing = false;
  }

  void _skip(int seconds) {
    // Toques seguidos somam: +10, +20, +30.
    _skipped = _skipped.sign == seconds.sign ? _skipped + seconds : seconds;
    _skipTimer?.cancel();
    _skipTimer = Timer(const Duration(milliseconds: 900), () => _skipped = 0);
    seek(player.state.position + Duration(seconds: seconds));
    _say(seconds > 0 ? Icons.fast_forward : Icons.fast_rewind,
        '${_skipped > 0 ? '+' : '−'}${_skipped.abs()} s', 1);
    _autoHide();
  }

  void _doubleTap(double width) {
    if (_tapKind == PointerDeviceKind.mouse && _desktop) {
      _fullScreen(!_full);
      return;
    }
    final x = _tapAt.dx / width;
    if (x < .35) {
      _skip(-prefs.back);
    } else if (x > .65) {
      _skip(prefs.step);
    } else {
      _toggle();
    }
  }

  Future<void> _levelStart(DragStartDetails d, double width) async {
    // O Windows não deixa mudar o brilho de qualquer tela.
    _dragVolume = _desktop || d.localPosition.dx > width / 2;
    if (_desktop) return;
    _level = -1;
    _level = await _host.level(volume: _dragVolume);
  }

  void _levelMove(DragUpdateDetails d, double height) {
    if (_desktop) return setVolume(_volume - d.delta.dy / (height * .7));
    if (_level < 0) return;
    _level = (_level - d.delta.dy / (height * .7)).clamp(0.0, 1.0);
    _host.level(volume: _dragVolume, set: _dragVolume ? _level : max(.01, _level));
    if (_dragVolume) return _sayVolume(_level);
    _say(Icons.brightness_6, '${(_level * 100).round()}%', 1);
  }

  void _sayVolume(double v) =>
      _say(v == 0 ? Icons.volume_off : Icons.volume_up, '${(v * 100).round()}%', 1);

  // Segurar a tela acelera. Para os lados troca a velocidade, para baixo mantém.

  static const _holdStep = 46.0;

  void _holdStart(Offset at) {
    if (!playing || _panel != null || _seekTo != null) return;
    _hide?.cancel();
    setState(() {
      _holding = true;
      _kept = false;
      _controls = false;
      _toast = null;
    });
    _holdFrom = at;
    _host.vibrate();
    setSpeed(prefs.hold);
  }

  void _holdMove(Offset at) {
    if (!_holding || _kept) return;
    final d = at - _holdFrom;
    if (d.dy > 56 && d.dy > d.dx.abs()) {
      setState(() => _kept = true);
      _host.vibrate(twice: true);
      return;
    }
    // Cada trecho andado vale uma referência, e a conta recomeça dali.
    final steps = (d.dx / _holdStep).truncate();
    if (steps == 0) return;
    _holdFrom = Offset(_holdFrom.dx + _holdStep * steps, at.dy);
    final marks = [for (final m in SpeedStrip.marks) m.$1];
    var next = speed;
    for (var i = 0; i < steps.abs(); i++) {
      next = steps > 0
          ? marks.firstWhere((m) => m > next + .01, orElse: () => next)
          : marks.lastWhere((m) => m < next - .01, orElse: () => next);
    }
    if (next == speed) return;
    _host.vibrate();
    setSpeed(next);
    setPrefs(prefs.copyWith(hold: next));
  }

  void _holdStop() {
    if (!_holding) return;
    setState(() => _holding = false);
    if (!_kept) setSpeed(1);
  }

  void _cycleFit() {
    final next = VideoFit.values[(prefs.fit.index + 1) % VideoFit.values.length];
    setPrefs(prefs.copyWith(fit: next));
    _say(Icons.aspect_ratio, next.label, 2);
    _autoHide();
  }

  void _cycleRepeat() {
    final next = Repeat.values[(prefs.repeat.index + 1) % Repeat.values.length];
    setPrefs(prefs.copyWith(repeat: next));
    _say(_repeatIcon(next), next.label, 2);
    _autoHide();
  }

  static IconData _repeatIcon(Repeat r) => switch (r) {
        Repeat.nao => Icons.repeat,
        Repeat.este => Icons.repeat_one_on_outlined,
        Repeat.todos => Icons.repeat_on_outlined,
      };

  // ---- Computador ----

  void setVolume(double v, {bool say = true}) {
    setState(() {
      _volume = v.clamp(0, 1);
      _muted = false;
    });
    player.setVolume(_volume * 100);
    _store.setLocal('playerVolume', _volume.toStringAsFixed(2), quiet: true);
    if (say) _sayVolume(_volume);
  }

  void _mute() {
    setState(() => _muted = !_muted);
    player.setVolume(_muted ? 0 : _volume * 100);
    _sayVolume(_muted ? 0 : _volume);
  }

  Future<void> _fullScreen(bool on) async {
    if (!_desktop || _full == on) return;
    setState(() => _full = on);
    await windowManager.setFullScreen(on);
    _autoHide();
  }

  /// O mouse em movimento mostra os botões; parado, some junto com eles.
  void _wake() {
    if (_locked || _panel != null) return;
    if (!_controls) setState(() => _controls = true);
    _autoHide();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey, keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isAltPressed || keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final again = e is KeyRepeatEvent;
    if (k == LogicalKeyboardKey.escape) {
      if (again) return KeyEventResult.handled;
      if (_panel == null && _full) {
        _fullScreen(false);
      } else {
        Navigator.maybePop(context);
      }
      return KeyEventResult.handled;
    }
    if (!ready || _locked) return KeyEventResult.ignored;
    // Com Tab se chega aos botões: aí estas teclas são deles.
    if (_keys.focusedChild != null &&
        (k == LogicalKeyboardKey.space ||
            k == LogicalKeyboardKey.enter ||
            k.keyLabel.startsWith('Arrow'))) {
      return KeyEventResult.ignored;
    }
    int step(int normal) => keyboard.isShiftPressed ? 60 : normal;
    final held = switch (k) {
      LogicalKeyboardKey.arrowRight => () => _skip(step(prefs.step)),
      LogicalKeyboardKey.arrowLeft => () => _skip(-step(prefs.back)),
      LogicalKeyboardKey.arrowUp when _desktop => () => setVolume(_volume + .05),
      LogicalKeyboardKey.arrowDown when _desktop => () => setVolume(_volume - .05),
      LogicalKeyboardKey.period => () => _frame(1),
      LogicalKeyboardKey.comma => () => _frame(-1),
      _ => null,
    };
    final once = switch (k) {
      LogicalKeyboardKey.space ||
      LogicalKeyboardKey.keyK ||
      LogicalKeyboardKey.mediaPlayPause =>
        _toggle,
      LogicalKeyboardKey.keyF ||
      LogicalKeyboardKey.f11 ||
      LogicalKeyboardKey.enter when _desktop =>
        () => _fullScreen(!_full),
      LogicalKeyboardKey.keyM when _desktop => _mute,
      LogicalKeyboardKey.keyL => _swapSubtitle,
      LogicalKeyboardKey.keyS => screenshot,
      LogicalKeyboardKey.keyN when _following != null => () => _open(_following!),
      LogicalKeyboardKey.keyR => _cycleRepeat,
      LogicalKeyboardKey.keyP when _index > 0 => () => _open(_index - 1),
      LogicalKeyboardKey.bracketRight => () => _faster(.25),
      LogicalKeyboardKey.bracketLeft => () => _faster(-.25),
      LogicalKeyboardKey.home => () => seek(Duration.zero),
      _ => null,
    };
    if (held != null) {
      held();
    } else if (once != null) {
      if (!again) once();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Future<void> _frame(int by) async {
    if (playing) await player.pause();
    await mpv.command([by > 0 ? 'frame-step' : 'frame-back-step']);
    _refreshPaused();
  }

  void _faster(double by) {
    setSpeed((speed + by).clamp(.25, 3));
    _say(Icons.speed, speedLabel(speed), 1);
  }

  MediaTrack? _lastSubtitle;

  /// Liga e desliga a legenda, voltando à mesma.
  Future<void> _swapSubtitle() async {
    final now = _selected('sub');
    if (now != null) _lastSubtitle = now;
    final back = tracks.where((t) => t.type == 'sub');
    final next = now != null
        ? null
        : back.where((t) => t.id == _lastSubtitle?.id).firstOrNull ?? back.firstOrNull;
    if (now == null && next == null) return _say(Icons.subtitles_off_outlined, tr('Este vídeo não tem legenda.'));
    await chooseSubtitle(next);
    _say(next == null ? Icons.subtitles_off_outlined : Icons.subtitles_outlined,
        next == null ? tr('Legenda desligada') : tr('Legenda ligada'));
  }

  /// No Windows, a janela de abrir arquivos do próprio sistema.
  Future<void> _browseSubtitle() async {
    if (!_desktop) return _show(_Panel.browser);
    final f = await FilePicker.pickFile(
        dialogTitle: tr('Escolha uma legenda'),
        initialDirectory: file.folder,
        type: FileType.custom,
        allowedExtensions: [for (final e in subtitleExts) e.substring(1)]);
    if (f?.path case final String path when mounted) await openSubtitle(path);
  }

  Future<void> screenshot() async {
    final at = player.state.position;
    var bytes = await player.screenshot();
    if (bytes == null && prefs.decoder != Decoder.sw) {
      // No HW+ a imagem fica dentro do chip: troca um instante para poder copiar.
      await mpv.setProperty('hwdec', Decoder.hw.mpv);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      bytes = await player.screenshot();
      await mpv.setProperty('hwdec', prefs.decoder.mpv);
    }
    if (bytes == null) return _say(Icons.error_outline, tr('Não deu para capturar a tela.'));
    final when = clock(at).replaceAll(':', '-');
    try {
      await _host.savePicture(bytes, '${file.name} $when.jpg');
      _say(Icons.photo_camera_outlined, tr('Imagem salva em Imagens/NetMe'));
    } on PlatformException catch (e) {
      _say(Icons.error_outline, tr(e.message ?? '') == '' ? tr('Não deu para salvar a imagem.') : tr(e.message!));
    }
  }

  /// Vídeo deitado, tela deitada. Em pé, em pé.
  void _orient() {
    SystemChrome.setPreferredOrientations(_portrait ?? _vertical
        ? const [DeviceOrientation.portraitUp]
        : const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  }

  void _rotate() {
    _portrait = MediaQuery.orientationOf(context) == Orientation.landscape;
    _orient();
    _autoHide();
  }

  // ---- Tela ----

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _panel == null && !_locked,
        onPopInvokedWithResult: (did, _) {
          if (did) return;
          if (_panel != null) return _show(_before(_panel));
          setState(() => _controls = true);
        },
        child: Theme(
          data: buildTheme(Brightness.dark),
          child: Scaffold(
            backgroundColor: Colors.black,
            resizeToAvoidBottomInset: false,
            body: _input(LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth > box.maxHeight;
              final panel = _panel;
              final side = min(400.0, box.maxWidth * .5);
              final scrubbing = _seekTo != null;
              return Stack(fit: StackFit.expand, children: [
                Positioned.fill(
                    child: VideoPicture(_view, prefs.fit, key: const ValueKey('imagem'))),
                if (!_engineDraws(_selected('sub')) && (_selected('sub') != null || _sample))
                  _subtitles(box, wide, side),
                Positioned.fill(key: const ValueKey('gestos'), child: _gestures(box)),
                if (!ready && error == null) const Center(child: CircularProgressIndicator()),
                if (error != null) _failure(),
                if (_toast case (final IconData icon, final String text)) _toastView(icon, text),
                if (_locked && _controls)
                  Positioned(
                      left: 24,
                      top: 0,
                      bottom: 0,
                      child: Center(
                          child: IconButton.filled(
                              tooltip: tr('Destravar a tela'),
                              iconSize: 30,
                              icon: const Icon(Icons.lock_open),
                              onPressed: () => setState(() => _locked = false)))),
                if (!_locked &&
                    ((_controls && panel == null) || scrubbing || panel == _Panel.bar))
                  Positioned.fill(
                      // Um aviso que aparece ou some não pode soltar a barra do dedo.
                      key: const ValueKey('controles'),
                      child: _controlsView(box, onlyBar: scrubbing || panel == _Panel.bar)),
                if (_nextIn != null && panel == null && !_locked) _nextCard(),
                if (panel == _Panel.speed || _holding)
                  _speedStrip()
                else if (panel != null && panel != _Panel.subtitle)
                  _card(box, panel)
                else if (panel != null)
                  Positioned(
                    // A legenda de exemplo entra e sai da pilha: sem chave, a rolagem voltaria ao topo.
                    key: const ValueKey('ajustes'),
                    right: 0,
                    bottom: 0,
                    top: wide ? 0 : null,
                    width: wide ? side : box.maxWidth,
                    height: wide ? null : box.maxHeight * .55,
                    child: Material(
                      color: const Color(0xF01A1A1A),
                      child: SafeArea(left: false, top: wide, child: _panelView(panel)),
                    ),
                  ),
              ]);
            })),
          ),
        ),
      );

  /// Teclado e mouse por cima de tudo.
  Widget _input(Widget child) => FocusScope(
        node: _keys,
        autofocus: true,
        onKeyEvent: _key,
        child: MouseRegion(
          cursor: _controls || _panel != null || !playing
              ? MouseCursor.defer
              : SystemMouseCursors.none,
          onHover: (_) => _wake(),
          child: child,
        ),
      );

  Widget _speedStrip() => Positioned(
        key: const ValueKey('velocidade'),
        left: 0,
        right: 0,
        bottom: 0,
        child: DecoratedBox(
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black54])),
          child: SafeArea(
            top: false,
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      SpeedStrip(speed, setSpeed),
                      if (_holding)
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(_kept ? Icons.check : Icons.keyboard_double_arrow_down,
                              size: 18, color: Colors.white),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                                _kept
                                    ? tr('Velocidade mantida')
                                    : tr('Deslize para baixo para manter'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    shadows: [Shadow(blurRadius: 6)])),
                          ),
                        ]),
                    ])),
              ),
            ),
          ),
        ),
      );

  /// Painel solto: embaixo o que abre pelos botões de baixo, no alto o resto.
  Widget _card(BoxConstraints box, _Panel panel) {
    final low = panel == _Panel.fit;
    final width = switch (panel) {
      _Panel.browser => 640.0,
      _Panel.tracks => TracksPanel.hasChoice(tracks) ? 640.0 : 400.0,
      // Celular deitado: as cores vão para o lado da lista.
      _Panel.bar when box.maxHeight < 500 => 620.0,
      _Panel.work => 480.0,
      _ => 360.0,
    };
    return Positioned.fill(
      key: ValueKey(panel),
      child: SafeArea(
        child: Align(
          alignment: low ? Alignment.bottomCenter : Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxWidth: width,
                  // Trilhas e efeitos deixam o vídeo à vista.
                  maxHeight: box.maxHeight *
                      (const {_Panel.tracks, _Panel.browser, _Panel.bar}.contains(panel)
                          ? .65
                          : .9)),
              child: Material(
                color: const Color(0xF01A1A1A),
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: _panelView(panel),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String get _sampleText => tr('A legenda vai aparecer assim.\nSe gostou é só voltar');

  Widget _subtitles(BoxConstraints box, bool wide, double side) {
    // Longe dos botões e fora do painel, para dar para ver o efeito dos ajustes.
    final styling = _panel == _Panel.subtitle;
    final low = styling && !wide ? box.maxHeight * .55 : 0.0;
    final busy = _locked
        ? 0.0
        : _panel == _Panel.speed || _holding || (_controls && _panel == null && _seekTo == null)
            ? (_holding ? 160.0 : 130.0)
            : _seekTo != null || _panel == _Panel.bar
                ? 110.0
                : 0.0;
    final on = _selected('sub') != null;
    return Positioned(
      key: const ValueKey('legenda'),
      left: 24,
      right: styling && wide ? side + 24 : 24,
      bottom: max(low + box.maxHeight * prefs.bottom, busy),
      child: IgnorePointer(
        child: StreamBuilder<List<String>>(
          stream: player.stream.subtitle,
          initialData: player.state.subtitle,
          builder: (_, s) {
            final text = on ? (s.data ?? const ['']).first.trim() : '';
            Widget show(String text) => text.isEmpty
                ? const SizedBox()
                : Center(
                    heightFactor: 1,
                    child: SubtitleText(text, prefs,
                        scale: (box.biggest.shortestSide / 400).clamp(1, 1.7)));
            if (text.isEmpty && styling && _sample) return show(_sampleText);
            return _translates(_selected('sub')) && translator != null
                ? Translated(text, translator!, show)
                : show(text);
          },
        ),
      ),
    );
  }

  Widget _gestures(BoxConstraints box) => Listener(
        onPointerSignal: (e) {
          if (_desktop && !_locked && e is PointerScrollEvent) {
            setVolume(_volume - e.scrollDelta.dy.sign * .05);
          }
        },
        // O sistema pode tomar o toque: sem isto a velocidade ficaria presa.
        onPointerCancel: (_) => _holdStop(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _tapKind = d.kind,
          onTap: _tap,
          onDoubleTapDown: _locked
              ? null
              : (d) {
                  _tapAt = d.localPosition;
                  _tapKind = d.kind;
                },
          onDoubleTap: _locked || !ready ? null : () => _doubleTap(box.maxWidth),
          onLongPressStart: _locked || !ready ? null : (d) => _holdStart(d.localPosition),
          onLongPressMoveUpdate: _locked || !ready ? null : (d) => _holdMove(d.localPosition),
          onLongPressEnd: _locked || !ready ? null : (_) => _holdStop(),
          child: _drags(box),
        ),
      );

  Widget _drags(BoxConstraints box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        // No computador, arrastar é só para telas de toque.
        supportedDevices: _desktop
            ? const {PointerDeviceKind.touch, PointerDeviceKind.stylus, PointerDeviceKind.trackpad}
            : null,
        onVerticalDragStart: _locked ? null : (d) => _levelStart(d, box.maxWidth),
        onVerticalDragUpdate: _locked ? null : (d) => _levelMove(d, box.maxHeight),
        onHorizontalDragStart: _locked || !ready
            ? null
            : (_) {
                _dragFrom = player.state.position.inMilliseconds / 1000;
                _dragX = 0;
                _scrubStart();
              },
        onHorizontalDragUpdate: _locked || !ready
            ? null
            : (d) {
                // A largura da tela vale 90 segundos, ou mais em vídeos longos.
                final reach = max(90, player.state.duration.inSeconds * .04);
                _dragX += d.delta.dx / box.maxWidth * reach;
                _scrubTo(Duration(milliseconds: ((_dragFrom + _dragX) * 1000).round()));
                _say(_dragX < 0 ? Icons.fast_rewind : Icons.fast_forward,
                    '${clock(_seekTo!)}  (${_dragX < 0 ? '−' : '+'}${_dragX.abs().round()} s)', 1);
              },
        onHorizontalDragEnd: _locked || !ready ? null : (_) => _scrubEnd(),
        onHorizontalDragCancel: _locked || !ready ? null : _scrubEnd,
      );

  Widget _toastView(IconData icon, String text) => Positioned(
        key: const ValueKey('aviso'),
        left: 24,
        right: 24,
        top: 72,
        child: IgnorePointer(
          child: Center(
            child: Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                    color: Colors.black87, borderRadius: BorderRadius.circular(24)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 20),
                  const SizedBox(width: 10),
                  Flexible(
                      child: Text(text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                ]),
              ),
            ),
          ),
        ),
      );

  Widget _failure() => Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 64, 32, 32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, size: 40),
            const SizedBox(height: 12),
            Text(error!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Wrap(spacing: 12, children: [
              OutlinedButton(
                  onPressed: () => Navigator.pop(context), child: Text(tr('Voltar'))),
              FilledButton(onPressed: () => _open(_index), child: Text(tr('Tentar de novo'))),
            ]),
          ]),
        ),
      );

  Widget _nextCard() => Positioned(
        right: 24,
        bottom: 120,
        child: Card(
          color: const Color(0xF01A1A1A),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('A seguir em {0} s', [_nextIn])),
                const SizedBox(height: 4),
                Text(_title(widget.playlist[_following ?? _index]),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  FilledButton(
                      onPressed: () => _open(_following ?? _index), child: Text(tr('Assistir agora'))),
                  const SizedBox(width: 8),
                  TextButton(
                      onPressed: () {
                        _nextTimer?.cancel();
                        setState(() => _nextIn = null);
                      },
                      child: Text(tr('Cancelar'))),
                ]),
              ]),
            ),
          ),
        ),
      );

  String _title(VideoFile f) => _matchOf(f)?.label ?? f.name;

  /// Com [onlyBar], só a barra de tempo fica à vista, para não cobrir a imagem.
  Widget _controlsView(BoxConstraints box, {bool onlyBar = false}) {
    final text = Theme.of(context).textTheme;
    final turns = !_desktop && MediaQuery.sizeOf(context).shortestSide < 600;
    // Em pé, no celular, os oito botões de baixo dividem a largura.
    final safe = MediaQuery.paddingOf(context);
    final cell = _desktop ? 48.0 : min(48.0, (box.maxWidth - safe.horizontal - 16) / 8);
    Widget button(IconData icon, String tip, VoidCallback? tap, {double size = 26, double? wide}) {
      final b = IconButton(
          tooltip: tip,
          iconSize: size,
          padding: EdgeInsets.all(wide == null ? 8 : 4),
          color: Colors.white,
          disabledColor: Colors.white30,
          icon: Icon(icon),
          onPressed: tap);
      return wide == null ? b : SizedBox(width: wide, child: b);
    }

    // Some sem mudar de lugar: a barra pode estar debaixo do dedo.
    Widget rest(Widget child) => Visibility(
        visible: !onlyBar,
        maintainState: true,
        maintainAnimation: true,
        maintainSize: true,
        child: child);
    return Stack(children: [
      Positioned.fill(
          child: IgnorePointer(
              child: DecoratedBox(
                  decoration: BoxDecoration(
                      gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0, .3, .65, 1],
                          colors: onlyBar
                              ? const [
                                  Colors.transparent,
                                  Colors.transparent,
                                  Colors.transparent,
                                  Colors.black87
                                ]
                              : const [
                                  Colors.black87,
                                  Colors.black26,
                                  Colors.black26,
                                  Colors.black87
                                ]))))),
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        child: rest(SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(children: [
              button(Icons.arrow_back, tr('Voltar'), () => Navigator.maybePop(context)),
              const SizedBox(width: 4),
              Expanded(
                  child: Text(_title(file),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium?.copyWith(color: Colors.white))),
              if (ready) ...[
                if (_videos.canIdentify)
                  button(Icons.album_outlined, tr('Obra'), () => _show(_Panel.work)),
                button(
                    Icons.subtitles_outlined,
                    TracksPanel.hasChoice(tracks) ? tr('Áudio e legenda') : tr('Legenda'),
                    () => _show(_Panel.tracks)),
                button(Icons.more_vert, tr('Mais opções'), () => _show(_Panel.menu)),
              ],
            ]),
          ),
        )),
      ),
      if (ready) ...[
        Center(
          child: rest(Row(mainAxisSize: MainAxisSize.min, children: [
            _SkipButton(-prefs.back, _skip),
            const SizedBox(width: 20),
            button(playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
                playing ? tr('Pausar') : tr('Reproduzir'), _toggle, size: 64),
            const SizedBox(width: 20),
            _SkipButton(prefs.step, _skip),
          ])),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                StreamBuilder<Duration>(
                  stream: player.stream.position,
                  builder: (_, _) => SeekBar(
                    at: _seekTo ?? player.state.position,
                    total: player.state.duration,
                    prefs: prefs,
                    sound: _sound,
                    peek: _desktop && _seekTo == null
                        ? (at) => FrameCard(_peek ??= FramePeek(prefs.decoder), file.path, at)
                        : null,
                    onStart: _scrubStart,
                    onMove: _scrubTo,
                    onEnd: _scrubEnd,
                    onSkip: _skip,
                    onSwapTime: () {
                      setPrefs(prefs.copyWith(remaining: !prefs.remaining));
                      _autoHide();
                    },
                  ),
                ),
                rest(Row(children: [
                  Expanded(
                    child: Row(children: [
                      button(Icons.skip_previous, tr('Vídeo anterior'),
                          _index > 0 ? () => _open(_index - 1) : null, size: 30, wide: cell),
                      if (_desktop) ..._volumeControls(button, box.maxWidth),
                    ]),
                  ),
                  button(Icons.photo_camera_outlined, tr('Capturar imagem'), () {
                    screenshot();
                    _autoHide();
                  }, wide: cell),
                  if (speed == 1)
                    button(Icons.speed, tr('Velocidade'), () => _show(_Panel.speed), wide: cell)
                  else
                    Tooltip(
                      message: tr('Velocidade'),
                      child: TextButton(
                          style: TextButton.styleFrom(
                              minimumSize: Size(cell, 48), padding: EdgeInsets.zero),
                          onPressed: () => _show(_Panel.speed),
                          child: Text(speedLabel(speed),
                              style: const TextStyle(fontWeight: FontWeight.w700))),
                    ),
                  // Nos tablets o Android novo ignora o pedido de girar.
                  if (turns) button(Icons.screen_rotation, tr('Girar a tela'), _rotate, wide: cell),
                  button(_repeatIcon(prefs.repeat), tr('Repetição'), _cycleRepeat, wide: cell),
                  if (!_desktop)
                    button(Icons.lock_outline, tr('Travar a tela'), () {
                      setState(() {
                        _locked = true;
                        _controls = false;
                      });
                      _say(Icons.lock_outline,
                          tr('Tela travada. Toque para ver o botão de destravar.'));
                    }, wide: cell),
                  Tooltip(
                    message: tr('Preenchimento'),
                    // Segurar é do menu, não da dica.
                    triggerMode: TooltipTriggerMode.manual,
                    child: GestureDetector(
                      onSecondaryTap: () => _show(_Panel.fit),
                      child: SizedBox(
                        width: cell,
                        child: IconButton(
                            iconSize: 26,
                            padding: const EdgeInsets.all(4),
                            color: Colors.white,
                            icon: const Icon(Icons.aspect_ratio),
                            onPressed: _cycleFit,
                            onLongPress: () => _show(_Panel.fit)),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      if (_desktop)
                        button(_full ? Icons.fullscreen_exit : Icons.fullscreen,
                            _full ? tr('Sair da tela cheia') : tr('Tela cheia'),
                            () => _fullScreen(!_full), size: 30),
                      button(Icons.skip_next, tr('Próximo vídeo'),
                          _following == null ? null : () => _open(_following!), size: 30, wide: cell),
                    ]),
                  ),
                ])),
              ]),
            ),
          ),
        ),
      ],
    ]);
  }

  List<Widget> _volumeControls(
      Widget Function(IconData, String, VoidCallback?) button, double width) {
    final level = _muted ? 0.0 : _volume;
    return [
      button(
          level == 0
              ? Icons.volume_off
              : level < .5
                  ? Icons.volume_down
                  : Icons.volume_up,
          _muted ? tr('Ligar o som') : tr('Sem som'),
          _mute),
      if (width >= 760)
        SizedBox(
          width: 130,
          // As setas do teclado continuam sendo do vídeo.
          child: ExcludeFocus(
            child: SliderTheme(
              data: const SliderThemeData(
                  trackHeight: 3,
                  activeTrackColor: Colors.white,
                  inactiveTrackColor: Colors.white30,
                  thumbColor: Colors.white,
                  thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6)),
              child: Slider(
                  value: level,
                  semanticFormatterCallback: (v) => tr('Volume {0}%', [(v * 100).round()]),
                  onChanged: (v) {
                    setVolume(v, say: false);
                    _autoHide();
                  }),
            ),
          ),
        ),
    ];
  }

  /// Como no arquivo: 1920x1080p.
  String? get _resolution {
    final s = player.state;
    final w = s.videoParams.w ?? s.width ?? 0, h = s.videoParams.h ?? s.height ?? 0;
    return w > 0 && h > 0 ? '${w}x${h}p' : null;
  }

  Widget _panelView(_Panel panel) {
    void close() => _show(null);
    void back() => _show(_before(panel));
    return switch (panel) {
      _Panel.speed => const SizedBox(), // tem o próprio lugar na tela
      _Panel.tracks => TracksPanel(tracks,
          onAudio: chooseAudio,
          onSubtitle: chooseSubtitle,
          onBrowse: _browseSubtitle,
          onClose: close,
          translated: prefs.translate,
          onTranslate: Lang.now == Lang.pt ? (v) => setPrefs(prefs.copyWith(translate: v)) : null),
      _Panel.browser => PanelFrame(p.basename(_folder), [
          SubtitleBrowser(_folder, (d) => setState(() => _folder = d), (f) async {
            _show(_Panel.tracks);
            await openSubtitle(f);
          }),
        ], onClose: close, onBack: back),
      _Panel.work => PanelFrame(tr('Obra'), [
          WorkPanel(
            match: _matchOf(file),
            fileName: p.basename(file.path),
            finding: _finding,
            error: _findError,
            onLink: _linkWork,
            onUnlink: () async {
              await _videos.unlink(file);
              if (mounted) setState(() {});
            },
          ),
        ], onClose: close),
      _Panel.fit => PanelFrame(tr('Preenchimento'), [
          ChoicePanel([for (final f in VideoFit.values) (f, f.label, null)], prefs.fit,
              (f) => setPrefs(prefs.copyWith(fit: f))),
        ], onClose: close),
      _Panel.menu => MenuPanel([
          (Icons.subtitles_outlined, tr('Legenda'), null, () => _show(_Panel.subtitle)),
          (Icons.update, tr('Avanço'), StepPanel.label(prefs), () => _show(_Panel.step)),
          (Icons.auto_awesome, tr('Efeito da barra'), prefs.bar.label, () => _show(_Panel.bar)),
          (Icons.memory, tr('Decodificador'), prefs.decoder.short, () => _show(_Panel.decoder)),
          (Icons.info_outline, tr('Sobre a mídia'), _resolution, () => _show(_Panel.about)),
          if (_desktop)
            (Icons.keyboard_outlined, tr('Atalhos do teclado'), null, () => _show(_Panel.keys)),
        ]),
      _Panel.keys => PanelFrame(tr('Atalhos do teclado'), [KeysPanel(prefs.back, prefs.step)],
          onClose: close, onBack: back),
      _Panel.subtitle => PanelFrame(tr('Legenda'), [
          SubtitlePanel(
            track: _selected('sub'),
            delay: subtitleDelay,
            onDelay: setSubtitleDelay,
            speed: subtitleSpeed,
            onSpeed: setSubtitleSpeed,
            prefs: prefs,
            onPrefs: (v) {
              _sample = true;
              setPrefs(v);
            },
          ),
        ], onClose: close, onBack: back),
      _Panel.step => PanelFrame(tr('Avançar e voltar'), [
          StepPanel(prefs, setPrefs),
        ], onClose: close, onBack: back),
      _Panel.about => PanelFrame(tr('Sobre a mídia'), [
          FutureBuilder(
            // Outro vídeo, outra leitura.
            key: ValueKey(file.path),
            future: MediaInfo.of(mpv),
            builder: (_, s) => MediaInfoView(file, s.data),
          ),
        ], onClose: close, onBack: back),
      _Panel.bar => PanelFrame(tr('Efeito da barra'), [BarPanel(prefs, setPrefs)],
          aside: BarColorPanel(prefs, setPrefs),
          onClose: close, onBack: back),
      _Panel.decoder => PanelFrame(tr('Decodificador'), [
          ChoicePanel([for (final d in Decoder.values) (d, d.label, d.about)], prefs.decoder,
              (d) => setPrefs(prefs.copyWith(decoder: d))),
          FutureBuilder<String>(
            // A troca leva um instante para valer.
            key: ValueKey(prefs.decoder),
            future: Future<void>.delayed(const Duration(milliseconds: 700))
                .then((_) => mounted ? mpv.getProperty('hwdec-current') : ''),
            builder: (_, s) => Padding(
              padding: const EdgeInsets.all(16),
              child: Text(switch (s.data) {
                null => '',
                '' || 'no' => tr('Em uso agora: processador (SW).'),
                'mediacodec' => tr('Em uso agora: chip, direto (HW+).'),
                'd3d11va' => tr('Em uso agora: placa de vídeo, direto (HW+).'),
                'd3d11va-copy' => tr('Em uso agora: placa de vídeo, com cópia (HW).'),
                'mediacodec-copy' => tr('Em uso agora: chip, com cópia (HW).'),
                final String other => tr('Em uso agora: {0}.', [other]),
              }),
            ),
          ),
        ], onClose: close, onBack: back),
    };
  }
}

/// Seta circular com os segundos dentro.
class _SkipButton extends StatelessWidget {
  const _SkipButton(this.seconds, this.onSkip);
  final int seconds;
  final ValueChanged<int> onSkip;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tr('{0} {1} segundos', [seconds < 0 ? tr('Voltar') : tr('Avançar'), seconds.abs()]),
        padding: const EdgeInsets.all(6),
        onPressed: () => onSkip(seconds),
        icon: SizedBox.square(
          dimension: 52,
          child: Stack(alignment: Alignment.center, children: [
            Transform.flip(
                flipX: seconds > 0, child: const Icon(Icons.replay, size: 52, color: Colors.white)),
            // O círculo da seta fica um pouco abaixo do meio do ícone.
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: MediaQuery.withNoTextScaling(
                child: Text('${seconds.abs()}',
                    style: const TextStyle(
                        color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ),
      );
}

/// A imagem do vídeo no tamanho pedido.
class VideoPicture extends StatelessWidget {
  const VideoPicture(this.controller, this.fit, {super.key});
  final VideoController controller;
  final VideoFit fit;

  static Size sizeFor(VideoFit fit, Size video, Size screen, double pixelRatio) => switch (fit) {
        VideoFit.ajustar => applyBoxFit(BoxFit.contain, video, screen).destination,
        VideoFit.preencher => video * max(screen.width / video.width, screen.height / video.height),
        VideoFit.esticar => screen,
        VideoFit.original => video / pixelRatio,
        VideoFit.largo => applyBoxFit(BoxFit.contain, const Size(16, 9), screen).destination,
        VideoFit.classico => applyBoxFit(BoxFit.contain, const Size(4, 3), screen).destination,
      };

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: controller.notifier,
        builder: (_, platform, _) => platform == null
            ? const SizedBox()
            : ListenableBuilder(
                listenable: Listenable.merge([platform.id, platform.rect]),
                builder: (context, _) {
                  final id = platform.id.value, rect = platform.rect.value;
                  if (id == null || rect == null || rect.width <= 1) return const SizedBox();
                  return LayoutBuilder(builder: (context, box) {
                    final size = sizeFor(
                        fit, rect.size, box.biggest, MediaQuery.devicePixelRatioOf(context));
                    return ClipRect(
                      child: OverflowBox(
                        minWidth: 0,
                        minHeight: 0,
                        maxWidth: double.infinity,
                        maxHeight: double.infinity,
                        child: SizedBox.fromSize(size: size, child: Texture(textureId: id)),
                      ),
                    );
                  });
                }),
      );
}
