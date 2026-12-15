import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/security/password_hasher.dart';
import 'models.dart';
import 'services/database_service.dart';
import 'services/json_validator.dart';
import 'services/notification_service.dart';

// ============================================================================
// КОДЫ ДОСТУПА / ПРЕПОДАВАТЕЛЕЙ
// ============================================================================

class AccessCode {
  final String code;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final String? allowedUrl;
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

// ============================================================================
// ХРАНИЛИЩЕ
// ============================================================================

class AppStorage extends ChangeNotifier {
  AppStorage._();
  static final AppStorage instance = AppStorage._();

  static const _sessionKey = 'exam_app_session_v1';
  static const _codesKey = 'exam_app_teacher_codes_v1';
  static const _codeXorKey = 'exam2026';
  static const _accessKey = 'exam_app_access_codes_v1';
  static const _legacyDbKey = 'exam_app_db_v1';

  final List<AccessCode> _accessCodes = [];

  AppDatabase db = AppDatabase(
    students: <Student>[],
    tickets: <Ticket>[],
    results: <ExamResult>[],
  );

  Student? currentUser;
  final ValueNotifier<Student?> currentUserNotifier = ValueNotifier(null);
  SharedPreferences? _prefs;
  final List<TeacherCode> _teacherCodes = [];
  List<String> lastImportSkipped = [];

  Map<String, Student>? _studentMapCache;
  Map<String, List<ExamResult>>? _resultsByStudentCache;
  Map<String, Map<String, ExamResult>>? _bestResultsCache;
  List<ExamResult>? _sortedResultsCache;

  void _invalidateStudentCache() => _studentMapCache = null;

  void _invalidateResultCaches() {
    _resultsByStudentCache = null;
    _bestResultsCache = null;
    _sortedResultsCache = null;
  }

  Future<dynamic> get _rawDb async => DatabaseService.instance.database;

  // ==================== СТАРЫЕ ХЭШИ ====================

  static bool _isLegacyHash(String stored) {
    final parts = stored.split(':');
    if (parts.length != 2) return false;
    return parts[0].length == 64 &&
        parts[1].length == 64 &&
        _isHex(parts[0]) &&
        _isHex(parts[1]);
  }

  static bool _isHex(String s) => s.codeUnits.every((c) =>
  (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x46) ||
      (c >= 0x61 && c <= 0x66));

  static bool _verifyLegacyHash(String password, String stored) {
    final parts = stored.split(':');
    if (parts.length != 2) return false;

    var bytes = Uint8List.fromList(utf8.encode('${parts[0]}:$password'));
    for (var i = 0; i < 10000; i++) {
      bytes = Uint8List.fromList(crypto.sha256.convert(bytes).bytes);
    }
    final derived =
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

    if (derived.length != parts[1].length) return false;
    var diff = 0;
    for (var i = 0; i < derived.length; i++) {
      diff |= derived.codeUnitAt(i) ^ parts[1].codeUnitAt(i);
    }
    return diff == 0;
  }

  // ============================================================================
  // ДОСТУП К ДАННЫМ
  // ============================================================================

  Student? studentById(String id) {
    _studentMapCache ??= {for (final s in db.students) s.id: s};
    return _studentMapCache![id];
  }

  List<ExamResult> get sortedResults {
    _sortedResultsCache ??= List<ExamResult>.from(db.results)
      ..sort((a, b) => b.date.compareTo(a.date));
    return _sortedResultsCache!;
  }

  List<ExamResult> resultsFor(String studentId) {
    _resultsByStudentCache ??= () {
      final map = <String, List<ExamResult>>{};
      for (final r in db.results) {
        map.putIfAbsent(r.studentId, () => []).add(r);
      }
      return map;
    }();
    return _resultsByStudentCache![studentId] ?? const [];
  }

