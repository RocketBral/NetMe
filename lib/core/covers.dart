import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'models.dart';
import 'tmdb.dart';

/// Capas gravadas no aparelho, para funcionar sem internet.
class Covers {
  Covers(this.dir, {http.Client? client}) : _client = client ?? http.Client();
  final Directory dir;
  final http.Client _client;

  static const maxAge = Duration(days: 150);

  File file(String titleId) => File(p.join(dir.path, '${titleId.replaceAll(':', '_')}.jpg'));

  Future<void> ensure(Meta meta) async {
    if (meta.poster == null) return;
    final f = file(meta.id);
    if (await f.exists() &&
        DateTime.now().difference(await f.lastModified()) < maxAge) {
      return;
    }
    try {
      final r = await _client
          .get(Uri.parse(Tmdb.image(meta.poster!)))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return;
      await dir.create(recursive: true);
      // Grava à parte e renomeia, para nunca deixar uma capa pela metade.
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsBytes(r.bodyBytes, flush: true);
      await tmp.rename(f.path);
    } on Exception {
      // Sem rede: a próxima atualização tenta de novo.
    }
  }

  Future<void> remove(Meta meta) async {
    final f = file(meta.id);
    if (await f.exists()) await f.delete();
  }
}
