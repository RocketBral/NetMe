import 'dart:io';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'models.dart';
import 'store.dart';
import 'tmdb.dart';

/// Tudo que tem imagem para guardar: capas dos títulos salvos e logos.
Set<String> imageIds(Store store) {
  final ids = <String>{};
  for (final r in store.all('entry')) {
    final id = bareId(r.id);
    if (!ids.add(id)) continue;
    final logos = store.get('meta', id)?.data['logos'] as Map?;
    ids.addAll([for (final p in logos?.values ?? const []) Covers.logoId(p as String)]);
  }
  return ids;
}

/// Quanto uma pasta ocupa, em bytes.
int folderSize(String path) {
  final dir = Directory(path);
  if (!dir.existsSync()) return 0;
  return dir.listSync(recursive: true).whereType<File>().fold(0, (n, f) {
    try {
      return n + f.lengthSync();
    } on FileSystemException {
      return n; // acabou de ser trocado por outro
    }
  });
}

/// Capas gravadas no aparelho, para funcionar sem internet.
/// Avisa quem estiver ouvindo quando chega uma nova.
class Covers extends ChangeNotifier {
  Covers(this.dir, {http.Client? client}) : _client = client ?? http.Client();
  final Directory dir;
  final http.Client _client;
  final Set<String> _busy = {};

  /// Desligado, nada é gravado: as imagens só aparecem com internet.
  bool Function() keep = () => true;

  static const maxAge = Duration(days: 150);
  static const maxBytes = 5 * 1024 * 1024;

  /// O id pode vir de um backup ou de outro aparelho: só letras e números
  /// entram no nome, para nunca apontar para fora da pasta.
  File file(String titleId) =>
      File(p.join(dir.path, '${titleId.replaceAll(RegExp('[^a-zA-Z0-9]'), '_')}.jpg'));

  bool has(String titleId) => file(titleId).existsSync();

  bool _fresh(File f) =>
      f.existsSync() && DateTime.now().difference(f.lastModifiedSync()) < maxAge;

  /// Capa e logos dos serviços. Falso só quando a rede falhou.
  Future<bool> ensure(Meta meta) async {
    if (!keep()) return true;
    if (meta.poster case final String path) {
      if (!await _fetch(meta.id, Tmdb.image(path))) return false;
    }
    for (final path in {...?meta.logos?.values}) {
      if (!await _fetch(logoId(path), Tmdb.image(path, size: 'w154'))) return false;
    }
    return true;
  }

  static String logoId(String path) => 'logo:$path';

  Future<bool> _fetch(String id, String url) async {
    if (_fresh(file(id)) || !_busy.add(id)) return true;
    try {
      final r = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (r.statusCode == 200) await save(id, r.bodyBytes, DateTime.now());
      return true;
    } on Exception {
      return false;
    } finally {
      _busy.remove(id);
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
    if (!keep() || bytes.isEmpty || bytes.length > maxBytes) return;
    final f = file(titleId);
    await dir.create(recursive: true);
    // Grava à parte e renomeia, para nunca deixar uma capa pela metade.
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.setLastModified(at.isAfter(DateTime.now()) ? DateTime.now() : at);
    await tmp.rename(f.path);
    notifyListeners();
  }

  int get size => folderSize(dir.path);

  Future<void> clear() async {
    if (await dir.exists()) await dir.delete(recursive: true);
    notifyListeners();
  }

  Future<void> remove(Meta meta) async {
    final f = file(meta.id);
    if (await f.exists()) await f.delete();
  }
}
