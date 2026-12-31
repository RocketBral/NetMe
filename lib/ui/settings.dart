import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/alerts.dart';
import '../core/backup.dart';
import '../core/lang.dart';
import '../core/library.dart';
import '../core/session.dart';
import '../core/sync.dart';
import '../core/tracker.dart';
import '../core/videos.dart';
import '../core/version.dart';
import 'common.dart';
import 'hidden.dart';
import 'player/player_settings.dart';
import 'home_tab.dart';
import 'profiles.dart';
import 'segments.dart';
import 'storage.dart';

/// Menu de ajustes: cada categoria abre a própria página.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  static List<(IconData, String, String, Widget)> get _menu => [
    (Icons.tune, tr('Preferências'), tr('Tema, idioma, tela inicial, perfil e detecção'), const PreferencesPage()),
    if (Videos.supported)
      (Icons.play_circle_outline, tr('Reprodutor de vídeo'), tr('Pastas, legendas e decodificador'), const PlayerSettingsPage()),
    (Icons.vpn_key_outlined, tr('Chaves de API'), tr('TMDB e Streaming Availability'), const KeysPage()),
    (Icons.notifications_outlined, tr('Notificações'), tr('Temporadas novas'), const NotificationsPage()),
    (Icons.sync, tr('Backup e sincronização'), tr('Exportar, importar e ligar seus aparelhos'), const DataPage()),
    (Icons.storage, tr('Armazenamento'), tr('Espaço usado, capas e apagar os dados'), const StoragePage()),
    (Icons.info_outline, tr('Sobre'), tr('Versão, última atualização e créditos'), const AboutPage()),
  ];

  @override
  Widget build(BuildContext context) => _Column([
        SectionTitle(tr('Ajustes')),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final (icon, name, about, page) in _menu)
              ListTile(
                  leading: Icon(icon),
                  title: Text(name),
                  subtitle: Text(about),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                      context, MaterialPageRoute<void>(builder: (_) => page))),
          ]),
        ),
      ]);
}

class _Column extends StatelessWidget {
  const _Column(this.children);
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: children),
        ),
      );
}

class _Page extends StatelessWidget {
  const _Page(this.title, this.children);
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(title)), body: SafeArea(child: _Column(children)));
}

class PreferencesPage extends StatelessWidget {
  const PreferencesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final p = lib.profile;
    return _Page(tr('Preferências'), [
      SectionTitle(tr('Aparência')),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          _Choice(
              tr('Tema'),
              Segments([
                Segment('system', tr('Sistema')),
                Segment('light', tr('Claro')),
                Segment('dark', tr('Escuro')),
              ], lib.store.local('theme') ?? 'system', (v) => lib.store.setLocal('theme', v))),
          _Menu(
              title: () => tr('Tela inicial'),
              about: () => tr('A aba que aparece ao entrar neste perfil.'),
              options: () => [for (final t in HomeTab.shown(lib)) (t, t.label)],
              selected: () => HomeTab.of(lib),
              onSelected: (t) => lib.store.setLocal('startTab:${p.id}', t.name)),
        ]),
      ),
      const SizedBox(height: 12),
      Card(
        clipBehavior: Clip.antiAlias,
        child: _Menu<Lang?>(
            title: () => tr('Idioma'),
            about: () =>
                tr('Os nomes e as sinopses mudam aos poucos, conforme os dados são atualizados.'),
            options: () => [
                  (null, tr('Sistema')),
                  for (final l in Lang.values) (l, l.label),
                ],
            selected: () => Lang.values.asNameMap()[lib.store.local('lang')],
            onSelected: (v) => setLanguage(lib, v)),
      ),
      SectionTitle(tr('Perfil e privacidade')),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          ListTile(
              leading: Avatar.of(p, size: 36),
              title: Text(p.name),
              subtitle: Text(tr('Nome, ícone, cor, PIN, senha e biometria')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => editCurrentProfile(context)),
          if (lib.revealHidden)
            ListTile(
                leading: const Icon(Icons.lock_outline),
                title: Text(tr('Títulos ocultos')),
                subtitle: Text(tr('Lista, PIN ou senha do cadeado e biometria')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                    context, MaterialPageRoute<void>(builder: (_) => const HiddenPage()))),
          ListTile(
              leading: const Icon(Icons.switch_account_outlined),
              title: Text(tr('Trocar de perfil')),
              onTap: context.read<Session>().leave),
        ]),
      ),
      SectionTitle(tr('Detectar o que assisto')),
      const _TrackingCard(),
    ]);
  }
}

