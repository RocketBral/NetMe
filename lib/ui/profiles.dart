import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

import '../core/lang.dart';
import '../core/library.dart';
import '../core/models.dart';
import '../core/session.dart';
import 'common.dart';
import 'lock_ui.dart';

/// Ícones, cada um com a cor que usa enquanto nenhuma foi escolhida.
const avatars = <(Color, IconData)>[
  (Color(0xFFE50914), Icons.sentiment_very_satisfied),
  (Color(0xFF1F6FEB), Icons.rocket_launch),
  (Color(0xFF2E8B57), Icons.pets),
  (Color(0xFF8E44AD), Icons.auto_awesome),
  (Color(0xFFD35400), Icons.local_fire_department),
  (Color(0xFF00838F), Icons.sailing),
  (Color(0xFFC2185B), Icons.favorite),
  (Color(0xFF5D4037), Icons.coffee),
  (Color(0xFF455A64), Icons.smart_toy),
  (Color(0xFF6B7A00), Icons.sports_esports),
  (Color(0xFF283593), Icons.headphones),
  (Color(0xFFA66A00), Icons.diamond),
];

const avatarColors = <(String, Color)>[
  ('Vermelho', Color(0xFFE50914)),
  ('Vinho', Color(0xFF7B1530)),
  ('Rosa', Color(0xFFC2185B)),
  ('Roxo', Color(0xFF8E44AD)),
  ('Violeta', Color(0xFF5E35B1)),
  ('Anil', Color(0xFF283593)),
  ('Azul', Color(0xFF1F6FEB)),
  ('Petróleo', Color(0xFF00838F)),
  ('Verde', Color(0xFF2E8B57)),
  ('Verde-escuro', Color(0xFF1B5E20)),
  ('Oliva', Color(0xFF6B7A00)),
  ('Mostarda', Color(0xFFA66A00)),
  ('Laranja', Color(0xFFD35400)),
  ('Marrom', Color(0xFF5D4037)),
  ('Grafite', Color(0xFF455A64)),
];

class Avatar extends StatelessWidget {
  const Avatar(this.index, {super.key, this.color, this.size = 100});
  Avatar.of(Profile p, {super.key, this.size = 100})
      : index = p.avatar,
        color = p.color == null ? null : Color(p.color!);
  final int index;
  final Color? color;
  final double size;
  @override
  Widget build(BuildContext context) {
    final (own, icon) = avatars[index % avatars.length];
    return Container(
      width: size,
      height: size,
      decoration:
          BoxDecoration(color: color ?? own, borderRadius: BorderRadius.circular(size * .1)),
      child: Icon(icon, color: Colors.white, size: size * .56),
    );
  }
}

/// Avatar no topo das telas, que leva à troca de perfil.
class ProfileButton extends StatelessWidget {
  const ProfileButton({super.key});
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final p = lib.profile;
    return IconButton(
        tooltip: lib.revealHidden
            ? tr('{0}, pelo cadeado: trocar de perfil', [p.name])
            : tr('{0}: trocar de perfil', [p.name]),
        onPressed: context.read<Session>().leave,
        icon: Badge(
            isLabelVisible: lib.revealHidden,
            backgroundColor: Colors.black87,
            padding: const EdgeInsets.all(2),
            largeSize: 18,
            label: const Icon(Icons.lock, size: 12, color: Colors.white),
            child: Avatar.of(p, size: 36)));
  }
}

/// "Quem está assistindo?", a primeira tela do app.
class ProfilesPage extends StatefulWidget {
  const ProfilesPage({super.key});
  @override
  State<ProfilesPage> createState() => _ProfilesPageState();
}

class _ProfilesPageState extends State<ProfilesPage> {
  bool _managing = false;
  bool _holding = false;

  Future<void> _tap(Profile p) async {
    final session = context.read<Session>();
    if (!await unlock(context, p.id, _managing ? tr('Editar {0}', [p.name]) : tr('Entrar em {0}', [p.name]))) return;
    if (!mounted) return;
    _managing ? _edit(p) : await session.enter(p.id);
  }

