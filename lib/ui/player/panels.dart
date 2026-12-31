import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/lang.dart';
import '../../core/player_prefs.dart';
import '../../core/subtitles.dart';
import '../../core/video_name.dart';
import '../../core/videos.dart';
import '../common.dart';
import 'seek_bar.dart';
import 'subtitle_style.dart';

/// Título e conteúdo de um painel. Ocupa só a altura de que precisa.
class PanelFrame extends StatelessWidget {
  const PanelFrame(this.title, this.children,
      {super.key, required this.onClose, this.onBack, this.aside});
  final String title;
  final List<Widget> children;
  final VoidCallback onClose;
  final VoidCallback? onBack;

  /// Fica sempre à vista, sem rolar com o resto: ao lado se couber, senão embaixo.
  final Widget? aside;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: Row(children: [
            if (onBack != null)
              IconButton(tooltip: tr('Voltar'), icon: const Icon(Icons.arrow_back), onPressed: onBack)
            else
              const SizedBox(width: 12),
            Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium)),
            IconButton(tooltip: tr('Fechar'), icon: const Icon(Icons.close), onPressed: onClose),
          ]),
        ),
        Flexible(child: LayoutBuilder(builder: (context, box) {
          final list = ListView(
              shrinkWrap: true, padding: const EdgeInsets.only(bottom: 12), children: children);
          final extra = aside;
          if (extra == null) return list;
          return box.maxWidth >= 500
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: list),
                  SizedBox(width: 248, child: SingleChildScrollView(child: extra)),
                ])
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(child: list),
                  const Divider(height: 1),
                  extra,
                ]);
        })),
      ]);
}

/// O que abre pelos 3 pontinhos.
class MenuPanel extends StatelessWidget {
  const MenuPanel(this.items, {super.key});
  final List<(IconData, String, String?, VoidCallback)> items;
  @override
  Widget build(BuildContext context) => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            for (final (icon, title, value, tap) in items)
              ListTile(
                  leading: Icon(icon),
                  title: Text(title),
                  trailing: value == null
                      ? null
                      : Text(value,
                          style: TextStyle(
                              fontSize: 14,
                              color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  onTap: tap),
          ]);
}

/// O que cada tecla faz, no computador.
class KeysPanel extends StatelessWidget {
  const KeysPanel(this.back, this.step, {super.key});
  final int back;
  final int step;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final (keys, what) in [
          (tr('Espaço ou clique'), tr('Pausar e continuar')),
          (tr('F ou clique duplo'), tr('Tela cheia')),
          ('← →', tr('Voltar {0} s e avançar {1} s', [back, step])),
          ('Shift + ← →', tr('Voltar e avançar 1 min')),
          (tr('↑ ↓ ou roda do mouse'), tr('Volume')),
          ('M', tr('Sem som')),
          ('L', tr('Ligar e desligar a legenda')),
          (',  .', tr('Um quadro para trás ou para a frente')),
          ('[  ]', tr('Mais devagar, mais rápido')),
          ('P  N', tr('Vídeo anterior e próximo')),
          ('S', tr('Capturar imagem')),
          ('R', tr('Repetição')),
          (tr('Segurar o clique'), tr('Acelerar; para os lados muda, para baixo mantém')),
          ('Home', tr('Voltar ao começo')),
          ('Esc', tr('Sair da tela cheia ou do vídeo')),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                  width: 140,
                  child: Text(keys, style: const TextStyle(fontWeight: FontWeight.w600))),
              Expanded(child: Text(what)),
            ]),
          ),
      ]);
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
      child: Text(text,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant)));
}

/// Botão de pontas redondas: cheio quando [on], só o contorno quando não.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, required this.on, this.onTap});
  final String text;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final child = Text(text, maxLines: 1, style: const TextStyle(fontWeight: FontWeight.w600));
    const size = Size(0, 40);
    return on
        ? FilledButton(
            style: FilledButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: size,
                shape: const StadiumBorder(),
                // Branco no escuro, preto no claro.
                backgroundColor: c.onSurface,
                foregroundColor: c.surface),
            onPressed: onTap,
            child: child)
        : OutlinedButton(
            style: OutlinedButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: size,
                shape: const StadiumBorder(),
                side: BorderSide(color: c.outline)),
            onPressed: onTap,
            child: child);
  }
}

