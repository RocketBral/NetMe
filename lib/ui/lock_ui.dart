import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/biometrics.dart';
import '../core/library.dart';
import '../core/locks.dart';
import '../core/models.dart';
import 'common.dart';

/// Pede biometria (se ligada neste aparelho) e, sem ela, o PIN ou a senha.
Future<bool> unlock(BuildContext context, String id, String reason) async {
  final locks = context.read<Library>().locks;
  if (locks.get(id) == null) return true;
  if (locks.bio(id) && await Biometrics.ask(reason)) return true;
  if (!context.mounted) return false;
  return await showDialog<bool>(
          context: context, builder: (_) => _UnlockDialog(id: id, reason: reason)) ??
      false;
}

/// Confere o cadeado de [p]. Sem um ainda, pede o PIN do perfil e cria.
Future<bool> unlockVault(BuildContext context, Profile p) async {
  final id = Locks.vault(p.id);
  if (context.read<Library>().locks.get(id) != null) {
    return unlock(context, id, 'Entrar pelo cadeado');
  }
  return await unlock(context, p.id, 'Entrar em ${p.name}') &&
      context.mounted &&
      await setLock(context, id);
}

/// Cria ou troca um bloqueio. Não confere o anterior: quem chama faz isso.
Future<bool> setLock(BuildContext context, String id) async =>
    await showDialog<bool>(
        context: context, barrierDismissible: false, builder: (_) => _SetLockDialog(id)) ??
    false;

class _UnlockDialog extends StatefulWidget {
  const _UnlockDialog({required this.id, required this.reason});
  final String id;
  final String reason;
  @override
  State<_UnlockDialog> createState() => _UnlockDialogState();
}

class _UnlockDialogState extends State<_UnlockDialog> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  late final Locks _locks = context.read<Library>().locks;
  late final bool _pin = _locks.get(widget.id)?.pin ?? false;
  String? _error;
  bool _busy = false;

  /// Só para perfis: a senha da conta de sincronização remove o PIN esquecido.
  bool _forgot = false;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || _text.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bool ok;
      if (_forgot) {
        ok = await _locks.isAccountPassword(_text.text);
        if (ok) await _locks.remove(widget.id);
      } else {
        ok = await _locks.verify(widget.id, _text.text);
      }
      if (!mounted) return;
      if (ok) return Navigator.pop(context, true);
      _error = _forgot || !_pin ? 'Senha incorreta.' : 'PIN incorreto.';
    } on LockException catch (e) {
      _error = e.message;
    }
    if (!mounted) return;
    _text.clear();
    setState(() => _busy = false);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.read<Library>().store;
    final canForget =
        !widget.id.startsWith('oculto|') && store.local('user') != null && !_forgot;
    final digits = _pin && !_forgot;
    return AlertDialog(
      title: Text(widget.reason),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_forgot)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('Digite a senha da conta de sincronização. O bloqueio deste perfil será removido.'),
          ),
        TextField(
          key: ValueKey(_forgot),
          controller: _text,
          focusNode: _focus,
          autofocus: true,
          obscureText: true,
          keyboardType: digits ? TextInputType.number : TextInputType.visiblePassword,
          inputFormatters: [if (digits) FilteringTextInputFormatter.digitsOnly],
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
              labelText: _forgot ? 'Senha da conta' : _pin ? 'PIN' : 'Senha',
              errorText: _error,
              errorMaxLines: 2,
              border: const OutlineInputBorder(),
              focusedBorder: focusedBorder(context)),
        ),
      ]),
      actions: [
        if (canForget)
          TextButton(
              onPressed: () => setState(() {
                    _forgot = true;
                    _error = null;
                    _text.clear();
                  }),
              child: Text(_pin ? 'Esqueci o PIN' : 'Esqueci a senha')),
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(
            onPressed: _busy ? null : _submit, child: Text(_busy ? 'Conferindo...' : 'Entrar')),
      ],
    );
  }
}

class _SetLockDialog extends StatefulWidget {
  const _SetLockDialog(this.id);
  final String id;
  @override
  State<_SetLockDialog> createState() => _SetLockDialogState();
}

class _SetLockDialogState extends State<_SetLockDialog> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  late final Library _lib = context.read<Library>();
  late final bool _vault = widget.id.startsWith('oculto|');
  bool _pin = true;
  bool _hasBio = false;
  bool _bio = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Biometrics.available().then((v) {
      if (mounted) setState(() => _hasBio = v);
    });
  }

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final v = _first.text;
    final problem = _pin && !RegExp(r'^\d{4,6}$').hasMatch(v)
        ? 'O PIN precisa ter de 4 a 6 números.'
        : !_pin && v.length < 4
            ? 'A senha precisa ter pelo menos 4 caracteres.'
            : v != _second.text
                ? 'Os dois campos não são iguais.'
                : null;
    if (problem != null) return setState(() => _error = problem);
    setState(() => _busy = true);
    try {
      await _lib.locks.set(widget.id, v, pin: _pin, bio: _bio);
      if (mounted) Navigator.pop(context, true);
    } on LockException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _busy = false;
        });
      }
    }
  }

  Widget _field(TextEditingController c, String label, {bool last = false}) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          controller: c,
          autofocus: !last,
          obscureText: true,
          keyboardType: _pin ? TextInputType.number : TextInputType.visiblePassword,
          inputFormatters: [
            if (_pin) ...[
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
          ],
          textInputAction: last ? TextInputAction.done : TextInputAction.next,
          onSubmitted: last ? (_) => _save() : null,
          decoration: InputDecoration(
              labelText: label,
              errorText: last ? _error : null,
              errorMaxLines: 2,
              border: const OutlineInputBorder(),
              focusedBorder: focusedBorder(context)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final noAccount = _lib.store.local('user') == null;
    return AlertDialog(
      title: Text(_vault ? 'Cadeado dos títulos ocultos' : 'Bloquear perfil'),
      scrollable: true,
      content: SizedBox(
        width: 360,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_vault
              ? 'Use um PIN ou senha diferente do perfil e da conta. Se você esquecer, não há como recuperar.'
              : noAccount
                  ? 'Sem conta de sincronização, não há como recuperar se você esquecer.'
                  : 'Se esquecer, a senha da conta de sincronização remove este bloqueio.'),
          Padding(
              padding: const EdgeInsets.only(top: 14),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('PIN')),
                  ButtonSegment(value: false, label: Text('Senha')),
                ],
                selected: {_pin},
                onSelectionChanged: (v) => setState(() {
                  _pin = v.first;
                  _error = null;
                  _first.clear();
                  _second.clear();
                }),
              ),
            ),
          _field(_first, _pin ? 'PIN de 4 a 6 números' : 'Senha'),
          _field(_second, 'Repita', last: true),
          if (_hasBio)
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Aceitar ${Biometrics.name} neste aparelho'),
                value: _bio,
                onChanged: (v) => setState(() => _bio = v)),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context, false),
            child: const Text('Cancelar')),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Salvando...' : 'Salvar')),
      ],
    );
  }
}

/// Liga ou desliga a biometria de um bloqueio. Some se o aparelho não tiver.
class BioSwitch extends StatelessWidget {
  const BioSwitch(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) {
    final locks = context.watch<Library>().locks;
    return FutureBuilder(
      future: Biometrics.available(),
      builder: (_, s) => s.data != true || locks.get(id) == null
          ? const SizedBox.shrink()
          : SwitchListTile(
              title: Text('Aceitar ${Biometrics.name} neste aparelho'),
              value: locks.bio(id),
              onChanged: (v) => guard(context, () => locks.setBio(id, v))),
    );
  }
}
