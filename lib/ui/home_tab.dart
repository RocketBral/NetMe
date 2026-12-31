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

  /// Novidades depende da chave do Streaming Availability.
  static List<HomeTab> shown(Library lib) => [
        for (final t in values)
          if ((t != videos || Videos.supported) &&
              (t != novidades || lib.catalogKey.isNotEmpty))
            t,
      ];

  /// A escolhida pelo perfil em uso.
  static HomeTab of(Library lib) {
    final t = values.asNameMap()[lib.store.local('startTab:${lib.profile.id}')];
    return t != null && shown(lib).contains(t) ? t : inicio;
  }
}
