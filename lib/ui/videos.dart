import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../core/lang.dart';
import '../core/models.dart';
import '../core/player_host.dart';
import '../core/tmdb.dart';
import '../core/video_name.dart';
import '../core/videos.dart';
import 'back_steps.dart';
import 'common.dart';
import 'detail.dart';
import 'pick.dart';
import 'player/media_info_view.dart';
import 'player/player_page.dart';
import 'player/player_settings.dart';
import 'player/seek_bar.dart';

/// Vídeos guardados no aparelho.
class VideosPage extends StatefulWidget {
  const VideosPage({super.key});
  @override
  State<VideosPage> createState() => _VideosPageState();
}

class _VideosPageState extends State<VideosPage> with BackStep {
  final _text = TextEditingController();

  /// Voltar fecha a busca antes de sair da aba.
  @override
  bool stepBack() {
    if (_text.text.isEmpty) return false;
    setState(_text.clear);
    return true;
  }

  @override
  void initState() {
    super.initState();
    // No computador não há o gesto de puxar para atualizar.
    if (PlayerHost.desktop) context.read<Videos>().refresh();
  }

  Future<void> _openFile() async {
    final f = await FilePicker.pickFile(
        dialogTitle: tr('Escolha um vídeo'),
        type: FileType.custom,
        allowedExtensions: [for (final e in videoExts) e.substring(1)]);
    if (f?.path case final String path when mounted) {
      await playVideo(context, context.read<Videos>().open(path));
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final videos = context.watch<Videos>();
    if (!videos.access) {
      return EmptyState(Icons.folder_off_outlined, tr('Falta autorizar o acesso aos arquivos'),
          tr('Para achar seus vídeos e as legendas ao lado deles, o Android pede a permissão "Acesso a todos os arquivos". O NetMe só mexe em um vídeo quando você manda renomear ou apagar, e nada sai do aparelho.'),
          action: FilledButton(onPressed: videos.askAccess, child: Text(tr('Autorizar'))));
    }
    final all = videos.files;
    final q = normalize(_text.text);
    final started = videos.started.take(20).toList();
    final folders = <String, List<VideoFile>>{};
    for (final f in all) {
      folders.putIfAbsent(f.folder, () => []).add(f);
    }
    final names = folders.keys.toList()
      ..sort((a, b) => naturalCompare(p.basename(a), p.basename(b)));
    final found = [
      if (q.isNotEmpty)
        for (final f in all)
          if (normalize('${f.name} ${videos.matchOf(f)?.label ?? ''}').contains(q)) f,
    ];
    const side = EdgeInsets.symmetric(horizontal: 16);
    return RefreshIndicator(
      onRefresh: videos.refresh,
      child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 0),
          sliver: SliverToBoxAdapter(
            child: Row(children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: SearchBar(
                      controller: _text,
                      hintText: tr('Buscar nos seus vídeos'),
                      leading: const Padding(
                          padding: EdgeInsets.only(left: 8, right: 4), child: Icon(Icons.search)),
                      trailing: [
                        if (q.isNotEmpty)
                          IconButton(
                              tooltip: tr('Limpar'),
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(_text.clear)),
                      ],
                      elevation: const WidgetStatePropertyAll(0),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ),
              ),
              if (PlayerHost.desktop) ...[
                IconButton(
                    tooltip: tr('Abrir um arquivo'),
                    icon: const Icon(Icons.file_open_outlined),
                    onPressed: _openFile),
                IconButton(
                    tooltip: tr('Procurar de novo'),
                    icon: const Icon(Icons.refresh),
                    onPressed: videos.refresh),
              ],
              IconButton(
                  tooltip: tr('Onde procurar'),
                  icon: const Icon(Icons.folder_outlined),
                  onPressed: () => openFolders(context)),
            ]),
          ),
        ),
        if (q.isNotEmpty)
          found.isEmpty
              ? SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(Icons.search_off, tr('Nenhum vídeo encontrado'),
                      tr('A busca olha o nome do arquivo e o título ligado a ele.')))
              : SliverList.builder(
                  itemCount: found.length, itemBuilder: (_, i) => VideoTile(found[i]))
        else if (!videos.scanned)
          const SliverFillRemaining(
              hasScrollBody: false, child: Center(child: CircularProgressIndicator()))
        else if (all.isEmpty)
          SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                  Icons.video_library_outlined,
                  tr('Nenhum vídeo por aqui'),
                  PlayerHost.desktop
                      ? tr('Escolha as pastas em que você guarda filmes e séries.')
                      : videos.chosen == null
                      ? tr('Copie vídeos para o aparelho e puxe esta tela para baixo.')
                      : tr('As pastas escolhidas não têm vídeos.'),
                  action: videos.chosen == null && !PlayerHost.desktop
                      ? null
                      : OutlinedButton(
                          onPressed: () => openFolders(context),
                          child: Text(tr('Mudar as pastas')))))
        else ...[
          if (started.isNotEmpty) ...[
            SliverPadding(
                padding: side, sliver: SliverToBoxAdapter(child: SectionTitle(tr('Continuar')))),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 112 + MediaQuery.textScalerOf(context).scale(40),
                child: ListView.separated(
                  padding: side,
                  scrollDirection: Axis.horizontal,
                  itemCount: started.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (_, i) => _StartedCard(started[i].$1),
                ),
              ),
            ),
          ],
          SliverPadding(
              padding: side, sliver: SliverToBoxAdapter(child: SectionTitle(tr('Pastas')))),
          SliverList.builder(
            itemCount: names.length,
            itemBuilder: (_, i) => ListTile(
              contentPadding: side,
              leading: const Icon(Icons.folder, size: 36),
              title: Text(p.basename(names[i])),
              subtitle: Text(
                  '${count(folders[names[i]]!.length)} · ${shortFolder(p.dirname(names[i]))}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute<void>(builder: (_) => VideoFolderPage(names[i]))),
            ),
          ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
        ],
      ]),
    );
  }
}

