import 'dart:io';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'models.dart';
import 'tmdb.dart';

/// Capas gravadas no aparelho, para funcionar sem internet.
/// Avisa quem estiver ouvindo quando chega uma nova.
class Covers extends ChangeNotifier {
  Covers(this.dir, {http.Client? client}) : _client = client ?? http.Client();
  final Directory dir;
  final http.Client _client;
  final Set<String> _busy = {};

  static const maxAge = Duration(days: 150);
  static const maxBytes = 5 * 1024 * 1024;

  /// O id pode vir de um backup ou de outro aparelho: só letras e números
  /// entram no nome, para nunca apontar para fora da pasta.
  File file(String titleId) =>
      File(p.join(dir.path, '${titleId.replaceAll(RegExp('[^a-zA-Z0-9]'), '_')}.jpg'));

  bool has(String titleId) => file(titleId).existsSync();

  bool _fresh(File f) =>
      f.existsSync() && DateTime.now().difference(f.lastModifiedSync()) < maxAge;

  /// Falso só quando a rede falhou e vale tentar de novo mais tarde.
  Future<bool> ensure(Meta meta) async {
    if (meta.poster == null || _fresh(file(meta.id)) || !_busy.add(meta.id)) return true;
    try {
      final r = await _client
          .get(Uri.parse(Tmdb.image(meta.poster!)))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode == 200) await save(meta.id, r.bodyBytes, DateTime.now());
      return true;
    } on Exception {
      return false;
    } finally {
      _busy.remove(meta.id);
    }
  }

  /// Baixa as que faltam ou venceram. Para na primeira falha de rede.
  Future<void> ensureAll(Iterable<Meta> metas) async {
    for (final m in metas.toList()) {
      if (!await ensure(m)) return;
    }
  }

  /// [at] é quando ela saiu do TMDB. Vai junto entre aparelhos, para a
  /// renovação contar a idade real.
  Future<void> save(String titleId, List<int> bytes, DateTime at) async {
    if (bytes.isEmpty || bytes.length > maxBytes) return;
    final f = file(titleId);
    await dir.create(recursive: true);
    // Grava à parte e renomeia, para nunca deixar uma capa pela metade.
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.setLastModified(at.isAfter(DateTime.now()) ? DateTime.now() : at);
    await tmp.rename(f.path);
    notifyListeners();
  }

  Future<void> remove(Meta meta) async {
    final f = file(meta.id);
    if (await f.exists()) await f.delete();
  }
}