/// Mostra só a opção escolhida; tocar abre a página com todas.
/// Os textos vêm de funções porque a página fica aberta enquanto o idioma troca.
class _Menu<T> extends StatelessWidget {
  const _Menu({
    required this.title,
    required this.about,
    required this.options,
    required this.selected,
    required this.onSelected,
  });
  final String Function() title;
  final String Function() about;
  final List<(T, String)> Function() options;
  final T Function() selected;
  final Future<void> Function(T) onSelected;

  @override
  Widget build(BuildContext context) => ListTile(
      title: Text(title()),
      subtitle: Text(options().firstWhere((o) => o.$1 == selected()).$2),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: _page)));

  Widget _page(BuildContext context) => Builder(builder: (context) {
        context.watch<Library>();
        final now = selected();
        return _Page(title(), [
          Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 16),
              child: Text(about(),
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (final (v, label) in options())
                ListTile(
                  title: Text(label),
                  selected: v == now,
                  selectedColor: linkColor(Theme.of(context).brightness),
                  trailing: v == now ? const Icon(Icons.check) : null,
                  onTap: () => onSelected(v),
                ),
            ]),
          ),
        ]);
      });
}

/// O nome do ajuste e, embaixo, as opções lado a lado.
class _Choice extends StatelessWidget {
  const _Choice(this.title, this.options);
  final String title;
  final Widget options;
  @override
  Widget build(BuildContext context) => Column(children: [
        ListTile(title: Text(title)),
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: options),
      ]);
}

class StoragePage extends StatelessWidget {
  const StoragePage({super.key});
  @override
  Widget build(BuildContext context) => _Page(tr('Armazenamento'), [StorageSettings()]);
}

class KeysPage extends StatelessWidget {
  const KeysPage({super.key});
  @override
  Widget build(BuildContext context) => _Page(tr('Chaves de API'), [
        const SizedBox(height: 16),
        _KeyField(
          store: 'tmdbKey',
          label: tr('Chave do TMDB'),
          help: tr('Necessária para buscar títulos, capas e episódios. É gratuita para uso pessoal.'),
          url: 'https://www.themoviedb.org/settings/api',
          validate: (lib) => lib.tmdb.search('teste'),
        ),
        const SizedBox(height: 14),
        _KeyField(
          store: 'catalogKey',
          label: tr('Chave do Streaming Availability (opcional)'),
          help: tr('Mostra a aba Novidades, com o que entra e sai dos streamings. Gratuita até 1.000 consultas por mês.'),
          url: 'https://www.movieofthenight.com/about/api',
        ),
      ]);
}

class NotificationsPage extends StatelessWidget {
  const NotificationsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.watch<Library>().store;
    return _Page(tr('Notificações'), [
      const SizedBox(height: 16),
      Card(
        child: SwitchListTile(
            title: Text(tr('Avisar sobre temporadas novas')),
            subtitle: Text(
                tr('De séries cujas temporadas anteriores você terminou. Títulos ocultos nunca avisam.')),
            value: store.local('notify') != '0',
            onChanged: (v) async {
              await store.setLocal('notify', v ? '1' : '0');
              if (v) await Alerts.askPermission();
            }),
      ),
    ]);
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});
  @override
  Widget build(BuildContext context) => _Page(tr('Sobre'), [
        const SizedBox(height: 16),
        Card(
          child: Column(children: [
            ListTile(title: Text(tr('Versão')), trailing: Text(appVersion)),
            ListTile(
                title: Text(tr('Última atualização')),
                trailing: Text(dateFormat.format(DateTime.parse(appUpdatedAt)))),
          ]),
        ),
        SectionTitle(tr('Créditos')),
        Text(
          tr('Este produto usa a API do TMDB, mas não é endossado nem certificado pelo TMDB.\nDisponibilidade nos streamings: JustWatch, via TMDB.\nEntradas e saídas do catálogo: Streaming Availability API, da Movie of the Night.'),
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.5),
        ),
      ]);
}

