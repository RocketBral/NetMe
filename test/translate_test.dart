import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:netme/core/subtitles.dart';
import 'package:netme/core/translate_text.dart';

void main() {
  String mark(String s) => '<$s>';
  String cue(String s, [String Function(String)? by]) => translateCue(s, by ?? mark);

  test('cada frase vai sozinha, e a quebra de linha não corta a frase', () {
    expect(cue('I was at the\nstudio.'), '<I was at the studio.>');
    expect(cue('It is late. Go home!'), '<It is late.> <Go home!>');
    expect(cue('Mr. Lahey is here.'), '<Mr. Lahey is here.>');
    expect(cue('Well... I know.'), '<Well... I know.>');
  });

  test('diálogos, sons, músicas e nomes de quem fala ficam no lugar', () {
    expect(cue('-I saw it.\n-Where is it?'), '- <I saw it.>\n- <Where is it?>');
    expect(cue('-[door closing] -I saw it.'), '- [<door closing>]\n- <I saw it.>');
    expect(cue('Wait here. -I saw it.'), startsWith('<Wait here.>\n- '));
    expect(cue('[Dallas] I saw it.'), '[Dallas] <I saw it.>');
    expect(cue('♪ I see you ♪'), '♪ <I see you> ♪');
    expect(cue('GABBY: I saw it.'), 'GABBY: <I saw it.>');
    expect(cue('a well-known man'), '<a well-known man>');
    for (final s in ['[♪♪♪]', '...', '1984', '♪']) {
      expect(cue(s), s);
    }
  });

  test('respostas curtas, maiúsculas, nomes e repetições', () {
    expect(cue('Okay.'), 'Tá bom.');
    expect(cue("I'm sorry..."), 'Desculpa...');
    expect(cue('All right. You good?'), 'Tudo bem. Tudo certo?');
    expect(cue('GET OUT OF HERE!', (s) => s == 'Get out of here!' ? 'Saia daqui!' : s), 'SAIA DAQUI!');
    expect(cue('Gabby!', (_) => 'A Gabby!'), 'Gabby!');
    expect(cue('and I left', (_) => 'E eu saí'), 'e eu saí');
    expect(cue('Alright then.', (_) => 'Está bem. Está bem.'), 'Está bem.');
    expect(cue('Please, please.', (_) => 'Por favor. Por favor.'), 'Por favor. Por favor.');
    expect(cue('Hm?', (_) => ''), 'Hm?');
  });

  test('de Portugal para o Brasil', () {
    for (final (from, to) in [
      ('Está a ficar tarde.', 'Está ficando tarde.'),
      ('Estou só a sentir-me mal.', 'Estou só me sentindo mal.'),
      ('A loja está a par disso.', 'A loja está a par disso.'),
      ('O bar está a 10 metros.', 'O bar está a 10 metros.'),
      ('Então, vais à festa comigo?', 'Então, você vai à festa comigo?'),
      ('Não vás.', 'Não vá.'),
      ('Não sei do que estás a falar.', 'Não sei do que você está falando.'),
      ('Achas que és melhor?', 'Você acha que é melhor?'),
      ('Isto é teu.', 'Isto é seu.'),
      ('Quero ir contigo.', 'Quero ir com você.'),
      ('Eu levo-te.', 'Eu te levo.'),
      ('Quero ajudar-te.', 'Quero te ajudar.'),
      ('Amo-te.', 'Te amo.'),
      ('Encontraste o gato?', 'Você encontrou o gato?'),
      ('De facto, a equipa ganhou.', 'De fato, a equipe ganhou.'),
      ('O contraste entre as peças.', 'O contraste entre as peças.'),
    ]) {
      expect(brazilianText(from), to);
    }
  });

  test('o vocabulário divide e remonta o texto', () {
    final pieces = Pieces.parse(
        gzip.decode(File('assets/translate/enpt.vocab').readAsBytesSync()) as Uint8List);
    expect(pieces.length, 32000);
    for (final s in ['It is late.', "I'm not going, Drayton!", 'Não estou só: é ótimo.']) {
      expect(pieces.decode(pieces.encode(s)), s);
    }
    final ids = pieces.encode('It is late.');
    expect(ids.length, lessThan(6));
    final bias = pieces.brazilian();
    expect(bias[pieces.word('tu')!], lessThan(0));
    expect(bias[pieces.word('você')!], greaterThan(0));
  });

  test('só legenda em inglês, ou sem idioma, passa pelo tradutor', () {
    MediaTrack t({String? lang, String? title, String? file, String codec = 'subrip'}) =>
        MediaTrack(1, 'sub', language: lang, title: title, external: file, codec: codec);
    expect(t(lang: 'eng').maybeEnglish, isTrue);
    expect(t(lang: 'eng', codec: 'ass').maybeEnglish, isTrue);
    expect(t().maybeEnglish, isTrue);
    expect(t(title: 'It.2017.srt', file: '/v/It.2017.srt').maybeEnglish, isTrue);
    expect(t(lang: 'por').maybeEnglish, isFalse);
    expect(t(title: 'Portuguese (Brazil)').maybeEnglish, isFalse);
    expect(t(lang: 'eng', codec: 'hdmv_pgs_subtitle').maybeEnglish, isFalse);
  });
}
