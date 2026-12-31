import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'package:workmanager/workmanager.dart';

import 'core/alerts.dart';
import 'core/covers.dart';
import 'core/lang.dart';
import 'core/library.dart';
import 'core/session.dart';
import 'core/store.dart';
import 'core/sync.dart';
import 'core/tracker.dart';
import 'core/videos.dart';
import 'ui/back_steps.dart';
import 'ui/common.dart';
import 'ui/home.dart';
import 'ui/home_tab.dart';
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
  await Lang.prepare();
  Lang.now = Lang.of(store);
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
  final lib = await openLibrary();
  final sync = SyncService(lib.store,
      covers: lib.covers,
      deviceName: Platform.isWindows ? Platform.localHostname : tr('Celular Android'));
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
    context.select<Library, String?>((l) => l.store.local('lang'));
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
      locale: Locale(Lang.now.code, Lang.now.country),
      supportedLocales: [for (final l in Lang.values) Locale(l.code, l.country)],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Permite arrastar listas horizontais com o mouse.
      scrollBehavior: const MaterialScrollBehavior().copyWith(dragDevices: PointerDeviceKind.values.toSet()),
      // Relógio e bateria legíveis também nas telas sem barra no topo.
      builder: (context, child) => AnnotatedRegion(
          value: Theme.of(context).brightness == Brightness.dark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          child: child!),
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
    _lib.addListener(_followLanguage);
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

  Lang _lang = Lang.now;

  void _followLanguage() {
    if (_lang == Lang.now) return;
    _lang = Lang.now;
    if (Platform.isWindows) _setMenu().ignore();
    _lib.refresh(force: true, limit: 500).ignore();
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
    await _setMenu();
    if (widget.hidden) await windowManager.hide();
  }

  Future<void> _setMenu() => trayManager.setContextMenu(Menu(items: [
        MenuItem(key: 'open', label: tr('Abrir')),
        MenuItem(key: 'quit', label: tr('Sair')),
      ]));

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
    _lib.removeListener(_followLanguage);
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
  late final HomeTab _start = HomeTab.of(context.read<Library>());

  /// As abas por onde você passou, sem repetir; nulo são os Ajustes.
  /// A última é a que está aberta.
  late final List<HomeTab?> _path = [_start];

  static List<(HomeTab?, IconData, IconData, String, Widget)> _tabs(Library lib) => [
        for (final t in HomeTab.shown(lib))
          (
            t,
            t.icon,
            t.selectedIcon,
            t.label,
            switch (t) {
              HomeTab.inicio => const HomePage(),
              HomeTab.lista => const WishlistPage(),
              HomeTab.videos => const VideosPage(),
              HomeTab.novidades => const NewsPage(),
              HomeTab.relatorios => const ReportsPage(),
            }
          ),
        (null, Icons.settings_outlined, Icons.settings, tr('Ajustes'), const SettingsPage()),
      ];

  void _select(HomeTab? i) => setState(() {
        i == _start ? _path.clear() : _path.remove(i);
        _path.add(i);
      });

  /// Um passo de cada vez: o que está aberto na aba, as abas por onde você
  /// passou até a inicial e, só então, sai do app.
  void _back() {
    if (BackStep.run()) return;
    if (_path.length > 1) {
      setState(_path.removeLast);
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final tabs = _tabs(lib);
    // A aba aberta pode sumir, como Novidades quando a chave sai.
    _path.removeWhere((t) => !tabs.any((x) => x.$1 == t));
    if (_path.isEmpty) _path.add(HomeTab.inicio);
    final tab = tabs.indexWhere((x) => x.$1 == _path.last);
    final body = Column(children: [
      if (lib.tmdbKey.isEmpty && _path.last != null)
        MaterialBanner(
          leading: const Icon(Icons.vpn_key_outlined),
          content: Text(tr('Para buscar títulos, cadastre uma chave gratuita do TMDB.')),
          actions: [TextButton(onPressed: () => Navigator.push(
                    context, MaterialPageRoute<void>(builder: (_) => const KeysPage())), child: Text(tr('Cadastrar')))],
        ),
      Expanded(child: tabs[tab].$5),
    ]);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) _back();
      },
      child: Scaffold(
      body: SafeArea(
        child: !wide
            ? body
            : Row(children: [
                NavigationRail(
                  selectedIndex: tab,
                  onDestinationSelected: (i) => _select(tabs[i].$1),
                  labelType: NavigationRailLabelType.all,
                  scrollable: true, // com o celular deitado, os itens não cabem
                  destinations: [
                    for (final (_, i, s, l, _) in tabs)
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
              selectedIndex: tab,
              onDestinationSelected: (i) => _select(tabs[i].$1),
              destinations: [
                for (final (_, i, s, l, _) in tabs)
                  NavigationDestination(icon: Icon(i), selectedIcon: Icon(s), label: l),
              ],
            ),
      ),
    );
  }
}
