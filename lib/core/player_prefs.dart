import 'dart:convert';
import 'dart:io';

import 'lang.dart';
import 'store.dart';

enum VideoFit {
  ajustar('Ajustar à tela'),
  preencher('Preencher, cortando as bordas'),
  esticar('Esticar'),
  original('100%, tamanho real'),
  largo('Forçar 16:9'),
  classico('Forçar 4:3');

  const VideoFit(this._label);
  final String _label;
  String get label => tr(_label);
}

/// O que acontece quando o vídeo termina.
enum Repeat {
  nao('Sem repetição'),
  este('Repetir este vídeo'),
  todos('Repetir a pasta toda');

  const Repeat(this._label);
  final String _label;
  String get label => tr(_label);
}

/// Quem transforma o arquivo em imagem: o chip do aparelho ou o processador.
enum Decoder {
  auto('Auto', 'Automático', 'O app escolhe o melhor para cada vídeo.', 'auto-safe', 'auto-safe'),
  hwPlus('HW+', 'HW+', 'Direto pelo chip. Gasta menos energia.', 'mediacodec', 'd3d11va'),
  hw('HW', 'HW', 'Pelo chip, com cópia. Tente se o HW+ falhar.', 'mediacodec-copy', 'd3d11va-copy'),
  sw('SW', 'SW', 'Pelo processador. Abre quase tudo, mas esquenta mais.', 'no', 'no');

  const Decoder(this.short, this._label, this._about, this._android, this._windows);
  final String short;
  final String _label;
  final String _about;
  String get label => tr(_label);
  String get about => tr(_about);
  final String _android;
  final String _windows;

  /// O nome no motor de vídeo.
  String get mpv => Platform.isWindows ? _windows : _android;
}

/// Aparência da barra de reprodução.
enum BarEffect {
  simples('Simples'),
  sabre('Sabre de luz'),
  laser('Laser'),
  onda('Onda'),
  espectro('Espectro'),
  pulso('Pulso'),
  sonar('Sonar'),
  impacto('Impacto'),
  energia('Energia'),
  raio('Raio'),
  arcoIris('Arco-íris');

  const BarEffect(this._label);
  final String _label;
  String get label => tr(_label);
}

/// Ajustes do reprodutor, só deste aparelho.
class PlayerPrefs {
  const PlayerPrefs({
    this.size = 1,
    this.color = 0xFFFFFFFF,
    this.background = 0,
    this.outline = true,
    this.bottom = .06,
    this.original = false,
    this.translate = false,
    this.back = 10,
    this.step = 10,
    this.decoder = Decoder.auto,
    this.autoNext = true,
    this.fit = VideoFit.ajustar,
    this.bar = BarEffect.simples,
    this.barColor = 0xFFFF1A24,
    this.remaining = false,
    this.repeat = Repeat.nao,
    this.hold = 2,
  });

  /// Segundos que se pode escolher para avançar e voltar.
  static final steps = [for (var s = 5; s <= 60; s += 5) s];

  /// Tamanho da legenda, de 0,5 a 2,5.
  final double size;
  final int color;

  /// Opacidade do fundo preto da legenda.
  final double background;
  final bool outline;

  /// Distância da borda de baixo, em parte da altura da tela.
  final double bottom;

  /// Mostra legendas ASS com as cores e posições do arquivo.
  final bool original;

  /// Traduz para o português as legendas em inglês.
  final bool translate;

  /// Segundos de cada volta e de cada avanço.
  final int back;
  final int step;
  final Decoder decoder;
  final bool autoNext;
  final VideoFit fit;
  final BarEffect bar;
  final int barColor;

  /// À esquerda da barra, quanto falta no lugar de quanto já passou.
  final bool remaining;
  final Repeat repeat;

  /// Velocidade ao segurar a tela: a última que você escolheu nesse gesto.
  final double hold;

