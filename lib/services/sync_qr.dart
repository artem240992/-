import 'dart:convert';
import 'link_masker.dart';

/// Кодирование и разбор QR для переноса настроек синхронизации.
///
/// Формат EXAMSYNC2 — шифрованный: в QR лежит XOR+Base64 от JSON с
/// полями url/token/clientId, зашифрованный кодом доступа. Тот же код
/// нужен для расшифровки: у кого нет кода — у того из QR не выйдет
/// ничего, кроме мусора. Код в сам QR не зашивается.
///
/// Формат EXAMSYNC3 — транспортный: в payload зашифрованы ссылка,
/// токен, ClientID И сам код доступа. Расшифровка не требует ввода:
/// код едет внутри. Шифрование здесь — обфускация, а не криптография:
/// ключ зашит в приложение, и фотография QR расшифровывается тем,
/// кто достанет APK. Поэтому код в QR одноразовый: после подключения
/// деактивируется локально и перезаписывается отозванным на Диске.
class SyncQr {
  /// Префикс шифрованного формата.
  static const prefix = 'EXAMSYNC2:';

  /// Магическая метка внутри расшифрованного JSON: по ней отличаем
  /// успешную расшифровку от «мусора при неверном коде».
  static const magic = 'EXAMSYNC2';

  /// Префикс старого формата (только ссылка, без шифрования).
  /// Оставлен для совместимости: старые распечатки QR продолжают работать.
  static const legacyPrefix = 'EXAMSYNC1:';

  /// Префикс транспортного формата с кодом внутри.
  static const transportPrefix = 'EXAMSYNC3:';
  static const _transportMagic = 'EXAMSYNC3';

  /// Ключ транспортного шифрования. Статический: защищает QR от
  /// случайного подглядывания, не от владельца APK. Реальная защита —
  /// одноразовость кода, а не этот ключ.
  static const _transportKey = 'exam2026-transport3';

  /// Формат ACC-кода: ACC-XXXX-XXXX, алфавит без 0/O/1/I.
  static final RegExp accCodeRegExp = RegExp(r'^ACC-[A-Z2-9]{4}-[A-Z2-9]{4}$');

  static String _normalizeKey(String key) => key.trim().toUpperCase();

  static List<int> _xor(List<int> bytes, String key) {
    final kb = utf8.encode(key);
    return [
      for (var i = 0; i < bytes.length; i++) bytes[i] ^ kb[i % kb.length],
    ];
  }

  /// Собирает шифрованный payload для QR. [key] — код доступа: им же
  /// расшифровывают на принимающем устройстве.
  static String encodeSecure({
    required String url,
    String token = '',
    String clientId = '',
    required String key,
  }) {
    final json = jsonEncode({
      'magic': magic,
      'url': url.trim(),
      'token': token.trim(),
      'clientId': clientId.trim(),
    });
    final encrypted = _xor(utf8.encode(json), _normalizeKey(key));
    return '$prefix${base64Encode(encrypted)}';
  }

