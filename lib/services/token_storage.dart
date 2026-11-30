import 'package:shared_preferences/shared_preferences.dart';

/// Хранение OAuth-токена Яндекс.Диска, вставленного вручную в настройках.
class TokenStorage {
  static const _key = 'yandex_oauth_token';

  /// Токен для выгрузки на Диск. null — токен не задан.
  static Future<String?> getToken() => read();

  static Future<void> save(String token) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_key, token.trim());
  }

  /// Старый интерфейс: сохранение токена из экрана авторизации Яндекса.
  static Future<void> saveToken(String token) => save(token);

  static Future<String?> read() async {
    final sp = await SharedPreferences.getInstance();
    final t = sp.getString(_key);
    return (t == null || t.trim().isEmpty) ? null : t.trim();
  }

  /// Проверка наличия токена без его чтения.
  static Future<bool> hasToken() async => await read() != null;

  static Future<void> clear() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_key);
  }
}