  /// Duas linhas cheias no painel do reprodutor.
  static const barColors = [
    (0xFFFF1A24, 'Vermelha'),
    (0xFFFF7A6B, 'Coral'),
    (0xFFFF7A1A, 'Laranja'),
    (0xFFFFC21A, 'Amarela'),
    (0xFFB4F51A, 'Verde-limão'),
    (0xFF2BE35A, 'Verde'),
    (0xFF1FE0A8, 'Turquesa'),
    (0xFF1FDDFF, 'Ciano'),
    (0xFF2E8BFF, 'Azul'),
    (0xFF6259FF, 'Anil'),
    (0xFFA64DFF, 'Roxa'),
    (0xFFF03DFF, 'Magenta'),
    (0xFFFF4DB8, 'Rosa'),
    (0xFFE8F1FF, 'Branca'),
  ];

  static const colors = [
    (0xFFFFFFFF, 'Branca'),
    (0xFFFFEB3B, 'Amarela'),
    (0xFF80DEEA, 'Azul-clara'),
    (0xFFA5D6A7, 'Verde-clara'),
    (0xFFFFB74D, 'Laranja'),
    (0xFFF48FB1, 'Rosa'),
    (0xFFBDBDBD, 'Cinza'),
    (0xFF000000, 'Preta'),
  ];

  PlayerPrefs copyWith(
          {double? size,
          int? color,
          double? background,
          bool? outline,
          double? bottom,
          bool? original,
          bool? translate,
          int? back,
          int? step,
          Decoder? decoder,
          bool? autoNext,
          VideoFit? fit,
          BarEffect? bar,
          int? barColor,
          bool? remaining,
          Repeat? repeat,
          double? hold}) =>
      PlayerPrefs(
        size: size ?? this.size,
        color: color ?? this.color,
        background: background ?? this.background,
        outline: outline ?? this.outline,
        bottom: bottom ?? this.bottom,
        original: original ?? this.original,
        translate: translate ?? this.translate,
        back: back ?? this.back,
        step: step ?? this.step,
        decoder: decoder ?? this.decoder,
        autoNext: autoNext ?? this.autoNext,
        fit: fit ?? this.fit,
        bar: bar ?? this.bar,
        barColor: barColor ?? this.barColor,
        remaining: remaining ?? this.remaining,
        repeat: repeat ?? this.repeat,
        hold: hold ?? this.hold,
      );

  factory PlayerPrefs.load(Store store) {
    final j = jsonDecode(store.local('player') ?? '{}') as Map;
    const d = PlayerPrefs();
    double number(String k, double or) => (j[k] as num?)?.toDouble() ?? or;
    return PlayerPrefs(
      size: number('size', d.size),
      color: j['color'] as int? ?? d.color,
      background: number('bg', d.background),
      outline: j['outline'] as bool? ?? d.outline,
      bottom: number('bottom', d.bottom),
      original: j['original'] as bool? ?? d.original,
      translate: j['translate'] as bool? ?? d.translate,
      // Antes, um valor só servia para os dois lados.
      back: j['back'] as int? ?? j['step'] as int? ?? d.back,
      step: j['step'] as int? ?? d.step,
      decoder: Decoder.values.asNameMap()[j['decoder']] ?? d.decoder,
      autoNext: j['next'] as bool? ?? d.autoNext,
      fit: VideoFit.values.asNameMap()[j['fit']] ?? d.fit,
      bar: BarEffect.values.asNameMap()[j['bar']] ?? d.bar,
      barColor: j['barColor'] as int? ?? d.barColor,
      remaining: j['remaining'] as bool? ?? d.remaining,
      repeat: Repeat.values.asNameMap()[j['repeat']] ?? d.repeat,
      hold: number('hold', d.hold),
    );
  }

  Future<void> save(Store store) => store.setLocal(
      'player',
      jsonEncode({
        'size': size,
        'color': color,
        'bg': background,
        'outline': outline,
        'bottom': bottom,
        'original': original,
        'translate': translate,
        'back': back,
        'step': step,
        'decoder': decoder.name,
        'next': autoNext,
        'fit': fit.name,
        'bar': bar.name,
        'barColor': barColor,
        'remaining': remaining,
        'repeat': repeat.name,
        'hold': hold,
      }));
}
