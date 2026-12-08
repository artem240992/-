import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'services/json_validator.dart';
import 'services/notification_service.dart';

class PasswordHasher {
  static const _iterations = 10000;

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
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x46) ||
      (c >= 0x61 && c <= 0x66));

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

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

class AppStorage extends ChangeNotifier {
  AppStorage._();
  static final AppStorage instance = AppStorage._();

  static const _dbKey = 'exam_app_db_v1';
  static const _sessionKey = 'exam_app_session_v1';
  static const _codesKey = 'exam_app_teacher_codes_v1';
  static const _codeXorKey = 'exam2026';
  static const _accessKey = 'exam_app_access_codes_v1';

  final List<AccessCode> _accessCodes = [];
  late AppDatabase db;
  Student? currentUser;
  final ValueNotifier<Student?> currentUserNotifier = ValueNotifier(null);
  SharedPreferences? _prefs;
  final List<TeacherCode> _teacherCodes = [];
  List<String> lastImportSkipped = [];

  // ==================== КЭШИ ДЛЯ ОПТИМИЗАЦИИ ====================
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

  // Быстрый поиск студента (O(1))
  Student? studentById(String id) {
    _studentMapCache ??= {for (final s in db.students) s.id: s};
    return _studentMapCache![id];
  }

  // Отсортированные по дате результаты (кэшированные)
  List<ExamResult> get sortedResults {
    _sortedResultsCache ??= List<ExamResult>.from(db.results)
      ..sort((a, b) => b.date.compareTo(a.date));
    return _sortedResultsCache!;
  }

  // Результаты по студенту (кэш)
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

  // Лучшие результаты по каждому билету для студента (кэш)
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

  // Студенты, доступные преподавателю (с учётом групп)
  List<Student> visibleStudentsForTeacher(Student teacher) {
    final base = db.students.where((s) => s.role == 'student');
    if (teacher.allowedGroups.isEmpty) return base.toList();
    final allowed = teacher.allowedGroups.toSet();
    return base.where((s) => allowed.contains(s.group)).toList();
  }

  // Результаты, доступные преподавателю (с учётом групп, отсортированы по дате)
  List<ExamResult> visibleResultsForTeacher(Student teacher) {
    if (teacher.allowedGroups.isEmpty) {
      return List<ExamResult>.from(sortedResults);
    }
    final allowed = teacher.allowedGroups.toSet();
    final visibleIds = <String>{};
    for (final s in db.students) {
      if (s.role == 'student' && allowed.contains(s.group)) {
        visibleIds.add(s.id);
      }
    }
    return sortedResults
        .where((r) => visibleIds.contains(r.studentId))
        .toList();
  }
  // ============================================================

  Future<void> updateTeacherGroups(List<String> groups) async {
    final user = currentUser;
    if (user == null || user.role == 'student') return;

    final idx = db.students.indexWhere((s) => s.id == user.id);
    if (idx == -1) return;

    db.students[idx] = Student(
      id: user.id,
      login: user.login,
      password: user.password,
      name: user.name,
      group: user.group,
      role: user.role,
      isPro: user.isPro,
      allowedGroups: groups,
    );

    currentUser = db.students[idx];
    currentUserNotifier.value = currentUser;
    _invalidateStudentCache();
    await _persist();
    notifyListeners();
  }

  Future<void> load() async {
    _invalidateStudentCache();
    _invalidateResultCaches();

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
    await _migratePasswords();
    final sessionId = _prefs!.getString(_sessionKey);
    if (sessionId != null) {
      currentUser = _findStudent(sessionId);
      currentUserNotifier.value = currentUser;
    }
    await _loadCodes();
    await _loadAccessCodes();
  }

  Future<void> _migratePasswords() async {
    var migrated = false;
    for (var i = 0; i < db.students.length; i++) {
      final s = db.students[i];
      if (s.password.isEmpty || PasswordHasher.isHashed(s.password)) continue;
      db.students[i] = Student(
        id: s.id,
        login: s.login,
        password: PasswordHasher.hash(s.password),
        name: s.name,
        group: s.group,
        role: s.role,
        isPro: s.isPro,
        allowedGroups: s.allowedGroups,
      );
      migrated = true;
    }
    if (migrated) {
      _invalidateStudentCache();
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

  bool _passwordMatches(Student s, String input) {
    if (PasswordHasher.isHashed(s.password)) {
      return PasswordHasher.verify(input, s.password);
    }
    final plainOk = s.password == input;
    if (plainOk) {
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
          allowedGroups: s.allowedGroups,
        );
        _invalidateStudentCache();
        _persist();
      }
    }
    return plainOk;
  }

