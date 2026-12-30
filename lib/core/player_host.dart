import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'decode_text.dart';
import 'lang.dart';
import 'store.dart';

/// O motor usa o prefixo de caminhos longos do Windows: "\\?\D:\Filmes\a.mkv".
String plainPath(String path) => path.startsWith(r'\\?\UNC\')
    ? r'\\' + path.substring(8)
    : path.startsWith(r'\\?\')
        ? path.substring(4)
        : path;

/// O que o reprodutor precisa do sistema: arquivos, som e tela.
abstract class PlayerHost {
  static final PlayerHost instance = Platform.isAndroid ? _Android() : _Windows();

  static const _channel = MethodChannel('netme/player');

  /// Mouse, teclado e janela, no lugar de gestos e tela girada.
  static final desktop = Platform.isWindows;

  Future<bool> hasFiles();
  Future<void> askFiles();

  /// Onde procurar vídeos.
  Future<List<String>> roots(Store store);

  /// Uma legenda, com os acentos certos.
  Future<String> readText(String path);

  /// Grava uma miniatura e devolve a duração em milissegundos.
  Future<int> preview(String from, String to) async =>
      await _channel.invokeMethod<int>('preview', {'from': from, 'to': to}) ?? 0;

  /// Prepara as fontes do estilo original das legendas.
  Future<void> fonts(String dir);
  String get subtitleFont;

  /// Pasta de arquivos temporários do NetMe.
  Future<String> cache(String name);

  Future<void> savePicture(Uint8List bytes, String name);

  /// Brilho da tela ou volume do aparelho, de 0 a 1. Só no Android.
  Future<double> level({required bool volume, double? set}) async =>
      await _channel.invokeMethod<double>(volume ? 'volume' : 'brightness', {'set': ?set}) ?? 0;

  /// Tela acesa e, no Android, a vez no áudio.
  void playing(bool on) => _channel.invokeMethod<void>('playing', on);
  void close() => _channel.invokeMethod<void>('close');

  /// Um toque leve, ou dois rápidos com [twice]. No computador não há o que vibrar.
  void vibrate({bool twice = false}) {}

  /// Ligação, outro app tocando ou fone desconectado.
  void onPause(Future<void> Function()? pause) => _channel.setMethodCallHandler(pause == null
      ? null
      : (call) async {
          if (call.method == 'pause') await pause();
        });
}

class _Android extends PlayerHost {
  static const _channel = PlayerHost._channel;

  @override
  Future<bool> hasFiles() async => await _channel.invokeMethod<bool>('hasFiles') == true;
  @override
  Future<void> askFiles() => _channel.invokeMethod('askFiles');
  @override
  Future<List<String>> roots(Store store) async =>
      (await _channel.invokeListMethod<String>('roots'))!;
  @override
  Future<String> readText(String path) async =>
      await _channel.invokeMethod<String>('readText', path) ?? '';
  @override
  Future<void> fonts(String dir) => _channel.invokeMethod<String>('fonts', dir);
  @override
  void vibrate({bool twice = false}) => _channel.invokeMethod<void>('vibrate', twice);
  @override
  String get subtitleFont => 'Roboto';
  @override
  Future<String> cache(String name) async => p.join((await getTemporaryDirectory()).path, name);
  @override
  Future<void> savePicture(Uint8List bytes, String name) =>
      _channel.invokeMethod('savePicture', {'bytes': bytes, 'name': name});
}

class _Windows extends PlayerHost {
  static const _channel = PlayerHost._channel;

  Future<String> _folder(String name) async =>
      await _channel.invokeMethod<String>('folder', name) ?? '';

  @override
  Future<bool> hasFiles() async => true;
  @override
  Future<void> askFiles() async {}

  @override
  Future<List<String>> roots(Store store) async {
    if (store.local('videoRoots') case final String raw) {
      return (jsonDecode(raw) as List).cast<String>();
    }
    return [
      for (final n in ['videos', 'downloads'])
        if (await _folder(n) case final String f when f.isNotEmpty) f,
    ];
  }

  @override
  Future<String> readText(String path) async {
    final f = File(path);
    if (await f.length() > 20000000) {
      throw PlatformException(code: 'player', message: tr('Arquivo grande demais para uma legenda.'));
    }
    return decodeText(await f.readAsBytes());
  }

  // O motor já usa as fontes instaladas no Windows.
  @override
  Future<void> fonts(String dir) async {}
  @override
  String get subtitleFont => 'Segoe UI';

  @override
  Future<String> cache(String name) async =>
      p.join((await getApplicationCacheDirectory()).path, name);

  @override
  Future<void> savePicture(Uint8List bytes, String name) async {
    final pictures = await _folder('pictures');
    try {
      final dir = await Directory(p.join(pictures, 'NetMe')).create(recursive: true);
      await File(p.join(dir.path, name)).writeAsBytes(bytes);
    } on FileSystemException {
      throw PlatformException(code: 'player', message: tr('O Windows não deixou salvar a imagem.'));
    }
  }
}
