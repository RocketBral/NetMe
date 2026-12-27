import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import 'covers.dart';
import 'lang.dart';
import 'store.dart';

class SyncException implements Exception {
  const SyncException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Deriva a chave da conta. O mesmo usuário e senha geram a mesma chave em
/// qualquer aparelho, então não é preciso servidor de login.
Future<String> deriveKey(String user, String password) =>
    compute(_derive, (user.trim().toLowerCase(), password));

Future<String> _derive((String, String) a) async {
  final key = await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 210000, bits: 256)
      .deriveKeyFromPassword(password: a.$2, nonce: utf8.encode('netme:v1:${a.$1}'));
  return base64Encode(await key.extractBytes());
}

/// Cifra e autentica. Só abre quem tem a mesma chave.
class Envelope {
  Envelope(String key64) : _key = SecretKey(base64Decode(key64));
  final SecretKey _key;
  static final _aes = AesGcm.with256bits();

  Future<Uint8List> seal(Object json, String context) async {
    final box = await _aes.encrypt(gzip.encode(utf8.encode(jsonEncode(json))),
        secretKey: _key, aad: utf8.encode(context));
    return box.concatenation();
  }

  Future<Map<String, dynamic>> open(List<int> bytes, String context) async {
    try {
      final box = SecretBox.fromConcatenation(bytes, nonceLength: 12, macLength: 16);
      final clear = await _aes.decrypt(box, secretKey: _key, aad: utf8.encode(context));
      return jsonDecode(utf8.decode(gzip.decode(clear))) as Map<String, dynamic>;
    } on Exception {
      throw SyncException(tr('O outro aparelho usa outro usuário ou senha.'));
    } on ArgumentError {
      throw SyncException(tr('Resposta inválida do outro aparelho.'));
    }
  }
}

class Peer {
  Peer(this.id, this.name, this.host, this.port);
  final String id;
  final String name;
  final String host;
  final int port;
  DateTime lastSeen = DateTime.now();
}

/// Encontra e sincroniza aparelhos da mesma conta na rede local.
class SyncService extends ChangeNotifier {
  SyncService(this.store, {this.covers, this.deviceName = '', this.discoveryPort = 47811});

  final Store store;
  final Covers? covers;
  final String deviceName;
  final int discoveryPort;

  /// Só trafegam dentro do envelope cifrado e nunca vão para o arquivo exportado.
  static const sharedSettings = ['tmdbKey', 'catalogKey'];
  static const maxBody = 64 * 1024 * 1024;
  static const _coverBatch = 20;

  final Map<String, Peer> peers = {};
  final Map<String, DateTime> _attempts = {};
  HttpServer? _server;
  RawDatagramSocket? _udp;
  Timer? _timer;
  Envelope? _envelope;
  Future<void> _queue = Future.value();
  String? message;
  DateTime? lastSync;
  bool busy = false;

  String? get user => store.local('user');
  bool get signedIn => store.local('syncKey') != null;
  int? get port => _server?.port;
  String get deviceId => store.local('deviceId')!;

  Future<void> signIn(String user, String password) async {
    final key = await deriveKey(user, password);
    await stop();
    await store.setLocal('user', user.trim());
    await store.setLocal('syncKey', key);
    await start();
  }

  Future<void> signOut() async {
    await stop();
    await store.setLocal('syncKey', null);
    await store.setLocal('user', null);
    notifyListeners();
  }

