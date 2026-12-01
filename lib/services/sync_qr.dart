/// Кодирование и разбор QR для переноса настроек синхронизации.
///
/// В QR кладётся ТОЛЬКО ссылка на опубликованную папку. Код доступа
/// (AAC) внутрь не зашивается намеренно: если он попадёт в QR,
/// отсканировать настройку сможет кто угодно — код-подтверждение
/// теряет смысл. Код всегда вводится вручную.
class SyncQr {
  /// Префикс нашего формата. Версия «1» — на случай будущих изменений
  /// пейлоада.
  static const prefix = 'EXAMSYNC1:';

  /// Собирает payload для QR-изображения.
  static String encode(String url) => '$prefix${url.trim()}';

  /// Разбирает содержимое QR. Возвращает ссылку или null.
  ///
  /// Понимает два вида содержимого:
  ///   - EXAMSYNC1:https://...  — наш формат;
  ///   - https://...            — «сырая» ссылка (QR из стороннего
  ///     генератора: админ может распечатать её где угодно).
  static String? decode(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    String candidate;
    if (trimmed.startsWith(prefix)) {
      candidate = trimmed.substring(prefix.length).trim();
    } else {
      candidate = trimmed;
    }

    final ok =
        candidate.startsWith('https://') || candidate.startsWith('http://');
    if (!ok) return null;
    if (candidate.contains(RegExp(r'[\r\n]'))) return null; // не ссылка
    return candidate;
  }
}
