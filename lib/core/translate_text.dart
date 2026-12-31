import 'dart:convert';
import 'dart:typed_data';

/// Vocabulário SentencePiece: o modelo lê e escreve pedaços de palavras.
class Pieces {
  Pieces._(this._text, this._score, this._bytes, this._ids, this._longest, this._unknown);

  static const _space = '\u2581';
  final List<String> _text;
  final List<double> _score;

  /// Pedaços que valem um byte, para letras fora do vocabulário.
  final Map<int, int> _bytes;
  final Map<String, int> _ids;
  final int _longest;
  final double _unknown;

  int get length => _text.length;

  /// O número do pedaço, se a palavra inteira couber em um.
  int? word(String w) => _ids['$_space$w'];

  factory Pieces.parse(Uint8List file) {
    final text = <String>[], score = <double>[];
    final bytes = <int, int>{}, ids = <String, int>{};
    var longest = 1;
    var lowest = 0.0;
    for (final (field, value) in _fields(file)) {
      if (field != 1) continue;
      var piece = '';
      var points = 0.0;
      var kind = 1;
      for (final (f, v) in _fields(value as Uint8List)) {
        if (f == 1) piece = utf8.decode(v as Uint8List);
        if (f == 2) points = v as double;
        if (f == 3) kind = v as int;
      }
      final id = text.length;
      text.add(piece);
      score.add(points);
      if (kind == 6) bytes[id] = int.parse(piece.substring(3, 5), radix: 16);
      if (kind != 1) continue;
      ids[piece] = id;
      if (piece.length > longest) longest = piece.length;
      if (points < lowest) lowest = points;
    }
    return Pieces._(text, score, bytes, ids, longest, lowest - 10);
  }

  /// Leitura mínima de protobuf: número do campo e valor.
  static Iterable<(int, Object)> _fields(Uint8List b) sync* {
    final data = ByteData.sublistView(b);
    var i = 0;
    int number() {
      var r = 0, s = 0;
      while (true) {
        final c = b[i++];
        r |= (c & 127) << s;
        if (c < 128) return r;
        s += 7;
      }
    }

    while (i < b.length) {
      final tag = number();
      switch (tag & 7) {
        case 0:
          yield (tag >> 3, number());
        case 1:
          i += 8;
        case 2:
          final n = number();
          yield (tag >> 3, Uint8List.sublistView(b, i, i + n));
          i += n;
        case 5:
          yield (tag >> 3, data.getFloat32(i, Endian.little));
          i += 4;
        default:
          throw const FormatException('vocabulário');
      }
    }
  }

  /// A divisão com a melhor soma de pontos.
  List<int> encode(String sentence) {
    final t = _space + sentence.trim().replaceAll(RegExp(r'\s+'), _space);
    final n = t.length;
    final best = List.filled(n + 1, double.negativeInfinity)..[0] = 0;
    final from = List.filled(n + 1, 0), piece = List.filled(n + 1, 1);
    for (var i = 0; i < n; i++) {
      if (best[i] == double.negativeInfinity) continue;
      for (var j = i + 1; j <= n && j <= i + _longest; j++) {
        final id = _ids[t.substring(i, j)];
        if (id == null && j > i + 1) continue;
        final s = best[i] + (id == null ? _unknown : _score[id]);
        if (s > best[j]) {
          best[j] = s;
          from[j] = i;
          piece[j] = id ?? 1;
        }
      }
    }
    final out = <int>[];
    for (var i = n; i > 0; i = from[i]) {
      out.add(piece[i]);
    }
    return out.reversed.toList();
  }

  String decode(List<int> ids) {
    final out = BytesBuilder();
    for (final id in ids) {
      final byte = _bytes[id];
      byte != null ? out.addByte(byte) : out.add(utf8.encode(_text[id]));
    }
    return utf8.decode(out.takeBytes(), allowMalformed: true).replaceAll(_space, ' ').trim();
  }

  /// Quanto evitar cada palavra. O modelo aprendeu com textos do Brasil e de Portugal
  /// misturados; isto o puxa para o nosso jeito.
  Float32List brazilian() {
    final out = Float32List(length);
    void add(String words, double v) {
      for (final w in words.split(' ')) {
        for (final s in [w, w[0].toUpperCase() + w.substring(1)]) {
          if (word(s) case final id?) out[id] = v;
        }
      }
    }

    add(_tu, -8);
    add(_portugal, -8);
    add('você vocês', .7);
    return out;
  }

