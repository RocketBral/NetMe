import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../core/lang.dart';
import '../../core/library.dart';
import '../../core/player_host.dart';
import '../../core/player_prefs.dart';
import '../../core/video_name.dart';
import '../../core/videos.dart';
import '../common.dart';
import '../segments.dart';
import 'panels.dart';
import 'subtitle_style.dart';

/// Ajustes do reprodutor que também existem fora dele.
class PlayerSettingsPage extends StatelessWidget {
  const PlayerSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Library>().store;
    final videos = context.watch<Videos>();
    final prefs = PlayerPrefs.load(store);
    void set(PlayerPrefs v) => v.save(store);
    final chosen = videos.chosen;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Reprodutor de vídeo'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: [
              SectionTitle(tr('Vídeos')),
              Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(tr('Onde procurar')),
                    subtitle: Text(!videos.access
                        ? tr('Falta autorizar o acesso aos arquivos')
                        : PlayerHost.desktop
                            ? _folders(videos.visibleRoots.length)
                        : chosen == null
                            ? tr('Em todo o aparelho')
                            : _folders(chosen.length)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => videos.access ? openFolders(context) : videos.askAccess()),
              ),
              SectionTitle(tr('Reprodução')),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  ListTile(
                    title: Text(tr('Avanço')),
                    subtitle: Text(tr('Segundos de cada volta e de cada avanço.')),
                    trailing: Text(StepPanel.label(prefs),
                        style: Theme.of(context).textTheme.bodyMedium),
                    onTap: () => _steps(context),
                  ),
                  ListTile(
                      title: Text(tr('Decodificador')), subtitle: Text(prefs.decoder.about)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Segments([
                      for (final d in Decoder.values) Segment(d, d.label, short: d.short),
                    ], prefs.decoder, (v) => set(prefs.copyWith(decoder: v))),
                  ),
                  SwitchListTile(
                      title: Text(tr('Abrir o próximo ao terminar')),
                      subtitle: Text(tr('Segue a ordem dos vídeos da pasta.')),
                      value: prefs.autoNext,
                      onChanged: (v) => set(prefs.copyWith(autoNext: v))),
                ]),
              ),
              SectionTitle(tr('Legendas')),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  Container(
                    height: 120,
                    width: double.infinity,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                        gradient: LinearGradient(colors: [Color(0xFF37474F), Color(0xFF8D6E63)])),
                    child: SubtitleText(tr('Assim fica a legenda'), prefs),
                  ),
                  SubtitleStyleEditor(prefs, set),
                  const SizedBox(height: 8),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

void _steps(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 420),
      builder: (_) => Consumer<Library>(
        builder: (_, lib, _) => SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 20),
          child: StepPanel(PlayerPrefs.load(lib.store), (v) => v.save(lib.store)),
        ),
      ),
    );

String _folders(int n) => n == 1 ? tr('1 pasta') : tr('{0} pastas', [n]);

Future<void> openFolders(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(
        builder: (_) =>
            PlayerHost.desktop ? const VideoRootsPage() : const VideoFoldersPage()));

/// No computador, você diz em quais pastas procurar, com as subpastas.
class VideoRootsPage extends StatelessWidget {
  const VideoRootsPage({super.key});

  Future<void> _add(Videos videos) async {
    final f = (await FilePicker.pickDirectory(dialogTitle: tr('Escolha uma pasta com vídeos')))
        ?.toFilePath();
    if (f == null || videos.roots.any((r) => p.equals(r, f))) return;
    await videos.setRoots([...videos.roots, f]);
  }

  @override
  Widget build(BuildContext context) {
    final videos = context.watch<Videos>();
    final all = videos.files;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Onde procurar vídeos'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
              for (final r in videos.visibleRoots)
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(r),
                  subtitle: Text(count(all.where((f) => p.isWithin(r, f.path)).length)),
                  trailing: IconButton(
                      tooltip: tr('Não procurar aqui'),
                      icon: const Icon(Icons.close),
                      onPressed: () => videos.setRoots([...videos.roots]..remove(r))),
                ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                    onPressed: () => _add(videos),
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: Text(tr('Adicionar pasta'))),
              ),
              const SizedBox(height: 12),
              Text(tr('As subpastas entram junto. Tirar uma pasta daqui não apaga nada do disco.')),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Tudo, ou só as pastas marcadas.
class VideoFoldersPage extends StatelessWidget {
  const VideoFoldersPage({super.key});
  @override
  Widget build(BuildContext context) {
    final videos = context.watch<Videos>();
    final chosen = videos.chosen;
    final found = videos.allFolders;
    // Uma escolhida que ficou vazia continua na lista, para dar para tirar.
    final folders = {...found.keys, if (!videos.library.concealing) ...?chosen}.toList()
      ..sort(naturalCompare);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Onde procurar vídeos'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
              SwitchListTile(
                  title: Text(tr('Em todo o aparelho')),
                  subtitle: Text(tr('Inclui o cartão de memória.')),
                  value: chosen == null,
                  onChanged: (v) => videos.choose(v ? null : found.keys.toSet())),
              const Divider(),
              if (folders.isEmpty)
                Padding(
                    padding: EdgeInsets.all(16), child: Text(tr('Nenhuma pasta com vídeos.'))),
              for (final f in folders)
                CheckboxListTile(
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(p.basename(f)),
                  subtitle: Text('${count(found[f] ?? 0)} · ${shortFolder(f)}'),
                  value: chosen == null || chosen.contains(f),
                  onChanged: chosen == null
                      ? null
                      : (v) => videos.choose(v! ? {...chosen, f} : ({...chosen}..remove(f))),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

String count(int n) => n == 1 ? tr('1 vídeo') : tr('{0} vídeos', [n]);

String shortFolder(String path) =>
    path.replaceFirst('/storage/emulated/0', tr('Memória do aparelho')).replaceFirst(
        RegExp(r'^/storage/[0-9A-F]{4}-[0-9A-F]{4}'), tr('Cartão de memória'));