  /// Entrada pelo cadeado: só a senha dele, sem o PIN do perfil.
  Future<void> _enterVault(Profile p) async {
    final session = context.read<Session>();
    if (await unlockVault(context, p) && mounted) await session.enter(p.id, vault: true);
  }

  void _edit(Profile? p) => Navigator.push(
      context, MaterialPageRoute<void>(builder: (_) => ProfileEditPage(p?.id)));

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final t = Theme.of(context);
    final size = MediaQuery.sizeOf(context).width < 500 ? 104.0 : 132.0;

    Widget tile(Widget face, String name, VoidCallback onTap, {bool locked = false}) => InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: SizedBox(
              width: size,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                face,
                const SizedBox(height: 10),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (locked) ...[
                    Icon(Icons.lock, size: 14, color: t.colorScheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                      child: Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.titleMedium)),
                ]),
              ]),
            ),
          ),
        );

    return PopScope(
      // Voltar sai do gerenciamento antes de sair do app.
      canPop: !_managing,
      onPopInvokedWithResult: (did, _) {
        if (!did) setState(() => _managing = false);
      },
      child: Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              // O cadeado aparece por cima do cabeçalho.
              AnimatedOpacity(
                opacity: _holding ? 0 : 1,
                duration: const Duration(milliseconds: 150),
                child: Column(children: [
                  SvgPicture.asset('assets/logo.svg',
                      width: size * 1.9,
                      semanticsLabel: 'NetMe',
                      colorFilter: ColorFilter.mode(t.colorScheme.primary, BlendMode.srcIn)),
                  const SizedBox(height: 28),
                  Text(_managing ? tr('Gerenciar perfis') : tr('Quem está assistindo?'),
                      textAlign: TextAlign.center,
                      style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
                ]),
              ),
              const SizedBox(height: 24),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 780),
                child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    runSpacing: 16,
                    children: [
                      for (final p in lib.profiles)
                        _LockDrag(
                          enabled: !_managing,
                          onHold: (v) => setState(() => _holding = v),
                          onLock: () => _enterVault(p),
                          child: tile(
                            Stack(alignment: Alignment.center, children: [
                              Avatar.of(p, size: size),
                              if (_managing)
                                Container(
                                    width: size,
                                    height: size,
                                    decoration: BoxDecoration(
                                        color: Colors.black54,
                                        borderRadius: BorderRadius.circular(size * .1)),
                                    child: const Icon(Icons.edit, color: Colors.white, size: 34)),
                            ]),
                            p.name,
                            () => _tap(p),
                            locked: lib.locks.get(p.id) != null),
                        ),
                      if (lib.profiles.length < 8)
                        tile(
                            Container(
                                width: size,
                                height: size,
                                decoration: BoxDecoration(
                                    color: t.colorScheme.surfaceContainerHigh,
                                    borderRadius: BorderRadius.circular(size * .1)),
                                child: Icon(Icons.add,
                                    size: size * .45, color: t.colorScheme.onSurfaceVariant)),
                            tr('Adicionar'),
                            () => _edit(null)),
                    ]),
              ),
              const SizedBox(height: 32),
              OutlinedButton(
                  onPressed: () => setState(() => _managing = !_managing),
                  child: Text(_managing ? tr('Concluir') : tr('Gerenciar perfis'))),
            ]),
          ),
        ),
      ),
      ),
    );
  }
}

/// Segurar mostra um cadeado acima do perfil; arrastar até ele chama [onLock].
class _LockDrag extends StatefulWidget {
  const _LockDrag(
      {required this.enabled, required this.onHold, required this.onLock, required this.child});
  final bool enabled;
  final ValueChanged<bool> onHold;
  final VoidCallback onLock;
  final Widget child;
  @override
  State<_LockDrag> createState() => _LockDragState();
}

