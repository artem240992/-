import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Хранение OAuth-токена Яндекс.Диска в защищённом хранилище платформы
/// (iOS Keychain, Android EncryptedSharedPreferences, Windows DPAPI).
/// В SharedPreferences токен больше не хранится: при первом чтении
/// старое значение, если есть, переносится в secure storage и из
/// SharedPreferences удаляется — пользователю не придётся заново
/// проходить авторизацию.
class TokenStorage {
  static const _key = 'yandex_oauth_token';

  /// Ключ в SharedPreferences, где токен хранился до перехода
  /// на защищённое хранилище. Нужен только для одноразовой миграции.
  static const _legacyKey = 'yandex_oauth_token';

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  /// Токен для выгрузки на Диск. null — токен не задан.
  static Future<String?> getToken() => read();

  static Future<void> save(String token) async {
    final t = token.trim();
    if (t.isEmpty) return;
    await _storage.write(key: _key, value: t);
    // На всякий случай убираем след из старого хранилища, если вдруг
    // токен туда попал между миграциями.
    await _removeLegacy();
  }

  /// Старый интерфейс: сохранение токена из экрана авторизации Яндекса.
  static Future<void> saveToken(String token) => save(token);

  static Future<String?> read() async {
    // 1. Читаем из защищённого хранилища.
    final t = await _storage.read(key: _key);
    if (t != null && t.trim().isNotEmpty) return t.trim();

    // 2. Токена в secure storage нет — проверяем старое место.
    //    Если там он есть, переносим в защищённое хранилище и удаляем
    //    из SharedPreferences (миграция без повторной авторизации).
    final migrated = await _migrateLegacy();
    return migrated;
  }

  /// Переносит токен из SharedPreferences в защищённое хранилище.
  /// Возвращает перенесённый токен или null, если в старом месте его нет.
  static Future<String?> _migrateLegacy() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final old = sp.getString(_legacyKey);
      if (old == null || old.trim().isEmpty) return null;
      final t = old.trim();
      await _storage.write(key: _key, value: t);
      await sp.remove(_legacyKey);
      return t;
    } catch (_) {
      // Сбой миграции не должен ломать работу: токен можно задать заново.
      return null;
    }
  }

  /// Убирает токен из старого хранилища, если он там остался.
  static Future<void> _removeLegacy() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.remove(_legacyKey);
    } catch (_) {}
  }

  /// Проверка наличия токена без его чтения.
  static Future<bool> hasToken() async {
    final t = await read();
    return t != null;
  }

  static Future<void> clear() async {
    await _storage.delete(key: _key);
    await _removeLegacy();
  }
}