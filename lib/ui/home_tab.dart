import 'package:flutter/material.dart';

import '../core/lang.dart';
import '../core/library.dart';
import '../core/videos.dart';

/// As abas que podem ser a primeira ao entrar no perfil.
enum HomeTab {
  inicio('Início', Icons.home_outlined, Icons.home),
  lista('Minha Lista', Icons.bookmark_border, Icons.bookmark),
  videos('Vídeos', Icons.play_circle_outline, Icons.play_circle),
  novidades('Novidades', Icons.upcoming_outlined, Icons.upcoming),
  relatorios('Relatórios', Icons.insights_outlined, Icons.insights);

  const HomeTab(this._label, this.icon, this.selectedIcon);
  final String _label;
  String get label => tr(_label);
  final IconData icon;
  final IconData selectedIcon;

  static List<HomeTab> get shown => [
        for (final t in values)
          if (t != videos || Videos.supported) t,
      ];

  /// A escolhida pelo perfil em uso.
  static HomeTab of(Library lib) {
    final t = values.asNameMap()[lib.store.local('startTab:${lib.profile.id}')];
    return t != null && shown.contains(t) ? t : inicio;
  }
}