  Future<void> start() async {
    final key = store.local('syncKey');
    if (key == null || _server != null) return;
    _envelope = Envelope(key);
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _server!.listen((r) => _serve(r).ignore());
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort,
          reuseAddress: true);
      _udp!
        ..broadcastEnabled = true
        ..listen(_onDatagram, onError: (_) {});
      _timer = Timer.periodic(const Duration(seconds: 20), (_) => announce());
      await announce();
    } on SocketException {
      message = tr('Não consegui abrir a rede local neste aparelho.');
    }
    notifyListeners();
  }

  Future<void> stop() async {
    _timer?.cancel();
    _udp?.close();
    await _server?.close(force: true);
    _timer = null;
    _udp = null;
    _server = null;
    _envelope = null;
    peers.clear();
    _attempts.clear();
  }

  // ---- Descoberta ----

  Future<Uint8List> _hello(bool reply) => _envelope!.seal(
      {'id': deviceId, 'name': deviceName, 'port': _server!.port, 'reply': reply}, 'hello');

  Future<void> announce() async {
    if (_envelope == null || _udp == null) return;
    peers.removeWhere((_, p) => DateTime.now().difference(p.lastSeen) > const Duration(seconds: 70));
    final data = await _hello(false);
    final targets = {'255.255.255.255'};
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          // Alguns roteadores só repassam o broadcast da própria sub-rede.
          targets.add('${a.address.substring(0, a.address.lastIndexOf('.'))}.255');
        }
      }
    } on SocketException {
      // Fica só com o broadcast geral.
    }
    for (final t in targets) {
      try {
        _udp?.send(data, InternetAddress(t), discoveryPort);
      } on SocketException {
        // Interface sem rota: ignora e tenta as outras.
      }
    }
    notifyListeners();
  }

  Future<void> _onDatagram(RawSocketEvent e) async {
    if (e != RawSocketEvent.read) return;
    final d = _udp?.receive();
    if (d == null || _envelope == null) return;
    try {
      final j = await _envelope!.open(d.data, 'hello');
      final id = j['id'] as String;
      if (id == deviceId) return;
      final peer = Peer(id, j['name'] as String, d.address.address, j['port'] as int);
      final isNew = !peers.containsKey(id);
      peers[id] = peer;
      // Responde direto: o firewall do Windows aceita a resposta a um pedido
      // próprio mesmo quando barra conexões novas.
      if (j['reply'] != true) _udp?.send(await _hello(true), d.address, d.port);
      if (isNew) notifyListeners();
      _autoSync(peer);
    } on Exception {
      // Outra conta ou outro programa na mesma porta.
    }
  }

  void _autoSync(Peer p) {
    final last = _attempts[p.id];
    if (last != null && DateTime.now().difference(last) < const Duration(minutes: 1)) return;
    _attempts[p.id] = DateTime.now();
    syncWith(p.host, p.port).then((_) {}, onError: (_) {});
  }

  Future<void> syncAll() async {
    await announce();
    await Future<void>.delayed(const Duration(seconds: 2));
    if (peers.isEmpty) {
      message = tr('Nenhum aparelho encontrado. Abra o NetMe no outro, na mesma rede e conta.');
      notifyListeners();
      return;
    }
    for (final p in peers.values.toList()) {
      _attempts[p.id] = DateTime.now();
      try {
        await syncWith(p.host, p.port);
      } on SyncException {
        // A mensagem já foi registrada.
      }
    }
  }

  // ---- Troca de dados ----

  Map<String, int> _manifest() => {for (final r in store.everything) r.key: r.updated};

  Map<String, String> _settings() => {
        for (final k in sharedSettings)
          if ((store.local(k) ?? '').isNotEmpty) k: store.local(k)!,
      };

  Future<int> _absorb(Map j) async {
    for (final e in (j['settings'] as Map? ?? {}).entries) {
      if (sharedSettings.contains(e.key) && (store.local(e.key as String) ?? '').isEmpty) {
        await store.setLocal(e.key as String, e.value as String);
      }
    }
    return store.merge([for (final r in (j['recs'] as List? ?? [])) Rec.fromJson(r as Map)]);
  }

  // As capas vão em lotes, depois dos registros. Um aparelho com versão
  // antiga não informa as que tem, e então esta parte é pulada.
  List<String> _coverIds() => [
        for (final id in imageIds(store))
          if (covers?.has(id) ?? false) id,
      ];

  Future<Map<String, Object>> _packCovers(Iterable<String> ids) async {
    final known = imageIds(store);
    return {
      for (final id in ids.take(_coverBatch))
        if (known.contains(id) && (covers?.has(id) ?? false))
          id: {
            'at': (await covers!.file(id).lastModified()).millisecondsSinceEpoch,
            'img': base64Encode(await covers!.file(id).readAsBytes()),
          },
    };
  }

  Future<int> _saveCovers(Object? packed) async {
    var saved = 0;
    final known = imageIds(store);
    for (final e in (packed as Map? ?? {}).entries) {
      final id = e.key as String;
      if (covers == null || !known.contains(id) || covers!.has(id)) continue;
      final v = e.value as Map;
      await covers!.save(id, base64Decode(v['img'] as String),
          DateTime.fromMillisecondsSinceEpoch(v['at'] as int));
      saved++;
    }
    return saved;
  }

  Future<int> _swapCovers(Envelope env, String host, int port, Set<String> theirs) async {
    final mine = _coverIds().toSet();
    final get = theirs.difference(mine).intersection(imageIds(store)).toList();
    final give = mine.difference(theirs).toList();
    var moved = 0;
    for (var i = 0; i < get.length; i += _coverBatch) {
      final r = await _post(
          env, host, port, {'getCovers': get.skip(i).take(_coverBatch).toList()});
      moved += await _saveCovers(r['covers']);
    }
    for (var i = 0; i < give.length; i += _coverBatch) {
      final pack = await _packCovers(give.skip(i));
      await _post(env, host, port, {'covers': pack});
      moved += pack.length;
    }
    return moved;
  }

  /// Uma sincronização por vez.
  Future<void> syncWith(String host, int port) {
    final run = _queue.then((_) => _syncWith(host, port));
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _syncWith(String host, int port) async {
    final env = _envelope;
    if (env == null) throw SyncException(tr('Entre na sua conta primeiro.'));
    busy = true;
    notifyListeners();
    try {
      final r1 = await _post(env, host, port, {'manifest': _manifest(), 'settings': _settings()});
      final received = await _absorb(r1);
      final want = (r1['want'] as List).cast<String>().toSet();
      if (want.isNotEmpty) {
        await _post(env, host, port, {
          'recs': [for (final r in store.everything) if (want.contains(r.key)) r.toJson()],
        });
      }
      final theirs = r1['covers'];
      final moved = theirs is List && (covers?.keep() ?? false)
          ? await _swapCovers(env, host, port, theirs.cast<String>().toSet())
          : 0;
      lastSync = DateTime.now();
      message = received == 0 && want.isEmpty && moved == 0
          ? tr('Tudo em dia.')
          : tr('Recebidos {0} e enviados {1} registros. Capas trocadas: {2}.', [received, want.length, moved]);
    } on SyncException catch (e) {
      message = e.message;
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> _post(Envelope env, String host, int port, Map body) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      // O número amarra a resposta a este pedido.
      final nonce = base64UrlEncode(List.generate(16, (_) => Random.secure().nextInt(256)));
      final req = await client.post(host, port, '/sync');
      req.add(await env.seal({...body, 'nonce': nonce}, 'request'));
      final res = await req.close().timeout(const Duration(seconds: 60));
      if (res.statusCode == HttpStatus.forbidden) {
        throw SyncException(tr('O outro aparelho usa outro usuário ou senha.'));
      }
      if (res.statusCode != 200) throw SyncException(tr('O outro aparelho não respondeu bem.'));
      return env.open(await _read(res), 'response:$nonce');
    } on SocketException {
      throw SyncException(tr('Não consegui conectar ao outro aparelho.'));
    } on HttpException {
      throw SyncException(tr('A conexão com o outro aparelho caiu.'));
    } on TimeoutException {
      throw SyncException(tr('O outro aparelho demorou demais.'));
    } finally {
      client.close(force: true);
    }
  }

  static Future<Uint8List> _read(Stream<List<int>> s) async {
    final b = BytesBuilder(copy: false);
    await for (final c in s) {
      b.add(c);
      if (b.length > maxBody) throw SyncException(tr('Dados grandes demais.'));
    }
    return b.takeBytes();
  }

  Future<void> _serve(HttpRequest req) async {
    final res = req.response;
    try {
      final env = _envelope;
      if (env == null || req.method != 'POST' || req.uri.path != '/sync') {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      final j = await env.open(await _read(req), 'request');
      await _absorb(j);
      final out = <String, dynamic>{};
      if (j['manifest'] case final Map theirs) {
        final mine = _manifest();
        out['recs'] = [
          for (final r in store.everything)
            if ((theirs[r.key] as int? ?? -1) < r.updated) r.toJson(),
        ];
        out['want'] = [
          for (final e in theirs.entries)
            if ((mine[e.key] ?? -1) < (e.value as int)) e.key,
        ];
        out['settings'] = _settings();
        // Sem guardar capas, não informa nada, para não receber nenhuma.
        if (covers?.keep() ?? false) out['covers'] = _coverIds();
      }
      if (j['getCovers'] case final List ids) out['covers'] = await _packCovers(ids.cast());
      if (j['covers'] != null) await _saveCovers(j['covers']);
      lastSync = DateTime.now();
      res.add(await env.seal(out, 'response:${j['nonce']}'));
      notifyListeners();
    } on SyncException {
      res.statusCode = HttpStatus.forbidden;
    } on Object {
      res.statusCode = HttpStatus.badRequest;
    } finally {
      await res.close();
    }
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

Future<List<String>> localAddresses() async => [
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
        for (final a in i.addresses) a.address,
    ];