  Map<String, ExamResult> bestResultsFor(String studentId) {
    _bestResultsCache ??= () {
      final map = <String, Map<String, ExamResult>>{};
      for (final r in db.results) {
        final perStudent = map.putIfAbsent(r.studentId, () => {});
        final cur = perStudent[r.ticketId];
        if (cur == null || r.percent > cur.percent) {
          perStudent[r.ticketId] = r;
        }
      }
      return map;
    }();
    return _bestResultsCache![studentId] ?? const {};
  }

  List<Student> visibleStudentsForTeacher(Student teacher) {
    final base = db.students.where((s) => s.isStudent);
    if (teacher.allowedGroups.isEmpty) return base.toList();
    final allowed = teacher.allowedGroups.toSet();
    return base.where((s) => allowed.contains(s.group)).toList();
  }

  List<ExamResult> visibleResultsForTeacher(Student teacher) {
    if (teacher.allowedGroups.isEmpty) {
      return List<ExamResult>.from(sortedResults);
    }
    final allowed = teacher.allowedGroups.toSet();
    final visibleIds = <String>{};
    for (final s in db.students) {
      if (s.isStudent && allowed.contains(s.group)) {
        visibleIds.add(s.id);
      }
    }
    return sortedResults
        .where((r) => visibleIds.contains(r.studentId))
        .toList();
  }

  Future<void> updateTeacherGroups(List<String> groups) async {
    final user = currentUser;
    if (user == null || user.isStudent) return;

    final idx = db.students.indexWhere((s) => s.id == user.id);
    if (idx == -1) return;

    db.students[idx] = user.copyWith(allowedGroups: groups);
    currentUser = db.students[idx];
    currentUserNotifier.value = currentUser;
    _invalidateStudentCache();
    await DatabaseService.instance.upsertStudents([db.students[idx]]);
    notifyListeners();
  }

  // ============================================================================
  // ЗАГРУЗКА
  // ============================================================================

  Future<void> load() async {
    _invalidateStudentCache();
    _invalidateResultCaches();

    currentUser = null;
    currentUserNotifier.value = null;

    _prefs = await SharedPreferences.getInstance();

    final dbService = DatabaseService.instance;
    final students = await dbService.loadStudents();
    final tickets = await dbService.loadTickets();
    final results = await dbService.loadResults();

    db = AppDatabase(
      students: List<Student>.from(students),
      tickets: List<Ticket>.from(tickets),
      results: List<ExamResult>.from(results),
    );

    for (var i = 0; i < db.students.length; i++) {
      final s = db.students[i];
      if (!s.enrolled) {
        final h = await dbService.getPasswordHash(s.id);
        if (h != null && h.isNotEmpty) {
          db.students[i] = s.copyWith(enrolled: true);
        }
      }
    }

    await _migrateFromPrefsIfNeeded();

    final sessionId = _prefs!.getString(_sessionKey);
    if (sessionId != null) {
      currentUser = _findStudent(sessionId);
      currentUserNotifier.value = currentUser;
    }

    await _loadCodes();
    await _loadAccessCodes();
  }

