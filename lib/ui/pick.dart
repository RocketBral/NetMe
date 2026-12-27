import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/lang.dart';
import '../core/library.dart';
import '../core/models.dart';
import '../core/video_name.dart';
import '../core/videos.dart';
import 'common.dart';
import 'search.dart';

/// Escolhe um título na busca e devolve com todos os detalhes.
Future<Meta?> pickTitle(BuildContext context, String text) async {
  final lib = context.read<Library>();
  final picked = await Navigator.push(
      context,
      MaterialPageRoute<Meta>(
          builder: (ctx) =>
              SearchPage(initial: text, onPick: (meta) => Navigator.pop(ctx, meta))));
  if (picked == null || !context.mounted) return null;
  return picked.fetchedAt > 0
      ? picked
      : guard(context, () => lib.tmdb.details(picked.isTv, picked.tmdbId));
}

/// Liga um arquivo de vídeo a um título escolhido na busca.
Future<void> linkVideo(BuildContext context, VideoFile file) async {
  final videos = context.read<Videos>();
  final g = parseFile(file.path), old = videos.matchOf(file);
  final films = g.films.where((f) => f.$2 != null).followedBy(g.films);
  final name = g.episode != null ? g.show ?? films.firstOrNull?.$1 : films.firstOrNull?.$1;
  final meta = await pickTitle(context, name ?? file.name);
  if (meta == null || !context.mounted) return;
  // O nome já diz o episódio. Escolher o mesmo título de novo é para corrigir.
  final known = meta.isTv &&
      g.sure &&
      old?.title.id != meta.id &&
      meta.episode(g.season ?? 1, g.episode!) != null;
  final slot = known ? (g.season ?? 1, g.episode!) : await pickEpisode(context, meta);
  if (slot != null) await videos.link(file, meta, slot.$1, slot.$2);
}

/// Temporada e episódio. Para filmes, (0, 0) sem perguntar.
Future<(int, int)?> pickEpisode(BuildContext context, Meta meta) async => !meta.isTv
    ? (0, 0)
    : showModalBottomSheet<(int, int)>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _EpisodePicker(meta),
      );

class _EpisodePicker extends StatelessWidget {
  const _EpisodePicker(this.meta);
  final Meta meta;
  @override
  Widget build(BuildContext context) => ListView(children: [
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(meta.title, style: Theme.of(context).textTheme.titleMedium)),
        for (final s in meta.seasons)
          ExpansionTile(
              title: Text(s.name.isEmpty ? tr('Temporada {0}', [s.number]) : s.name),
              children: [
                for (final e in s.aired(DateTime.now()))
                  ListTile(
                      title: Text('${e.number}. ${e.name}'),
                      onTap: () => Navigator.pop(context, (s.number, e.number))),
              ]),
      ]);
}
