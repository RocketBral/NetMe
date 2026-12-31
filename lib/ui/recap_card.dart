import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/lang.dart';
import '../core/library.dart';
import '../core/recap.dart';
import '../core/stats.dart';
import 'common.dart';
import 'recap.dart';

void openRecap(BuildContext context, int year, [RecapStyle? style]) => Navigator.push(
    context,
    MaterialPageRoute<void>(
        fullscreenDialog: true, builder: (_) => RecapPage(year, style: style)));

/// O convite para a retrospectiva, com as capas do ano passando ao lado.
/// Só aparece na época dela e se houver algo registrado no ano.
class RecapCard extends StatelessWidget {
  const RecapCard({super.key, this.now});

  /// Outra data, para os testes.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<Library>();
    final year = recapYear(now ?? DateTime.now());
    if (year == null) return const SizedBox.shrink();
    final works = [
      for (final x in Stats.of(lib.titles, Period.of(PeriodKind.ano, DateTime(year))).byTime.take(12))
        x.title,
    ];
    if (works.isEmpty) return const SizedBox.shrink();
    final title = tr('{0} Recap', [year]), about = tr('Relembre o ano de {0}', [year]);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Semantics(
        button: true,
        label: '$title. $about',
        excludeSemantics: true,
        onTap: () => openRecap(context, year),
        child: Material(
          color: const Color(0xFF8C0710),
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            height: 124 * max(1, MediaQuery.textScalerOf(context).scale(1)),
            child: Stack(children: [
              Positioned(
                  top: 0, bottom: 0, right: 0, width: 210, child: RepaintBoundary(child: _CoverWall(works))),
              Positioned.fill(
                child: InkWell(
                  onTap: () => openRecap(context, year),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 130, 0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(title,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 32,
                                  height: 1.1,
                                  letterSpacing: -.5,
                                  fontWeight: FontWeight.w900)),
                        ),
                        const SizedBox(height: 4),
                        Text(about,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 15)),
                      ],
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Três colunas inclinadas de capas, que sobem e descem devagar.
class _CoverWall extends StatefulWidget {
  const _CoverWall(this.works);
  final List<Work> works;
  @override
  State<_CoverWall> createState() => _CoverWallState();
}

class _CoverWallState extends State<_CoverWall> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(vsync: this, duration: const Duration(seconds: 36));

  static const _wide = 58.0, _gap = 7.0, _step = _wide * 1.5 + _gap, _loop = 6;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _time.stop() : _time.repeat();
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  Widget _column(int k) {
    final works = widget.works;
    return SizedBox(
      width: _wide,
      child: AnimatedBuilder(
        animation: _time,
        builder: (_, child) {
          final t = k.isEven ? _time.value : 1 - _time.value;
          return Transform.translate(offset: Offset(0, -t * _step * _loop), child: child);
        },
        child: OverflowBox(
          alignment: Alignment.topCenter,
          maxHeight: double.infinity,
          child: RepaintBoundary(
            // Duas voltas iguais, para a emenda não aparecer.
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < _loop * 2; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: _gap),
                  child: Cover(works[(i % _loop * 3 + k) % works.length].meta,
                      width: _wide, radius: 5),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        Positioned(
          // Mais alta que o cartão: inclinada, não deixa os cantos vazios.
          top: -40,
          bottom: -40,
          right: -8,
          child: Transform.rotate(
            angle: .16,
            child: Row(children: [
              for (var k = 0; k < 3; k++)
                Padding(padding: const EdgeInsets.only(left: _gap), child: _column(k)),
            ]),
          ),
        ),
        // As capas somem na cor do cartão, do lado do texto.
        const Positioned.fill(
          child: RepaintBoundary(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    colors: [Color(0xFF8C0710), Color(0x998C0710), Color(0x008C0710)],
                    stops: [.05, .45, .85]),
              ),
            ),
          ),
        ),
      ]);
}

/// Todos os estilos, com uma tela de verdade de cada um.
class RecapModels extends StatelessWidget {
  const RecapModels(this.year, {super.key});
  final int year;

  @override
  Widget build(BuildContext context) {
    final scenes = recapScenes(context.watch<Library>().titles, year);
    if (scenes.isEmpty) return const SizedBox.shrink();
    // Uma tela com capa mostra melhor cada tema.
    final shown = max(0, scenes.indexWhere((s) => s.moment == Moment.topo));
    final t = Theme.of(context);
    const wide = 148.0;
    return SizedBox(
      height: 252 + MediaQuery.textScalerOf(context).scale(44),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: RecapStyle.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          final style = RecapStyle.values[i];
          return SizedBox(
            width: wide,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => openRecap(context, year, style),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                      width: wide,
                      height: 252,
                      child: ExcludeSemantics(child: RecapFace(style, scenes, shown, year))),
                ),
                const SizedBox(height: 6),
                Text(style.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                // Os estilos se revezam, um por ano.
                Text(tr('Vez de {0}', [year + (i - (year - 2026)) % RecapStyle.values.length]),
                    style: t.textTheme.bodySmall
                        ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ]),
            ),
          );
        },
      ),
    );
  }
}