class DataPage extends StatelessWidget {
  const DataPage({super.key});
  @override
  Widget build(BuildContext context) {
    final lib = context.read<Library>();
    return _Page(tr('Backup e sincronização'), [
      SectionTitle(tr('Backup')),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          ListTile(
              leading: const Icon(Icons.upload),
              title: Text(tr('Exportar tudo')),
              subtitle: Text(
                  tr('Todos os perfis, com notas, selos, datas e capas. Inclui os títulos ocultos. Sem PIN, senhas nem chaves.')),
              onTap: () => guard(context, () => _export(context, lib))),
          ListTile(
              leading: const Icon(Icons.download),
              title: Text(tr('Importar arquivo')),
              subtitle: Text(tr('Junta com o que já está aqui, sem duplicar')),
              onTap: () => guard(context, () => _import(context, lib))),
        ]),
      ),
      SectionTitle(tr('Conta e sincronização')),
      const _SyncCard(),
    ]);
  }

  Future<void> _export(BuildContext context, Library lib) async {
    final messenger = ScaffoldMessenger.of(context);
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final to = await FilePicker.saveFile(
        fileName: 'netme-$day.netme', bytes: await Backup.export(lib));
    if (to != null) messenger.showSnackBar(SnackBar(content: Text(tr('Arquivo exportado.'))));
  }

  Future<void> _import(BuildContext context, Library lib) async {
    final messenger = ScaffoldMessenger.of(context);
    final f = await FilePicker.pickFile(dialogTitle: tr('Escolha um arquivo .netme'));
    if (f == null) return;
    final n = await Backup.import(lib, await f.readAsBytes());
    messenger.showSnackBar(SnackBar(
        content: Text(n == 0 ? tr('Nada novo no arquivo.') : tr('{0} registros importados.', [n]))));
  }
}

class _KeyField extends StatefulWidget {
  const _KeyField(
      {required this.store, required this.label, required this.help, required this.url, this.validate});
  final String store;
  final String label;
  final String help;
  final String url;
  final Future<void> Function(Library)? validate;
  @override
  State<_KeyField> createState() => _KeyFieldState();
}

class _KeyFieldState extends State<_KeyField> {
  late final _text =
      TextEditingController(text: context.read<Library>().store.local(widget.store));
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final lib = context.read<Library>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final v = _text.text.trim();
    await lib.store.setLocal(widget.store, v.isEmpty ? null : v);
    if (!mounted) return;
    final ok = await guard(context, () async {
      if (v.isNotEmpty) await widget.validate?.call(lib);
      return true;
    });
    if (ok == true) messenger.showSnackBar(SnackBar(content: Text(tr('Chave salva.'))));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          controller: _text,
          obscureText: true,
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(
            labelText: widget.label,
            helperText: widget.help,
            helperMaxLines: 2,
            border: const OutlineInputBorder(),
            focusedBorder: focusedBorder(context),
          ),
        ),
        Row(children: [
          TextButton(onPressed: _busy ? null : _save, child: Text(tr('Salvar'))),
          TextButton(
              onPressed: () =>
                  launchUrl(Uri.parse(widget.url), mode: LaunchMode.externalApplication),
              child: Text(tr('Como conseguir'))),
        ]),
      ]);
}

class _SyncCard extends StatefulWidget {
  const _SyncCard();
  @override
  State<_SyncCard> createState() => _SyncCardState();
}

class _SyncCardState extends State<_SyncCard> {
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _address = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _signIn(SyncService sync) => guard(context, () async {
        if (_user.text.trim().isEmpty || _password.text.length < 8) {
          throw FormatException(tr('Informe um usuário e uma senha de pelo menos 8 caracteres.'));
        }
        setState(() => _busy = true);
        await sync.signIn(_user.text, _password.text);
        _password.clear();
        if (mounted) setState(() => _busy = false);
      });

