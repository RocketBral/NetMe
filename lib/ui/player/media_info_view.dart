import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/lang.dart';
import '../../core/media_info.dart';
import '../../core/videos.dart';
import 'player_settings.dart';
import 'seek_bar.dart';

/// Detalhes de um arquivo de vídeo. [info] é nulo enquanto está sendo lido.
class MediaInfoView extends StatelessWidget {
  const MediaInfoView(this.file, this.info, {super.key});
  final VideoFile file;
  final MediaInfo? info;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget title(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall));
    Widget row(String name, String value) => value.isEmpty
        ? const SizedBox()
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 104, child: Text(name, style: TextStyle(color: muted))),
              Expanded(child: SelectableText(value)),
            ]),
          );
    final i = info;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      title(tr('Arquivo')),
      row(tr('Nome'), p.basename(file.path)),
      row(tr('Pasta'), shortFolder(file.folder)),
      row(tr('Tamanho'), formatBytes(file.size)),
      row(tr('Modificado'), dateTimeFormat.format(DateTime.fromMillisecondsSinceEpoch(file.modified))),
      if (i == null)
        const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator())
      else if (i.isEmpty)
        Padding(
            padding: EdgeInsets.all(16), child: Text(tr('Não deu para ler os detalhes deste arquivo.')))
      else ...[
        row(tr('Formato'), i.format),
        if (i.duration > Duration.zero) row(tr('Duração'), clock(i.duration)),
        for (final v in i.video) ...[
          title(tr('Imagem')),
          row(tr('Formato'), [v.codec, ?v.hdr].join(' · ')),
          if (v.width > 0) row(tr('Resolução'), '${v.width} × ${v.height}'),
          if (v.fps > 0) row(tr('Quadros'), tr('{0} por segundo', [formatDecimal(v.fps, v.fps == v.fps.roundToDouble() ? 0 : 2)])),
          if (v.bitrate > 0) row(tr('Taxa'), _rate(v.bitrate)),
        ],
        if (i.audio.isNotEmpty) title(tr('Áudio')),
        for (final a in i.audio)
          row(
              a.track.label,
              [
                a.codec,
                ?a.track.channelsLabel,
                if (a.rate > 0) '${formatDecimal(a.rate / 1000, a.rate % 1000 == 0 ? 0 : 1)} kHz',
                if (a.bitrate > 0) _rate(a.bitrate),
              ].join(' · ')),
        if (i.subtitles.isNotEmpty) title(tr('Legendas no arquivo')),
        for (final s in i.subtitles) row(s.label, s.detail),
      ],
    ]);
  }

  static String _rate(int bits) => bits >= 1000000
      ? '${formatDecimal(bits / 1000000, 1)} Mbps'
      : '${(bits / 1000).round()} kbps';
}

/// Os detalhes de um vídeo da lista, sem abrir o reprodutor.
class MediaInfoPage extends StatefulWidget {
  const MediaInfoPage(this.file, {super.key});
  final VideoFile file;
  @override
  State<MediaInfoPage> createState() => _MediaInfoPageState();
}

class _MediaInfoPageState extends State<MediaInfoPage> {
  late final _info = readMedia(widget.file.path);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Sobre a mídia'))),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: FutureBuilder(
                future: _info,
                builder: (_, s) => ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                  MediaInfoView(widget.file, s.hasError ? const MediaInfo() : s.data),
                ]),
              ),
            ),
          ),
        ),
      );
}
