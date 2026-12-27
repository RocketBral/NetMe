import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show compute;

import 'lang.dart';
import 'store.dart';
import 'sync.dart';

Future<String> _hash((String, String) a) async {
  final key = await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 100000, bits: 256)
      .deriveKeyFromPassword(password: a.$1, nonce: base64Decode(a.$2));
  return base64Encode(await key.extractBytes());
}

bool constantTimeEquals(String a, String b) {
  if (a.length != b.length) return false;
  var d = 0;
  for (var i = 0; i < a.length; i++) {
    d |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return d == 0;
}

/// PIN ou senha de um perfil, ou a senha dos títulos ocultos.
/// Só o resumo é guardado. Vai para os seus aparelhos, nunca para o backup.
class Lock {
  const Lock(this.salt, this.hash, {this.pin = false});
  final String salt;
  final String hash;
  final bool pin;

  factory Lock.fromJson(Map j) => Lock(j['salt'] as String, j['hash'] as String,
      pin: j['pin'] == true);
  Map<String, dynamic> toJson() => {'salt': salt, 'hash': hash, 'pin': pin};
}

class LockException implements Exception {
  const LockException(this.message);
  final String message;
  @override
  String toString() => message;
}

class Locks {
  Locks(this.store);
  final Store store;

  static String vault(String profile) => 'oculto|$profile';

  Lock? get(String id) => switch (store.get('lock', id)) {
        final Rec r => Lock.fromJson(r.data),
        _ => null,
      };

  Future<bool> _matches(Lock l, String secret) async =>
      constantTimeEquals(await compute(_hash, (secret, l.salt)), l.hash);

  /// Cinco erros seguidos travam por 30 segundos, e a espera dobra a cada novo erro.
  Future<bool> verify(String id, String secret) async {
    final l = get(id);
    if (l == null) return true;
    final saved = (store.local('tries:$id') ?? '0:0').split(':').map(int.parse).toList();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now < saved[1]) {
      final s = ((saved[1] - now) / 1000).ceil();
      throw LockException(tr('Muitas tentativas. Espere {0}.', [s < 60 ? '$s s' : '${(s / 60).ceil()} min']));
    }
    if (await _matches(l, secret)) {
      await store.setLocal('tries:$id', null);
      return true;
    }
    final n = saved[0] + 1;
    final wait = n < 5 ? 0 : 30000 * (1 << min(n - 5, 5));
    await store.setLocal('tries:$id', '$n:${wait == 0 ? 0 : now + wait}');
    return false;
  }

  /// A senha dos ocultos precisa ser diferente do PIN do perfil e da senha da conta.
  Future<void> set(String id, String secret, {required bool pin, required bool bio}) async {
    final isVault = id.startsWith('oculto|');
    final other = get(isVault ? id.substring(7) : vault(id));
    if (other != null && await _matches(other, secret)) {
      throw LockException(isVault
          ? tr('Use um PIN ou senha diferente do seu perfil.')
          : tr('Use algo diferente do cadeado dos títulos ocultos.'));
    }
    if (isVault && await isAccountPassword(secret)) {
      throw LockException(tr('Use algo diferente da senha da conta de sincronização.'));
    }
    final rnd = Random.secure();
    final salt = base64Encode(List.generate(16, (_) => rnd.nextInt(256)));
    await store.put('lock', id,
        Lock(salt, await compute(_hash, (secret, salt)), pin: pin).toJson());
    await store.setLocal('tries:$id', null);
    await setBio(id, bio);
  }

  /// A biometria é de cada aparelho: ligar no celular não libera o PC.
  bool bio(String id) => store.local('bio:$id') == '1';
  Future<void> setBio(String id, bool on) => store.setLocal('bio:$id', on ? '1' : null);

  Future<void> remove(String id) async {
    await store.remove('lock', [id]);
    await setBio(id, false);
    await store.setLocal('tries:$id', null);
  }

  Future<bool> isAccountPassword(String secret) async {
    final user = store.local('user'), key = store.local('syncKey');
    return user != null && key != null && await deriveKey(user, secret) == key;
  }
}
