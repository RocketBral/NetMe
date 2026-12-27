import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'package:workmanager/workmanager.dart';

import 'core/alerts.dart';
import 'core/covers.dart';
import 'core/library.dart';
import 'core/session.dart';
import 'core/store.dart';
import 'core/sync.dart';
import 'core/tracker.dart';
import 'core/videos.dart';
import 'ui/common.dart';
import 'ui/home.dart';
import 'ui/news.dart';
import 'ui/profiles.dart';
import 'ui/reports.dart';
import 'ui/settings.dart';
import 'ui/videos.dart';

Future<Library> openLibrary() async {
  final custom = Platform.environment['NETME_DATA'];
  final dir = custom != null ? Directory(custom) : await getApplicationSupportDirectory();
  await dir.create(recursive: true);
  final store = await Store.open(p.join(dir.path, 'netme.db'));
  return Library(store, Covers(Directory(p.join(dir.path, 'covers'))));
}

/// Checagem periódica do Android, que roda com o app fechado.
@pragma('vm:entry-point')
void backgroundMain() {
  Workmanager().executeTask((_, _) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    final lib = await openLibrary();
    try {
      await Alerts.init();
      await lib.refresh(limit: 40);
      await Alerts.check(lib);
    } finally {
      await lib.store.close();
    }
    return true;
  });
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('pt_BR');
  final lib = await openLibrary();
  final sync = SyncService(lib.store,
      covers: lib.covers,
      deviceName: Platform.isWindows ? Platform.localHostname : 'Celular Android');
  final tracker = Tracker(lib);
  final session = Session(lib);
  final videos = Videos(lib);

  if (Platform.isWindows) await windowManager.ensureInitialized();

  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: lib),
      ChangeNotifierProvider.value(value: sync),
      ChangeNotifierProvider.value(value: session),
      ChangeNotifierProvider.value(value: videos),
      Provider.value(value: tracker),
    ],
    child: NetMeApp(hidden: args.contains('--hidden')),
  ));
}

class NetMeApp extends StatelessWidget {
  const NetMeApp({super.key, this.hidden = false});
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final theme = context.select<Library, String?>((l) => l.store.local('theme'));
    return MaterialApp(
      title: 'NetMe',
      navigatorKey: context.read<Session>().navigator,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: switch (theme) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Permite arrastar listas horizontais com o mouse.
      scrollBehavior: const MaterialScrollBehavior().copyWith(dragDevices: PointerDeviceKind.values.toSet()),
      home: Services(hidden: hidden, child: const _Gate()),
    );
  }
}

/// Sem perfil escolhido, só existe a tela de perfis.
class _Gate extends StatelessWidget {
  const _Gate();
  @override
  Widget build(BuildContext context) =>
      context.select<Session, bool>((s) => s.entered) ? const Shell() : const ProfilesPage();
}

/// Liga os serviços de fundo e cuida da bandeja do Windows.
class Services extends StatefulWidget {
  const Services({super.key, required this.child, this.hidden = false});
  final Widget child;
  final bool hidden;
  @override
  State<Services> createState() => _ServicesState();
}