  Future<void> _migrateFromPrefsIfNeeded() async {
    final raw = _prefs?.getString(_legacyDbKey);
    if (raw == null) return;

    try {
      final parsed = jsonDecode(raw) as Map<String, dynamic>;

      final rawStudents = (parsed['students'] as List?) ?? const [];
      for (final s in rawStudents) {
        if (s is! Map) continue;
        final m = Map<String, dynamic>.from(s);
        final id = (m['id'] ?? '').toString();
        if (id.isEmpty) continue;

        String? legacyPwd;
        final pwd = m['password'];
        if (pwd is String && pwd.isNotEmpty) {
          legacyPwd = pwd;
        }

        final student = Student.fromJson(m);

        String hash;
        if (legacyPwd == null || legacyPwd.isEmpty) {
          hash = '';
        } else if (_isLegacyHash(legacyPwd)) {
          hash = legacyPwd;
        } else {
          hash = PasswordHasher.hash(legacyPwd);
        }

        final existing = await DatabaseService.instance.findById(id);
        if (existing != null) {
          if (!db.students.any((e) => e.id == id)) {
            db.students.add(existing.copyWith(enrolled: true));
          }
          final currentHash =
          await DatabaseService.instance.getPasswordHash(id);
          if ((currentHash == null || currentHash.isEmpty) &&
              hash.isNotEmpty) {
            await DatabaseService.instance.updatePasswordHash(id, hash);
          }
          continue;
        }

        await DatabaseService.instance.insertStudentRaw(
          id: student.id,
          fullName: student.name,
          passwordHash: hash,
          group: student.group,
          login: student.login,
          role: student.role.code,
        );

        db.students.add(student.copyWith(enrolled: hash.isNotEmpty));
      }

      final rawTickets = (parsed['tickets'] as List?) ?? const [];
      for (final t in rawTickets) {
        if (t is! Map) continue;
        try {
          final ticket = Ticket.fromJson(Map<String, dynamic>.from(t));
          await DatabaseService.instance.saveTicket(ticket);
          if (!db.tickets.any((e) => e.id == ticket.id)) {
            db.tickets.add(ticket);
          }
        } catch (_) {}
      }

      final rawResults = (parsed['results'] as List?) ?? const [];
      for (final r in rawResults) {
        if (r is! Map) continue;
        try {
          final result = ExamResult.fromJson(Map<String, dynamic>.from(r));
          await DatabaseService.instance.saveResult(result);
          if (!db.results.any((e) => e.id == result.id)) {
            db.results.add(result);
          }
        } catch (_) {}
      }

      await _prefs?.remove(_legacyDbKey);
    } catch (e) {
      debugPrint('Migration from prefs failed: $e');
    }
  }

  Student? _findStudent(String id) {
    for (final s in db.students) {
      if (s.id == id) return s;
    }
    return null;
  }

  // ============================================================================
  // ЛОГИН / РЕГИСТРАЦИЯ / ПАРОЛЬ
  // ============================================================================

  Future<String?> login(String login, String password) async {
    final dbService = DatabaseService.instance;
    final s = await dbService.findByLogin(login.trim());
    if (s == null) return 'Неверный логин или пароль';

    final hash = await dbService.getPasswordHash(s.id);
    if (hash == null || hash.isEmpty) {
      return 'Пользователь ещё не зачислен. '
          'Используйте «Зачислиться по токену».';
    }

    bool ok = false;
    bool needsUpgrade = false;

    if (hash.startsWith('pbkdf2-sha256\$')) {
      ok = PasswordHasher.verify(password, hash);
    } else if (_isLegacyHash(hash)) {
      ok = _verifyLegacyHash(password, hash);
      needsUpgrade = ok;
    } else {
      ok = (hash == password);
      needsUpgrade = ok;
    }

    if (!ok) return 'Неверный логин или пароль';

    if (needsUpgrade) {
      final newHash = PasswordHasher.hash(password);
      await dbService.updatePasswordHash(s.id, newHash);
    }

    currentUser = s;
    await _prefs?.setString(_sessionKey, s.id);
    currentUserNotifier.value = s;
    notifyListeners();
    return null;
  }

  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = currentUser;
    if (user == null) return 'Пользователь не авторизован';
    if (newPassword.length < 8) {
      return 'Новый пароль должен быть не короче 8 символов';
    }

    final dbService = DatabaseService.instance;
    final hash = await dbService.getPasswordHash(user.id);
    if (hash == null || hash.isEmpty) {
      return 'Текущий пароль неверный';
    }

    bool ok = false;
    if (hash.startsWith('pbkdf2-sha256\$')) {
      ok = PasswordHasher.verify(currentPassword, hash);
    } else if (_isLegacyHash(hash)) {
      ok = _verifyLegacyHash(currentPassword, hash);
    } else {
      ok = (hash == currentPassword);
    }

