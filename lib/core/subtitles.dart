import 'dart:io';

import 'package:path/path.dart' as p;

import 'lang.dart';
import 'video_name.dart';

const subtitleExts = {'.srt', '.ass', '.ssa', '.vtt', '.smi', '.sub', '.idx', '.sup'};

/// Desenhadas como imagem: o app não muda cor nem tamanho.
const _imageCodecs = {'hdmv_pgs_subtitle', 'dvd_subtitle', 'dvb_subtitle', 'xsub'};

bool isSubtitle(String path) => subtitleExts.contains(p.extension(path).toLowerCase());

const _languages = {
  'por': ('Português', ['pt', 'por', 'pob', 'ptbr', 'portuguese', 'portugues', 'br']),
  'eng': ('Inglês', ['en', 'eng', 'english', 'ingles']),
  'kor': ('Coreano', ['ko', 'kor', 'korean', 'coreano']),
  'jpn': ('Japonês', ['ja', 'jpn', 'jp', 'japanese', 'japones']),
  'spa': ('Espanhol', ['es', 'spa', 'spanish', 'espanhol', 'espanol']),
  'fra': ('Francês', ['fr', 'fra', 'fre', 'french', 'frances']),
  'ita': ('Italiano', ['it', 'ita', 'italian']),
  'deu': ('Alemão', ['de', 'deu', 'ger', 'german']),
  'zho': ('Chinês', ['zh', 'zho', 'chi', 'chs', 'cht', 'chinese']),
};

/// Código único do idioma, a partir de "pt-BR", "por", "Portuguese"...
String? languageCode(String? tag) {
  if (tag == null) return null;
  final t = tag.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  final first = tag.toLowerCase().split(RegExp(r'[^a-z]')).first;
  for (final e in _languages.entries) {
    if (e.value.$2.contains(t) || e.value.$2.contains(first)) return e.key;
  }
  return null;
}

String? languageName(String? code) => switch (_languages[code]) {
      (final String name, _) => tr(name),
      _ => null,
    };

class SubFile {
  const SubFile(this.path, this.language);
  final String path;
  final String? language;
}

/// Legendas do vídeo: mesmo nome, na pasta dele ou numa subpasta de legendas.
List<SubFile> sidecars(String video) {
  final dir = Directory(p.dirname(video));
  final base = p.basenameWithoutExtension(video).toLowerCase();
  final same = <String>[], episode = <String>[];
  final guess = parseFile(video);

  void scan(Directory d, {bool all = false}) {
    List<FileSystemEntity> items;
    try {
      items = d.listSync();
    } on FileSystemException {
      return;
    }
    for (final f in items.whereType<File>().where((f) => isSubtitle(f.path))) {
      final name = p.basename(f.path).toLowerCase();
      if (all || name.startsWith('$base.') || name.startsWith('$base ') || name.startsWith('${base}_')) {
        same.add(f.path);
      } else if (guess.episode != null) {
        final g = parseFile(f.path);
        if (g.episode == guess.episode &&
            (g.season ?? 1) == (guess.season ?? 1) &&
            g.show == guess.show) {
          episode.add(f.path);
        }
      }
    }
    for (final s in items.whereType<Directory>()) {
      final name = p.basename(s.path).toLowerCase();
      if (all) continue;
      if (name == base) {
        scan(s, all: true);
      } else if (const {'subs', 'sub', 'subtitles', 'legendas', 'legenda'}.contains(name)) {
        scan(s);
      }
    }
  }

  scan(dir);
  // Outro lançamento do mesmo episódio só entra na falta do nome igual.
  final found = same.isNotEmpty ? same : episode;
  // O .sub que acompanha um .idx é lido junto com ele.
  final idx = {
    for (final f in found)
      if (p.extension(f).toLowerCase() == '.idx') p.withoutExtension(f),
  };
  found
    ..removeWhere((f) => p.extension(f).toLowerCase() == '.sub' && idx.contains(p.withoutExtension(f)))
    ..sort(naturalCompare);
  return [for (final f in found) SubFile(f, _suffixLanguage(f))];
}

String? _suffixLanguage(String path) {
  final parts = p.basenameWithoutExtension(path).split(RegExp(r'[._ ]'));
  for (final s in parts.skip(1).toList().reversed.take(2)) {
    final c = languageCode(s);
    if (c != null) return c;
  }
  return null;
}

/// Uma trilha, como o motor de vídeo a descreve.
class MediaTrack {
  const MediaTrack(this.id, this.type,
      {this.language, this.title, this.codec, this.external, this.channels, this.selected = false, this.isDefault = false, this.forced = false});
  final int id;
  final String type;

  /// Já como código único. Nulo se o arquivo não disser.
  final String? language;
  final String? title;
  final String? codec;

  /// Caminho do arquivo, quando não vem embutida.
  final String? external;
  final int? channels;
  final bool selected;
  final bool isDefault;
  final bool forced;

  bool get isImage => _imageCodecs.contains(codec);
  bool get isStyled => codec == 'ass' || codec == 'ssa';

  /// Dá para passar pelo tradutor. Sem idioma marcado, quem assiste decide.
  bool get maybeEnglish =>
      type == 'sub' &&
      !isImage &&
      const {null, 'eng'}.contains(language ?? (external == null ? languageCode(title) : null));