class VideoFolderPage extends StatelessWidget {
  const VideoFolderPage(this.folder, {super.key});
  final String folder;
  @override
  Widget build(BuildContext context) {
    final files = context.watch<Videos>().files.where((f) => f.folder == folder).toList();
    return Scaffold(
      appBar: AppBar(title: Text(p.basename(folder))),
      body: ListView.builder(
          padding: const EdgeInsets.only(bottom: 32),
          itemCount: files.length,
          itemBuilder: (_, i) => VideoTile(files[i])),
    );
  }
}

/// Miniatura, com a duração e até onde você viu.
class VideoThumb extends StatelessWidget {
  const VideoThumb(this.file, {super.key, this.width = 124});
  final VideoFile file;
  final double width;

  @override
  Widget build(BuildContext context) {
    final videos = context.read<Videos>();
    final x = videos.progressOf(file);
    final c = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: width,
        height: width * 9 / 16,
        child: FutureBuilder(
          future: videos.preview(file),
          initialData: videos.readyPreview(file),
          builder: (_, s) {
            final (image, known) = s.data ?? (null, 0);
            final seconds = known > 0 ? known : x?.duration ?? 0;
            return Stack(fit: StackFit.expand, children: [
              ColoredBox(
                  color: c.surfaceContainerHighest,
                  child: image == null
                      ? Icon(Icons.movie_outlined, color: c.onSurfaceVariant)
                      : Image.file(image, fit: BoxFit.cover)),
              if (seconds > 0)
                Positioned(
                  right: 4,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                        color: Colors.black87, borderRadius: BorderRadius.circular(3)),
                    child: Text(clock(Duration(seconds: seconds)),
                        style: const TextStyle(color: Colors.white, fontSize: 11)),
                  ),
                ),
              if (x != null && x.resumable)
                Align(
                    alignment: Alignment.bottomCenter,
                    child: LinearProgressIndicator(
                        value: x.fraction, minHeight: 3, backgroundColor: Colors.black54)),
            ]);
          },
        ),
      ),
    );
  }
}

class _StartedCard extends StatelessWidget {
  const _StartedCard(this.file);
  final VideoFile file;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 180,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => playVideo(context, file),
          onLongPress: () => videoOptions(context, file),
          onSecondaryTap: () => videoOptions(context, file),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            VideoThumb(file, width: 180),
            const SizedBox(height: 6),
            Text(context.read<Videos>().matchOf(file)?.label ?? file.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      );
}

class VideoTile extends StatelessWidget {
  const VideoTile(this.file, {super.key});
  final VideoFile file;

  @override
  Widget build(BuildContext context) {
    final videos = context.watch<Videos>();
    final m = videos.matchOf(file);
    final x = videos.progressOf(file);
    final t = Theme.of(context);
    return InkWell(
      onTap: () => playVideo(context, file),
      onLongPress: () => videoOptions(context, file),
      onSecondaryTap: () => videoOptions(context, file),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(children: [
          VideoThumb(file),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.basename(file.path), maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Row(children: [
                if (m != null && m.seen) ...[
                  Icon(Icons.check_circle, size: 15, color: t.colorScheme.onSurfaceVariant, semanticLabel: tr('Visto')),
                  const SizedBox(width: 5),
                ],
                Flexible(
                    child: Text(m?.label ?? tr('Sem título ligado'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.bodySmall
                            ?.copyWith(color: t.colorScheme.onSurfaceVariant))),
              ]),
            ]),
          ),
          PopupMenuButton<void>(
            tooltip: tr('Opções do vídeo'),
            itemBuilder: (_) => [
              if (x != null && x.resumable)
                PopupMenuItem(
                    onTap: () => playVideo(context, file, fromStart: true),
                    child: Text(tr('Assistir do começo'))),
              PopupMenuItem(
                  onTap: () => completeVideo(context, file),
                  child: Text(tr('Marcar como concluído'))),
              PopupMenuItem(
                  onTap: () => linkVideo(context, file),
                  child: Text(m == null ? tr('Ligar a um título') : tr('Ligar a outro título'))),
              if (m != null) ...[
                PopupMenuItem(
                    onTap: () => videos.unlink(file), child: Text(tr('Desligar do título'))),
                PopupMenuItem(
                    onTap: () => openDetail(context, m.title.meta),
                    child: Text(tr('Ver o título'))),
              ],
              const PopupMenuDivider(),
              PopupMenuItem(
                  onTap: () => openMediaInfo(context, file),
                  child: Text(tr('Sobre a mídia'))),
              PopupMenuItem(
                  onTap: () => renameVideo(context, file), child: Text(tr('Renomear'))),
              PopupMenuItem(
                  onTap: () => deleteVideo(context, file), child: Text(tr('Apagar'))),
            ],
          ),
        ]),
      ),
    );
  }
}