  Future<void> _connect(SyncService sync) => guard(context, () async {
        final m = RegExp(r'^\s*([\d.]+):(\d{1,5})\s*$').firstMatch(_address.text);
        if (m == null) throw FormatException(tr('Use o formato 192.168.0.10:50000.'));
        await sync.syncWith(m[1]!, int.parse(m[2]!));
      });

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: !sync.signedIn
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                    tr('Crie um usuário e senha aqui e use os mesmos no outro aparelho. Nada sai da sua rede, e não há como recuperar a senha.')),
                const SizedBox(height: 12),
                TextField(controller: _user, decoration: InputDecoration(labelText: tr('Usuário'))),
                TextField(
                    controller: _password,
                    obscureText: true,
                    onSubmitted: (_) => _signIn(sync),
                    decoration: InputDecoration(labelText: tr('Senha'))),
                const SizedBox(height: 14),
                FilledButton(
                    onPressed: _busy ? null : () => _signIn(sync),
                    child: Text(_busy ? tr('Preparando...') : tr('Ativar sincronização'))),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Conectado como {0}', [sync.user]), style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(sync.message ?? tr('Sincroniza sozinho quando os dois aparelhos estão com o app aberto.'),
                    style: muted),
                if (sync.lastSync != null)
                  Text(tr('Última vez: {0}', [dateTimeFormat.format(sync.lastSync!)]), style: muted),
                for (final p in sync.peers.values)
                  ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.devices),
                      title: Text(p.name),
                      subtitle: Text(p.host)),
                const SizedBox(height: 12),
                Wrap(spacing: 8, children: [
                  FilledButton.icon(
                      icon: const Icon(Icons.sync),
                      onPressed: sync.busy ? null : sync.syncAll,
                      label: Text(tr('Sincronizar agora'))),
                  TextButton(onPressed: sync.signOut, child: Text(tr('Sair da conta'))),
                ]),
                ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    title: Text(tr('Não encontrou o outro aparelho?')),
                    children: [
                      FutureBuilder(
                          future: localAddresses(),
                          builder: (_, s) => Text(
                              tr('Digite em um aparelho o endereço mostrado no outro.\nEste aparelho: {0}', [(s.data ?? []).map((a) => '$a:${sync.port}').join('  /  ')]),
                              style: muted)),
                      Row(children: [
                        Expanded(
                            child: TextField(
                                controller: _address,
                                decoration:
                                    InputDecoration(labelText: tr('Endereço do outro aparelho')))),
                        TextButton(onPressed: () => _connect(sync), child: Text(tr('Conectar'))),
                      ]),
                      const SizedBox(height: 8),
                    ]),
              ]),
      ),
    );
  }
}

class _TrackingCard extends StatefulWidget {
  const _TrackingCard();
  @override
  State<_TrackingCard> createState() => _TrackingCardState();
}

class _TrackingCardState extends State<_TrackingCard> with WidgetsBindingObserver {
  bool _access = true;
  bool _available = true;
  bool _autostart = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final tracker = context.read<Tracker>();
    final available = await tracker.available();
    final access = await tracker.hasAccess();
    final auto = await getAutostart();
    if (mounted) {
      setState(() {
        _access = access;
        _available = available;
        _autostart = auto;
      });
    }
  }

  Future<void> _setAutostart(bool on) async {
    await setAutostart(on);
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<Library>();
    final tracker = context.read<Tracker>();
    if (!_available) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.info_outline),
          title: Text(tr('Esta versão não tem a detecção')),
          subtitle: Text(tr(
              'O Android bloqueia apps com acesso a notificações quando são instalados por arquivo. Para detectar sozinho o que você assiste, instale pelo cabo a versão com detecção. Seus dados continuam.')),
        ),
      );
    }
    return Card(
      child: Column(children: [
        SwitchListTile(
          title: Text(tr('Detectar automaticamente')),
          subtitle: Text(Platform.isWindows
              ? tr('Observa os streamings no navegador e players como o VLC enquanto o NetMe está aberto ou na bandeja.')
              : tr('Observa só os apps de streaming e players de vídeo. O conteúdo das notificações não é lido.')),
          value: tracker.enabled,
          onChanged: (v) async {
            await tracker.setEnabled(v);
            if (v && !await tracker.hasAccess()) await tracker.openAccessSettings();
          },
        ),
        if (tracker.enabled && !_access)
          ListTile(
            leading: const Icon(Icons.warning_amber),
            title: Text(tr('Falta liberar o acesso a notificações')),
            subtitle: Text(tr('O Android exige isso para informar o que está tocando.')),
            trailing: FilledButton(
                onPressed: tracker.openAccessSettings, child: Text(tr('Liberar'))),
          ),
        if (Platform.isWindows)
          SwitchListTile(
              title: Text(tr('Abrir com o Windows')),
              subtitle: Text(tr('Começa escondido na bandeja')),
              value: _autostart,
              onChanged: _setAutostart),
        if (tracker.enabled)
          ListTile(
            leading: Icon(Icons.info_outline),
            title: Text(tr('Como funciona')),
            subtitle: Text(
                tr('Não precisa salvar o título antes. O que está tocando aparece no Início. Ao passar de 60% da duração, é marcado como visto quando você termina ou sai do player. Se eu não tiver certeza do que é, fica no Início para você conferir. Menos de 5 minutos não conta.')),
          ),
      ]),
    );
  }
}
