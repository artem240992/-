import 'dart:convert';
import 'package:crypto/crypto.dart';

/// HMAC-SHA256 для проверки подписи JSON-файлов, приходящих из 1С.
/// Подпись — hex-строка (64 символа), лежит в файле `<name>.sig`.
class HmacVerifier {
  HmacVerifier._();

  /// Считает HMAC-SHA256 от [content] с ключом [secret].
  /// Возвращает hex-строку (lowercase).
  static String sign(String content, String secret) {
    final hmac = Hmac(sha256, utf8.encode(secret));
    return hmac.convert(utf8.encode(content)).toString();
  }

  /// Проверяет подпись. Constant-time сравнение.
  static bool verify({
    required String content,
    required String signatureHex,
    required String secret,
  }) {
    if (secret.isEmpty) return false;
    final expected = sign(content, secret);
    final a = expected.toLowerCase().trim();
    final b = signatureHex.toLowerCase().trim();
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