/// Um valor em destaque entre os botões de menos e mais, de passo largo e fino.
class Nudger extends StatelessWidget {
  const Nudger(this.label, this.value,
      {super.key,
      this.hint,
      required this.small,
      required this.big,
      required this.format,
      required this.onStep,
      required this.onReset});
  final String label;
  final String value;
  final String? hint;
  final double small;
  final double big;
  final String Function(double) format;

  /// Nulo enquanto não há legenda para ajustar.
  final ValueChanged<double>? onStep;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    Widget step(double d) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Semantics(
              label: d < 0 ? tr('{0} menos {1}', [label, format(d.abs())]) : tr('{0} mais {1}', [label, format(d.abs())]),
              excludeSemantics: true,
              button: true,
              child: Pill('${d < 0 ? '−' : '+'}${format(d.abs())}',
                  on: true, onTap: onStep == null ? null : () => onStep!(d)),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(13, 4, 13, 8),
      child: Column(children: [
        Row(children: [
          const SizedBox(width: 3),
          Expanded(
            child: Text.rich(TextSpan(text: label, children: [
              if (hint != null)
                TextSpan(text: '  $hint', style: TextStyle(fontSize: 13, color: c.onSurfaceVariant)),
            ])),
          ),
          IconButton(
              tooltip: tr('{0}: voltar ao original', [label]),
              icon: const Icon(Icons.restart_alt),
              onPressed: onReset),
        ]),
        Row(children: [
          step(-big),
          step(-small),
          Container(
            width: 68,
            height: 68,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.all(7),
            alignment: Alignment.center,
            decoration:
                BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.outline)),
            child: Semantics(
              liveRegion: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value,
                    style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        // Em destaque só enquanto está fora do original.
                        color: onStep == null
                            ? c.onSurfaceVariant
                            : onReset == null
                                ? c.onSurface
                                : linkColor(Brightness.dark),
                        fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ),
          ),
          step(small),
          step(big),
        ]),
      ]),
    );
  }
}

/// As legendas e, se houver mais de um áudio para escolher, os áudios ao lado.
class TracksPanel extends StatelessWidget {
  const TracksPanel(this.tracks,
      {super.key,
      required this.onAudio,
      required this.onSubtitle,
      required this.onBrowse,
      required this.onClose,
      this.translated = false,
      this.onTranslate});
  final List<MediaTrack> tracks;
  final ValueChanged<MediaTrack?> onAudio;
  final ValueChanged<MediaTrack?> onSubtitle;
  final VoidCallback onBrowse;
  final VoidCallback onClose;

  /// Se a legenda ligada está traduzida, e o que o botão ao lado dela faz.
  /// Sem [onTranslate], o botão não aparece.
  final bool translated;
  final ValueChanged<bool>? onTranslate;

  static bool hasChoice(List<MediaTrack> tracks) =>
      tracks.where((t) => t.type == 'audio').length > 1;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    Widget row(bool on, String title, String? detail, VoidCallback tap,
            {IconData? icon, Widget? action}) =>
        ListTile(
          dense: true,
          selected: on,
          selectedColor: c.onSurface,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          horizontalTitleGap: 10,
          minLeadingWidth: 22,
          leading: Icon(icon ?? (on ? Icons.radio_button_checked : Icons.radio_button_off),
              size: 22, color: on ? linkColor(Brightness.dark) : null),
          title: Text(title, style: const TextStyle(fontSize: 15)),
          subtitle: detail == null ? null : Text(detail),
          trailing: action,
          onTap: tap,
        );
    // Em pé, com duas colunas, só cabe o ícone.
    Widget translate(bool roomy) {
      final tip = translated
          ? tr('Mostrar a legenda original')
          : tr('Traduzir do inglês para o português');
      void tap() => onTranslate!(!translated);
      const icon = Icon(Icons.translate, size: 18);
      if (!roomy) {
        return translated
            ? IconButton.filled(tooltip: tip, onPressed: tap, icon: icon)
            : IconButton.outlined(tooltip: tip, onPressed: tap, icon: icon);
      }
      final label = Text(translated ? tr('Traduzida') : tr('Traduzir'));
      const style = ButtonStyle(
          padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
          visualDensity: VisualDensity.compact);
      return Tooltip(
        message: tip,
        child: translated
            ? FilledButton.icon(onPressed: tap, style: style, icon: icon, label: label)
            : OutlinedButton.icon(onPressed: tap, style: style, icon: icon, label: label),
      );
    }

