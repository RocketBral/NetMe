import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/player_prefs.dart';
import '../../core/subtitles.dart';
import '../../core/video_name.dart';
import '../../core/videos.dart';
import '../common.dart';
import 'seek_bar.dart';
import 'subtitle_style.dart';

/// Título e conteúdo de um painel. Ocupa só a altura de que precisa.
class PanelFrame extends StatelessWidget {
  const PanelFrame(this.title, this.children, {super.key, required this.onClose, this.onBack});
  final String title;
  final List<Widget> children;
  final VoidCallback onClose;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: Row(children: [
            if (onBack != null)
              IconButton(tooltip: 'Voltar', icon: const Icon(Icons.arrow_back), onPressed: onBack)
            else
              const SizedBox(width: 12),
            Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium)),
            IconButton(tooltip: 'Fechar', icon: const Icon(Icons.close), onPressed: onClose),
          ]),
        ),
        Flexible(
            child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 12),
                children: children)),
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
  const KeysPanel(this.step, {super.key});
  final int step;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final (keys, what) in [
          ('Espaço ou clique', 'Pausar e continuar'),
          ('F ou clique duplo', 'Tela cheia'),
          ('← →', 'Voltar e avançar $step s'),
          ('Shift + ← →', 'Voltar e avançar 1 min'),
          ('↑ ↓ ou roda do mouse', 'Volume'),
          ('M', 'Sem som'),
          ('L', 'Ligar e desligar a legenda'),
          (', e .', 'Um quadro para trás ou para a frente'),
          ('[ e ]', 'Mais devagar, mais rápido'),
          ('P e N', 'Vídeo anterior e próximo'),
          ('S', 'Capturar imagem'),
          ('Home', 'Voltar ao começo'),
          ('Esc', 'Sair da tela cheia ou do vídeo'),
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
              label: '$label ${d < 0 ? 'menos' : 'mais'} ${format(d.abs())}',
              excludeSemantics: true,
              button: true,
              child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 44),
                      side: BorderSide(color: c.outline),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                  onPressed: onStep == null ? null : () => onStep!(d),
                  child: Text('${d < 0 ? '−' : '+'}${format(d.abs())}', maxLines: 1)),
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
              tooltip: '$label: voltar ao original',
              icon: const Icon(Icons.restart_alt),
              onPressed: onReset),
        ]),
        Row(children: [
          step(-big),
          step(-small),
          Expanded(
            flex: 1,
            child: Semantics(
              liveRegion: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value,
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: onStep == null ? c.onSurfaceVariant : linkColor(Brightness.dark),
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

/// Áudio e legenda lado a lado, cada um com a sua rolagem.
class TracksPanel extends StatelessWidget {
  const TracksPanel(this.tracks,
      {super.key,
      required this.onAudio,
      required this.onSubtitle,
      required this.onBrowse,
      required this.onClose});
  final List<MediaTrack> tracks;
  final ValueChanged<MediaTrack?> onAudio;
  final ValueChanged<MediaTrack?> onSubtitle;
  final VoidCallback onBrowse;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    Widget row(bool on, String title, String? detail, VoidCallback tap, [IconData? icon]) =>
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
          onTap: tap,
        );
    List<MediaTrack> of(String type) => [for (final t in tracks) if (t.type == type) t];
    final audio = of('audio'), subs = of('sub');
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
            title('Áudio'),
            const SizedBox(width: 14),
            title('Legenda'),
          ]),
          IconButton(tooltip: 'Fechar', icon: const Icon(Icons.close), onPressed: onClose),
        ]),
      ),
      Flexible(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          column([
            for (final t in audio) row(t.selected, t.label, t.detail, () => onAudio(t)),
            if (audio.isEmpty)
              const Padding(padding: EdgeInsets.all(14), child: Text('Este vídeo não tem áudio.')),
          ]),
          column([
            row(false, 'Escolher um arquivo', null, onBrowse, Icons.folder_open),
            row(!subs.any((t) => t.selected), 'Sem legenda', null, () => onSubtitle(null)),
            for (final t in subs) row(t.selected, t.label, t.detail, () => onSubtitle(t)),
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
      if (!on) note('Ligue uma legenda para ajustar a sincronia e a velocidade.'),
      Nudger('Sincronia', '${delay > 0 ? '+' : delay < 0 ? '−' : ''}${_decimal(delay.abs(), 1)} s',
          hint: delay == 0 ? null : delay > 0 ? 'mais tarde' : 'mais cedo',
          small: .1,
          big: 1,
          format: (v) => '${_decimal(v, v < 1 ? 1 : 0)} s',
          onStep: on ? (d) => onDelay(delay + d) : null,
          onReset: delay == 0 ? null : () => onDelay(0)),
      Nudger('Velocidade', '${_decimal(speed * 100, 1)}%',
          small: .001,
          big: .01,
          format: (v) => '${_decimal(v * 100, v < .01 ? 1 : 0)}%',
          onStep: on ? (d) => onSpeed(speed + d) : null,
          onReset: speed == 1 ? null : () => onSpeed(1)),
      note('Mude a velocidade quando a legenda vai se atrasando ou adiantando aos poucos.'),
      const _Heading('Aparência'),
      if (track?.isImage ?? false)
        note('Esta legenda é uma imagem. Cor, tamanho e fundo não mudam.')
      else
        SubtitleStyleEditor(prefs, onPrefs),
    ]);
  }
}

String _decimal(double v, int digits) => v.toStringAsFixed(digits).replaceAll('.', ',');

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
                thumbColor: Theme.of(context).colorScheme.primary,
                overlayColor: Theme.of(context).colorScheme.primary.withValues(alpha: .25),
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
                    child: Text(label,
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
  return s == 1 ? 'Normal' : '${t}x';
}

/// Segundos de cada avanço ou volta.
class StepPanel extends StatelessWidget {
  const StepPanel(this.step, this.onPick, {super.key});
  final int step;
  final ValueChanged<int> onPick;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Wrap(spacing: 8, runSpacing: 4, children: [
          for (final s in PlayerPrefs.steps)
            ChoiceChip(
                showCheckmark: false,
                label: SizedBox(width: 36, child: Text('$s s', textAlign: TextAlign.center)),
                selected: s == step,
                onSelected: (_) => onPick(s)),
        ]),
      );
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
        if (prefs.bar != BarEffect.arcoIris) ...[
          const _Heading('Cor'),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ColorPicks(PlayerPrefs.barColors, prefs.barColor,
                  (v) => onChanged(prefs.copyWith(barColor: v)))),
        ],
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
          Text(finding ? 'Procurando a obra...' : 'Título não identificado',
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
                label: const Text('Cadastrar')),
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
            Text(meta.isTv ? m.code : '${meta.year ?? 'Filme'}', style: text.titleMedium),
            if (name.isNotEmpty) Text(name, style: muted),
            if (m.seen) Text('Já visto', style: muted),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              OutlinedButton(onPressed: onLink, child: const Text('Trocar')),
              TextButton(onPressed: onUnlink, child: const Text('Não é este título')),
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
            title: const Text('Pasta acima'),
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
        const Padding(
            padding: EdgeInsets.all(16), child: Text('Nenhuma legenda nesta pasta.')),
    ]);
  }
}
