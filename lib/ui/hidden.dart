import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/lang.dart';
import '../core/library.dart';
import 'common.dart';
import 'detail.dart';
import 'lock_ui.dart';

/// Lista dos títulos com cadeado. Só existe para quem entrou por ele.
class HiddenPage extends StatelessWidget {
  const HiddenPage({super.key});

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final items = lib.hiddenTitles.toList()
      ..sort((a, b) => a.meta.title.compareTo(b.meta.title));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Títulos ocultos'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
            Card(
              child: Column(children: [
                BioSwitch(lib.vaultId),
                ListTile(
                    title: Text(tr('Trocar o PIN ou a senha do cadeado')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => setLock(context, lib.vaultId)),
              ]),
            ),
            SectionTitle(items.length == 1 ? tr('1 título') : tr('{0} títulos', [items.length]),
                trailing: items.isEmpty
                    ? null
                    : TextButton(
                        onPressed: () async {
                          if (await confirm(
                              context,
                              tr('Mostrar todos para sempre?'),
                              items.length == 1
                                  ? tr('O título volta a aparecer no acesso normal, nos relatórios e na retrospectiva.')
                                  : tr('Os {0} títulos voltam a aparecer no acesso normal, nos relatórios e na retrospectiva.', [items.length]),
                              tr('Mostrar todos'))) {
                            await lib.hide(items, false);
                          }
                        },
                        child: Text(tr('Mostrar todos para sempre')))),
            if (items.isEmpty)
              EmptyState(Icons.lock_open, tr('Nenhum título oculto'),
                  tr('Para ocultar um, abra a página dele e use o menu de três pontinhos.')),
            for (final t in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Cover(t.meta, width: 40, radius: 6),
                title: Text(t.meta.title),
                subtitle: Text(t.status.label),
                trailing: TextButton(
                    onPressed: () => lib.hide([t], false), child: Text(tr('Tirar daqui'))),
                onTap: () => openDetail(context, t.meta),
              ),
          ]),
        ),
      ),
    );
  }
}
