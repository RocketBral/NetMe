import 'dart:io';

import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

import 'lang.dart';

/// Digital ou rosto no Android; Windows Hello no PC.
class Biometrics {
  static final _auth = LocalAuthentication();
  static String get name => Platform.isWindows ? 'Windows Hello' : tr('biometria');

  static Future<bool> available() async {
    try {
      if (Platform.isWindows) return await _auth.isDeviceSupported();
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } on Exception {
      return false;
    }
  }

  /// Falso também quando a pessoa cancela: aí vale o PIN ou a senha.
  static Future<bool> ask(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        // No Android, o PIN do aparelho não pode servir de atalho.
        biometricOnly: Platform.isAndroid,
        authMessages: [
          AndroidAuthMessages(
              signInTitle: 'NetMe', signInHint: '', cancelButton: tr('Usar PIN ou senha')),
        ],
      );
    } on Exception {
      return false;
    }
  }
}
