import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../core/library.dart';
import '../../core/player_host.dart';
import '../../core/player_prefs.dart';
import '../../core/video_name.dart';
import '../../core/videos.dart';
import '../common.dart';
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
      appBar: AppBar(title: const Text('Reprodutor de vídeo')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: [
              const SectionTitle('Vídeos'),
              Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: const Text('Onde procurar'),
                    subtitle: Text(!videos.access
                        ? 'Falta autorizar o acesso aos arquivos'
                        : PlayerHost.desktop
                            ? _folders(videos.visibleRoots.length)
                        : chosen == null
                            ? 'Em todo o aparelho'
                            : _folders(chosen.length)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => videos.access ? openFolders(context) : videos.askAccess()),
              ),
              const SectionTitle('Reprodução'),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  ListTile(
                    title: const Text('Avançar e voltar'),
                    trailing: DropdownButton<int>(
                      value: prefs.step,
                      underline: const SizedBox(),
                      items: [
                        for (final s in PlayerPrefs.steps)
                          DropdownMenuItem(value: s, child: Text('$s segundos')),
                      ],
                      onChanged: (v) => set(prefs.copyWith(step: v)),
                    ),
                  ),
                  ListTile(
                    title: const Text('Decodificador'),
                    subtitle: Text(prefs.decoder.about),
                    trailing: DropdownButton<Decoder>(
                      value: prefs.decoder,
                      underline: const SizedBox(),
                      items: [
                        for (final d in Decoder.values)
                          DropdownMenuItem(value: d, child: Text(d.label)),
                      ],
                      onChanged: (v) => set(prefs.copyWith(decoder: v)),
                    ),
                  ),
                  SwitchListTile(
                      title: const Text('Abrir o próximo ao terminar'),
                      subtitle: const Text('Segue a ordem dos vídeos da pasta.'),
                      value: prefs.autoNext,
                      onChanged: (v) => set(prefs.copyWith(autoNext: v))),
                ]),
              ),
              const SectionTitle('Legendas'),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  Container(
                    height: 120,
                    width: double.infinity,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                        gradient: LinearGradient(colors: [Color(0xFF37474F), Color(0xFF8D6E63)])),
                    child: SubtitleText('Assim fica a legenda', prefs),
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

String _folders(int n) => n == 1 ? '1 pasta' : '$n pastas';

Future<void> openFolders(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(
        builder: (_) =>
            PlayerHost.desktop ? const VideoRootsPage() : const VideoFoldersPage()));

/// No computador, você diz em quais pastas procurar, com as subpastas.
class VideoRootsPage extends StatelessWidget {
  const VideoRootsPage({super.key});

  Future<void> _add(Videos videos) async {
    final f = (await FilePicker.pickDirectory(dialogTitle: 'Escolha uma pasta com vídeos'))
        ?.toFilePath();
    if (f == null || videos.roots.any((r) => p.equals(r, f))) return;
    await videos.setRoots([...videos.roots, f]);
  }

  @override
  Widget build(BuildContext context) {
    final videos = context.watch<Videos>();
    final all = videos.files;
    return Scaffold(
      appBar: AppBar(title: const Text('Onde procurar vídeos')),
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
                      tooltip: 'Não procurar aqui',
                      icon: const Icon(Icons.close),
                      onPressed: () => videos.setRoots([...videos.roots]..remove(r))),
                ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                    onPressed: () => _add(videos),
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('Adicionar pasta')),
              ),
              const SizedBox(height: 12),
              const Text('As subpastas entram junto. Tirar uma pasta daqui não apaga nada do disco.'),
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
      appBar: AppBar(title: const Text('Onde procurar vídeos')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
              SwitchListTile(
                  title: const Text('Em todo o aparelho'),
                  subtitle: const Text('Inclui o cartão de memória.'),
                  value: chosen == null,
                  onChanged: (v) => videos.choose(v ? null : found.keys.toSet())),
              const Divider(),
              if (folders.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(16), child: Text('Nenhuma pasta com vídeos.')),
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

String count(int n) => n == 1 ? '1 vídeo' : '$n vídeos';

String shortFolder(String path) =>
    path.replaceFirst('/storage/emulated/0', 'Memória do aparelho').replaceFirst(
        RegExp(r'^/storage/[0-9A-F]{4}-[0-9A-F]{4}'), 'Cartão de memória');
