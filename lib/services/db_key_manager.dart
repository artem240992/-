import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Управление ключом шифрования локальной БД.
///
/// Ключ — 32 случайных байта (base64) — генерируется при первом
/// открытии зашифрованной БД и хранится в flutter_secure_storage.
/// При удалении приложения ключ тоже удаляется — без него БД
/// не прочитать, что и требуется.
class DbKeyManager {
  DbKeyManager._();

  static const _keyName = 'db_encryption_key';

  static final _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  static Future<String?> read() async {
    final s = await _storage.read(key: _keyName);
    if (s == null || s.isEmpty) return null;
    return s;
  }

  static Future<String> getOrCreate() async {
    final existing = await read();
    if (existing != null) return existing;

    final rnd = Random.secure();
    final bytes = List<int>.generate(32, (_) => rnd.nextInt(256));
    final key = base64.encode(bytes);
    await _storage.write(key: _keyName, value: key);
    return key;
  }

  static Future<void> clear() => _storage.delete(key: _keyName);
}
