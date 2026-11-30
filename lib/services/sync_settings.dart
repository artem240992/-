import 'package:shared_preferences/shared_preferences.dart';

/// Хранит ссылку на опубликованную папку Яндекс.Диска с данными.
///
/// По умолчанию ссылки нет: getUrl() возвращает null, пока
/// пользователь (админ) не задаст ссылку в настройках или не введёт
/// код доступа.
///
/// Пользовательская ссылка хранится «как есть»: это может быть и обычная
/// ссылка https://disk.yandex.ru/d/... (админский сценарий без кодов),
/// и зашифрованный код — PublicSyncService._decodeLink различает их сам.
class SyncSettings {
  static const _key = 'sync_public_url';

  /// Сохранённая пользователем ссылка. null — ссылка не задана.
  static Future<String?> getUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final url = prefs.getString(_key);
    if (url == null || url.isEmpty) return null;
    return url;
  }

  /// Задаёт пользовательскую ссылку. Пустая строка (после обрезки) —
  /// то же самое, что clearUrl: ссылка сбрасывается в null.
  static Future<void> saveUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      await prefs.remove(_key);
    } else {
      await prefs.setString(_key, trimmed);
    }
  }

  static Future<void> clearUrl() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