    List<MediaTrack> of(String type) => [for (final t in tracks) if (t.type == type) t];
    final audio = of('audio'), subs = of('sub'), choose = hasChoice(tracks);
    Widget column(List<Widget> rows) => Expanded(
        child: ListView(
            shrinkWrap: true, padding: const EdgeInsets.only(bottom: 12), children: rows));
    Widget title(String text) =>
        Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 4, 4, 0),
        child: Stack(alignment: Alignment.centerRight, children: [
          Row(children: [
            const SizedBox(width: 14),
            if (choose) ...[title(tr('Áudio')), const SizedBox(width: 14)],
            title(tr('Legenda')),
          ]),
          IconButton(tooltip: tr('Fechar'), icon: const Icon(Icons.close), onPressed: onClose),
        ]),
      ),
      Flexible(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (choose)
            column([for (final t in audio) row(t.selected, t.label, t.detail, () => onAudio(t))]),
          column([
            row(false, tr('Escolher um arquivo'), null, onBrowse, icon: Icons.folder_open),
            row(!subs.any((t) => t.selected), tr('Sem legenda'), null, () => onSubtitle(null)),
            for (final t in subs)
              LayoutBuilder(
                  builder: (_, box) => row(t.selected, t.label, t.detail, () => onSubtitle(t),
                      action: t.selected && t.maybeEnglish && onTranslate != null
                          ? translate(box.maxWidth >= 290)
                          : null)),
          ]),
        ]),
      ),
    ]);
  }
}

class SubtitlePanel extends StatelessWidget {
  const SubtitlePanel({
    super.key,
    required this.track,
    required this.delay,
    required this.onDelay,
    required this.speed,
    required this.onSpeed,
    required this.prefs,
    required this.onPrefs,
  });

  /// A legenda ligada agora.
  final MediaTrack? track;
  final double delay;
  final ValueChanged<double> onDelay;
  final double speed;
  final ValueChanged<double> onSpeed;
  final PlayerPrefs prefs;
  final ValueChanged<PlayerPrefs> onPrefs;

  @override
  Widget build(BuildContext context) {
    final on = track != null;
    final muted = TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant);
    Widget note(String text) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(text, style: muted));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (!on) note(tr('Ligue uma legenda para ajustar a sincronia e a velocidade.')),
      Nudger(tr('Sincronia'), '${delay > 0 ? '+' : delay < 0 ? '−' : ''}${formatDecimal(delay.abs(), 1)} s',
          hint: delay == 0 ? null : delay > 0 ? tr('mais tarde') : tr('mais cedo'),
          small: .1,
          big: 1,
          format: (v) => '${formatDecimal(v, v < 1 ? 1 : 0)} s',
          onStep: on ? (d) => onDelay(delay + d) : null,
          onReset: delay == 0 ? null : () => onDelay(0)),
      Nudger(tr('Velocidade'), '${formatDecimal(speed * 100, 1)}%',
          small: .001,
          big: .01,
          format: (v) => '${formatDecimal(v * 100, v < .01 ? 1 : 0)}%',
          onStep: on ? (d) => onSpeed(speed + d) : null,
          onReset: speed == 1 ? null : () => onSpeed(1)),
      note(tr('Mude a velocidade quando a legenda vai se atrasando ou adiantando aos poucos.')),
      _Heading(tr('Aparência')),
      if (track?.isImage ?? false)
        note(tr('Esta legenda é uma imagem. Cor, tamanho e fundo não mudam.'))
      else
        SubtitleStyleEditor(prefs, onPrefs),
    ]);
  }
}

/// Só a barra e as referências, para o vídeo continuar à vista.
class SpeedStrip extends StatelessWidget {
  const SpeedStrip(this.speed, this.onChanged, {super.key});
  final double speed;
  final ValueChanged<double> onChanged;

  static const marks = [
    (.5, '0.5x'),
    (.75, '0.75x'),
    (1.0, 'Normal'),
    (1.5, '1.5x'),
    (2.0, '2.0x'),
    (2.5, '2.5x'),
    (3.0, '3.0x'),
  ];

  /// As referências ficam à mesma distância umas das outras.
  static double place(double speed) {
    if (speed <= marks.first.$1) return 0;
    for (var i = 1; i < marks.length; i++) {
      final a = marks[i - 1].$1, b = marks[i].$1;
      if (speed <= b) return i - 1 + (speed - a) / (b - a);
    }
    return marks.length - 1;
  }

