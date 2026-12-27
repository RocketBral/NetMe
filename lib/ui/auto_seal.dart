import 'package:flutter/material.dart';

import '../core/lang.dart';

/// Selo do que o app detectou e registrou sozinho.
class AutoSeal extends StatelessWidget {
  const AutoSeal({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget line() => Container(width: size * .34, height: size * .035, color: Colors.white);
    return Tooltip(
      message: tr('Detectado automaticamente'),
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * .05),
        decoration: const BoxDecoration(color: Color(0xFFD10812), shape: BoxShape.circle),
        child: DecoratedBox(
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: size * .035)),
          child: ExcludeSemantics(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              line(),
              SizedBox(height: size * .07),
              MediaQuery.withNoTextScaling(
                child: Text('AUTO',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: size * .255,
                        height: 1,
                        letterSpacing: size * .01,
                        fontWeight: FontWeight.w800)),
              ),
              SizedBox(height: size * .07),
              line(),
            ]),
          ),
        ),
      ),
    );
  }
}