class _LockDragState extends State<_LockDrag> {
  static const _size = 72.0;
  final _over = ValueNotifier(false);
  OverlayEntry? _entry;
  Offset _target = Offset.zero;

  @override
  void dispose() {
    _close();
    _over.dispose();
    super.dispose();
  }

  void _close() {
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
  }

  void _start(LongPressStartDetails d) {
    final overlay = Overlay.of(context);
    final area = overlay.context.findRenderObject()! as RenderBox;
    final box = context.findRenderObject()! as RenderBox;
    final top = box.localToGlobal(Offset(box.size.width / 2, 0), ancestor: area);
    final edge = MediaQuery.paddingOf(context).top + _size / 2 + 8;
    _target = Offset(
        top.dx, (top.dy - _size / 2 - 20).clamp(edge, double.infinity).toDouble());
    _over.value = false;
    _close();
    overlay.insert(_entry = OverlayEntry(builder: _buildTarget));
    HapticFeedback.vibrate();
    widget.onHold(true);
  }

  void _move(LongPressMoveUpdateDetails d) {
    if (_entry == null) return;
    final area = Overlay.of(context).context.findRenderObject()! as RenderBox;
    // Folga em volta, porque o dedo cobre o alvo.
    final over = (area.globalToLocal(d.globalPosition) - _target).distance < _size * .75;
    if (over && !_over.value) HapticFeedback.selectionClick();
    _over.value = over;
  }

  void _end(LongPressEndDetails _) {
    final go = _over.value && _entry != null;
    _cancel();
    if (go) widget.onLock();
  }

  void _cancel() {
    if (_entry == null) return;
    _close();
    widget.onHold(false);
  }