    if (!ok) return 'Текущий пароль неверный';

    final newHash = PasswordHasher.hash(newPassword);
    await dbService.updatePasswordHash(user.id, newHash);
    notifyListeners();
    return null;
  }

  Future<String?> register({
    required String name,
    required String group,
    required String login,
    required String password,
  }) async {
    if (password.length < 8) {
      return 'Пароль должен быть не короче 8 символов';
    }
    final dbService = DatabaseService.instance;
    final existing = await dbService.findByLogin(login.trim());
    if (existing != null) {
      return 'Такой логин уже занят. Если это ваш логин — войдите '
          'на вкладке «Вход» с выданным паролем, либо выберите другой';
    }

    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final hash = PasswordHasher.hash(password);
    await dbService.insertStudentRaw(
      id: id,
      fullName: name.trim(),
      passwordHash: hash,
      group: group.trim(),
      login: login.trim(),
      role: 'student',
    );

    final s = Student(
      id: id,
      login: login.trim(),
      name: name.trim(),
      group: group.trim(),
      role: UserRole.student,
      enrolled: true,
    );
    db.students.add(s);
    _invalidateStudentCache();
    currentUser = s;
    await _prefs?.setString(_sessionKey, id);
    currentUserNotifier.value = s;
    notifyListeners();
    return null;
  }

  Future<bool> registerTeacher({
    required String name,
    required String login,
    required String password,
  }) async {
    final l = login.trim().toLowerCase();
    if (l.isEmpty || password.length < 8) return false;
    final dbService = DatabaseService.instance;
    final existing = await dbService.findByLogin(l);
    if (existing != null) return false;

    final id = 'teacher_${DateTime.now().microsecondsSinceEpoch}';
    final hash = PasswordHasher.hash(password);
    await dbService.insertStudentRaw(
      id: id,
      fullName: name.trim(),
      passwordHash: hash,
      group: '',
      login: l,
      role: 'teacher',
    );

    final s = Student(
      id: id,
      login: l,
      name: name.trim(),
      group: '',
      role: UserRole.teacher,
      enrolled: true,
    );
    db.students.add(s);
    _invalidateStudentCache();
    notifyListeners();
    return true;
  }

  /// Только для debug/profile: создаёт или чинит admin/admin.
  /// В release НЕ вызывается.
  Future<void> seedTestAdmin({
    String login = 'admin',
    String password = 'admin',
  }) async {
    final dbService = DatabaseService.instance;
    final existing = await dbService.findByLogin(login);

    if (existing == null) {
      final id = 'admin_${DateTime.now().microsecondsSinceEpoch}';
      final hash = PasswordHasher.hash(password);
      await dbService.insertStudentRaw(
        id: id,
        fullName: 'Администратор (тест)',
        passwordHash: hash,
        group: '',
        login: login,
        role: 'admin',
      );

      final admin = Student(
        id: id,
        login: login,
        name: 'Администратор (тест)',
        group: '',
        role: UserRole.admin,
        enrolled: true,
      );
      db.students.add(admin);
      _invalidateStudentCache();
      notifyListeners();
      return;
    }

    final currentHash = await dbService.getPasswordHash(existing.id);
    bool hashMatches = false;
    if (currentHash != null && currentHash.isNotEmpty) {
      if (currentHash.startsWith('pbkdf2-sha256\$')) {
        hashMatches = PasswordHasher.verify(password, currentHash);
      } else if (_isLegacyHash(currentHash)) {
        hashMatches = _verifyLegacyHash(password, currentHash);
      } else {
        hashMatches = currentHash == password;
      }
    }

    final needsRepair = !hashMatches ||
        existing.role != UserRole.admin ||
        !existing.enrolled;

    if (needsRepair) {
      final hash = PasswordHasher.hash(password);
      await dbService.updatePasswordHash(existing.id, hash);

      final repaired = existing.copyWith(
        role: UserRole.admin,
        enrolled: true,
      );
      await dbService.upsertStudents([repaired]);

      final idx = db.students.indexWhere((s) => s.id == existing.id);
      if (idx != -1) {
        db.students[idx] = repaired;
      } else {
        db.students.add(repaired);
      }
      _invalidateStudentCache();
      notifyListeners();
    }
  }