  static const _tu = 'tu teu tua teus tuas ti contigo estás és tens vais podes queres sabes fazes '
      'dizes estavas eras deves precisas gostas achas pensas tinhas foste fizeste disseste viste '
      'tiveste vens vês estiveste estejas sejas tenhas faças vás possas digas queiras conheces '
      'lembras acreditas ouviste percebes entendes vieste ficas amas quiseres puderes fores '
      'tiveres estiveres ias podias querias devias sabias pareces sentes vives trabalhas falas '
      'começas chamas perdeste ganhaste deixaste ficaste encontraste pensaste chegaste mataste '
      'conseguiste conheceste perceberes fizeres disseres serás terás irás poderás estarás farás '
      'verás vosso vossa vossos vossas convosco vós';

  static const _portugal = 'miúda miúdas miúdo miúdos rapariga raparigas telemóvel telemóveis '
      'autocarro autocarros comboio comboios fixe gajo gajos gaja demasiado imenso connosco '
      'ecrã ficheiro ficheiros pequeno-almoço equipa equipas bué malta sítio '
      'sítios percebo perceber autoclismo talho peúgas portagem camião camiões passadeira '
      'frigorífico chávena rebuçado';
}

final _letter = RegExp(r'\p{L}', unicode: true);
final _speaker = RegExp(r'''(?:^|\s+)[-–—](?=\s?["'“¿¡[(♪]*[\p{Lu}\d.…])''', unicode: true);

/// O que não passa pelo tradutor: sons entre colchetes ou parênteses e notas musicais.
final _marks = RegExp(r'[♪♫#]+|\[[^\]]*\]|\([^)]*\)|\{[^}]*\}');
final _label = RegExp(r"^((?:[A-Z][A-Z .'’]+|[A-Z][a-z]+) ?\d*:)\s+(?=\S)");
final _sentenceEnd = RegExp(r'''(?<=(?<!\.\.)[.!?]["'”’]?)\s+(?=["'“‘]?\p{Lu})''', unicode: true);
final _abbreviation = RegExp(r'\b(?:Mr|Mrs|Ms|Dr|St|Jr|Sr|Prof|Sgt|Lt|Capt|Col|Gen|vs|[A-Z])\.$');

/// Traduz o que está na tela, usando [sentence] para cada frase. Conserva quem fala,
/// notas musicais e colchetes.
String translateCue(String cue, String Function(String) sentence) {
  final joined = cue
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll(RegExp('[\u200b-\u200f\u202a-\u202e\ufeff]'), '')
      .replaceAll(RegExp('[‘’´`]'), "'")
      .replaceAll(RegExp('[“”]'), '"')
      .replaceAll('…', '...')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (!_letter.hasMatch(joined)) return cue;
  final turns = joined.split(_speaker).where((t) => t.trim().isNotEmpty).toList();
  final dashed = _speaker.allMatches(joined).length;
  return [
    for (final (i, t) in turns.indexed)
      // Sem traço antes da primeira fala, ela não era de um diálogo.
      (dashed > 0 && i >= turns.length - dashed ? '- ' : '') + _turn(t.trim(), sentence),
  ].join('\n');
}

String _turn(String text, String Function(String) sentence) {
  final out = <String>[];
  var at = 0;
  void plain(String s) {
    s = s.trim();
    if (s.isEmpty) return;
    out.add(_letter.hasMatch(s) ? _sentences(s, sentence) : s);
  }

  final label = _label.firstMatch(text);
  if (label != null) {
    out.add(label[1]!);
    at = label.end;
  }
  for (final m in _marks.allMatches(text, at)) {
    plain(text.substring(at, m.start));
    final s = m[0]!;
    final inner = s.length > 2 ? s.substring(1, s.length - 1).trim() : '';
    // Nome de quem fala fica como está.
    out.add(!_letter.hasMatch(inner) || _isName(inner)
        ? s
        : '${s[0]}${_sentences(inner, sentence)}${s[s.length - 1]}');
    at = m.end;
  }
  plain(text.substring(at));
  return out.join(' ');
}

bool _isName(String s) =>
    !s.contains(RegExp(r'[.!?,]')) &&
    s.split(' ').every((w) => w.startsWith(RegExp(r'\p{Lu}', unicode: true))) &&
    s != s.toUpperCase();

String _sentences(String text, String Function(String) sentence) {
  final parts = <String>[];
  var at = 0;
  for (final m in _sentenceEnd.allMatches(text)) {
    final s = text.substring(at, m.start);
    if (_abbreviation.hasMatch(s)) continue;
    parts.add(s);
    at = m.end;
  }
  parts.add(text.substring(at));
  return parts.map((s) => _sentence(s, sentence)).join(' ');
}

