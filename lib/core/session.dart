import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'library.dart';

/// Quem está usando o app agora e o que está destravado.
class Session extends ChangeNotifier {
  Session(this.library) {
    library.addListener(_check);
  }
  final Library library;
  final navigator = GlobalKey<NavigatorState>();

  static const away = Duration(minutes: 5);

  bool entered = false;

  /// Muda a cada entrada, para os blocos do início variarem.
  int seed = Random().nextInt(1 << 31);
  DateTime? _pausedAt;

  String? _who;

  /// O perfil em uso pode ser excluído em outro aparelho.
  void _check() {
    if (entered && library.profile.id != _who) leave();
  }

  @override
  void dispose() {
    library.removeListener(_check);
    super.dispose();
  }

  /// Com [vault], a entrada foi pelo cadeado e os títulos ocultos aparecem.
  Future<void> enter(String profile, {bool vault = false}) async {
    entered = false;
    await library.useProfile(profile);
    library.revealHidden = vault;
    _hidePreview(vault);
    _who = profile;
    entered = true;
    seed = Random().nextInt(1 << 31);
    notifyListeners();
  }

  /// Volta para a escolha de perfil.
  void leave() {
    entered = false;
    library.revealHidden = false;
    _hidePreview(false);
    _closeAll();
    notifyListeners();
  }

  /// Sem animação: na volta ao app, a página antiga não pode piscar na tela.
  void _closeAll() {
    final nav = navigator.currentState;
    while (nav != null) {
      late Route<dynamic> top;
      nav.popUntil((r) {
        top = r;
        return true;
      });
      if (top.isFirst) return;
      nav.removeRoute(top);
    }
  }

  /// Quem entrou pelo cadeado volta à escolha de perfil ao sair do app.
  void paused() {
    _pausedAt = DateTime.now();
    if (library.revealHidden) leave();
  }

  /// Sem miniatura na lista de apps recentes do Android enquanto há ocultos.
  void _hidePreview(bool on) {
    if (!Platform.isAndroid) return;
    const MethodChannel('netme/media').invokeMethod<void>('hidePreview', on).ignore();
  }

  void resumed() {
    final at = _pausedAt;
    _pausedAt = null;
    if (!entered || at == null) return;
    if (library.locks.get(library.profile.id) != null && DateTime.now().difference(at) > away) {
      leave();
    } else {
      seed = Random().nextInt(1 << 31);
      notifyListeners();
    }
  }
}