  /// Есть ли в БД хотя бы один пользователь (любой роли).
  /// Используется в release для решения: показать FirstRunScreen или AuthScreen.
  Future<bool> hasAnyUsers() async {
    final dbService = DatabaseService.instance;
    final students = await dbService.loadStudents();
    return students.isNotEmpty;
  }

  /// Создаёт администратора с заданными логином/паролем.
  /// Вызывается с FirstRunScreen в release при пустой БД.
  Future<String?> createAdmin({
    required String login,
    required String password,
  }) async {
    final l = login.trim();
    if (l.length < 3) return 'Логин слишком короткий (минимум 3 символа)';
    if (password.length < 8) {
      return 'Пароль должен быть не короче 8 символов';
    }

    final dbService = DatabaseService.instance;
    final existing = await dbService.findByLogin(l);
    if (existing != null) {
      return 'Пользователь с таким логином уже существует';
    }

    final id = 'admin_${DateTime.now().microsecondsSinceEpoch}';
    final hash = PasswordHasher.hash(password);

    await dbService.insertStudentRaw(
      id: id,
      fullName: 'Администратор',
      passwordHash: hash,
      group: '',
      login: l,
      role: 'admin',
    );

    final admin = Student(
      id: id,
      login: l,
      name: 'Администратор',
      group: '',
      role: UserRole.admin,
      enrolled: true,
    );
    db.students.add(admin);
    _invalidateStudentCache();
    notifyListeners();
    return null;
  }

  Future<void> logout() async {
    currentUser = null;
    currentUserNotifier.value = null;
    await _prefs?.remove(_sessionKey);
    notifyListeners();
  }

  // ============================================================================
  // РЕЗУЛЬТАТЫ
  // ============================================================================

  Future<void> addResult(ExamResult r) async {
    final idx = db.results.indexWhere((e) => e.id == r.id);
    if (idx != -1) {
      db.results[idx] = r;
    } else {
      db.results.add(r);
    }
    await DatabaseService.instance.saveResult(r);
    _invalidateResultCaches();
    notifyListeners();
  }

  Future<void> clearStudentResults(String studentId) async {
    db.results.removeWhere((r) => r.studentId == studentId);
    _invalidateResultCaches();

    final raw = await _rawDb;
    await raw
        .delete('results', where: 'student_id = ?', whereArgs: [studentId]);

    notifyListeners();
  }

  Future<void> allowRetake(String resultId) async {
    final idx = db.results.indexWhere((r) => r.id == resultId);
    if (idx != -1) {
      db.results[idx] = db.results[idx].copyWith(isRetakeAllowed: true);
      await DatabaseService.instance.saveResult(db.results[idx]);
      _invalidateResultCaches();
      notifyListeners();
    }
  }

  Future<void> consumeRetake(String studentId, String ticketId) async {
    for (var i = 0; i < db.results.length; i++) {
      if (db.results[i].studentId == studentId &&
          db.results[i].ticketId == ticketId &&
          db.results[i].isRetakeAllowed) {
        db.results[i] = db.results[i].copyWith(isRetakeAllowed: false);
        await DatabaseService.instance.saveResult(db.results[i]);
      }
    }
    _invalidateResultCaches();
    notifyListeners();
  }

  // ============================================================================
  // БИЛЕТЫ
  // ============================================================================

  Ticket? ticketById(String id) {
    for (final t in db.tickets) {
      if (t.id == id) return t;
    }
    return null;
  }

