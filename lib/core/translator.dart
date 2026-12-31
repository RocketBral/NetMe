import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

import 'translate_text.dart';

typedef _LoadC = Pointer<Void> Function(Pointer<Uint8>, Int64);
typedef _Load = Pointer<Void> Function(Pointer<Uint8>, int);
typedef _RunC = Int32 Function(Pointer<Void>, Pointer<Int32>, Int32, Pointer<Float>, Int32, Pointer<Int32>, Int32);
typedef _Run = int Function(Pointer<Void>, Pointer<Int32>, int, Pointer<Float>, int, Pointer<Int32>, int);

/// O modelo na memória. Trava quem chama: use em outro isolate.
class Engine {
  Engine(String library, Uint8List model, Uint8List vocabulary) : _pieces = Pieces.parse(vocabulary) {
    final lib = DynamicLibrary.open(library);
    _run = lib.lookupFunction<_RunC, _Run>('nt_translate');
    _free = lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('nt_free');
    final copy = malloc<Uint8>(model.length);
    copy.asTypedList(model.length).setAll(0, model);
    _model = lib.lookupFunction<_LoadC, _Load>('nt_load')(copy, model.length);
    malloc.free(copy);
    if (_model == nullptr) throw StateError('modelo de tradução');
    if (lib.lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>('nt_vocab')(_model) !=
        _pieces.length) {
      close();
      throw StateError('vocabulário de tradução');
    }
    _bias.asTypedList(_pieces.length).setAll(0, _pieces.brazilian());
  }

  static const _room = 512;
  final Pieces _pieces;
  late final _Run _run;
  late final void Function(Pointer<Void>) _free;
  late final Pointer<Void> _model;
  late final Pointer<Float> _bias = malloc<Float>(_pieces.length);
  final _in = malloc<Int32>(_room), _out = malloc<Int32>(_room);

  String cue(String text) => translateCue(text, _sentence);

  String _sentence(String s) {
    final ids = _pieces.encode(s);
    if (ids.length >= _room) return s;
    _in.asTypedList(_room)
      ..setAll(0, ids)
      ..[ids.length] = 0;
    final n = _run(_model, _in, ids.length + 1, _bias, 2, _out, _room);
    return _pieces.decode(_out.asTypedList(n));
  }

  void close() {
    _free(_model);
    [_bias, _in, _out].forEach(malloc.free);
  }
}

/// Traduz falas do inglês para o português no próprio aparelho, fora da tela.
class Translator {
  Translator._(this._isolate, this._port);
  final Isolate _isolate;
  final SendPort _port;
  final _done = <String, String>{};
  final _waiting = <String, Future<String>>{};

  static String get library =>
      Platform.isWindows ? 'netme_translator.dll' : 'libnetme_translator.so';

  static Future<Translator> start() async {
    Future<TransferableTypedData> asset(String name) async {
      final d = await rootBundle.load('assets/translate/$name');
      return TransferableTypedData.fromList([Uint8List.sublistView(d)]);
    }

    final data = (await asset('enpt.model'), await asset('enpt.vocab'));
    final answer = ReceivePort();
    final isolate = await Isolate.spawn(_work, (answer.sendPort, library, data.$1, data.$2),
        onError: answer.sendPort, errorsAreFatal: true);
    final first = await answer.first;
    if (first is! SendPort) {
      isolate.kill();
      throw StateError('$first');
    }
    return Translator._(isolate, first);
  }

  static void _work((SendPort, String, TransferableTypedData, TransferableTypedData) start) {
    Uint8List open(TransferableTypedData d) =>
        gzip.decode(d.materialize().asUint8List()) as Uint8List;
    final engine = Engine(start.$2, open(start.$3), open(start.$4));
    final asks = ReceivePort();
    asks.listen((m) {
      if (m is! (String, SendPort)) {
        engine.close();
        asks.close();
        return;
      }
      String? out;
      try {
        out = engine.cue(m.$1);
      } finally {
        m.$2.send(out);
      }
    });
    start.$1.send(asks.sendPort);
  }

  /// A tradução, se já estiver pronta.
  String? ready(String text) => _done[text];

  /// Na falta de tradução, o próprio texto.
  Future<String> call(String text) async {
    final old = _done[text];
    if (old != null) return old;
    return _waiting[text] ??= () async {
      final answer = ReceivePort();
      _port.send((text, answer.sendPort));
      final out = await answer.first as String? ?? text;
      _waiting.remove(text);
      return _done[text] = out;
    }();
  }

  void close() {
    _port.send(null);
    // Quem ainda espera uma resposta não importa mais.
    unawaited(Future<void>.delayed(const Duration(seconds: 5), _isolate.kill));
  }
}
