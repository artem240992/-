import 'dart:convert';

/// Маскировка и обфускация ссылки синхронизации.
///
/// ВАЖНО: это не криптография. maskForDisplay необратим и годится только
/// для показа на экране. wrapLinkForSharing — обратимая обфускация
/// (base64url): её задача — чтобы ссылка не читалась глазами в переписке
/// и на чужом экране. Настоящая защита ссылки остаётся за кодом доступа:
/// без него применить настройки нельзя.
class LinkMasker {
  LinkMasker._();

  /// Префикс обёртки для передачи текстом.
  static const wrappedPrefix = 'EXAMSYNC-V1:';

  /// Сколько символов пути видно в начале (вместе с ведущим «/») и в конце.
  static const _visible = 2;

  /// Маскированная ссылка для показа пользователю: схема и хост читаются,
  /// в пути видны первые символы и последние 2, середина заменена точками.
  /// Строка только для отображения: обратно в ссылку не разворачивается.
  ///
  /// Пример:
  /// https://disk.yandex.ru/d/xYAxJmOPqR4
  ///   -> https://disk.yandex.ru/d/•••••••••R4
  static String maskForDisplay(String url) {
    final u = Uri.tryParse(url.trim());
    if (u == null || !u.hasScheme || u.host.isEmpty) return url;
    final origin = '${u.scheme}://${u.host}';
    final path = u.path;
    // Короткий или пустой путь — маскируем целиком, ничего не выдаём.
    if (path.length <= _visible + 4) return '$origin/••••••••';
    // Первые _visible+1 символа пути — вместе с ведущим «/», чтобы
    // не получилось двойного слэша в выводе.
    final head = path.substring(0, _visible + 1);
    final tail = path.substring(path.length - _visible);
    final dots = '•' * (path.length - head.length - _visible);
    return '$origin$head$dots$tail';
  }

  /// Обёртка для передачи текстом (чат, письмо): весь URL уходит в
  /// base64url без паддинга, читаемой части не остаётся.
  ///
  /// Пример:
  /// https://disk.yandex.ru/d/xYAxJmOPqR4
  ///   -> EXAMSYNC-V1:aHR0cHM6Ly9kaXNrLnlhbmRleC5ydS9kL3hZQXhKbU9Qcg
  static String wrapLinkForSharing(String url) {
    final b64 = base64Url.encode(utf8.encode(url.trim())).replaceAll('=', '');
    return '$wrappedPrefix$b64';
  }

  /// Разворачивает обёртку обратно в ссылку. Возвращает null, если строка
  /// не в формате EXAMSYNC-V1 или внутри после развёртки не ссылка —
  /// тогда вызывающий код обрабатывает вход как обычно.
  static String? unwrapLink(String raw) {
    final cleaned = raw.trim();
    if (!cleaned.startsWith(wrappedPrefix)) return null;
    try {
      var b64 = cleaned.substring(wrappedPrefix.length);
      while (b64.length % 4 != 0) {
        b64 += '=';
      }
      final decoded = utf8.decode(base64Url.decode(b64));
      if (decoded.startsWith('http://') || decoded.startsWith('https://')) {
        return decoded;
      }
    } on FormatException {
      // Невалидный base64 или utf8 — не наша строка, отдаём null.
    }
    return null;
  }
}