String _sentence(String s, String Function(String) sentence) {
  final letters = s.replaceAll(RegExp(r'[^\p{L}]', unicode: true), '');
  if (letters.isEmpty) return s;
  if (_known(s) case final short?) return short;
  final loud = letters.length > 3 && s == s.toUpperCase();
  final input = loud ? _capital(s.toLowerCase()).replaceAll(RegExp(r"\bi\b"), 'I') : s;
  var out = _once(brazilianText(sentence(input)), input);
  if (out.isEmpty) return s;
  // "Gabby!" não vira "A Gabby!".
  if (RegExp(r'^[OA]s? ').hasMatch(out) && out.substring(out.indexOf(' ') + 1) == input) return s;
  final first = RegExp(r'\p{L}+', unicode: true).firstMatch(out);
  final before = RegExp(r'\p{L}+', unicode: true).firstMatch(input);
  if (first != null && before != null) {
    final low = before[0]! == before[0]!.toLowerCase();
    // Nome próprio no começo aparece igual no original.
    if (low && !input.contains(first[0]!) && first[0]!.substring(1) == first[0]!.substring(1).toLowerCase()) {
      out = out.replaceRange(first.start, first.start + 1, out[first.start].toLowerCase());
    } else if (!low) {
      out = out.replaceRange(first.start, first.start + 1, out[first.start].toUpperCase());
    }
  }
  return loud ? out.toUpperCase() : out;
}

/// Falas curtas, que sozinhas não dão pista ao modelo.
const _short = {
  'okay': 'tá bom', 'ok': 'tá bom', 'all right': 'tudo bem', 'alright': 'tudo bem',
  'fine': 'tudo bem', 'you good': 'tudo certo', 'you okay': 'você está bem',
  'are you okay': 'você está bem', 'you all right': 'você está bem', 'yeah': 'é', 'yes': 'sim',
  'yep': 'sim', 'yup': 'sim', 'nope': 'não', 'nah': 'não', 'no': 'não', 'hey': 'ei', 'hi': 'oi',
  'hello': 'olá', 'bye': 'tchau', 'sorry': 'desculpa', "i'm sorry": 'desculpa',
  "i'm so sorry": 'me desculpa', 'come on': 'vamos lá', "let's go": 'vamos', "c'mon": 'vamos lá',
  'shut up': 'cala a boca', "what's up": 'e aí', 'whatever': 'tanto faz', 'see': 'viu',
  'oh my god': 'ai, meu Deus', 'oh, my god': 'ai, meu Deus', 'damn': 'droga', 'damn it': 'droga',
  'wait': 'espera', 'stop': 'para', 'stop it': 'para com isso', 'look': 'olha', 'right': 'certo',
  'great': 'ótimo', 'thank you': 'obrigado', 'thanks': 'obrigado', 'ouch': 'ai', 'guys': 'gente',
  "you're welcome": 'de nada', 'good night': 'boa noite', 'good luck': 'boa sorte',
  'hold up': 'espera aí', 'hold on': 'espera aí', 'really': 'sério', 'seriously': 'sério',
  'exactly': 'exatamente', 'of course': 'claro', 'sure': 'claro', 'no way': 'nem pensar',
  'never mind': 'deixa pra lá', 'got it': 'entendi', 'i got it': 'entendi', 'well': 'bem',
};

String? _known(String s) {
  final m = RegExp(r'''^(["']?)(.*?)([.,!?"']*)$''').firstMatch(s)!;
  final to = _short[m[2]!.toLowerCase()];
  if (to == null) return null;
  final low = m[2]![0] == m[2]![0].toLowerCase();
  final loud = m[2]!.length > 2 && m[2] == m[2]!.toUpperCase();
  return '${m[1]}${loud ? to.toUpperCase() : low ? to : _capital(to)}${m[3]}';
}

/// O modelo às vezes repete uma frase curta: "Está bem. Está bem."
String _once(String out, String input) {
  final m = RegExp(r'^(.+?[.!?])(?: \1)+$').firstMatch(out);
  return m == null || RegExp(r'(\b.+\b).*\1', caseSensitive: false).hasMatch(input) ? out : m[1]!;
}

String _capital(String s) {
  final i = s.indexOf(_letter);
  return i < 0 ? s : s.replaceRange(i, i + 1, s[i].toUpperCase());
}