  factory MediaTrack.fromJson(Map j) => MediaTrack(j['id'] as int, j['type'] as String,
      language: languageCode(j['lang'] as String?),
      title: j['title'] as String?,
      codec: j['codec'] as String?,
      external: j['external-filename'] as String?,
      channels: j['demux-channel-count'] as int?,
      selected: j['selected'] == true,
      isDefault: j['default'] == true,
      forced: j['forced'] == true);

  String get label {
    final name = languageName(language);
    return [
      ?name,
      if (title != null && title!.isNotEmpty && title != name) title!,
      if (name == null && (title ?? '').isEmpty) tr('Trilha {0}', [id]),
    ].join(' · ');
  }

  String? get channelsLabel => switch (channels) {
        null => null,
        1 => 'mono',
        2 => tr('estéreo'),
        final int n => '${n - 1}.1',
      };

  String get detail => [
        external != null ? tr('Arquivo') : tr('Embutida'),
        if (codec != null) _codecName(codec!),
        ?channelsLabel,
        if (forced) tr('só trechos em outro idioma'),
      ].join(' · ');

  static String _codecName(String c) => switch (c) {
        'subrip' => 'SRT',
        'hdmv_pgs_subtitle' => 'imagem (PGS)',
        'dvd_subtitle' => 'imagem (DVD)',
        'mov_text' => 'texto',
        _ => c.toUpperCase(),
      };

  /// O que lembrar para os próximos episódios da mesma pasta.
  String get memory => external != null ? 'arquivo:${language ?? ''}' : '${language ?? ''}:${title ?? ''}';
}

const subtitlesOff = 'desligada';

/// Áudio: o que você usou na pasta, ou o padrão do arquivo.
MediaTrack? pickAudio(List<MediaTrack> all, String? remembered) {
  final t = all.where((t) => t.type == 'audio').toList();
  return _recall(t, remembered) ?? t.where((t) => t.isDefault).firstOrNull ?? t.firstOrNull;
}

/// Legenda: o que você usou na pasta; senão arquivo ao lado, português
/// embutido e, na falta, a primeira. Com áudio em português, só se for arquivo.
MediaTrack? pickSubtitle(List<MediaTrack> all, String? remembered, String? audioLanguage) {
  if (remembered == subtitlesOff) return null;
  final t = all.where((t) => t.type == 'sub').toList();
  final full = t.where((t) => !t.forced).toList();
  bool pt(MediaTrack t) => t.language == 'por';
  final files = t.where((t) => t.external != null);
  final auto = _recall(t, remembered) ?? files.where(pt).firstOrNull ?? files.firstOrNull;
  if (auto != null || audioLanguage == 'por') return auto;
  return full.where(pt).firstOrNull ??
      full.where((t) => t.isDefault).firstOrNull ??
      full.firstOrNull;
}

MediaTrack? _recall(List<MediaTrack> t, String? remembered) {
  if (remembered == null) return null;
  final exact = t.where((t) => t.memory == remembered).firstOrNull;
  if (exact != null) return exact;
  final lang = remembered.startsWith('arquivo:')
      ? remembered.substring(8)
      : remembered.split(':').first;
  return lang.isEmpty ? null : t.where((t) => t.language == lang && !t.forced).firstOrNull;
}

/// Converte uma legenda SAMI, comum na Coreia. Se houver mais de um idioma no
/// arquivo, fica o que tem mais falas.
String smiToSrt(String smi) {
  final byClass = <String, List<(int, String)>>{};
  final sync = RegExp(r'<sync\s+start\s*=\s*"?(\d+)"?[^>]*>', caseSensitive: false);
  final starts = sync.allMatches(smi).toList();
  for (final (i, m) in starts.indexed) {
    final end = i + 1 < starts.length ? starts[i + 1].start : smi.length;
    final body = smi.substring(m.end, end);
    final kind = RegExp(r'<p\s+class\s*=\s*"?(\w+)', caseSensitive: false).firstMatch(body)?[1];
    (byClass[kind?.toUpperCase() ?? ''] ??= []).add((int.parse(m[1]!), _smiText(body)));
  }
  if (byClass.isEmpty) return '';
  int spoken(List<(int, String)> l) => l.where((e) => e.$2.isNotEmpty).length;
  final lines = byClass.values.reduce((a, b) => spoken(b) > spoken(a) ? b : a)
    ..sort((a, b) => a.$1.compareTo(b.$1));
  String two(int v, [int n = 2]) => v.toString().padLeft(n, '0');
  String stamp(int ms) => '${two(ms ~/ 3600000)}:${two(ms ~/ 60000 % 60)}:'
      '${two(ms ~/ 1000 % 60)},${two(ms % 1000, 3)}';
  final out = StringBuffer();
  var n = 0;
  for (final (i, (start, text)) in lines.indexed) {
    if (text.isEmpty) continue;
    final end = i + 1 < lines.length ? lines[i + 1].$1 : start + 5000;
    if (end <= start) continue;
    out.write('${++n}\n${stamp(start)} --> ${stamp(end)}\n$text\n\n');
  }
  return out.toString();
}

String _smiText(String html) => html
    .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '')
    .replaceAll(RegExp(r'\s*[\r\n]+\s*'), ' ')
    .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAll(RegExp(r'&nbsp;?', caseSensitive: false), ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&amp;', '&')
    .split('\n')
    .map((l) => l.trim())
    .where((l) => l.isNotEmpty)
    .join('\n');