  Future<Ticket> createTicket(String title) async {
    final t = Ticket(
      id: 't${DateTime.now().microsecondsSinceEpoch}',
      title: title,
      questions: const [],
    );
    await DatabaseService.instance.saveTicket(t);
    db.tickets.add(t);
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
    await DatabaseService.instance.saveTicket(ticket);
    notifyListeners();
  }

  Future<void> deleteTicket(String id) async {
    db.tickets.removeWhere((t) => t.id == id);
    db.results.removeWhere((r) => r.ticketId == id);
    _invalidateResultCaches();

    final raw = await _rawDb;
    await raw.delete('tickets', where: 'id = ?', whereArgs: [id]);
    await raw.delete('results', where: 'ticket_id = ?', whereArgs: [id]);

    notifyListeners();
  }

  // ============================================================================
  // КОДЫ ДОСТУПА
  // ============================================================================

  static String encodeCode(String input) {
    final bytes = utf8.encode(input);
    final out = <int>[
      for (var i = 0; i < bytes.length; i++)
        bytes[i] ^ _codeXorKey.codeUnitAt(i % _codeXorKey.length),
    ];
    return base64Encode(out);
  }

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
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _persistCodes() async {
    final encrypted = [
      for (final c in _teacherCodes) encodeCode(jsonEncode(c.toJson())),
    ];
    await _prefs?.setString(_codesKey, jsonEncode(encrypted));
  }

  Future<String> generateTeacherCode() async {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = Random.secure();
    String group() =>
        List.generate(4, (_) => alphabet[rnd.nextInt(alphabet.length)]).join();
    final code = 'TCH-${group()}-${group()}';
    _teacherCodes.add(TeacherCode(code: code, createdAt: DateTime.now()));
    await _persistCodes();
    notifyListeners();
    return code;
  }

  List<TeacherCode> get teacherCodes => List.unmodifiable(_teacherCodes);

  bool isTeacherCodeValid(String input) {
    final c = input.trim().toUpperCase();
    return _teacherCodes.any((t) => t.code == c && !t.used);
  }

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

  Future<void> deleteTeacherCode(String code) async {
    _teacherCodes.removeWhere((t) => t.code == code && !t.used);
    await _persistCodes();
    notifyListeners();
  }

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

  bool isAccessCodeValid(String input, String url) {
    final c = input.trim().toUpperCase();
    return _accessCodes.any((a) =>
    a.code == c && !a.revoked && !a.isExpired && a.isValidForUrl(url));
  }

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

  // ============================================================================
  // ПРО
  // ============================================================================

  Future<void> activatePro(String studentId) async {
    final index = db.students.indexWhere((s) => s.id == studentId);
    if (index != -1) {
      db.students[index] = db.students[index].copyWith(isPro: true);
      if (currentUser?.id == studentId) {
        currentUser = db.students[index];
        currentUserNotifier.value = currentUser;
      }
      _invalidateStudentCache();
      await DatabaseService.instance.upsertStudents([db.students[index]]);
      notifyListeners();
    }
  }

