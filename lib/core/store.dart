import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart' as sqf;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

/// Um registro sincronizável. Em conflito, vale a edição mais recente.
class Rec {
  const Rec(this.kind, this.id, this.updated, this.data, {this.deleted = false});
  final String kind;
  final String id;
  final int updated;
  final bool deleted;
  final Map<String, dynamic> data;

  String get key => '$kind/$id';

  /// Desempate fixo, para os dois aparelhos escolherem o mesmo lado.
  bool beats(Rec? o) {
    if (o == null || updated != o.updated) return o == null || updated > o.updated;
    if (deleted != o.deleted) return deleted;
    return jsonEncode(data).compareTo(jsonEncode(o.data)) > 0;
  }

  factory Rec.fromJson(Map j) => Rec(
        j['k'] as String,
        j['i'] as String,
        j['u'] as int,
        (j['v'] as Map? ?? {}).cast<String, dynamic>(),
        deleted: j['d'] == true,
      );
  Map<String, dynamic> toJson() =>
      {'k': kind, 'i': id, 'u': updated, 'v': data, if (deleted) 'd': true};
}

/// Banco local. Mantém tudo em memória e grava cada mudança no SQLite.
class Store extends ChangeNotifier {
  Store._(this._db);
  final Database _db;
  final Map<String, Rec> _recs = {};
  final Map<String, String> _local = {};
  int _maxStamp = 0;

  static const kinds = {'meta', 'entry', 'rating', 'watch', 'detect', 'event'};

  static Future<Store> open(String path) async {
    final factory = Platform.isAndroid ? sqf.databaseFactory : databaseFactoryFfi;
    if (!Platform.isAndroid) sqfliteFfiInit();
    // Conexão própria: a tarefa em segundo plano do Android não fecha a da tela.
    final db = await factory.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 1,
          singleInstance: false,
          onConfigure: (db) => db.rawQuery('PRAGMA busy_timeout = 5000'),
          onCreate: (db, _) async {
            await db.execute('CREATE TABLE records(kind TEXT, id TEXT, updated INTEGER, '
                'deleted INTEGER, data TEXT, PRIMARY KEY(kind, id))');
            await db.execute('CREATE TABLE local(key TEXT PRIMARY KEY, value TEXT)');
          },
        ));
    final s = Store._(db);
    await s.reload();
    if (s.local('deviceId') == null) await s.setLocal('deviceId', const Uuid().v4());
    return s;
  }

  Future<void> reload() async {
    final rows = await _db.query('records');
    final locals = await _db.query('local');
    for (final r in rows) {
      final rec = Rec(r['kind'] as String, r['id'] as String, r['updated'] as int,
          (jsonDecode(r['data'] as String) as Map).cast<String, dynamic>(),
          deleted: r['deleted'] == 1);
      if (rec.beats(_recs[rec.key])) _recs[rec.key] = rec;
      _maxStamp = max(_maxStamp, rec.updated);
    }
    for (final r in locals) {
      _local[r['key'] as String] = r['value'] as String;
    }
    notifyListeners();
  }

  Future<void> close() => _db.close();

  // Ajustes só deste aparelho. Nunca entram no arquivo exportado.
  String? local(String key) => _local[key];
  Future<void> setLocal(String key, String? value) async {
    if (value == null) {
      _local.remove(key);
      await _db.delete('local', where: 'key = ?', whereArgs: [key]);
    } else {
      _local[key] = value;
      await _db.insert('local', {'key': key, 'value': value},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    notifyListeners();
  }

  Iterable<Rec> all(String kind) => _recs.values.where((r) => r.kind == kind && !r.deleted);
  Iterable<Rec> get everything => _recs.values;
  Rec? get(String kind, String id) {
    final r = _recs['$kind/$id'];
    return r == null || r.deleted ? null : r;
  }

  /// Sempre cresce, mesmo que o relógio do aparelho volte.
  int _stamp() => _maxStamp = max(DateTime.now().millisecondsSinceEpoch, _maxStamp + 1);

  Future<void> put(String kind, String id, Map<String, dynamic> data) =>
      _write([Rec(kind, id, _stamp(), data)]);

  Future<void> putAll(String kind, Map<String, Map<String, dynamic>> items) =>
      _write([for (final e in items.entries) Rec(kind, e.key, _stamp(), e.value)]);

  Future<void> remove(String kind, Iterable<String> ids) =>
      _write([for (final id in ids) Rec(kind, id, _stamp(), const {}, deleted: true)]);

  /// Junta registros de outro aparelho ou arquivo. Devolve quantos mudaram.
  Future<int> merge(Iterable<Rec> incoming) async {
    final wins = [
      for (final r in incoming)
        if (kinds.contains(r.kind) && r.beats(_recs[r.key])) r,
    ];
    if (wins.isNotEmpty) await _write(wins);
    return wins.length;
  }

  Future<void> _write(List<Rec> recs) async {
    if (recs.isEmpty) return;
    for (final r in recs) {
      _recs[r.key] = r;
      _maxStamp = max(_maxStamp, r.updated);
    }
    notifyListeners();
    final batch = _db.batch();
    for (final r in recs) {
      batch.insert(
          'records',
          {
            'kind': r.kind,
            'id': r.id,
            'updated': r.updated,
            'deleted': r.deleted ? 1 : 0,
            'data': jsonEncode(r.data),
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }
}
