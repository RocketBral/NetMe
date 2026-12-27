import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/lang.dart';
import '../core/library.dart';
import '../core/session.dart';
import '../core/sync.dart';
import '../core/tracker.dart';
import '../core/videos.dart';
import 'common.dart';
import 'lock_ui.dart';

/// Quanto o app ocupa e o que dá para apagar.
class StorageSettings extends StatefulWidget {
  const StorageSettings({super.key});
  @override
  State<StorageSettings> createState() => _StorageSettingsState();
}

class _StorageSettingsState extends State<StorageSettings> {
  late final _lib = context.read<Library>();
  late final _videos = context.read<Videos>();
  (int, int, int)? _sizes;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    final previews = Videos.supported ? await _videos.previewsSize() : 0;
    if (mounted) setState(() => _sizes = (_lib.covers.size, previews, _lib.store.size));
  }

  Future<void> _clearCovers() async {
    if (!await confirm(
        context,
        tr('Apagar as capas?'),
        _lib.covers.keep()
            ? tr('Suas listas e notas continuam. As capas voltam a ser baixadas quando houver internet.')
            : tr('Suas listas e notas continuam. As capas só vão aparecer com internet.'),
        tr('Apagar capas'))) {
      return;
    }
    await _dropCovers();
  }

  Future<void> _dropCovers() async {
    await _lib.covers.clear();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await _measure();
  }

  Future<void> _clearPreviews() async {
    await _videos.clearPreviews();
    await _measure();
  }

  Future<void> _keep(bool on) async {
    await _lib.store.setLocal('keepCovers', on ? null : '0');
    if (!on) return _dropCovers();
    await _lib.ensureCovers();
    await _measure();
  }

  Future<void> _wipe() async {
    // Quem não sabe a senha deste perfil não apaga os dados de todos.
    if (!await unlock(context, _lib.profile.id, tr('Apagar todos os dados')) || !mounted) return;
    final sync = context.read<SyncService>();
    if (!await confirm(
            context,
            tr('Apagar todos os dados?'),
            tr('Todos os perfis, listas, notas, datas, títulos ocultos, senhas, chaves de API e ajustes saem deste aparelho. Não dá para desfazer. Se quiser guardar uma cópia, exporte um backup antes.') +
                (sync.signedIn
                    ? tr('\n\nOs outros aparelhos da sua conta não mudam. Entrando nela de novo aqui, os dados voltam.')
                    : ''),
            tr('Continuar')) ||
        !mounted) {
      return;
    }
    if (!await confirm(context, tr('Tem certeza?'),
            tr('O NetMe vai ficar como recém-instalado. Seus vídeos não são apagados.'), tr('Apagar tudo')) ||
        !mounted) {
      return;
    }
    setState(() => _busy = true);
    final tracker = context.read<Tracker>();
    final session = context.read<Session>();
    final messenger = ScaffoldMessenger.of(context);
    await tracker.setEnabled(false);
    if (Platform.isAndroid) await tracker.drain(again: false);
    if (Platform.isWindows) await setAutostart(false);
    await sync.signOut();
    session.leave();
    await _lib.wipe();
    await setLanguage(_lib, null);
    if (Videos.supported) {
      await _videos.clearPreviews();
      await _videos.refresh();
    }
    messenger.showSnackBar(SnackBar(content: Text(tr('Todos os dados foram apagados.'))));
  }

  @override
  Widget build(BuildContext context) {
    context.watch<Library>();
    final s = _sizes;
    String size(int? n) => n == null ? '...' : formatBytes(n);
    Widget row(IconData icon, String title, String about, int? bytes, VoidCallback? clear) =>
        ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(about),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(size(bytes), style: Theme.of(context).textTheme.bodyMedium),
            if (clear != null)
              IconButton(
                  tooltip: tr('Apagar: {0}', [title]),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: (bytes ?? 0) == 0 ? null : clear),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle(tr('Em uso'), trailing: Text(
          size(s == null ? null : s.$1 + s.$2 + s.$3),
          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          row(Icons.image_outlined, tr('Capas'), tr('Dos seus títulos e logos dos serviços'), s?.$1,
              _clearCovers),
          if (Videos.supported)
            row(Icons.video_library_outlined, tr('Miniaturas'), tr('Dos vídeos do aparelho'), s?.$2,
                _clearPreviews),
          row(Icons.storage, tr('Dados'), tr('Listas, notas, datas e ajustes'), s?.$3, null),
        ]),
      ),
      SectionTitle(tr('Capas')),
      Card(
        clipBehavior: Clip.antiAlias,
        child: SwitchListTile(
            title: Text(tr('Manter as capas no aparelho')),
            subtitle: Text(
                tr('Desligado, as salvas são apagadas e as capas só aparecem com internet.')),
            value: _lib.covers.keep(),
            onChanged: _keep),
      ),
      const SizedBox(height: 14),
      Wrap(spacing: 10, runSpacing: 10, children: [
        OutlinedButton.icon(
            icon: const Icon(Icons.hide_image_outlined),
            onPressed: (s?.$1 ?? 0) == 0 ? null : _clearCovers,
            label: Text(tr('Apagar capas'))),
        FilledButton.icon(
            icon: const Icon(Icons.delete_forever_outlined),
            onPressed: _busy ? null : _wipe,
            label: Text(tr('Apagar todos os dados'))),
      ]),
    ]);
  }
}

const _run = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';

/// Abrir junto com o Windows, escondido na bandeja.
Future<bool> getAutostart() async =>
    Platform.isWindows &&
    (await Process.run('reg', ['query', _run, '/v', 'NetMe'])).exitCode == 0;

Future<void> setAutostart(bool on) => Process.run('reg', on
    ? ['add', _run, '/v', 'NetMe', '/t', 'REG_SZ', '/d', '"${Platform.resolvedExecutable}" --hidden', '/f']
    : ['delete', _run, '/v', 'NetMe', '/f']);
