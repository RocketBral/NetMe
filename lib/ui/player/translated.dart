import 'package:flutter/widgets.dart';

import '../../core/translator.dart';

/// Entrega ao [builder] a fala traduzida. Enquanto ela não chega, nada aparece: é
/// menos de meio segundo, e trocar o texto na frente de quem lê atrapalha mais.
class Translated extends StatefulWidget {
  const Translated(this.text, this.translator, this.builder, {super.key});
  final String text;
  final Translator translator;
  final Widget Function(String text) builder;
  @override
  State<Translated> createState() => _TranslatedState();
}

class _TranslatedState extends State<Translated> {
  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(Translated old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text || old.translator != widget.translator) _ask();
  }

  Future<void> _ask() async {
    final text = widget.text;
    if (text.isEmpty || widget.translator.ready(text) != null) return;
    await widget.translator(text);
    if (mounted && text == widget.text) setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(widget.translator.ready(widget.text) ?? '');
}
