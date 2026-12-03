import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'services/json_validator.dart';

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

/// Код доступа к ссылке на папку Диска. Выдаётся администратором.
/// Бессрочный (expiresAt == null) или с датой окончания.
/// Может быть привязан к конкретной ссылке (allowedUrl).
class AccessCode {
  final String code;
  final DateTime createdAt;
  final DateTime? expiresAt; // null — бессрочный
  final String? allowedUrl; // null — подходит к любой ссылке
  final bool revoked;

  const AccessCode({
    required this.code,
    required this.createdAt,
    this.expiresAt,
    this.allowedUrl,
    this.revoked = false,
  });

  bool get isUnlimited => expiresAt == null;
  bool isValidForUrl(String url) {
    if (allowedUrl == null || allowedUrl!.trim().isEmpty) return true;
    return allowedUrl!.trim() == url.trim();
  }

  bool get isExpired => expiresAt != null && DateTime.now().isAfter(expiresAt!);

  Map<String, dynamic> toJson() => {
        'code': code,
        'createdAt': createdAt.toIso8601String(),
        'expiresAt': expiresAt?.toIso8601String(),
        'allowedUrl': allowedUrl,
        'revoked': revoked,
      };

  factory AccessCode.fromJson(Map<String, dynamic> j) => AccessCode(
        code: (j['code'] ?? '').toString(),
        createdAt: DateTime.tryParse('${j['createdAt']}') ?? DateTime.now(),
        expiresAt: j['expiresAt'] == null
            ? null
            : DateTime.tryParse('${j['expiresAt']}'),
        allowedUrl: (j['allowedUrl'] ?? '').toString().isEmpty
            ? null
            : (j['allowedUrl'] as String),
        revoked: j['revoked'] == true,
      );
}

/// Регистрационный код преподавателя: одноразовый, выдаётся администратором.
class TeacherCode {
  final String code;
  final bool used;
  final String usedBy;
  final DateTime createdAt;

  const TeacherCode({
    required this.code,
    this.used = false,
    this.usedBy = '',
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'used': used,
        'usedBy': usedBy,
        'createdAt': createdAt.toIso8601String(),
      };

  factory TeacherCode.fromJson(Map<String, dynamic> j) => TeacherCode(
        code: (j['code'] ?? '').toString(),
        used: j['used'] == true,
        usedBy: (j['usedBy'] ?? '').toString(),
        createdAt: DateTime.tryParse('${j['createdAt']}') ?? DateTime.now(),
      );
}

class AppStorage extends ChangeNotifier {
  AppStorage._();
  static final AppStorage instance = AppStorage._();

  static const _dbKey = 'exam_app_db_v1';
  static const _sessionKey = 'exam_app_session_v1';
  static const _codesKey = 'exam_app_teacher_codes_v1';

  /// Ключ шифрования регистрационных кодов (по аналогии со ссылкой на Диск).
  static const _codeXorKey = 'exam2026';

  static const _accessKey = 'exam_app_access_codes_v1';

  /// Коды доступа к ссылке. Хранятся зашифрованными.
  final List<AccessCode> _accessCodes = [];

  late AppDatabase db;
  Student? currentUser;

  final ValueNotifier<Student?> currentUserNotifier = ValueNotifier(null);

  SharedPreferences? _prefs;

  /// Регистрационные коды преподавателей. Хранятся зашифрованными.
  final List<TeacherCode> _teacherCodes = [];

  /// Список причин пропуска последнего импорта — можно показать
  /// снекбаром или диалогом из вызывающего экрана.
  List<String> lastImportSkipped = [];

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();

    final raw = _prefs!.getString(_dbKey);
    if (raw != null) {
      try {
        db = AppDatabase.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        db = AppDatabase.seed();
        await _persist();
      }
    } else {
      db = AppDatabase.seed();
      await _persist();
    }

    // Одноразовая миграция паролей: все plaintext-пароли в базе
    // заменяются на хэши. Идемпотентно — хэшированный пароль содержит
    // "salt:hash" и повторно не хэшируется.
    await _migratePasswords();

    final sessionId = _prefs!.getString(_sessionKey);
    if (sessionId != null) {
      currentUser = _findStudent(sessionId);
      currentUserNotifier.value = currentUser;
    }

