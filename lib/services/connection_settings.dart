import 'package:shared_preferences/shared_preferences.dart';

/// Настройки подключения к Яндексу, задаваемые администратором
/// в интерфейсе приложения (без правок кода).
class ConnectionSettings {
  static const _clientIdKey = 'yandex_oauth_client_id';
  static const _defaultUrlKey = 'default_public_url';

  // ---------- ClientID для OAuth ----------

  static Future<void> saveClientId(String id) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_clientIdKey, id.trim());
  }

  static Future<String?> getClientId() async {
    final sp = await SharedPreferences.getInstance();
    final v = sp.getString(_clientIdKey);
    return (v == null || v.trim().isEmpty) ? null : v.trim();
  }

  // ---------- Ссылка на папку по умолчанию ----------

  /// Сохранённая админом ссылка. Возвращается «как есть» —
  /// PublicSyncService сам кодирует её в percent-encoding.
  static Future<void> saveDefaultUrl(String url) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_defaultUrlKey, url.trim());
  }

  static Future<String?> getDefaultUrl() async {
    final sp = await SharedPreferences.getInstance();
    final v = sp.getString(_defaultUrlKey);
    return (v == null || v.trim().isEmpty) ? null : v.trim();
  }

  /// Ссылка на страницу авторизации Яндекса с подставленным ClientID.
  /// null — ClientID ещё не задан.
  static Future<String?> buildAuthorizeUrl() async {
    final id = await getClientId();
    if (id == null) return null;
    return 'https://oauth.yandex.ru/authorize'
        '?response_type=token&client_id=$id';
  }
}
