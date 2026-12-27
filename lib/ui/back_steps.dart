import 'package:flutter/widgets.dart';

/// Um passo que o botão voltar desfaz dentro de uma aba, como fechar uma busca.
/// O mais recente vem primeiro; sem nenhum, a tela principal troca de aba.
mixin BackStep<T extends StatefulWidget> on State<T> {
  static final _steps = <BackStep>[];

  /// Desfaz o passo e devolve verdadeiro, se havia algo a desfazer.
  bool stepBack();

  static bool run() => _steps.reversed.toList().any((s) => s.stepBack());

  @override
  void initState() {
    super.initState();
    _steps.add(this);
  }

  @override
  void dispose() {
    _steps.remove(this);
    super.dispose();
  }
}
