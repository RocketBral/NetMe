import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/covers.dart';
import '../core/lang.dart';
import '../core/library.dart';
import '../core/locks.dart';
import '../core/models.dart';
import '../core/sync.dart';
import '../core/tmdb.dart';
import '../core/videos.dart';

/// Para texto: o vermelho puro é escuro demais sobre preto.
Color linkColor(Brightness b) =>
    b == Brightness.dark ? const Color(0xFFFF6B6F) : const Color(0xFFC40812);

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  const red = Color(0xFFE50914);
  final primary = dark ? red : const Color(0xFFC40812);
  final link = linkColor(b);
  final scheme = ColorScheme.fromSeed(seedColor: red, brightness: b).copyWith(
    primary: primary,
    onPrimary: Colors.white,
    secondaryContainer: dark ? const Color(0xFF5A1014) : const Color(0xFFFFD9D8),
    onSecondaryContainer: dark ? const Color(0xFFFFE3E2) : const Color(0xFF5C0208),
    surface: dark ? const Color(0xFF141414) : const Color(0xFFFAFAFA),
    onSurface: dark ? const Color(0xFFF2F2F2) : const Color(0xFF181818),
    onSurfaceVariant: dark ? const Color(0xFFB8B8B8) : const Color(0xFF595959),
    outline: dark ? const Color(0xFF7D7D7D) : const Color(0xFF808080),
    outlineVariant: dark ? const Color(0xFF3A3A3A) : const Color(0xFFD5D5D5),
    surfaceContainerLow: dark ? const Color(0xFF1E1E1E) : Colors.white,
    surfaceContainer: dark ? const Color(0xFF1A1A1A) : const Color(0xFFF2F2F2),
    surfaceContainerHigh: dark ? const Color(0xFF2A2A2A) : const Color(0xFFE9E9E9),
    surfaceContainerHighest: dark ? const Color(0xFF363636) : const Color(0xFFDFDFDF),
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: link)),
    outlinedButtonTheme:
        OutlinedButtonThemeData(style: OutlinedButton.styleFrom(foregroundColor: scheme.onSurface)),
    tabBarTheme: TabBarThemeData(labelColor: scheme.onSurface),
    inputDecorationTheme:
        InputDecorationTheme(floatingLabelStyle: TextStyle(color: scheme.onSurfaceVariant)),
    chipTheme: ChipThemeData(iconTheme: IconThemeData(color: scheme.onSurfaceVariant)),
    appBarTheme: AppBarTheme(backgroundColor: scheme.surface, centerTitle: false),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// Borda neutra do campo em uso: em vermelho, pareceria um erro.
InputBorder focusedBorder(BuildContext context) => OutlineInputBorder(
    borderSide: BorderSide(width: 2, color: Theme.of(context).colorScheme.onSurface));

/// Troca o idioma na hora. Nulo segue o do aparelho.
Future<void> setLanguage(Library lib, Lang? lang) async {
  Lang.now = lang ?? Lang.system;
  await lib.store.setLocal('lang', lang?.name);
  // As telas já montadas não dependem do idioma: pede que todas se refaçam.
  void again(Element e) {
    e.markNeedsBuild();
    e.visitChildren(again);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(again);
}

/// O nome de um serviço. O dos seus arquivos muda com o idioma.
String serviceName(String s) => s == Videos.service ? tr('Arquivo pessoal') : s;

/// Executa uma ação e mostra a falha em vez de engolir.
Future<T?> guard<T>(BuildContext context, Future<T> Function() action) async {
  final messenger = ScaffoldMessenger.of(context);
  String text;
  try {
    return await action();
  } on ApiException catch (e) {
    text = e.message;
  } on SyncException catch (e) {
    text = e.message;
  } on LockException catch (e) {
    text = e.message;
  } on FormatException catch (e) {
    text = e.message;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
  return null;
}

/// Capa: usa o arquivo do aparelho e só vai à rede quando não está salvo.
class Cover extends StatelessWidget {
  const Cover(this.meta, {super.key, this.width, this.radius = 10});
  final Meta meta;
  final double? width;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final file = context.read<Library>().covers.file(meta.id);
    final blank = _Blank(meta);
    Widget online() => meta.poster == null
        ? blank
        : Image.network(Tmdb.image(meta.poster!, size: 'w342'),
            fit: BoxFit.cover, errorBuilder: (_, _, _) => blank);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        child: AspectRatio(
          aspectRatio: 2 / 3,
          child: file.existsSync()
              ? Image.file(file, fit: BoxFit.cover, errorBuilder: (_, _, _) => online())
              : online(),
        ),
      ),
    );
  }
}