  Widget _buildTarget(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Positioned(
      left: _target.dx - _size / 2,
      top: _target.dy - _size / 2,
      child: IgnorePointer(
        child: ValueListenableBuilder(
          valueListenable: _over,
          builder: (_, over, _) => AnimatedScale(
            scale: over ? 1.2 : 1,
            duration: const Duration(milliseconds: 120),
            child: Material(
              elevation: 6,
              shape: CircleBorder(side: BorderSide(color: c.onSurface, width: 2)),
              color: over ? c.primary : c.surfaceContainerHighest,
              child: SizedBox.square(
                  dimension: _size,
                  child: Icon(over ? Icons.lock_open : Icons.lock,
                      size: 32, color: over ? c.onPrimary : c.onSurface)),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => !widget.enabled
      ? widget.child
      : Semantics(
          // Quem usa leitor de tela não consegue arrastar.
          customSemanticsActions: {
            CustomSemanticsAction(label: tr('Entrar pelo cadeado')): widget.onLock,
          },
          child: GestureDetector(
            onLongPressStart: _start,
            onLongPressMoveUpdate: _move,
            onLongPressEnd: _end,
            onLongPressCancel: _cancel,
            child: widget.child,
          ),
        );
}

/// Nome, ícone, cor e bloqueio. Sem [id], cria um perfil.
class ProfileEditPage extends StatefulWidget {
  const ProfileEditPage(this.id, {super.key});
  final String? id;
  @override
  State<ProfileEditPage> createState() => _ProfileEditPageState();
}

class _ProfileEditPageState extends State<ProfileEditPage> {
  late final Library _lib = context.read<Library>();
  late final Profile? _old =
      _lib.profiles.where((p) => p.id == widget.id).firstOrNull;
  late final _name = TextEditingController(text: _old?.name);
  late int _avatar = (_old?.avatar ?? _lib.profiles.length) % avatars.length;
  late Color _color = switch (_old?.color) {
    final int c => Color(c),
    _ => avatars[_avatar].$1,
  };

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() => guard(context, () async {
        final name = _name.text.trim();
        if (name.isEmpty) throw FormatException(tr('Dê um nome ao perfil.'));
        await _lib.saveProfile(_old?.id, name, _avatar, _color.toARGB32());
        if (mounted) Navigator.pop(context);
      });

  Future<void> _delete(Profile p) async {
    final session = context.read<Session>();
    final nav = Navigator.of(context);
    if (!await confirm(context, tr('Excluir "{0}"?', [p.name]),
        tr('A lista, as notas e as datas deste perfil serão apagadas em todos os aparelhos da conta, com os títulos ocultos que houver. Não dá para desfazer.'), tr('Excluir'))) {
      return;
    }
    final using = session.entered && _lib.profile.id == p.id;
    await _lib.deleteProfile(p.id);
    using ? session.leave() : nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final p = _old;
    final lock = p == null ? null : lib.locks.get(p.id);
    return Scaffold(
      appBar: AppBar(title: Text(p == null ? tr('Novo perfil') : tr('Editar perfil'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
            TextField(
                controller: _name,
                maxLength: 20,
                decoration:
                    InputDecoration(
                    labelText: tr('Nome'),
                    border: const OutlineInputBorder(),
                    focusedBorder: focusedBorder(context))),
            const SizedBox(height: 8),
            Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
              for (var i = 0; i < avatars.length; i++)
                Semantics(
                  button: true,
                  selected: _avatar == i,
                  label: tr('Ícone {0}', [i + 1]),
                  child: InkWell(
                    onTap: () => setState(() => _avatar = i),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                width: 3,
                                color: _avatar == i
                                    ? Theme.of(context).colorScheme.onSurface
                                    : Colors.transparent)),
                        child: Avatar(i, color: _color, size: 62)),
                  ),
                ),
            ]),
            SectionTitle(tr('Cor')),
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              for (final (name, color) in avatarColors)
                Semantics(
                  button: true,
                  selected: _color == color,
                  label: tr(name),
                  excludeSemantics: true,
                  onTap: () => setState(() => _color = color),
                  child: Tooltip(
                    message: tr(name),
                    child: InkWell(
                      onTap: () => setState(() => _color = color),
                      customBorder: const CircleBorder(),
                      child: Container(
                        width: 48,
                        height: 48,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                                width: 3,
                                color: _color == color
                                    ? Theme.of(context).colorScheme.onSurface
                                    : Colors.transparent)),
                        child: CircleAvatar(
                            backgroundColor: color,
                            child: _color == color
                                ? const Icon(Icons.check, color: Colors.white, size: 20)
                                : null),
                      ),
                    ),
                  ),
                ),
            ]),
            if (p != null) ...[
              SectionTitle(tr('Bloqueio')),
              Card(
                child: Column(children: [
                  ListTile(
                      leading: Icon(lock == null ? Icons.lock_open : Icons.lock),
                      title: Text(lock == null
                          ? tr('Definir PIN ou senha')
                          : lock.pin
                              ? tr('Trocar o PIN')
                              : tr('Trocar a senha')),
                      onTap: () => setLock(context, p.id)),
                  BioSwitch(p.id),
                  if (lock != null)
                    ListTile(
                        leading: const Icon(Icons.no_encryption_outlined),
                        title: Text(tr('Remover o bloqueio')),
                        onTap: () => lib.locks.remove(p.id)),
                ]),
              ),
            ],
            const SizedBox(height: 24),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              if (p != null && p.id != Profile.main)
                Flexible(
                  child: TextButton.icon(
                      icon: const Icon(Icons.delete_outline),
                      label: Text(tr('Excluir perfil')),
                      onPressed: () => _delete(p)),
                )
              else
                const SizedBox(),
              FilledButton(
                  onPressed: _save, child: Text(p == null ? tr('Criar perfil') : tr('Salvar'))),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Editar o perfil em uso, conferindo o bloqueio antes.
Future<void> editCurrentProfile(BuildContext context) async {
  final p = context.read<Library>().profile;
  if (!await unlock(context, p.id, tr('Editar {0}', [p.name])) || !context.mounted) return;
  await Navigator.push(
      context, MaterialPageRoute<void>(builder: (_) => ProfileEditPage(p.id)));
}
