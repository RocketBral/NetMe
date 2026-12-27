import 'package:flutter/material.dart';

import '../core/lang.dart';
import '../core/models.dart';
import 'segments.dart';

/// As temporadas de uma série, lado a lado.
class SeasonBar extends StatelessWidget {
  const SeasonBar(this.seasons, this.selected, this.onSelected, {super.key});
  final List<Season> seasons;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => Segments(
        [
          for (final s in seasons)
            s.number == 0
                ? Segment(0, tr('Especiais'), width: 96)
                : Segment(s.number, tr('Temporada {0}', [s.number]),
                    short: tr('T{0}', [s.number]), width: 124, shortWidth: 64),
        ],
        selected,
        onSelected,
        before: tr('Temporadas anteriores'),
        after: tr('Próximas temporadas'),
      );
}