/// Símbolo de um serviço, do aparelho quando já foi salvo.
class ServiceLogo extends StatelessWidget {
  const ServiceLogo(this.name, this.path, {super.key, this.size = 40});
  final String name;
  final String? path;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final letter = Container(
        color: c.surfaceContainerHighest,
        alignment: Alignment.center,
        child: Text(name.characters.first.toUpperCase(),
            style: TextStyle(fontSize: size * .45, fontWeight: FontWeight.w800)));
    Widget face = letter;
    if (path case final String path) {
      final file = context.read<Library>().covers.file(Covers.logoId(path));
      Widget online() => Image.network(Tmdb.image(path, size: 'w154'),
          fit: BoxFit.cover, errorBuilder: (_, _, _) => letter);
      face = file.existsSync()
          ? Image.file(file, fit: BoxFit.cover, errorBuilder: (_, _, _) => online())
          : online();
    }
    return Tooltip(
      message: name,
      child: ClipRRect(
          borderRadius: BorderRadius.circular(size * .22),
          child: SizedBox.square(dimension: size, child: face)),
    );
  }
}

class _Blank extends StatelessWidget {
  const _Blank(this.meta);
  final Meta meta;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      color: c.surfaceContainerHigh,
      padding: const EdgeInsets.all(6),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: 110,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(meta.category.icon, color: c.onSurfaceVariant, size: 30),
            const SizedBox(height: 6),
            Text(meta.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: c.onSurfaceVariant)),
          ]),
        ),
      ),
    );
  }
}

/// Nome do título, com um cadeado quando ele está oculto.
class TitleText extends StatelessWidget {
  const TitleText(this.title, {super.key, this.style});
  final Work title;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) => Row(children: [
        if (title.entry.hidden) ...[
          Icon(Icons.lock, size: 15, semanticLabel: tr('Título oculto')),
          const SizedBox(width: 5),
        ],
        Flexible(
            child: Text(title.meta.title,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
      ]);
}

/// Registra algo de um título. No acesso normal, um oculto guarda o registro
/// sem mudar a tela, então só a mensagem confirma.
Future<void> record(BuildContext context, Meta meta, Future<void> Function(Library) action) async {
  final lib = context.read<Library>();
  final messenger = ScaffoldMessenger.of(context);
  await action(lib);
  if (!lib.concealedId(meta.id)) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tr('Salvo.'))));
}

class SealIcon extends StatelessWidget {
  const SealIcon(this.seal, {super.key, this.size = 18});
  final Seal seal;
  final double size;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: seal.label,
        child: SizedBox(
          width: seal == Seal.vida ? size * 1.5 : size,
          height: size,
          child: Stack(children: [
            if (seal == Seal.vida)
              Positioned(
                  left: size * .5, child: Icon(Icons.favorite, size: size, color: const Color(0xFFFF7A9E))),
            Icon(Icons.favorite, size: size, color: seal.color),
          ]),
        ),
      );
}

class MarkerIcon extends StatelessWidget {
  const MarkerIcon(this.marker, {super.key, this.size = 16});
  final Marker marker;
  final double size;
  @override
  Widget build(BuildContext context) => Tooltip(
      message: marker.label,
      child: Icon(marker.icon, size: size, color: Theme.of(context).colorScheme.onSurfaceVariant));
}

class ScoreText extends StatelessWidget {
  const ScoreText(this.score, {super.key, this.style});
  final double score;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) => Text('${score.round()}',
      semanticsLabel: tr('Nota {0} de 100', [score.round()]),
      style: const TextStyle(
              fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])
          .merge(style));
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.icon, this.title, this.text, {super.key, this.action});
  final IconData icon;
  final String title;
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 44, color: t.colorScheme.primary),
            const SizedBox(height: 14),
            Text(title, style: t.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(text,
                textAlign: TextAlign.center,
                style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            if (action != null) Padding(padding: const EdgeInsets.only(top: 18), child: action),
          ]),
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 10),
        child: Row(children: [
          Expanded(
              child: Text(text,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700))),
          ?trailing,
        ]),
      );
}

/// Quando foi: agora, uma data escolhida ou "não lembro".
/// Devolve nulo se cancelar; `(null,)` significa sem data.
Future<(DateTime?,)?> askWhen(BuildContext context) => showDialog<(DateTime?,)>(
      context: context,
      builder: (context) => SimpleDialog(title: Text(tr('Quando você assistiu?')), children: [
        ListTile(
            leading: const Icon(Icons.schedule),
            title: Text(tr('Agora')),
            onTap: () => Navigator.pop(context, (DateTime.now(),))),
        ListTile(
            leading: const Icon(Icons.event),
            title: Text(tr('Escolher data e hora')),
            onTap: () async {
              final d = await pickDateTime(context, DateTime.now());
              if (d != null && context.mounted) Navigator.pop(context, (d,));
            }),
        ListTile(
            leading: const Icon(Icons.help_outline),
            title: Text(tr('Não lembro')),
            subtitle: Text(tr('Conta como visto, mas fica fora dos relatórios')),
            onTap: () => Navigator.pop(context, (null,))),
      ]),
    );

Future<DateTime?> pickDateTime(BuildContext context, DateTime initial) async {
  final now = DateTime.now();
  final d = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(now) ? now : initial,
      firstDate: DateTime(1950),
      lastDate: now);
  if (d == null || !context.mounted) return null;
  final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
  if (t == null) return null;
  return DateTime(d.year, d.month, d.day, t.hour, t.minute);
}

Future<bool> confirm(BuildContext context, String title, String text, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(title: Text(title), content: Text(text), actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancelar'))),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
      ]),
    ) ??
    false;