  static double speedAt(double place) {
    final i = place.floor().clamp(0, marks.length - 2);
    final a = marks[i].$1, b = marks[i + 1].$1;
    final near = place.round();
    // Perto de uma referência, encaixa nela.
    if ((place - near).abs() < .08) return marks[near].$1;
    return a + (b - a) * (place - i);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final gap = box.maxWidth / marks.length;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Text(speedLabel(speed),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  shadows: [Shadow(blurRadius: 6)])),
          Padding(
            // A barra começa e termina no centro da primeira e da última referência.
            padding: EdgeInsets.symmetric(horizontal: gap / 2),
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 5,
                activeTrackColor: Colors.white,
                inactiveTrackColor: const Color(0xFF8A8A8A),
                thumbColor: Colors.white,
                overlayColor: Colors.white24,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
                padding: EdgeInsets.zero,
              ),
              child: SizedBox(
                height: 44,
                child: Slider(
                    value: place(speed),
                    max: marks.length - 1,
                    semanticFormatterCallback: (v) => speedLabel(speedAt(v)),
                    onChanged: (v) => onChanged(speedAt(v))),
              ),
            ),
          ),
          Row(children: [
            for (final (value, label) in marks)
              Expanded(
                child: TextButton(
                    style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 44),
                        foregroundColor: Colors.white),
                    onPressed: () => onChanged(value),
                    child: Text(tr(label),
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                            fontSize: 13,
                            shadows: const [Shadow(blurRadius: 6)],
                            fontWeight: (speed - value).abs() < .01
                                ? FontWeight.w800
                                : FontWeight.w500))),
              ),
          ]),
        ]);
      });
}

String speedLabel(double s) {
  final t = s.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
  return s == 1 ? tr('Normal') : '${t}x';
}

/// Segundos de cada volta e de cada avanço, escolhidos à parte.
class StepPanel extends StatelessWidget {
  const StepPanel(this.prefs, this.onChanged, {super.key});
  final PlayerPrefs prefs;
  final ValueChanged<PlayerPrefs> onChanged;

  /// "10 s", ou "−5 s · +10 s" quando são diferentes.
  static String label(PlayerPrefs p) =>
      p.back == p.step ? '${p.step} s' : '−${p.back} s · +${p.step} s';

  @override
  Widget build(BuildContext context) {
    Widget group(String title, int now, ValueChanged<int> pick) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13),
          child: Column(children: [
            for (var i = 0; i < PlayerPrefs.steps.length; i += 4)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(children: [
                  for (final s in PlayerPrefs.steps.skip(i).take(4))
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Semantics(
                          label: tr('{0} {1} segundos', [title, s]),
                          selected: s == now,
                          button: true,
                          excludeSemantics: true,
                          onTap: () => pick(s),
                          child: Pill('$s s', on: s == now, onTap: () => pick(s)),
                        ),
                      ),
                    ),
                ]),
              ),
          ]),
        );
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      _Heading(tr('Voltar')),
      group(tr('Voltar'), prefs.back, (s) => onChanged(prefs.copyWith(back: s))),
      _Heading(tr('Avançar')),
      group(tr('Avançar'), prefs.step, (s) => onChanged(prefs.copyWith(step: s))),
    ]);
  }
}

/// Os efeitos da barra, cada um com uma amostra.
class BarPanel extends StatelessWidget {
  const BarPanel(this.prefs, this.onChanged, {super.key});
  final PlayerPrefs prefs;
  final ValueChanged<PlayerPrefs> onChanged;
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final e in BarEffect.values)
          ListTile(
              dense: true,
              leading: Icon(
                  e == prefs.bar ? Icons.radio_button_checked : Icons.radio_button_off),
              title: Text(e.label, style: const TextStyle(fontSize: 15)),
              trailing: SizedBox(
                  width: 120, height: 36, child: GlowBar(e, prefs.barColor, .75)),
              onTap: () => onChanged(prefs.copyWith(bar: e))),
      ]);
}

