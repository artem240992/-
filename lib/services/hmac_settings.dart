import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Хранение HMAC-секрета и флага «требовать подписи».
/// Секрет и флаг — в flutter_secure_storage.
class HmacSettings {
  HmacSettings._();

  static const _secretKey = 'hmac_secret';
  static const _enforceKey = 'hmac_enforce';

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  static Future<String?> getSecret() async {
    try {
      final s = await _storage.read(key: _secretKey);
      if (s == null || s.trim().isEmpty) return null;
      return s.trim();
    } catch (e) {
      // MissingPluginException в тестах, KeychainError на iOS и т. п.
      // Трактуем как «секрет не настроен» — синхронизация продолжится
      // в обычном режиме (если HMAC не enforced).
      debugPrint('HmacSettings.getSecret: $e');
      return null;
    }
  }

  static Future<void> saveSecret(String secret) async {
    await _storage.write(key: _secretKey, value: secret.trim());
  }

  static Future<void> clearSecret() async {
    try {
      await _storage.delete(key: _secretKey);
    } catch (e) {
      debugPrint('HmacSettings.clearSecret: $e');
    }
  }

  static Future<bool> isEnforced() async {
    try {
      final s = await _storage.read(key: _enforceKey);
      return s == 'true';
    } catch (e) {
      debugPrint('HmacSettings.isEnforced: $e');
      return false;
    }
  }

  static Future<void> setEnforced(bool value) async {
    try {
      await _storage.write(key: _enforceKey, value: value ? 'true' : 'false');
    } catch (e) {
      debugPrint('HmacSettings.setEnforced: $e');
    }
  }
}