/// Ao segurar um vídeo, ou com o botão direito do mouse.
Future<void> videoOptions(BuildContext context, VideoFile file) async {
  final run = await showModalBottomSheet<void Function()>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(context.read<Videos>().matchOf(file)?.label ?? file.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Theme.of(sheet).textTheme.titleMedium),
        ),
        for (final (icon, label, action) in [
          (Icons.check_circle_outline, tr('Marcar como concluído'), () => completeVideo(context, file)),
          (Icons.drive_file_rename_outline, tr('Renomear'), () => renameVideo(context, file)),
          (Icons.delete_outline, tr('Apagar'), () => deleteVideo(context, file)),
          (Icons.info_outline, tr('Sobre a mídia'), () => openMediaInfo(context, file)),
        ])
          ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: Icon(icon),
              title: Text(label),
              onTap: () => Navigator.pop(sheet, action)),
        const SizedBox(height: 12),
      ]),
    ),
  );
  if (context.mounted) run?.call();
}

Future<void> openMediaInfo(BuildContext context, VideoFile file) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => MediaInfoPage(file)));

/// Marca como visto. Se o app não sabe qual obra é, pergunta: um vídeo pessoal
/// só sai de "Continuar", sem entrar nos Concluídos.
Future<void> completeVideo(BuildContext context, VideoFile file) async {
  final videos = context.read<Videos>();
  final messenger = ScaffoldMessenger.of(context);
  if (videos.matchOf(file) == null && parseFile(file.path).likely) {
    try {
      await videos.identify(file);
    } on ApiException {
      // Sem internet: pergunta.
    }
    if (!context.mounted) return;
  }
  if (videos.matchOf(file) == null) {
    final link = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Qual filme ou série é este?')),
        scrollable: true,
        content: Text(tr(
            'Ligue o vídeo a um título para ele entrar nos Concluídos. Um vídeo pessoal só sai de Continuar.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar'))),
          TextButton(
              onPressed: () => Navigator.pop(context, false), child: Text(tr('É um vídeo pessoal'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true), child: Text(tr('Ligar a um título'))),
        ],
      ),
    );
    if (link == null || !context.mounted) return;
    if (link) {
      await linkVideo(context, file);
      if (videos.matchOf(file) == null) return;
    }
  }
  final message = await videos.complete(file);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<void> renameVideo(BuildContext context, VideoFile file) async {
  final videos = context.read<Videos>();
  final messenger = ScaffoldMessenger.of(context);
  final name = await showDialog<String>(context: context, builder: (_) => _RenameDialog(file));
  if (name == null || !context.mounted) return;
  final done = await guard(context, () => videos.rename(file, name));
  if (done != null && done.path != file.path) {
    messenger.showSnackBar(SnackBar(content: Text(tr('Vídeo renomeado.'))));
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog(this.file);
  final VideoFile file;
  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _text = TextEditingController(text: widget.file.name)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.file.name.length);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Renomear vídeo')),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: _text,
            autofocus: true,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            onSubmitted: (v) => Navigator.pop(context, v),
            decoration: InputDecoration(
                suffixText: p.extension(widget.file.path),
                helperText: tr('As legendas com o mesmo nome mudam junto.'),
                helperMaxLines: 2,
                border: const OutlineInputBorder(),
                focusedBorder: focusedBorder(context)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, _text.text), child: Text(tr('Renomear'))),
        ],
      );
}

Future<void> deleteVideo(BuildContext context, VideoFile file) async {
  final videos = context.read<Videos>();
  final messenger = ScaffoldMessenger.of(context);
  final subs = Videos.subtitlesOf(file).length;
  var also = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, set) => AlertDialog(
        title: Text(tr('Apagar este vídeo?')),
        scrollable: true,
        content: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.basename(file.path), style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Text(PlayerHost.desktop
              ? tr('O arquivo vai para a Lixeira do Windows. O que você já marcou como visto continua registrado.')
              : tr('O arquivo sai do aparelho e não dá para desfazer. O que você já marcou como visto continua registrado.')),
          if (subs > 0)
            CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(subs == 1 ? tr('Apagar também a legenda dele') : tr('Apagar também as {0} legendas dele', [subs])),
                value: also,
                onChanged: (v) => set(() => also = v!)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancelar'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Apagar'))),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final done = await guard(context, () async {
    await videos.delete(file, subtitles: also);
    return true;
  });
  if (done == true) messenger.showSnackBar(SnackBar(content: Text(tr('Vídeo apagado.'))));
}