  /// Разбирает шифрованный QR. [key] — код доступа.
  /// Возвращает null, если код неверный (мусор вместо JSON) или payload
  /// повреждён. Распознать «неверный код» и «битый QR» снаружи нельзя —
  /// оба случая дают null, и это правильно: не подсказываем атакующему.
  static SyncQrPayload? decodeSecure(String raw, String key) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith(prefix)) return null;

    List<int> decrypted;
    try {
      final b64 = trimmed.substring(prefix.length);
      decrypted = _xor(base64Decode(b64), _normalizeKey(key));
    } catch (_) {
      return null;
    }

    Map<String, dynamic> obj;
    try {
      final decoded = utf8.decode(decrypted);
      final parsed = jsonDecode(decoded);
      if (parsed is! Map) return null;
      obj = Map<String, dynamic>.from(parsed);
    } catch (_) {
      return null;
    }

    if (obj['magic'] != magic) return null;
    final url = (obj['url'] ?? '').toString().trim();
    if (!url.startsWith('https://') && !url.startsWith('http://')) {
      return null;
    }
    return SyncQrPayload(
      url: url,
      token: (obj['token'] ?? '').toString().trim(),
      clientId: (obj['clientId'] ?? '').toString().trim(),
    );
  }

  /// Собирает транспортный payload: настройки + код доступа в одном QR.
  /// [code] — ACC-код, который после подключения будет деактивирован.
  static String encodeTransport({
    required String url,
    required String code,
    String token = '',
    String clientId = '',
  }) {
    final json = jsonEncode({
      'magic': _transportMagic,
      'url': url.trim(),
      'token': token.trim(),
      'clientId': clientId.trim(),
      'code': code.trim().toUpperCase(),
    });
    final encrypted = _xor(utf8.encode(json), _transportKey);
    return '$transportPrefix${base64Encode(encrypted)}';
  }

  /// Проверяет, транспортный ли это QR.
  static bool isTransport(String raw) => raw.trim().startsWith(transportPrefix);

  /// Разбирает транспортный QR. Возвращает null, если payload битый
  /// или код не в формате ACC-XXXX-XXXX.
  ///
  /// Ссылку не проверяем на http: она может быть и зашифрованным кодом
  /// папки — SyncSettings так и хранит, PublicSyncService при
  /// синхронизации понимает оба вида. Пустая ссылка — null.
  static SyncQrTransport? decodeTransport(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith(transportPrefix)) return null;

    Map<String, dynamic> obj;
    try {
      final b64 = trimmed.substring(transportPrefix.length);
      final decrypted = _xor(base64Decode(b64), _transportKey);
      final parsed = jsonDecode(utf8.decode(decrypted));
      if (parsed is! Map) return null;
      obj = Map<String, dynamic>.from(parsed);
    } catch (_) {
      return null;
    }

    if (obj['magic'] != _transportMagic) return null;

    final url = (obj['url'] ?? '').toString().trim();
    if (url.isEmpty) return null;

    final code = (obj['code'] ?? '').toString().trim().toUpperCase();
    if (!accCodeRegExp.hasMatch(code)) return null;

    return SyncQrTransport(
      url: url,
      code: code,
      token: (obj['token'] ?? '').toString().trim(),
      clientId: (obj['clientId'] ?? '').toString().trim(),
    );
  }

  /// Старый формат: только сырая ссылка. Пригодится как фолбэк —
  /// если QR сделан сторонним генератором.
  static String? decodeLegacy(String raw) {
    final trimmed = raw.trim();
    String candidate;
    if (trimmed.startsWith(legacyPrefix)) {
      candidate = trimmed.substring(legacyPrefix.length).trim();
    } else {
      candidate = trimmed;
    }
    if (candidate.isEmpty) return null;
    if (!candidate.startsWith('https://') && !candidate.startsWith('http://')) {
      // Обёрнутая ссылка EXAMSYNC-V1: разворачиваем и обрабатываем дальше
      // как обычную legacy-ссылку — ворота кода доступа работают без изменений.
      final unwrapped = LinkMasker.unwrapLink(candidate);
      if (unwrapped != null) return unwrapped;
      return null;
    }
    if (candidate.contains(RegExp(r'[\r\n]'))) return null;
    return candidate;
  }
}

/// Расшифрованные настройки из QR (EXAMSYNC2).
class SyncQrPayload {
  const SyncQrPayload({
    required this.url,
    required this.token,
    required this.clientId,
  });

  final String url;
  final String token; // пусто — токен на устройстве админа не настроен
  final String clientId; // пусто — аналогично

  bool get hasToken => token.isNotEmpty;
  bool get hasClientId => clientId.isNotEmpty;
}

/// Расшифрованный транспортный payload (EXAMSYNC3): настройки + код доступа.
class SyncQrTransport {
  const SyncQrTransport({
    required this.url,
    required this.code,
    required this.token,
    required this.clientId,
  });

  final String url;
  final String code;
  final String token;
  final String clientId;

  bool get hasToken => token.isNotEmpty;
  bool get hasClientId => clientId.isNotEmpty;
}