const _spelling = {
  'facto': 'fato', 'factos': 'fatos', 'equipa': 'equipe', 'equipas': 'equipes',
  'óptimo': 'ótimo', 'óptima': 'ótima', 'óptimos': 'ótimos', 'óptimas': 'ótimas',
  'acção': 'ação', 'acções': 'ações', 'direcção': 'direção', 'direcções': 'direções',
  'protecção': 'proteção', 'selecção': 'seleção', 'colecção': 'coleção', 'reacção': 'reação',
  'actual': 'atual', 'actualmente': 'atualmente', 'exactamente': 'exatamente', 'exacto': 'exato',
  'correcto': 'correto', 'correcta': 'correta', 'directo': 'direto', 'directamente': 'diretamente',
  'projecto': 'projeto', 'projectos': 'projetos', 'objecto': 'objeto', 'objectivo': 'objetivo',
  'actor': 'ator', 'actriz': 'atriz', 'director': 'diretor', 'directora': 'diretora',
  'registo': 'registro', 'registos': 'registros', 'contacto': 'contato', 'contactos': 'contatos',
  'contactar': 'contatar', 'connosco': 'conosco', 'bebé': 'bebê', 'bebés': 'bebês',
  'género': 'gênero', 'prémio': 'prêmio', 'prémios': 'prêmios', 'académico': 'acadêmico',
  'económico': 'econômico', 'António': 'Antônio', 'telemóvel': 'celular', 'telemóveis': 'celulares',
  'ecrã': 'tela', 'autocarro': 'ônibus', 'comboio': 'trem', 'desporto': 'esporte',
  'desportos': 'esportes', 'pára': 'para', 'cocó': 'cocô', 'bónus': 'bônus', 'pónei': 'pônei',
  'miúda': 'garota', 'miúdas': 'garotas', 'miúdo': 'garoto', 'miúdos': 'garotos',
  'rapariga': 'garota', 'raparigas': 'garotas', 'húmido': 'úmido', 'subtil': 'sutil',
  'planear': 'planejar', 'fixe': 'legal',
};

/// De "tu" para "você": o que o modelo escreve em pedaços escapa de [Pieces.brazilian].
const _you = {
  'estás': 'está', 'és': 'é', 'tens': 'tem', 'vais': 'vai', 'podes': 'pode', 'queres': 'quer',
  'sabes': 'sabe', 'fazes': 'faz', 'dizes': 'diz', 'estavas': 'estava', 'eras': 'era',
  'deves': 'deve', 'precisas': 'precisa', 'gostas': 'gosta', 'achas': 'acha', 'pensas': 'pensa',
  'tinhas': 'tinha', 'vens': 'vem', 'vês': 'vê', 'estejas': 'esteja', 'sejas': 'seja',
  'tenhas': 'tenha', 'faças': 'faça', 'vás': 'vá', 'possas': 'possa', 'digas': 'diga',
  'queiras': 'queira', 'conheces': 'conhece', 'lembras': 'lembra', 'acreditas': 'acredita',
  'percebes': 'percebe', 'entendes': 'entende', 'ficas': 'fica', 'amas': 'ama', 'ias': 'ia',
  'quiseres': 'quiser', 'puderes': 'puder', 'fores': 'for', 'tiveres': 'tiver',
  'estiveres': 'estiver', 'podias': 'podia', 'querias': 'queria', 'devias': 'devia',
  'sabias': 'sabia', 'pareces': 'parece', 'sentes': 'sente', 'vives': 'vive',
  'trabalhas': 'trabalha', 'serás': 'será', 'terás': 'terá', 'irás': 'irá', 'poderás': 'poderá',
  'estarás': 'estará', 'verás': 'verá', 'foste': 'foi', 'fizeste': 'fez', 'disseste': 'disse',
  'tiveste': 'teve', 'viste': 'viu', 'vieste': 'veio', 'estiveste': 'esteve', 'quiseste': 'quis',
  'perdeste': 'perdeu', 'ouviste': 'ouviu', 'conseguiste': 'conseguiu', 'conheceste': 'conheceu',
  'soubeste': 'soube', 'puseste': 'pôs', 'trouxeste': 'trouxe', 'prometeste': 'prometeu',
  'esqueceste': 'esqueceu', 'bebeste': 'bebeu', 'escolheste': 'escolheu', 'saíste': 'saiu',
  'vires': 'vir', 'disseres': 'disser', 'fizeres': 'fizer', 'deverias': 'deveria',
  'gostarias': 'gostaria', 'poderias': 'poderia', 'farias': 'faria', 'serias': 'seria',
  'terias': 'teria', 'estarias': 'estaria', 'consegues': 'consegue', 'vieres': 'vier',
};
const _yours = {
  'tu': 'você', 'ti': 'você', 'contigo': 'com você', 'teu': 'seu', 'tua': 'sua', 'teus': 'seus',
  'tuas': 'suas', 'vosso': 'seu', 'vossa': 'sua', 'vossos': 'seus', 'vossas': 'suas',
  'convosco': 'com vocês', 'vós': 'vocês',
};
const _notPast = {'contraste', 'haste', 'desgaste', 'baste', 'afaste', 'traste', 'gaste', 'arraste'};

