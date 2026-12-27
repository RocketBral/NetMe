import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/alerts.dart';
import '../core/backup.dart';
import '../core/library.dart';
import '../core/session.dart';
import '../core/sync.dart';
import '../core/tracker.dart';
import '../core/videos.dart';
import '../core/version.dart';
import 'common.dart';
import 'hidden.dart';
import 'player/player_settings.dart';
import 'profiles.dart';

/// Menu de ajustes: cada categoria abre a própria página.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  static final _menu = [
    (Icons.tune, 'Preferências', 'Tema, perfil e detecção', const PreferencesPage()),
    if (Videos.supported)
      (Icons.play_circle_outline, 'Reprodutor de vídeo', 'Pastas, legendas e decodificador', const PlayerSettingsPage()),
    (Icons.vpn_key_outlined, 'Chaves de API', 'TMDB e Streaming Availability', const KeysPage()),
    (Icons.notifications_outlined, 'Notificações', 'Temporadas novas', const NotificationsPage()),
    (Icons.sync, 'Backup e sincronização', 'Exportar, importar e ligar seus aparelhos', const DataPage()),
    (Icons.info_outline, 'Sobre', 'Versão, última atualização e créditos', const AboutPage()),
  ];

  @override
  Widget build(BuildContext context) => _Column([
        const SectionTitle('Ajustes'),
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
    return _Page('Preferências', [
      const SectionTitle('Aparência'),
      Card(
        child: ListTile(
          title: const Text('Tema'),
          trailing: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'system', icon: Icon(Icons.brightness_auto), tooltip: 'Do sistema'),
              ButtonSegment(value: 'light', icon: Icon(Icons.light_mode), tooltip: 'Claro'),
              ButtonSegment(value: 'dark', icon: Icon(Icons.dark_mode), tooltip: 'Escuro'),
            ],
            selected: {lib.store.local('theme') ?? 'system'},
            onSelectionChanged: (v) => lib.store.setLocal('theme', v.first),
          ),
        ),
      ),
      const SectionTitle('Perfil e privacidade'),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          ListTile(
              leading: Avatar.of(p, size: 36),
              title: Text(p.name),
              subtitle: const Text('Nome, ícone, cor, PIN, senha e biometria'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => editCurrentProfile(context)),
          if (lib.revealHidden)
            ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const Text('Títulos ocultos'),
                subtitle: const Text('Lista, PIN ou senha do cadeado e biometria'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                    context, MaterialPageRoute<void>(builder: (_) => const HiddenPage()))),
          ListTile(
              leading: const Icon(Icons.switch_account_outlined),
              title: const Text('Trocar de perfil'),
              onTap: context.read<Session>().leave),
        ]),
      ),
      const SectionTitle('Detectar o que assisto'),
      const _TrackingCard(),
    ]);
  }
}

class KeysPage extends StatelessWidget {
  const KeysPage({super.key});
  @override
  Widget build(BuildContext context) => _Page('Chaves de API', [
        const SizedBox(height: 16),
        _KeyField(
          store: 'tmdbKey',
          label: 'Chave do TMDB',
          help: 'Necessária para buscar títulos, capas e episódios. É gratuita para uso pessoal.',
          url: 'https://www.themoviedb.org/settings/api',
          validate: (lib) => lib.tmdb.search('teste'),
        ),
        const SizedBox(height: 14),
        const _KeyField(
          store: 'catalogKey',
          label: 'Chave do Streaming Availability (opcional)',
          help: 'Mostra o que entra e sai dos streamings. Gratuita até 1.000 consultas por mês.',
          url: 'https://www.movieofthenight.com/about/api',
        ),
      ]);
}

class NotificationsPage extends StatelessWidget {
  const NotificationsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.watch<Library>().store;
    return _Page('Notificações', [
      const SizedBox(height: 16),
      Card(
        child: SwitchListTile(
            title: const Text('Avisar sobre temporadas novas'),
            subtitle: const Text(
                'De séries cujas temporadas anteriores você terminou. Títulos ocultos nunca avisam.'),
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
  Widget build(BuildContext context) => _Page('Sobre', [
        const SizedBox(height: 16),
        Card(
          child: Column(children: [
            const ListTile(title: Text('Versão'), trailing: Text(appVersion)),
            ListTile(
                title: const Text('Última atualização'),
                trailing: Text(dateFormat.format(DateTime.parse(appUpdatedAt)))),
          ]),
        ),
        const SectionTitle('Créditos'),
        Text(
          'Este produto usa a API do TMDB, mas não é endossado nem certificado pelo TMDB.\n'
          'Disponibilidade nos streamings: JustWatch, via TMDB.\n'
          'Entradas e saídas do catálogo: Streaming Availability API, da Movie of the Night.',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.5),
        ),
      ]);
}

class DataPage extends StatelessWidget {
  const DataPage({super.key});
  @override
  Widget build(BuildContext context) {
    final lib = context.read<Library>();
    return _Page('Backup e sincronização', [
      const SectionTitle('Backup'),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          ListTile(
              leading: const Icon(Icons.upload),
              title: const Text('Exportar tudo'),
              subtitle: const Text(
                  'Todos os perfis, com notas, selos, datas e capas. Inclui os títulos ocultos. Sem PIN, senhas nem chaves.'),
              onTap: () => guard(context, () => _export(context, lib))),
          ListTile(
              leading: const Icon(Icons.download),
              title: const Text('Importar arquivo'),
              subtitle: const Text('Junta com o que já está aqui, sem duplicar'),
              onTap: () => guard(context, () => _import(context, lib))),
        ]),
      ),
      const SectionTitle('Conta e sincronização'),
      const _SyncCard(),
    ]);
  }