  String _preparePassword(String password) {
    if (password.isEmpty || PasswordHasher.isHashed(password)) return password;
    return PasswordHasher.hash(password);
  }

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
    debugPrint(
        'Создан код: $code, expiresAt: ${_accessCodes.last.expiresAt}, isExpired: ${_accessCodes.last.isExpired}');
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
        isPro: true,
        allowedGroups: old.allowedGroups,
      );
      if (currentUser?.id == studentId) {
        currentUser = db.students[index];
        currentUserNotifier.value = currentUser;
      }
      _invalidateStudentCache();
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

  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = currentUser;
    if (user == null) return 'Пользователь не авторизован';
    if (!_passwordMatches(user, currentPassword))
      return 'Текущий пароль неверный';
    if (newPassword.length < 8)
      return 'Новый пароль должен быть не короче 8 символов';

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
      allowedGroups: user.allowedGroups,
    );

    currentUser = db.students[idx];
    currentUserNotifier.value = currentUser;
    _invalidateStudentCache();
    await _persist();
    notifyListeners();
    return null;
  }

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
          allowedGroups: s.allowedGroups,
        );
        db.students[idx] = claimed;
        _invalidateStudentCache();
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
    _invalidateStudentCache();
    await _persist();
    currentUser = s;
    await _prefs?.setString(_sessionKey, s.id);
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
    if (l.isEmpty || password.length < 4) return false;
    if (db.students.any((s) => s.login.toLowerCase() == l || s.id == l))
      return false;
    db.students.add(Student(
      id: 'teacher_${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      group: '',
      login: l,
      password: PasswordHasher.hash(password),
      role: 'teacher',
    ));
    _invalidateStudentCache();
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
    _invalidateResultCaches();
    await _persist();
    notifyListeners();
  }

  Future<void> clearStudentResults(String studentId) async {
    db.results.removeWhere((r) => r.studentId == studentId);
    _invalidateResultCaches();
    await _persist();
    notifyListeners();
  }

  Future<void> allowRetake(String resultId) async {
    final idx = db.results.indexWhere((r) => r.id == resultId);
    if (idx != -1) {
      db.results[idx] = db.results[idx].copyWith(isRetakeAllowed: true);
      _invalidateResultCaches();
      await _persist();
      notifyListeners();
    }
  }

  Future<void> consumeRetake(String studentId, String ticketId) async {
    var changed = false;
    for (var i = 0; i < db.results.length; i++) {
      if (db.results[i].studentId == studentId &&
          db.results[i].ticketId == ticketId &&
          db.results[i].isRetakeAllowed) {
        db.results[i] = db.results[i].copyWith(isRetakeAllowed: false);
        changed = true;
      }
    }
    if (changed) {
      _invalidateResultCaches();
      await _persist();
      notifyListeners();
    }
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
    _invalidateStudentCache();
    await _persist();
    notifyListeners();
    return null;
  }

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
        allowedGroups: raw.allowedGroups,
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
          allowedGroups: s.allowedGroups.isNotEmpty
              ? s.allowedGroups
              : local.allowedGroups,
        );
        changed = true;
      }
    }
    if (changed) {
      _invalidateStudentCache();
      await _persist();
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
    }
    if (changed) {
      await _persist();
      notifyListeners();
    }
  }

  Future<void> applySyncResults(List<ExamResult> incoming) async {
    var changed = false;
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
    final retakesAllowed = <String>{}; // Ключи studentId_ticketId

    for (final r in allResults) {
      final key = '${r.studentId}_${r.ticketId}';
      if (r.isRetakeAllowed) {
        retakesAllowed.add(key);
      }
      final existing = latestResults[key];
      if (existing == null || r.date.isAfter(existing.date)) {
        latestResults[key] = r;
      }
    }

    // Применяем разрешение пересдачи к самой новой попытке
    final newDbResults = latestResults.entries.map((entry) {
      final r = entry.value;
      if (retakesAllowed.contains(entry.key) && !r.isRetakeAllowed) {
        return r.copyWith(isRetakeAllowed: true);
      }
      return r;
    }).toList();

    if (newDbResults.length != db.results.length) {
      changed = true;
    } else {
      for (var i = 0; i < newDbResults.length; i++) {
        final old = db.results.firstWhere((e) => e.id == newDbResults[i].id,
            orElse: () => newDbResults[i]);
        if (old.isRetakeAllowed != newDbResults[i].isRetakeAllowed) {
          changed = true;
          break;
        }
      }
    }

    if (changed) {
      final newlyAllowed = <ExamResult>[];
      for (final newR in newDbResults) {
        final oldR = db.results.where((e) => e.id == newR.id).firstOrNull;
        if (newR.isRetakeAllowed && (oldR == null || !oldR.isRetakeAllowed)) {
          newlyAllowed.add(newR);
        }
      }

      db.results = newDbResults;
      _invalidateResultCaches();
      await _persist();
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
  }

  Future<void> deleteStudent(String id) async {
    db.students.removeWhere((s) => s.id == id);
    db.results.removeWhere((r) => r.studentId == id);
    _invalidateStudentCache();
    _invalidateResultCaches();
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
    _invalidateResultCaches();
    await _persist();
    notifyListeners();
  }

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
        db.tickets.add(Ticket(
          id: 'import_${DateTime.now().microsecondsSinceEpoch}_$importedCount',
          title: map['title'] as String,
          questions: questions,
        ));
        importedCount++;
      }
      if (importedCount == 0) {
        if (lastImportSkipped.isNotEmpty) {
          return 'Не удалось импортировать билеты:\n${lastImportSkipped.join('\n')}';
        }
        return 'В файле не найдено билетов';
      }
      await _persist();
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
        return 'Не удалось импортировать студентов:\n${lastImportSkipped.join('\n')}';
      }
      if (importedCount == 0) return 'В файле не найдено студентов';
      _invalidateStudentCache();
      await _persist();
      notifyListeners();
      return null;
    } catch (e) {
      return 'Ошибка парсинга JSON: $e';
    }
  }
}