  // ============================================================================
  // ИМПОРТ ИЗ JSON
  // ============================================================================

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
        final ticket = Ticket(
          id: 'import_${DateTime.now().microsecondsSinceEpoch}_$importedCount',
          title: map['title'] as String,
          questions: questions,
        );
        await DatabaseService.instance.saveTicket(ticket);
        db.tickets.add(ticket);
        importedCount++;
      }
      if (importedCount == 0) {
        if (lastImportSkipped.isNotEmpty) {
          return 'Не удалось импортировать билеты:\n${lastImportSkipped.join('\n')}';
        }
        return 'В файле не найдено билетов';
      }
      notifyListeners();
      return null;
    } catch (e) {
      return 'Ошибка парсинга JSON: $e';
    }
  }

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

        final enrollHash = map['enroll_token_hash'] as String?;
        if (enrollHash != null && enrollHash.isNotEmpty) {
          final id = (map['id'] as String?) ??
              '${DateTime.now().microsecondsSinceEpoch}_$importedCount';
          final existing = await DatabaseService.instance.findById(id);
          if (existing != null) {
            lastImportSkipped
                .add('Студент «${map['full_name'] ?? id}»: уже существует');
            continue;
          }
          final expiresRaw = map['enroll_expires_at'] as String?;
          final student = Student(
            id: id,
            login: (map['login'] as String?) ?? id,
            name:
            (map['full_name'] as String?) ?? (map['name'] as String?) ?? '',
            group: (map['group'] as String?) ?? '',
            role: UserRole.student,
            enrollTokenHash: enrollHash,
            enrollExpiresAt:
            expiresRaw != null ? DateTime.tryParse(expiresRaw) : null,
          );
          await DatabaseService.instance.upsertStudents([student]);
          final memIdx = db.students.indexWhere((e) => e.id == student.id);
          if (memIdx == -1) {
            db.students.add(student);
          } else {
            db.students[memIdx] = student;
          }
          importedCount++;
          continue;
        }

        final err = JsonValidator.validateStudentJson(map);
        if (err != null) {
          lastImportSkipped
              .add('Студент ${i + 1} «${map['login'] ?? '?'}»: $err');
          continue;
        }
        final login = map['login'] as String;
        final existing = await DatabaseService.instance.findByLogin(login);
        if (existing != null) {
          lastImportSkipped.add('Студент «$login»: логин уже занят');
          continue;
        }
        final password = map['password'] as String?;
        final id = '${DateTime.now().microsecondsSinceEpoch}_$importedCount';
        final hash = (password == null || password.isEmpty)
            ? null
            : PasswordHasher.hash(password);
        await DatabaseService.instance.insertStudentRaw(
          id: id,
          fullName: map['name'] as String,
          passwordHash: hash ?? '',
          group: map['group'] as String,
          login: login,
          role: 'student',
        );
        db.students.add(Student(
          id: id,
          login: login,
          name: map['name'] as String,
          group: map['group'] as String,
          role: UserRole.student,
          enrolled: hash != null,
        ));
        importedCount++;
      }
      if (importedCount == 0 && lastImportSkipped.isNotEmpty) {
        return 'Не удалось импортировать студентов:\n${lastImportSkipped.join('\n')}';
      }
      if (importedCount == 0) return 'В файле не найдено студентов';
      _invalidateStudentCache();
      notifyListeners();
      return null;
    } catch (e) {
      return 'Ошибка парсинга JSON: $e';
    }
  }

  // ============================================================================
  // ОБНОВЛЕНИЕ ИЗ 1С (applySync*)
  // ============================================================================

  Future<void> applySyncStudents(List<Student> incoming) async {
    var changed = false;
    for (final s in incoming) {
      final idx = db.students.indexWhere((e) =>
      e.id == s.id ||
          (s.login.isNotEmpty &&
              e.login.toLowerCase() == s.login.toLowerCase()));
      if (idx == -1) {
        db.students.add(s);
        await DatabaseService.instance.upsertStudents([s]);
        changed = true;
      } else {
        final local = db.students[idx];
        final merged = s.copyWith(
          enrolled: local.enrolled,
          isPro: local.isPro,
          enrollTokenHash:
          (s.enrollTokenHash == null || s.enrollTokenHash!.isEmpty)
              ? local.enrollTokenHash
              : s.enrollTokenHash,
          enrollExpiresAt: s.enrollExpiresAt ?? local.enrollExpiresAt,
        );
        db.students[idx] = merged;
        await DatabaseService.instance.upsertStudents([merged]);
        changed = true;
      }
    }
    if (changed) {
      _invalidateStudentCache();
      notifyListeners();
    }
  }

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
      await DatabaseService.instance.saveTicket(t);
    }
    if (changed) notifyListeners();
  }

  Future<void> applySyncResults(List<ExamResult> incoming) async {
    final allResults = <ExamResult>[...db.results];
    for (final r in incoming) {
      final idx = allResults.indexWhere((e) => e.id == r.id);
      if (idx != -1) {
        allResults[idx] = r;
      } else {
        allResults.add(r);
      }
    }

    final latestResults = <String, ExamResult>{};
    final retakesAllowed = <String>{};

    for (final r in allResults) {
      final key = '${r.studentId}_${r.ticketId}';
      if (r.isRetakeAllowed) retakesAllowed.add(key);
      final existing = latestResults[key];
      if (existing == null || r.date.isAfter(existing.date)) {
        latestResults[key] = r;
      }
    }

    final newDbResults = latestResults.entries.map((entry) {
      final r = entry.value;
      if (retakesAllowed.contains(entry.key) && !r.isRetakeAllowed) {
        return r.copyWith(isRetakeAllowed: true);
      }
      return r;
    }).toList();

    final oldIds = db.results.map((r) => r.id).toSet();
    final newIds = newDbResults.map((r) => r.id).toSet();
    var changed = oldIds.length != newIds.length || !oldIds.containsAll(newIds);

    if (!changed) {
      for (final newR in newDbResults) {
        final oldR = db.results.firstWhere(
              (e) => e.id == newR.id,
          orElse: () => newR,
        );
        if (oldR.isRetakeAllowed != newR.isRetakeAllowed) {
          changed = true;
          break;
        }
      }
    }

    if (!changed) return;

    final newlyAllowed = <ExamResult>[];
    for (final newR in newDbResults) {
      final oldR = db.results.where((e) => e.id == newR.id).firstOrNull;
      if (newR.isRetakeAllowed && (oldR == null || !oldR.isRetakeAllowed)) {
        newlyAllowed.add(newR);
      }
    }

    final newIdSet = newDbResults.map((r) => r.id).toSet();
    final raw = await _rawDb;
    for (final old in db.results) {
      if (!newIdSet.contains(old.id)) {
        await raw.delete('results', where: 'id = ?', whereArgs: [old.id]);
      }
    }

    db.results = newDbResults;
    for (final r in newDbResults) {
      await DatabaseService.instance.saveResult(r);
    }
    _invalidateResultCaches();
    notifyListeners();

    for (final r in newlyAllowed) {
      final student = studentById(r.studentId);
      final ticket = ticketById(r.ticketId);
      if (student != null && ticket != null) {
        await NotificationService.showRetakeNotification(
            student.name, ticket.title);
      }
    }
  }

  Future<void> deleteStudent(String id) async {
    db.students.removeWhere((s) => s.id == id);
    db.results.removeWhere((r) => r.studentId == id);
    _invalidateStudentCache();
    _invalidateResultCaches();

    final raw = await _rawDb;
    await raw.delete('students', where: 'id = ?', whereArgs: [id]);
    await raw.delete('results', where: 'student_id = ?', whereArgs: [id]);

    if (currentUser?.id == id) {
      currentUser = null;
      currentUserNotifier.value = null;
      await _prefs?.remove(_sessionKey);
    }

    notifyListeners();
  }

  Future<String?> addStudent({
    required String name,
    required String group,
    required String login,
    required String password,
  }) async {
    final existing = await DatabaseService.instance.findByLogin(login);
    if (existing != null) return 'Такой логин уже занят';
    if (password.length < 8) return 'Пароль должен быть не короче 8 символов';

    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final hash = PasswordHasher.hash(password);
    await DatabaseService.instance.insertStudentRaw(
      id: id,
      fullName: name,
      passwordHash: hash,
      group: group,
      login: login,
      role: 'student',
    );
    db.students.add(Student(
      id: id,
      login: login,
      name: name,
      group: group,
      role: UserRole.student,
      enrolled: true,
    ));
    _invalidateStudentCache();
    notifyListeners();
    return null;
  }
}