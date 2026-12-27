import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import 'covers.dart';
import 'lang.dart';
import 'library.dart';
import 'store.dart';

/// Arquivo .netme: um zip com os dados em JSON e as capas.
/// Senhas, PINs, conta e chaves de API ficam de fora. Os títulos ocultos vão
/// junto e continuam marcados como ocultos.
class Backup {
  static const version = 1;

  static Future<Uint8List> export(Library lib) async {
    await lib.ensureCovers(); // sem internet, segue com as que já tem
    final zip = Archive();
    zip.addFile(ArchiveFile.string(
        'netme.json',
        jsonEncode({
          'app': 'netme',
          'version': version,
          'exportedAt': DateTime.now().toIso8601String(),
          'records': [for (final r in lib.store.everything) if (r.kind != 'lock') r.toJson()],
          'coverDates': {
            for (final id in imageIds(lib.store))
              if (lib.covers.has(id))
                id: lib.covers.file(id).lastModifiedSync().millisecondsSinceEpoch,
          },
        })));
    for (final id in imageIds(lib.store)) {
      final f = lib.covers.file(id);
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
    final Map dates;
    try {
      zip = ZipDecoder().decodeBytes(bytes);
      final j = jsonDecode(utf8.decode(zip.findFile('netme.json')!.content)) as Map;
      if (j['app'] != 'netme' || (j['version'] as int) > version) throw const FormatException();
      dates = j['coverDates'] as Map? ?? {};
      recs = [for (final r in j['records'] as List) Rec.fromJson(r as Map)]
        ..removeWhere((r) => r.kind == 'lock');
    } on Object {
      throw FormatException(tr('Este arquivo não é um backup do NetMe válido.'));
    }
    final changed = await lib.store.merge(recs);
    for (final id in imageIds(lib.store)) {
      if (lib.covers.has(id)) continue;
      final src = zip.findFile('covers/${p.basename(lib.covers.file(id).path)}');
      if (src == null) continue;
      final at = dates[id];
      await lib.covers.save(id, src.content,
          at is int ? DateTime.fromMillisecondsSinceEpoch(at) : DateTime.now());
    }
    return changed;
  }
}