    await _loadCodes();
    await _loadAccessCodes();
  }

  /// Переводит все пароли студентов и преподавателей из открытого вида
  /// в хэш. Вызывается при каждой загрузке, но меняет что-то только
  /// если в базе остались plaintext-пароли.
  Future<void> _migratePasswords() async {
    var migrated = false;
    for (var i = 0; i < db.students.length; i++) {
      final s = db.students[i];
      // Пустой пароль — это выданный преподавателем логин из students.json
      // без пароля; студент задаёт пароль сам при регистрации.
      if (s.password.isEmpty || PasswordHasher.isHashed(s.password)) continue;
      db.students[i] = Student(
        id: s.id,
        login: s.login,
        password: PasswordHasher.hash(s.password),
        name: s.name,
        group: s.group,
        role: s.role,
        isPro: s.isPro,
      );
      migrated = true;
    }
    if (migrated) {
      await _persist();
    }
  }

  Future<void> _persist() async {
    await _prefs?.setString(_dbKey, jsonEncode(db.toJson()));
  }

  Student? _findStudent(String id) {
    for (final s in db.students) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Проверяет пароль пользователя: хэшированный — через verify,
  /// ещё не захэшированный (вдруг миграция не дошла) — прямым сравнением
  /// с последующим обновлением до хэша.
  bool _passwordMatches(Student s, String input) {
    if (PasswordHasher.isHashed(s.password)) {
      return PasswordHasher.verify(input, s.password);
    }
    final plainOk = s.password == input;
    if (plainOk) {
      // Обновляем до хэша в фоне; ошибка записи не критична — миграция
      // всё равно сработает при следующей загрузке.
      final idx = db.students.indexWhere((e) => e.id == s.id);
      if (idx != -1) {
        db.students[idx] = Student(
          id: s.id,
          login: s.login,
          password: PasswordHasher.hash(input),
          name: s.name,
          group: s.group,
          role: s.role,
          isPro: s.isPro,
        );
        _persist();
      }
    }
    return plainOk;
  }

  /// Приводит пароль, пришедший извне (JSON-импорт, синхронизация),
  /// к хранимому виду: plaintext хэшируется, хэш остаётся как есть.
  String _preparePassword(String password) {
    if (password.isEmpty || PasswordHasher.isHashed(password)) return password;
    return PasswordHasher.hash(password);
  }

  // ==================== РЕГИСТРАЦИОННЫЕ КОДЫ ПРЕПОДАВАТЕЛЕЙ ====================

  /// Шифрует строку (XOR + Base64) — так же, как ссылка на Диск.
  /// Публичный метод: им пользуется и PublicSyncService для файлов .ecod.
  static String encodeCode(String input) {
    final bytes = utf8.encode(input);
    final out = <int>[
      for (var i = 0; i < bytes.length; i++)
        bytes[i] ^ _codeXorKey.codeUnitAt(i % _codeXorKey.length),
    ];
    return base64Encode(out);
  }

  /// Расшифровывает строку. Возвращает пустую строку при сбое.
  static String decodeCode(String input) {
    try {
      final raw = base64Decode(input.replaceAll('\n', ' ').trim());
      return utf8.decode([
        for (var i = 0; i < raw.length; i++)
          raw[i] ^ _codeXorKey.codeUnitAt(i % _codeXorKey.length),
      ]);
    } catch (_) {
      return '';
    }
  }

  Future<void> _loadCodes() async {
    _teacherCodes.clear();
    final raw = _prefs?.getString(_codesKey);
    if (raw == null) return;
    try {
      final list = jsonDecode(raw) as List;
      for (final e in list) {
        try {
          final obj = jsonDecode(decodeCode(e as String));
          if (obj is Map<String, dynamic>) {
            _teacherCodes.add(TeacherCode.fromJson(obj));
          }
        } catch (_) {
          // повреждённый код пропускаем, остальные остаются рабочими
        }
      }
    } catch (_) {}
  }

  Future<void> _persistCodes() async {
    final encrypted = [
      for (final c in _teacherCodes) encodeCode(jsonEncode(c.toJson())),
    ];
    await _prefs?.setString(_codesKey, jsonEncode(encrypted));
  }

  /// Генерирует новый одноразовый код преподавателя и возвращает его.
  /// Вызывается из админского экрана; код показывается один раз,
  /// дальше его можно только скопировать из списка.
  Future<String> generateTeacherCode() async {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // без 0/O и 1/I
    final rnd = Random.secure();
    String group() =>
        List.generate(4, (_) => alphabet[rnd.nextInt(alphabet.length)]).join();
    final code = 'TCH-${group()}-${group()}';
    _teacherCodes.add(TeacherCode(code: code, createdAt: DateTime.now()));
    await _persistCodes();
    notifyListeners();
    return code;
  }

  /// Список кодов для админского экрана (в расшифрованном виде).
  List<TeacherCode> get teacherCodes => List.unmodifiable(_teacherCodes);

  /// Проверяет код без расходования: существует и ещё не использован.
  bool isTeacherCodeValid(String input) {
    final c = input.trim().toUpperCase();
    return _teacherCodes.any((t) => t.code == c && !t.used);
  }

  /// Помечает код использованным за логином преподавателя.
  /// Возвращает false, если код не найден или уже израсходован.
  Future<bool> consumeTeacherCode(String input, String login) async {
    final c = input.trim().toUpperCase();
    final idx = _teacherCodes.indexWhere((t) => t.code == c && !t.used);
    if (idx == -1) return false;
    _teacherCodes[idx] = TeacherCode(
      code: c,
      used: true,
      usedBy: login,
      createdAt: _teacherCodes[idx].createdAt,
    );
    await _persistCodes();
    notifyListeners();
    return true;
  }

  /// Удаляет неиспользованный код. Использованные не удаляются —
  /// остаются в списке как история.
  Future<void> deleteTeacherCode(String code) async {
    _teacherCodes.removeWhere((t) => t.code == code && !t.used);
    await _persistCodes();
    notifyListeners();
  }

  /// Добавляет код, пришедший при синхронизации с Диска (.ecod).
  /// Локально уже израсходованный код не переводится обратно в «свободный»:
  /// применяется только вход нового кода или переход в «использован».
  Future<void> mergeRemoteTeacherCode(TeacherCode c) async {
    final idx = _teacherCodes.indexWhere((t) => t.code == c.code);
    if (idx == -1) {
      _teacherCodes.add(c);
      await _persistCodes();
      notifyListeners();
    } else if (c.used && !_teacherCodes[idx].used) {
      _teacherCodes[idx] = c;
      await _persistCodes();
      notifyListeners();
    }
  }

  // ==================== КОДЫ ДОСТУПА К ССЫЛКЕ ====================

  Future<void> _loadAccessCodes() async {
    _accessCodes.clear();
    final raw = _prefs?.getString(_accessKey);
    if (raw == null) return;
    try {
      final list = jsonDecode(raw) as List;
      for (final e in list) {
        try {
          final obj = jsonDecode(decodeCode(e as String));
          if (obj is Map<String, dynamic>) {
            _accessCodes.add(AccessCode.fromJson(obj));
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _persistAccessCodes() async {
    final encrypted = [
      for (final c in _accessCodes) encodeCode(jsonEncode(c.toJson())),
    ];
    await _prefs?.setString(_accessKey, jsonEncode(encrypted));
  }

  /// Создаёт код доступа. [validity] == null — бессрочный.
  /// [url] непустой — код действует только для этой ссылки.
  Future<String> generateAccessCode({Duration? validity, String? url}) async {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = Random.secure();
    String group() =>
        List.generate(4, (_) => alphabet[rnd.nextInt(alphabet.length)]).join();
    final code = 'ACC-${group()}-${group()}';
    _accessCodes.add(AccessCode(
      code: code,
      createdAt: DateTime.now(),
      expiresAt: validity == null ? null : DateTime.now().add(validity),
      allowedUrl: (url == null || url.trim().isEmpty) ? null : url.trim(),
    ));
    await _persistAccessCodes();
    notifyListeners();
    return code;
  }

  List<AccessCode> get accessCodes => List.unmodifiable(_accessCodes);

  /// Код действителен для этой ссылки: не отозван, не просрочен,
  /// и либо не привязан к ссылке, либо привязан к ней же.
  bool isAccessCodeValid(String input, String url) {
    final c = input.trim().toUpperCase();
    return _accessCodes.any((a) =>
        a.code == c && !a.revoked && !a.isExpired && a.isValidForUrl(url));
  }

  /// Отзывает код: перестаёт действовать сразу локально,
  /// после синхронизации — на всех устройствах.
  Future<void> revokeAccessCode(String code) async {
    final idx = _accessCodes.indexWhere((a) => a.code == code);
    if (idx == -1) return;
    final a = _accessCodes[idx];
    _accessCodes[idx] = AccessCode(
      code: a.code,
      createdAt: a.createdAt,
      expiresAt: a.expiresAt,
      allowedUrl: a.allowedUrl,
      revoked: true,
    );
    await _persistAccessCodes();
    notifyListeners();
  }

  /// Деактивирует код после подключения по транспортному QR.
  /// Отзывает существующий, а если на устройстве его ещё нет
  /// (первичная синхронизация) — создаёт сразу отозванным. Дальше
  /// mergeRemoteAccessCode не даст «оживить» код входящей синхронизацией.
  Future<void> deactivateAccessCode(String code) async {
    final c = code.trim().toUpperCase();
    final idx = _accessCodes.indexWhere((a) => a.code == c);
    if (idx == -1) {
      _accessCodes.add(AccessCode(
        code: c,
        createdAt: DateTime.now(),
        revoked: true,
      ));
      await _persistAccessCodes();
      notifyListeners();
      return;
    }
    await revokeAccessCode(c);
  }

  Future<void> deleteAccessCode(String code) async {
    _accessCodes.removeWhere((a) => a.code == code);
    await _persistAccessCodes();
    notifyListeners();
  }

  /// Код, пришедший при синхронизации. Отзыв распространяется,
  /// «оживить» отозванный удалённым кодом нельзя.
  Future<void> mergeRemoteAccessCode(AccessCode c) async {
    final idx = _accessCodes.indexWhere((a) => a.code == c.code);
    if (idx == -1) {
      _accessCodes.add(c);
      await _persistAccessCodes();
      notifyListeners();
    } else if (c.revoked && !_accessCodes[idx].revoked) {
      _accessCodes[idx] = c;
      await _persistAccessCodes();
      notifyListeners();
    }
  }

  // ==================== АККАУНТЫ ====================

  // Активация премиум-доступа
  Future<void> activatePro(String studentId) async {
    final index = db.students.indexWhere((s) => s.id == studentId);
    if (index != -1) {
      final old = db.students[index];
      db.students[index] = Student(
        id: old.id,
        login: old.login,
        password: old.password,
        name: old.name,
        group: old.group,
        role: old.role,
        isPro: true, // Снимаем ограничения
      );

      if (currentUser?.id == studentId) {
        currentUser = db.students[index];
        currentUserNotifier.value = currentUser;
      }

      await _persist();
      notifyListeners();
    }
  }

  Future<String?> login(String login, String password) async {
    for (final s in db.students) {
      if (s.login.toLowerCase() == login.toLowerCase() &&
          _passwordMatches(s, password)) {
        currentUser = s;
        await _prefs?.setString(_sessionKey, s.id);
        currentUserNotifier.value = s;
        notifyListeners();
        return null;
      }
    }
    return 'Неверный логин или пароль';
  }

  /// Смена пароля текущего пользователя.
  /// Возвращает null при успехе, текст ошибки — иначе.
  ///
  /// Проверка идёт через _passwordMatches — тот же путь, что при входе,
  /// включая автоматический апгрейд plaintext-пароля до хэша.
  /// Пароль хранится только локально (в SharedPreferences) и в публичную
  /// папку не выгружается, поэтому синхронизация на Диск здесь не нужна:
  /// applySyncStudents не перетирает локальный пароль пустым входящим.
  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = currentUser;
    if (user == null) return 'Пользователь не авторизован';

    if (!_passwordMatches(user, currentPassword)) {
      return 'Текущий пароль неверный';
    }
    if (newPassword.length < 8) {
      return 'Новый пароль должен быть не короче 8 символов';
    }

    final idx = db.students.indexWhere((e) => e.id == user.id);
    if (idx == -1) return 'Пользователь не найден';

    db.students[idx] = Student(
      id: user.id,
      login: user.login,
      password: PasswordHasher.hash(newPassword),
      name: user.name,
      group: user.group,
      role: user.role,
      isPro: user.isPro,
    );

    // currentUser указывает на старый объект — перевешиваем на обновлённый,
    // иначе до перезапуска приложения сессия держит устаревший пароль.
    currentUser = db.students[idx];
    currentUserNotifier.value = currentUser;

    await _persist();
    notifyListeners();
    return null;
  }

  /// Регистрация студента. Три сценария:
  ///
  /// 1. Логина нет в базе — создаём аккаунт с заданным паролем.
  /// 2. Логин выдан преподавателем (students.json без пароля, пароль
  ///    пуст) — регистрация «захватывает» его: студент сам задаёт
  ///    пароль, выданные ФИО и группа сохраняются, если заполнены.
  /// 3. Аккаунт уже существует с паролем — при совпадении пароля это
  ///    вход (человек доказал, что это его аккаунт), при несовпадении —
  ///    понятное сообщение.
  Future<String?> register({
    required String name,
    required String group,
    required String login,
    required String password,
  }) async {
    if (password.length < 4) return 'Пароль должен быть не короче 4 символов';

    final l = login.trim().toLowerCase();
    final existing =
        db.students.where((s) => s.login.toLowerCase() == l).toList();

    if (existing.isNotEmpty) {
      final s = existing.first;

      // Аккаунт без пароля — выданный преподавателем логин.
      // Регистрация захватывает его: пароль задаёт сам студент.
      if (s.password.isEmpty) {
        final idx = db.students.indexWhere((e) => e.id == s.id);
        final claimed = Student(
          id: s.id,
          login: s.login,
          password: PasswordHasher.hash(password),
          name: s.name.isEmpty ? name : s.name,
          group: s.group.isEmpty ? group : s.group,
          role: 'student',
          isPro: s.isPro,
        );
        db.students[idx] = claimed;
        await _persist();
        currentUser = claimed;
        await _prefs?.setString(_sessionKey, s.id);
        currentUserNotifier.value = currentUser;
        notifyListeners();
        return null;
      }

      if (_passwordMatches(s, password)) {
        currentUser = s;
        await _prefs?.setString(_sessionKey, s.id);
        currentUserNotifier.value = s;
        notifyListeners();
        return null;
      }
      return 'Такой логин уже занят. Если это ваш логин — войдите '
          'на вкладке «Вход» с выданным паролем, либо выберите другой';
    }

    final s = Student(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      login: login,
      password: PasswordHasher.hash(password),
      name: name,
      group: group,
      role: 'student',
    );
    db.students.add(s);
    await _persist();
    currentUser = s;
    await _prefs?.setString(_sessionKey, s.id);
    currentUserNotifier.value = s;
    notifyListeners();
    return null;
  }

  /// Регистрирует преподавателя. Возвращает false, если логин занят
  /// или пароль короче 4 символов. Сам код проверяется и расходуется
  /// на экране регистрации — до и после вызова этого метода.
  Future<bool> registerTeacher({
    required String name,
    required String login,
    required String password,
  }) async {
    final l = login.trim().toLowerCase();
    if (l.isEmpty || password.length < 4) return false;
    if (db.students.any((s) => s.login.toLowerCase() == l || s.id == l)) {
      return false;
    }
    db.students.add(Student(
      id: 'teacher_${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      group: '',
      login: l,
      password: PasswordHasher.hash(password),
      role: 'teacher',
    ));
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> logout() async {
    currentUser = null;
    currentUserNotifier.value = null;
    await _prefs?.remove(_sessionKey);
    notifyListeners();
  }

  Future<void> addResult(ExamResult r) async {
    db.results.add(r);
    await _persist();
    notifyListeners();
  }

  List<ExamResult> resultsFor(String studentId) =>
      db.results.where((r) => r.studentId == studentId).toList();

  Map<String, ExamResult> bestResultsFor(String studentId) {
    final best = <String, ExamResult>{};
    for (final r in resultsFor(studentId)) {
      final cur = best[r.ticketId];
      if (cur == null || r.percent > cur.percent) best[r.ticketId] = r;
    }
    return best;
  }

  Ticket? ticketById(String id) {
    for (final t in db.tickets) {
      if (t.id == id) return t;
    }
    return null;
  }

  Future<String?> addStudent({
    required String name,
    required String group,
    required String login,
    required String password,
  }) async {
    if (db.students.any((s) => s.login.toLowerCase() == login.toLowerCase())) {
      return 'Такой логин уже занят';
    }

    if (password.length < 4) return 'Пароль должен быть не короче 4 символов';

    db.students.add(Student(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      login: login,
      password: PasswordHasher.hash(password),
      name: name,
      group: group,
      role: 'student',
    ));
    await _persist();
    notifyListeners();
    return null;
  }

  /// Дописывает студентов из синхронизации во внутреннюю базу.
  /// Совпадение ищется по id, а при непустом логине — ещё и по логину.
  ///
  /// Защита пароля: пустой пароль во входящем файле (новый формат
  /// students.json без паролей) не затирает заданный локально —
  /// пароль задаётся на устройстве студента и в публичную папку
  /// не выгружается. Если пришёл plaintext (со старой версии), он
  /// хэшируется при записи через _preparePassword.
  Future<void> applySyncStudents(List<Student> incoming) async {
    var changed = false;
    for (final raw in incoming) {
      final s = Student(
        id: raw.id,
        login: raw.login,
        password: _preparePassword(raw.password),
        name: raw.name,
        group: raw.group,
        role: raw.role,
        isPro: raw.isPro,
      );
      final idx = db.students.indexWhere((e) =>
          e.id == s.id ||
          (s.login.isNotEmpty &&
              e.login.toLowerCase() == s.login.toLowerCase()));
      if (idx == -1) {
        db.students.add(s);
        changed = true;
      } else if (s.login.isNotEmpty) {
        final local = db.students[idx];
        final keepLocalPassword =
            s.password.isEmpty && local.password.isNotEmpty;
        db.students[idx] = Student(
          id: local.id,
          login: local.login,
          password: keepLocalPassword ? local.password : s.password,
          name:
              keepLocalPassword && local.name.isNotEmpty ? local.name : s.name,
          group: keepLocalPassword && local.group.isNotEmpty
              ? local.group
              : s.group,
          role: s.role,
          isPro: keepLocalPassword ? local.isPro : s.isPro,
        );
        changed = true;
      }
    }
    if (changed) {
      await _persist();
      notifyListeners();
    }
  }

  /// Дописывает билеты из синхронизации во внутреннюю базу.
  Future<void> applySyncTickets(List<Ticket> incoming) async {
    var changed = false;
    for (final t in incoming) {
      final idx = db.tickets.indexWhere((e) => e.id == t.id);
      if (idx == -1) {
        db.tickets.add(t);
        changed = true;
      } else {
        db.tickets[idx] = t;
        changed = true;
      }
    }
    if (changed) {
      await _persist();
      notifyListeners();
    }
  }

  /// Дописывает результаты из синхронизации. Дубликаты отсеиваются:
  /// тот же студент + тот же билет + то же время попытки уже есть — пропускаем.
  Future<void> applySyncResults(List<ExamResult> incoming) async {
    var changed = false;
    for (final r in incoming) {
      final exists = db.results.any((e) =>
          e.studentId == r.studentId &&
          e.ticketId == r.ticketId &&
          e.date.millisecondsSinceEpoch == r.date.millisecondsSinceEpoch);
      if (exists) continue;
      db.results.add(r);
      changed = true;
    }
    if (changed) {
      await _persist();
      notifyListeners();
    }
  }

  Future<void> deleteStudent(String id) async {
    db.students.removeWhere((s) => s.id == id);
    db.results.removeWhere((r) => r.studentId == id);
    await _persist();
    notifyListeners();
  }

  Future<Ticket> createTicket(String title) async {
    final t = Ticket(
      id: 't${DateTime.now().microsecondsSinceEpoch}',
      title: title,
      questions: const [],
    );
    db.tickets.add(t);
    await _persist();
    notifyListeners();
    return t;
  }

  Future<void> updateTicket(Ticket ticket) async {
    final idx = db.tickets.indexWhere((t) => t.id == ticket.id);
    if (idx == -1) {
      db.tickets.add(ticket);
    } else {
      db.tickets[idx] = ticket;
    }
    await _persist();
    notifyListeners();
  }

  Future<void> deleteTicket(String id) async {
    db.tickets.removeWhere((t) => t.id == id);
    db.results.removeWhere((r) => r.ticketId == id);
    await _persist();
    notifyListeners();
  }

  /// Импорт билетов с валидацией каждого элемента. Битый билет
  /// пропускается с причиной в lastImportSkipped, остальные
  /// импортируются. Возвращает null при успехе (возможно частичном),
  /// текст ошибки — если импортировать нечего или файл не разобрать.
  Future<String?> importTicketsFromJson(String jsonString) async {
    lastImportSkipped = [];
    try {
      final dynamic parsed = jsonDecode(jsonString);
      if (parsed is! List) return 'Ожидается массив билетов [...]';

      int importedCount = 0;

      for (var i = 0; i < parsed.length; i++) {
        final item = parsed[i];
        if (item is! Map) {
          lastImportSkipped.add('Билет ${i + 1}: элемент не объект {...}');
          continue;
        }
        final map = Map<String, dynamic>.from(item);

        // Битый билет пропускается, остальные импортируются.
        final err = JsonValidator.validateTicketJson(map);
        if (err != null) {
          lastImportSkipped
              .add('Билет ${i + 1} «${map['title'] ?? '?'}»: $err');
          continue;
        }

        final questions = (map['questions'] as List).map((q) {
          final qq = Map<String, dynamic>.from(q as Map);
          return Question(
            text: qq['text'] as String,
            options: List<String>.from(qq['options'] as List),
            correct: qq['correct'] as int,
            hint: qq['hint'] as String?,
          );
        }).toList();

        db.tickets.add(Ticket(
          id: 'import_${DateTime.now().microsecondsSinceEpoch}_$importedCount',
          title: map['title'] as String,
          questions: questions,
        ));
        importedCount++;
      }

      if (importedCount == 0) {
        if (lastImportSkipped.isNotEmpty) {
          return 'Не удалось импортировать билеты:\n'
              '${lastImportSkipped.join('\n')}';
        }
        return 'В файле не найдено билетов';
      }

      await _persist();
      notifyListeners();
      debugPrint('ImportTickets: загружено $importedCount, '
          'пропущено ${lastImportSkipped.length}: $lastImportSkipped');
      return null;
    } catch (e) {
      return 'Ошибка парсинга JSON: $e';
    }
  }

  /// Импорт студентов с валидацией каждого элемента. Пароль опционален:
  /// файл без паролей — список «выданных логинов» (студент задаст пароль
  /// сам при регистрации), plaintext из файла хэшируется на месте.
  Future<String?> importStudentsFromJson(String jsonString) async {
    lastImportSkipped = [];
    try {
      final dynamic parsed = jsonDecode(jsonString);
      if (parsed is! List) return 'Ожидается массив студентов [...]';

      int importedCount = 0;

      for (var i = 0; i < parsed.length; i++) {
        final item = parsed[i];
        if (item is! Map) {
          lastImportSkipped.add('Студент ${i + 1}: элемент не объект {...}');
          continue;
        }
        final map = Map<String, dynamic>.from(item);

        final err = JsonValidator.validateStudentJson(map);
        if (err != null) {
          lastImportSkipped
              .add('Студент ${i + 1} «${map['login'] ?? '?'}»: $err');
          continue;
        }

        final login = map['login'] as String;
        if (db.students
            .any((s) => s.login.toLowerCase() == login.toLowerCase())) {
          lastImportSkipped.add('Студент «$login»: логин уже занят');
          continue;
        }

        final password = map['password'] as String?;
        db.students.add(Student(
          id: '${DateTime.now().microsecondsSinceEpoch}_$importedCount',
          login: login,
          password: (password == null || password.isEmpty)
              ? ''
              : PasswordHasher.hash(password),
          name: map['name'] as String,
          group: map['group'] as String,
          role: 'student',
        ));
        importedCount++;
      }

      if (importedCount == 0 && lastImportSkipped.isNotEmpty) {
        return 'Не удалось импортировать студентов:\n'
            '${lastImportSkipped.join('\n')}';
      }
      if (importedCount == 0) return 'В файле не найдено студентов';

      await _persist();
      notifyListeners();
      debugPrint('ImportStudents: загружено $importedCount, '
          'пропущено ${lastImportSkipped.length}: $lastImportSkipped');
      return null;
    } catch (e) {
      return 'Ошибка парсинга JSON: $e';
    }
  }
}
