import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import 'library.dart';
import 'store.dart';

/// Arquivo .netme: um zip com os dados em JSON e as capas.
/// Senha, conta e chaves de API ficam de fora.
class Backup {
  static const version = 1;

  static Future<Uint8List> export(Library lib) async {
    final zip = Archive();
    zip.addFile(ArchiveFile.string(
        'netme.json',
        jsonEncode({
          'app': 'netme',
          'version': version,
          'exportedAt': DateTime.now().toIso8601String(),
          'records': [for (final r in lib.store.everything) r.toJson()],
        })));
    for (final t in lib.titles) {
      final f = lib.covers.file(t.id);
      if (await f.exists()) {
        zip.addFile(ArchiveFile.bytes('covers/${p.basename(f.path)}', await f.readAsBytes()));
      }
    }
    return ZipEncoder().encodeBytes(zip);
  }

  /// Junta com o que já existe; em conflito, vale a edição mais recente.
  static Future<int> import(Library lib, Uint8List bytes) async {
    final List<Rec> recs;
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(bytes);
      final j = jsonDecode(utf8.decode(zip.findFile('netme.json')!.content)) as Map;
      if (j['app'] != 'netme' || (j['version'] as int) > version) throw const FormatException();
      recs = [for (final r in j['records'] as List) Rec.fromJson(r as Map)];
    } on Object {
      throw const FormatException('Este arquivo não é um backup do NetMe válido.');
    }
    final changed = await lib.store.merge(recs);
    await lib.covers.dir.create(recursive: true);
    for (final t in lib.titles) {
      final dest = lib.covers.file(t.id);
      final src = zip.findFile('covers/${p.basename(dest.path)}');
      if (src != null && !await dest.exists()) await dest.writeAsBytes(src.content);
    }
    return changed;
  }
}