  Future<void> _export(BuildContext context, Library lib) async {
    final messenger = ScaffoldMessenger.of(context);
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final to = await FilePicker.saveFile(
        fileName: 'netme-$day.netme', bytes: await Backup.export(lib));
    if (to != null) messenger.showSnackBar(const SnackBar(content: Text('Arquivo exportado.')));
  }

  Future<void> _import(BuildContext context, Library lib) async {
    final messenger = ScaffoldMessenger.of(context);
    final f = await FilePicker.pickFile(dialogTitle: 'Escolha um arquivo .netme');
    if (f == null) return;
    final n = await Backup.import(lib, await f.readAsBytes());
    messenger.showSnackBar(SnackBar(
        content: Text(n == 0 ? 'Nada novo no arquivo.' : '$n registros importados.')));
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
    if (ok == true) messenger.showSnackBar(const SnackBar(content: Text('Chave salva.')));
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
          TextButton(onPressed: _busy ? null : _save, child: const Text('Salvar')),
          TextButton(
              onPressed: () =>
                  launchUrl(Uri.parse(widget.url), mode: LaunchMode.externalApplication),
              child: const Text('Como conseguir')),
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
          throw const FormatException('Informe um usuário e uma senha de pelo menos 8 caracteres.');
        }
        setState(() => _busy = true);
        await sync.signIn(_user.text, _password.text);
        _password.clear();
        if (mounted) setState(() => _busy = false);
      });

  Future<void> _connect(SyncService sync) => guard(context, () async {
        final m = RegExp(r'^\s*([\d.]+):(\d{1,5})\s*$').firstMatch(_address.text);
        if (m == null) throw const FormatException('Use o formato 192.168.0.10:50000.');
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
                const Text(
                    'Crie um usuário e senha aqui e use os mesmos no outro aparelho. Nada sai da sua rede, e não há como recuperar a senha.'),
                const SizedBox(height: 12),
                TextField(controller: _user, decoration: const InputDecoration(labelText: 'Usuário')),
                TextField(
                    controller: _password,
                    obscureText: true,
                    onSubmitted: (_) => _signIn(sync),
                    decoration: const InputDecoration(labelText: 'Senha')),
                const SizedBox(height: 14),
                FilledButton(
                    onPressed: _busy ? null : () => _signIn(sync),
                    child: Text(_busy ? 'Preparando...' : 'Ativar sincronização')),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Conectado como ${sync.user}', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(sync.message ?? 'Sincroniza sozinho quando os dois aparelhos estão com o app aberto.',
                    style: muted),
                if (sync.lastSync != null)
                  Text('Última vez: ${dateTimeFormat.format(sync.lastSync!)}', style: muted),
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
                      label: const Text('Sincronizar agora')),
                  TextButton(onPressed: sync.signOut, child: const Text('Sair da conta')),
                ]),
                ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    title: const Text('Não encontrou o outro aparelho?'),
                    children: [
                      FutureBuilder(
                          future: localAddresses(),
                          builder: (_, s) => Text(
                              'Digite em um aparelho o endereço mostrado no outro.\nEste aparelho: '
                              '${(s.data ?? []).map((a) => '$a:${sync.port}').join('  ou  ')}',
                              style: muted)),
                      Row(children: [
                        Expanded(
                            child: TextField(
                                controller: _address,
                                decoration:
                                    const InputDecoration(labelText: 'Endereço do outro aparelho'))),
                        TextButton(onPressed: () => _connect(sync), child: const Text('Conectar')),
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
  bool _autostart = false;
  static const _run = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';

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
    final access = await context.read<Tracker>().hasAccess();
    final auto = Platform.isWindows &&
        (await Process.run('reg', ['query', _run, '/v', 'NetMe'])).exitCode == 0;
    if (mounted) {
      setState(() {
        _access = access;
        _autostart = auto;
      });
    }
  }

  Future<void> _setAutostart(bool on) async {
    await Process.run('reg', on
        ? ['add', _run, '/v', 'NetMe', '/t', 'REG_SZ', '/d', '"${Platform.resolvedExecutable}" --hidden', '/f']
        : ['delete', _run, '/v', 'NetMe', '/f']);
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<Library>();
    final tracker = context.read<Tracker>();
    return Card(
      child: Column(children: [
        SwitchListTile(
          title: const Text('Detectar automaticamente'),
          subtitle: Text(Platform.isWindows
              ? 'Observa os streamings no navegador e players como o VLC enquanto o NetMe está aberto ou na bandeja.'
              : 'Observa só os apps de streaming e players de vídeo. O conteúdo das notificações não é lido.'),
          value: tracker.enabled,
          onChanged: (v) async {
            await tracker.setEnabled(v);
            if (v && !await tracker.hasAccess()) await tracker.openAccessSettings();
          },
        ),
        if (tracker.enabled && !_access)
          ListTile(
            leading: const Icon(Icons.warning_amber),
            title: const Text('Falta liberar o acesso a notificações'),
            subtitle: const Text('O Android exige isso para informar o que está tocando.'),
            trailing: FilledButton(
                onPressed: tracker.openAccessSettings, child: const Text('Liberar')),
          ),
        if (Platform.isWindows)
          SwitchListTile(
              title: const Text('Abrir com o Windows'),
              subtitle: const Text('Começa escondido na bandeja'),
              value: _autostart,
              onChanged: _setAutostart),
        if (tracker.enabled)
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Como funciona'),
            subtitle: Text(
                'Não precisa salvar o título antes. O que está tocando aparece no Início. '
                'Ao passar de 60% da duração, é marcado como visto quando você termina ou sai do player. '
                'Se eu não tiver certeza do que é, fica no Início para você conferir. '
                'Menos de 5 minutos não conta.'),
          ),
      ]),
    );
  }
}
