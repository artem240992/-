import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Хэширование паролей: итеративное перемешивание SHA-256 со случайной
/// солью. Формат хранения: "salt:hash" — salt и hash в hex по 32 байта.
/// По хэшу нельзя восстановить пароль и залогиниться под студентом.
class PasswordHasher {
  static const _iterations = 10000;

  /// Похоже ли значение на уже захэшированный пароль ("salt:hash").
  /// Используется для одноразовой миграции и для проверки файлов,
  /// пришедших из синхронизации со старых версий приложения.
  static bool isHashed(String stored) {
    final parts = stored.split(':');
    if (parts.length != 2) return false;
    return parts[0].length == 64 &&
        parts[1].length == 64 &&
        _isHex(parts[0]) &&
        _isHex(parts[1]);
  }

  static String hash(String password) {
    final salt = _randomSalt();
    return '$salt:${_derive(password, salt)}';
  }

  static bool verify(String password, String stored) {
    final parts = stored.split(':');
    if (parts.length != 2) return false;
    return _constantTimeEquals(_derive(password, parts[0]), parts[1]);
  }

  static String _derive(String password, String saltHex) {
    // Итеративное перемешивание: 10000 проходов SHA-256.
    var bytes = Uint8List.fromList(utf8.encode('$saltHex:$password'));
    for (var i = 0; i < _iterations; i++) {
      bytes = Uint8List.fromList(sha256.convert(bytes).bytes);
    }
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static String _randomSalt() {
    final rnd = Random.secure();
    return List.generate(32, (_) => rnd.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  static bool _isHex(String s) => s.codeUnits.every((c) =>
  (c >= 0x30 && c <= 0x39) || // 0-9
      (c >= 0x41 && c <= 0x46) || // A-F
      (c >= 0x61 && c <= 0x66)); // a-f

  /// Сравнение за постоянное время, чтобы не подсказывать таймингом,
  /// сколько символов совпало.
  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