class _ServicesState extends State<Services>
    with WidgetsBindingObserver, WindowListener, TrayListener {
  late final _lib = context.read<Library>();
  late final _sync = context.read<SyncService>();
  late final _tracker = context.read<Tracker>();
  late final _session = context.read<Session>();
  late final _videos = context.read<Videos>();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lib.addListener(_sendTheme);
    _sendTheme();
    _start();
  }

  String? _sentTheme;

  /// A tela de abertura do Android segue o tema escolhido no app.
  void _sendTheme() {
    final theme = _lib.store.local('theme') ?? 'system';
    if (!Platform.isAndroid || theme == _sentTheme) return;
    _sentTheme = theme;
    const MethodChannel('netme/media').invokeMethod<void>('theme', theme).ignore();
  }

  Future<void> _start() async {
    unawaited(_videos.refresh());
    if (Platform.isWindows) await _setupTray();
    await Alerts.init();
    if (Platform.isAndroid) {
      await Workmanager().initialize(backgroundMain);
      await Workmanager().registerPeriodicTask('novidades', 'novidades',
          frequency: const Duration(hours: 12),
          constraints: Constraints(networkType: NetworkType.connected));
      await Alerts.askPermission();
    }
    await _sync.start();
    _tracker.start();
    _timer = Timer.periodic(const Duration(hours: 6), (_) => _refresh());
    await _refresh();
  }

  Future<void> _refresh() async {
    await _lib.refresh();
    await Alerts.check(_lib);
  }

  Future<void> _setupTray() async {
    windowManager.addListener(this);
    trayManager.addListener(this);
    await windowManager.setPreventClose(true);
    await windowManager.setMinimumSize(const Size(420, 560));
    await trayManager.setIcon('assets/tray_icon.ico');
    await trayManager.setToolTip('NetMe');
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'open', label: 'Abrir'),
      MenuItem(key: 'quit', label: 'Sair'),
    ]));
    if (widget.hidden) await windowManager.hide();
  }

  // Com a detecção ligada, fechar só esconde. Sem ela, fecha de verdade.
  @override
  Future<void> onWindowClose() async {
    if (!_tracker.enabled) return _quit();
    _session.leave(); // ao reabrir, escolhe o perfil de novo
    await windowManager.hide();
  }

  Future<void> _quit() async {
    // Fecha o reprodutor, se estiver aberto, a tempo de guardar onde parou.
    _session.leave();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await _tracker.stop();
    await _sync.stop();
    await trayManager.destroy();
    await _lib.store.close();
    await windowManager.destroy();
  }

  @override
  void onTrayIconMouseDown() => windowManager.show();
  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();
  @override
  void onTrayMenuItemClick(MenuItem item) => item.key == 'quit' ? _quit() : windowManager.show();

  @override
  Future<void> didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.hidden) _session.paused();
    if (state != AppLifecycleState.resumed) return;
    _session.resumed();
    if (!Platform.isAndroid) return;
    unawaited(_videos.refresh());
    await _lib.store.reload(); // a tarefa de fundo pode ter gravado algo
    if (_tracker.enabled) await _tracker.drain();
    await _sync.announce();
    await _lib.ensureCovers();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lib.removeListener(_sendTheme);
    WidgetsBinding.instance.removeObserver(this);
    if (Platform.isWindows) {
      windowManager.removeListener(this);
      trayManager.removeListener(this);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

  static final _tabs = [
    (Icons.home_outlined, Icons.home, 'Início', const HomePage()),
    (Icons.bookmark_border, Icons.bookmark, 'Quero ver', const WishlistPage()),
    if (Videos.supported)
      (Icons.play_circle_outline, Icons.play_circle, 'Vídeos', const VideosPage()),
    (Icons.upcoming_outlined, Icons.upcoming, 'Novidades', const NewsPage()),
    (Icons.insights_outlined, Icons.insights, 'Relatórios', const ReportsPage()),
    (Icons.settings_outlined, Icons.settings, 'Ajustes', const SettingsPage()),
  ];

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final wide = MediaQuery.sizeOf(context).width >= 720;
    void select(int i) => setState(() => _tab = i);
    final body = Column(children: [
      if (lib.tmdbKey.isEmpty && _tab != _tabs.length - 1)
        MaterialBanner(
          leading: const Icon(Icons.vpn_key_outlined),
          content: const Text('Para buscar títulos, cadastre uma chave gratuita do TMDB.'),
          actions: [TextButton(onPressed: () => Navigator.push(
                    context, MaterialPageRoute<void>(builder: (_) => const KeysPage())), child: const Text('Cadastrar'))],
        ),
      Expanded(child: _tabs[_tab].$4),
    ]);
    return Scaffold(
      body: SafeArea(
        child: !wide
            ? body
            : Row(children: [
                NavigationRail(
                  selectedIndex: _tab,
                  onDestinationSelected: select,
                  labelType: NavigationRailLabelType.all,
                  scrollable: true, // com o celular deitado, os itens não cabem
                  destinations: [
                    for (final (i, s, l, _) in _tabs)
                      NavigationRailDestination(icon: Icon(i), selectedIcon: Icon(s), label: Text(l)),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ]),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: select,
              destinations: [
                for (final (i, s, l, _) in _tabs)
                  NavigationDestination(icon: Icon(i), selectedIcon: Icon(s), label: l),
              ],
            ),
    );
  }
}