/// Depois destas palavras, "você" não cabe antes do verbo.
const _joined = {
  'você', 'não', 'nunca', 'já', 'só', 'também', 'ainda', 'te', 'se', 'me', 'o', 'a', 'nos', 'lhe',
  'e', 'quem', 'sempre', 'tudo', 'nem',
};

String _toYou(String s) {
  var named = RegExp(r'\b(?:tu|você)(?![\p{L}])', caseSensitive: false, unicode: true).hasMatch(s);
  return s.replaceAllMapped(_anyWord, (m) {
    final w = m[0]!, low = w.toLowerCase();
    final after = m.end < s.length ? s[m.end] : '';
    var to = _yours[low];
    if (to == null) {
      to = _you[low];
      if (to == null && low.length > 5 && low.endsWith('aste') && !_notPast.contains(low)) {
        to = '${low.substring(0, low.length - 4)}ou';
      }
      if (to == null) return w;
      final before = _anyWord.allMatches(s.substring(0, m.start)).lastOrNull?[0]?.toLowerCase();
      if (!named && after != '-' && !_joined.contains(before)) {
        to = 'você $to';
        named = true;
      }
    }
    return w[0] == low[0] ? to : _capital(to);
  });
}

final _anyWord = RegExp(r'[\p{L}]+', unicode: true);
final _progressive = RegExp(
    r'\b(est(?:ou|á|ás|ão|amos|ava|avas|avam|ávamos|ive|eve|iveram|ivemos|ar|aria|ará|eja|ejam)|'
    r'ando|anda|andam|andamos|andava|continua|continuam|continuo|ficou|fiquei)'
    r'((?: (?:só|apenas|sempre|já|ainda|mesmo|aqui|aí|lá|todos|todas|literalmente|realmente))?) '
    r'a ([\p{L}]*?)(ar|er|ir|or|ôr)(?:-(me|te|se|nos))?(?![\p{L}-])',
    caseSensitive: false,
    unicode: true);

/// "Levo-te" e "ajudar-me" viram "te levo" e "me ajudar".
final _pronoun = RegExp(r'(?<![\p{L}-])(\p{L}*(?:o|ei|ou|eu|iu|r|am|em))-(te|me)(?![\p{L}-])', unicode: true);

/// Acerta o que sobrou de Portugal: grafias e "estou a fazer".
String brazilianText(String s) => _toYou(s)
    .replaceAllMapped(_progressive, (m) {
      final stem = m[3]!, end = m[4]!;
      const nouns = {'par', 'mar', 'lar', 'bar', 'dor', 'cor', 'favor', 'altar', 'lugar', 'luar'};
      if (nouns.contains('$stem$end') || ((end == 'or') && !stem.endsWith('p'))) return m[0]!;
      final gerund = stem + const {'ar': 'ando', 'er': 'endo', 'ir': 'indo', 'or': 'ondo', 'ôr': 'ondo'}[end]!;
      return '${m[1]}${m[2]} ${m[5] == null ? '' : '${m[5]} '}$gerund';
    })
    .replaceAllMapped(_pronoun, (m) {
      final low = m[1]!.toLowerCase();
      final text = '${m[2]} $low';
      return m[1] == low ? text : _capital(text);
    })
    .replaceAll('ter a certeza', 'ter certeza')
    .replaceAll('tenho a certeza', 'tenho certeza')
    .replaceAll('Tenho a certeza', 'Tenho certeza')
    .replaceAllMapped(_anyWord, (m) {
      final w = m[0]!, low = w.toLowerCase();
      final to = _spelling[w] ?? _spelling[low];
      if (to == null) return w;
      return w[0] == low[0] ? to : to[0].toUpperCase() + to.substring(1);
    });