/// As cores do efeito escolhido.
class BarColorPanel extends StatelessWidget {
  const BarColorPanel(this.prefs, this.onChanged, {super.key});
  final PlayerPrefs prefs;
  final ValueChanged<PlayerPrefs> onChanged;
  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Text(tr('Cor'), style: Theme.of(context).textTheme.titleSmall)),
        if (prefs.bar == BarEffect.arcoIris)
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Text(tr('O Arco-íris já usa todas as cores.')))
        else
          Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: ColorPicks(PlayerPrefs.barColors, prefs.barColor,
                  (v) => onChanged(prefs.copyWith(barColor: v)))),
      ]);
}

/// A obra reconhecida pelo nome do arquivo.
class WorkPanel extends StatelessWidget {
  const WorkPanel(
      {super.key,
      required this.match,
      required this.fileName,
      required this.finding,
      required this.error,
      required this.onLink,
      required this.onUnlink});
  final VideoMatch? match;
  final String fileName;
  final bool finding;
  final String? error;
  final VoidCallback onLink;
  final VoidCallback onUnlink;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final m = match;
    if (m == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(finding ? tr('Procurando a obra...') : tr('Título não identificado'),
              style: text.titleLarge),
          const SizedBox(height: 6),
          Text(fileName, style: muted, maxLines: 3, overflow: TextOverflow.ellipsis),
          if (error != null) ...[const SizedBox(height: 6), Text(error!)],
          const SizedBox(height: 14),
          if (finding)
            const LinearProgressIndicator()
          else
            FilledButton.icon(
                onPressed: onLink,
                icon: const Icon(Icons.add),
                label: Text(tr('Cadastrar'))),
        ]),
      );
    }
    final meta = m.title.meta;
    final name = meta.isTv ? meta.episode(m.season, m.episode)?.name ?? '' : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Cover(meta, width: 104),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(meta.title,
                maxLines: 3, overflow: TextOverflow.ellipsis, style: text.titleLarge),
            const SizedBox(height: 6),
            Text(meta.isTv ? m.code : '${meta.year ?? tr('Filme')}', style: text.titleMedium),
            if (name.isNotEmpty) Text(name, style: muted),
            if (m.seen) Text(tr('Já visto'), style: muted),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              OutlinedButton(onPressed: onLink, child: Text(tr('Trocar'))),
              TextButton(onPressed: onUnlink, child: Text(tr('Não é este título'))),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class ChoicePanel<T> extends StatelessWidget {
  const ChoicePanel(this.items, this.selected, this.onPick, {super.key});
  final List<(T, String, String?)> items;
  final T selected;
  final ValueChanged<T> onPick;
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final (value, title, about) in items)
          ListTile(
              leading: Icon(
                  value == selected ? Icons.radio_button_checked : Icons.radio_button_off),
              title: Text(title),
              subtitle: about == null ? null : Text(about),
              onTap: () => onPick(value)),
      ]);
}

/// Navega pelas pastas do aparelho atrás de um arquivo de legenda.
class SubtitleBrowser extends StatelessWidget {
  const SubtitleBrowser(this.folder, this.onFolder, this.onPick, {super.key});
  final String folder;
  final ValueChanged<String> onFolder;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    List<FileSystemEntity> items;
    try {
      items = Directory(folder).listSync().where((f) => !p.basename(f.path).startsWith('.')).toList();
    } on FileSystemException {
      items = const [];
    }
    int byName(FileSystemEntity a, FileSystemEntity b) => naturalCompare(a.path, b.path);
    final dirs = items.whereType<Directory>().toList()..sort(byName);
    final files = items.where((f) => f is File && isSubtitle(f.path)).toList()..sort(byName);
    // Acima da memória do aparelho e dos cartões não há o que listar.
    final up = p.split(folder).length > 3 && Directory(p.dirname(folder)).path != '/storage/emulated';
    return Column(children: [
      if (up)
        ListTile(
            leading: const Icon(Icons.arrow_upward),
            title: Text(tr('Pasta acima')),
            subtitle: Text(p.dirname(folder), maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => onFolder(p.dirname(folder))),
      for (final f in files)
        ListTile(
            leading: const Icon(Icons.subtitles_outlined),
            title: Text(p.basename(f.path)),
            onTap: () => onPick(f.path)),
      for (final d in dirs)
        ListTile(
            leading: const Icon(Icons.folder_outlined),
            title: Text(p.basename(d.path)),
            onTap: () => onFolder(d.path)),
      if (files.isEmpty)
        Padding(
            padding: EdgeInsets.all(16), child: Text(tr('Nenhuma legenda nesta pasta.'))),
    ]);
  }
}
