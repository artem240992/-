import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models.dart';
import '../services/database_service.dart';
import '../services/yandex_disk_service.dart';
import '../services/sync_settings.dart';
import '../services/json_validator.dart';
import '../storage.dart';
import '../core/security/hmac_verifier.dart';
import '../services/hmac_settings.dart';
import 'connection_settings.dart';

/// Прогресс синхронизации для UI.
class SyncProgress {
  final int total;
  final int current;
  final String currentFile;
  final String phase;

  const SyncProgress({
    this.total = 0,
    this.current = 0,
    this.currentFile = '',
    this.phase = '',
  });

  double get fraction => total == 0 ? 0 : current / total;
  bool get isActive => phase.isNotEmpty && phase != 'done';

  @override
  bool operator ==(Object other) =>
      other is SyncProgress &&
      total == other.total &&
      current == other.current &&
      currentFile == other.currentFile &&
      phase == other.phase;

  @override
  int get hashCode => Object.hash(total, current, currentFile, phase);
}

class PublicSyncService {
  static final ValueNotifier<SyncProgress> progress =
      ValueNotifier(const SyncProgress());

  /// Глобальный мьютекс: если синхронизация уже идёт, второй вызов
  /// дождётся того же результата (не будет параллельных запросов).
  static Future<SyncStats>? _ongoingSync;

  static const _base = 'https://cloud-api.yandex.net/v1/disk/public/resources';
  static bool isTestMode = false;

  static const _encodedDefault =
      'DQwVHUEKHRkBERIGHElTWAEdGUNARR1SSjNYLnRDek8/GwcaRQlV';

  static String get encodedDefault => _encodedDefault;

  static const _key = 'exam2026';

  static String _decodeLink(String input) {
    if (input.startsWith('http')) return input;
    try {
      final raw = base64Decode(input.replaceAll('\n', ' ').trim());
      return String.fromCharCodes([
        for (var i = 0; i < raw.length; i++)
          raw[i] ^ _key.codeUnitAt(i % _key.length),
      ]);
    } catch (_) {
      return '';
    }
  }

  static Map<String, dynamic>? _asMap(Object? v) =>
      v is Map ? Map<String, dynamic>.from(v) : null;

  static int _asInt(Object? v) =>
      v is int ? v : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);

  static String _digits(String s) {
    final d = s.replaceAll(RegExp(r'\D'), '');
    return d.isEmpty ? '' : int.tryParse(d).toString();
  }

  static Future<String> currentPublicKey() async {
    final saved = await SyncSettings.getUrl();
    return _decodeLink((saved ?? encodedDefault).trim());
  }

  static Future<String> resolveDefaultEncoded() async {
    final saved = await ConnectionSettings.getDefaultUrl();
    if (saved != null && saved.trim().isNotEmpty) return saved.trim();
    return encodedDefault;
  }

  static Future<SyncStats> syncFromPublicUrl(String input) async {
    if (isTestMode) {
      return const SyncStats(
          tickets: 0, students: 0, results: 0, codes: 0, lessons: 0);
    }

    if (_ongoingSync != null) {
      debugPrint('YandexSync: reusing ongoing sync');
      return _ongoingSync!;
    }

    final url = _decodeLink(input.trim());
    if (url.isEmpty || !url.startsWith('http')) {
      throw Exception('Неверный код доступа');
    }

    final future = _doSync(url);
    _ongoingSync = future;
    try {
      return await future;
    } finally {
      _ongoingSync = null;
    }
  }

  static Future<SyncStats> _doSync(String url) async {
    try {
      return await _syncAll(url);
    } on SocketException {
      debugPrint('YandexSync: SocketException — нет сети');
      throw Exception('Отсутствует подключение к интернету');
    } on TimeoutException {
      debugPrint('YandexSync: TimeoutException — нет сети или медленно');
      throw Exception('Отсутствует подключение к интернету');
    } on HttpException {
      debugPrint('YandexSync: HttpException — нет сети');
      throw Exception('Отсутствует подключение к интернету');
    } finally {
      if (progress.value.isActive) {
        progress.value = const SyncProgress(phase: 'done');
      }
    }
  }

  static Future<SyncStats> _syncAll(String url) async {
    var tickets = 0;
    var students = 0;
    var results = 0;
    var codes = 0;
    var lessons = 0;
    final newStudents = <Student>[];
    final newTickets = <Ticket>[];
    final pendingResults = <_PendingResult>[];

    progress.value = const SyncProgress(phase: 'scan');

    final files = <_RemoteFile>[];
    await _walk(url, '', files, 0);
    debugPrint('YandexSync: found ${files.length} json files');

    progress.value = SyncProgress(
      total: files.length,
      current: 0,
      phase: 'download',
    );

    var idx = 0;
    for (final f in files) {
      idx++;
      progress.value = SyncProgress(
        total: files.length,
        current: idx,
        currentFile: f.name,
        phase: 'download',
      );
      final lowerName = f.name.toLowerCase();

      if (lowerName.endsWith('.ecod')) {
        final body = await _downloadFile(url, f.path);
        if (body == null) continue;
        final decoded = AppStorage.decodeCode(body);
        if (decoded.isEmpty) {
          debugPrint('YandexSync: bad ecod "${f.name}"');
          continue;
        }
        try {
          final obj = jsonDecode(decoded);
          if (obj is Map<String, dynamic>) {
            final code = TeacherCode.fromJson(obj);
            await AppStorage.instance.mergeRemoteTeacherCode(code);
            codes++;
            debugPrint('YandexSync: teacher code ok "${f.name}"');

            if (code.used) {
              try {
                await deleteTeacherCodeRemote(code.code);
                debugPrint(
                    'YandexSync: used code "${code.code}" removed from public folder');
              } catch (e) {
                debugPrint(
                    'YandexSync: used code delete failed "${code.code}": $e');
              }
            }
          }
        } catch (e) {
          debugPrint('YandexSync: ecod parse error "${f.name}": $e');
        }
        continue;
      }

      if (lowerName.endsWith('.acod')) {
        final body = await _downloadFile(url, f.path);
        if (body == null) continue;
        final decoded = AppStorage.decodeCode(body);
        if (decoded.isEmpty) {
          debugPrint('YandexSync: bad acod "${f.name}"');
          continue;
        }
        try {
          final obj = jsonDecode(decoded);
          if (obj is Map<String, dynamic>) {
            await AppStorage.instance
                .mergeRemoteAccessCode(AccessCode.fromJson(obj));
            debugPrint('YandexSync: access code ok "${f.name}"');
          }
        } catch (e) {
          debugPrint('YandexSync: acod parse error "${f.name}": $e');
        }
        continue;
      }

      // Один раз скачиваем файл
      final body = await _downloadFile(url, f.path);
      if (body == null) continue;

      // Проверка HMAC-подписи (если включена / присутствует)
      await _verifySignatureIfPresent(url, f, body);

      final dynamic decoded;
      try {
        decoded = jsonDecode(body);
      } catch (e) {
        debugPrint('YandexSync: bad json in "${f.name}": $e');
        continue;
      }

      // ==================== МАССИВ БИЛЕТОВ ====================
      if (decoded is List) {
        for (final item in decoded) {
          if (item is! Map) continue;
          final map = Map<String, dynamic>.from(item);

          final err = JsonValidator.validateTicketJson(map);
          if (err != null) {
            debugPrint('YandexSync: ticket skipped in "${f.name}": $err');
            continue;
          }

          try {
            Ticket t = _ticketFromJson(map);
            if (!map.containsKey('allowed_groups')) {
              for (final existing in AppStorage.instance.db.tickets) {
                if (existing.id == t.id) {
                  t = t.copyWith(allowedGroups: existing.allowedGroups);
                  break;
                }
              }
            }
            await DatabaseService.instance.saveTicket(t);
            newTickets.add(t);
            tickets++;
            debugPrint('YandexSync: ticket ok in array "${f.name}"');
          } catch (e) {
            debugPrint(
                'YandexSync: ticket parse error in array "${f.name}": $e');
          }
        }
        continue;
      }

      // Одиночный объект
      if (decoded is! Map<String, dynamic>) {
        debugPrint('YandexSync: unknown format in "${f.name}"');
        continue;
      }
      final json = decoded;

      if (json.containsKey('questions')) {
        final err = JsonValidator.validateTicketJson(json);
        if (err != null) {
          debugPrint('YandexSync: ticket skipped "${f.name}": $err');
          continue;
        }
        try {
          Ticket t = _ticketFromJson(json);
          if (!json.containsKey('allowed_groups')) {
            for (final existing in AppStorage.instance.db.tickets) {
              if (existing.id == t.id) {
                t = t.copyWith(allowedGroups: existing.allowedGroups);
                break;
              }
            }
          }
          await DatabaseService.instance.saveTicket(t);
          newTickets.add(t);
          tickets++;
          debugPrint('YandexSync: ticket ok "${f.name}"');
        } catch (e) {
          debugPrint('YandexSync: ticket parse error "${f.name}": $e');
        }
      } else if (json['students'] is List) {
        for (final s in (json['students'] as List)) {
          if (s is! Map) continue;
          final sm = Map<String, dynamic>.from(s);
          final err = _validateStudent(sm);
          if (err != null) {
            debugPrint('YandexSync: student skipped in "${f.name}": $err');
            continue;
          }
          newStudents.add(_studentFromJson(sm));
          students++;
        }
        debugPrint('YandexSync: students list ok "${f.name}"');
      } else if (json['login'] != null ||
          json['enroll_token_hash'] != null ||
          json['full_name'] != null) {
        final err = _validateStudent(json);
        if (err != null) {
          debugPrint('YandexSync: student skipped "${f.name}": $err');
          continue;
        }
        newStudents.add(_studentFromJson(json));
        students++;
        debugPrint('YandexSync: single student ok "${f.name}"');
      } else if (json['lessons'] is List) {
        for (final l in (json['lessons'] as List)) {
          if (l is! Map) continue;
          try {
            final lesson = Lesson.fromJson(Map<String, dynamic>.from(l));
            await DatabaseService.instance.saveLesson(lesson);
            lessons++;
            debugPrint('YandexSync: lesson ok "${f.name}"');
          } catch (e) {
            debugPrint('YandexSync: lesson parse error "${f.name}": $e');
          }
        }
      } else if (json['result'] is Map) {
        final r = _parseResultFile(json);
        if (r != null) {
          pendingResults.add(r);
          results++;
          debugPrint('YandexSync: result ok "${f.name}"');
        } else {
          debugPrint('YandexSync: result incomplete "${f.name}"');
        }
      } else {
        debugPrint(
            'YandexSync: unknown format "${f.name}", keys: ${json.keys.toList()}');
      }
    }

    progress.value = SyncProgress(
      total: files.length,
      current: files.length,
      phase: 'apply',
    );

    if (newStudents.isNotEmpty) {
      await DatabaseService.instance.upsertStudents(newStudents);
      await AppStorage.instance.applySyncStudents(newStudents);
    }
    if (newTickets.isNotEmpty) {
      await AppStorage.instance.applySyncTickets(newTickets);
    }

    if (pendingResults.isNotEmpty) {
      final studentsDb = AppStorage.instance.db.students;
      final ticketsDb = AppStorage.instance.db.tickets;
      final resolved = <ExamResult>[];
      for (final p in pendingResults) {
        Student? s;
        for (final st in studentsDb) {
          if (st.id == p.studentLogin ||
              st.login.toLowerCase() == p.studentLogin.toLowerCase()) {
            s = st;
            break;
          }
        }
        s ??= _findByName(studentsDb, p.studentName);
        if (s == null) {
          debugPrint(
              'YandexSync: result skipped, student "${p.studentLogin}" not found');
          continue;
        }

        final keyDigits = _digits(p.ticketKey);
        Ticket? t;

        for (final tk in ticketsDb) {
          if (tk.id == p.ticketKey) {
            t = tk;
            break;
          }
        }

        if (t == null) {
          for (final tk in ticketsDb) {
            if (tk.title == p.ticketKey) {
              t = tk;
              break;
            }
          }
        }

        if (t == null && keyDigits.isNotEmpty) {
          for (final tk in ticketsDb) {
            if (_digits(tk.id) == keyDigits || _digits(tk.title) == keyDigits) {
              t = tk;
              break;
            }
          }
        }

        if (t == null) {
          debugPrint(
              'YandexSync: result skipped, ticket "${p.ticketKey}" not found');
          continue;
        }

        resolved.add(ExamResult(
          id: p.id,
          studentId: s.id,
          ticketId: t.id,
          score: p.score,
          total: p.total,
          percent: p.percent ??
              (p.total > 0 ? (p.score * 100 / p.total).round() : 0),
          passed: p.passed ?? (p.total > 0 && p.score * 100 / p.total >= 60),
          answers: const [],
          date: p.date,
          isRetakeAllowed: p.isRetakeAllowed,
        ));
      }
      if (resolved.isNotEmpty) {
        await AppStorage.instance.applySyncResults(resolved);
        debugPrint('YandexSync: applied ${resolved.length} results');
      }
    }

    progress.value = const SyncProgress(phase: 'done');

    return SyncStats(
      tickets: tickets,
      students: students,
      results: results,
      codes: codes,
      lessons: lessons,
    );
  }

  static Future<void> publishRetake(ExamResult result) async {
    final storage = AppStorage.instance;
    final student = storage.db.students.firstWhere(
      (s) => s.id == result.studentId,
      orElse: () => const Student(
        id: '',
        login: '',
        name: '',
        group: '',
        role: UserRole.student,
      ),
    );
    final ticket = storage.ticketById(result.ticketId);

    if (ticket != null && student.id.isNotEmpty) {
      await YandexDiskService().uploadRetake(
        result: result,
        ticket: ticket,
        student: student,
      );
    }
  }

  static Future<void> publishAccessCode(AccessCode c) async {
    await YandexDiskService().uploadAccessCode(c);
  }

  static Future<void> deleteAccessCodeRemote(String code) async {
    await YandexDiskService().deleteAccessCode(code);
  }

  static Future<void> publishTeacherCode(TeacherCode c) async {
    await YandexDiskService().uploadTeacherCode(c);
  }

  static Future<void> deleteTeacherCodeRemote(String code) async {
    await YandexDiskService().deleteTeacherCode(code);
  }

  static Student? _findByName(List<Student> list, String name) {
    final n = name.toLowerCase().trim();
    if (n.isEmpty) return null;
    for (final st in list) {
      if (st.name.toLowerCase().trim() == n) return st;
    }
    return null;
  }

  /// Проверяет подпись для файла. Если `.sig` рядом нет:
  /// - `hmacEnforce == true` → бросает исключение;
  /// - иначе — предупреждение в лог, продолжаем.
  /// Если `.sig` есть, но секрет не задан — аналогично.
  static Future<void> _verifySignatureIfPresent(
    String publicKey,
    _RemoteFile f,
    String content,
  ) async {
    // Подписываем только .json (не .ecod/.acod)
    if (!f.name.toLowerCase().endsWith('.json')) return;

    final sigPath = '${f.path}.sig';
    final sigBody = await _downloadFile(publicKey, sigPath);
    final secret = await HmacSettings.getSecret();
    final enforce = await HmacSettings.isEnforced();

    if (sigBody == null) {
      if (enforce) {
        throw Exception('HMAC: missing signature for ${f.name}');
      }
      if (secret != null) {
        debugPrint('YandexSync: no signature for ${f.name} (not enforced)');
      }
      return;
    }

    if (secret == null || secret.isEmpty) {
      if (enforce) {
        throw Exception('HMAC: secret is not configured');
      }
      debugPrint('YandexSync: signature present for ${f.name}, '
          'but no secret configured — skip verification');
      return;
    }

    final ok = HmacVerifier.verify(
      content: content,
      signatureHex: sigBody,
      secret: secret,
    );

    if (!ok) {
      throw Exception('HMAC: verification failed for ${f.name}');
    }
    debugPrint('YandexSync: signature ok for ${f.name}');
  }

  static _PendingResult? _parseResultFile(Map<String, dynamic> data) {
    final student = _asMap(data['student']);
    final ticket = _asMap(data['ticket']);
    final result = _asMap(data['result']);
    if (student == null || result == null) return null;

    final login = (student['login'] ?? student['id'] ?? '').toString().trim();
    final name = (student['name'] ?? student['fio'] ?? '').toString().trim();
    if (login.isEmpty && name.isEmpty) return null;

    final ticketKey =
        (ticket?['id'] ?? ticket?['title'] ?? '').toString().trim();

    final score = _asInt(result['score']);
    final total = _asInt(result['total'] ?? result['maxScore'] ?? 0);
    final dateRaw = (result['date'] ??
            result['finishedAt'] ??
            result['finished_at'] ??
            result['timestamp'] ??
            '')
        .toString();
    final date = DateTime.tryParse(dateRaw) ?? DateTime.now();

    final id = (result['id'] ??
            'sync_${login}_${ticketKey}_${date.millisecondsSinceEpoch}')
        .toString();

    final percentRaw = result['percent'];
    final percent =
        percentRaw is num ? percentRaw.toInt() : int.tryParse('$percentRaw');

    final passedRaw = result['passed'];
    final passed = passedRaw is bool
        ? passedRaw
        : (passedRaw is num ? passedRaw != 0 : null);

    final retakeRaw = result['is_retake_allowed'];
    final isRetakeAllowed = retakeRaw is bool ? retakeRaw : false;

    return _PendingResult(
      studentLogin: login,
      studentName: name,
      ticketKey: ticketKey,
      score: score,
      total: total,
      percent: percent,
      passed: passed,
      isRetakeAllowed: isRetakeAllowed,
      date: date,
      id: id,
    );
  }

  static Future<void> _walk(
      String publicKey, String path, List<_RemoteFile> out, int depth) async {
    if (depth > 5) return;
    final uri = Uri.parse(_base).replace(queryParameters: {
      'public_key': publicKey,
      if (path.isNotEmpty) 'path': path,
      'limit': '1000',
    });
    final resp = await http.get(uri, headers: {
      'Accept': 'application/json'
    }).timeout(const Duration(seconds: 20));
    debugPrint('YandexSync: list "$path" HTTP ${resp.statusCode}');
    if (resp.statusCode != 200) {
      throw Exception(
          'Папка недоступна (HTTP ${resp.statusCode}). Проверьте, что это ссылка на публичную папку Диска: $publicKey');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final embedded = data['_embedded'];
    if (embedded is! Map || embedded['items'] is! List) return;

    for (final item in (embedded['items'] as List)) {
      if (item is! Map) continue;
      final type = (item['type'] as String?) ?? '';
      final name = (item['name'] as String?) ?? '';
      final itemPath = (item['path'] as String?) ?? '';

      if (type == 'dir') {
        await _walk(publicKey, itemPath, out, depth + 1);
      } else if (name.toLowerCase().endsWith('.json') ||
          name.toLowerCase().endsWith('.ecod') ||
          name.toLowerCase().endsWith('.acod')) {
        out.add(_RemoteFile(name: name, path: itemPath));
      }
    }
  }

  /// Загрузка файла. При сетевой ошибке возвращает null (пропустить
  /// файл и продолжить синхронизацию остальных), а не роняет весь цикл.
  static Future<String?> _downloadFile(String publicKey, String path) async {
    try {
      final uri = Uri.parse('$_base/download')
          .replace(queryParameters: {'public_key': publicKey, 'path': path});
      final resp = await http.get(uri, headers: {
        'Accept': 'application/json'
      }).timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) {
        debugPrint(
            'YandexSync: get-download-href "$path" HTTP ${resp.statusCode}');
        return null;
      }
      final href = (jsonDecode(resp.body) as Map<String, dynamic>)['href'];
      if (href is! String) return null;
      final fileResp =
          await http.get(Uri.parse(href)).timeout(const Duration(seconds: 30));
      debugPrint('YandexSync: download "$path" HTTP ${fileResp.statusCode}');
      return fileResp.statusCode == 200
          ? utf8.decode(fileResp.bodyBytes)
          : null;
    } catch (e) {
      debugPrint('YandexSync: download error "$path": $e');
      return null;
    }
  }

  static String? _validateStudent(Map<String, dynamic> s) {
    final hasToken = s['enroll_token_hash'] is String &&
        (s['enroll_token_hash'] as String).isNotEmpty;
    if (hasToken) {
      if (s['id'] == null || s['id'].toString().isEmpty) {
        return 'нет поля id';
      }
      return null;
    }

    if (s['id'] != null &&
        s['id'].toString().isNotEmpty &&
        (s['full_name'] != null || s['name'] != null)) {
      return null;
    }

    return JsonValidator.validateStudentJson(s);
  }

  static Student _studentFromJson(Map<String, dynamic> s) {
    final id = (s['id'] ?? s['login'] ?? DateTime.now().microsecondsSinceEpoch)
        .toString();
    final login = (s['login'] as String?) ?? '';
    final name =
        (s['full_name'] as String?) ?? (s['name'] as String?) ?? 'Без имени';
    final expiresRaw = s['enroll_expires_at'] as String?;
    final enrollHash = s['enroll_token_hash'] as String?;

    return Student(
      id: id,
      name: name,
      group: (s['group'] as String?) ?? '',
      login: login.isNotEmpty ? login : id,
      role: UserRoleX.fromCode(s['role'] as String?),
      allowedGroups:
          (s['allowed_groups'] as List?)?.map((e) => e.toString()).toList() ??
              const [],
      enrollTokenHash: enrollHash,
      enrollExpiresAt:
          expiresRaw != null ? DateTime.tryParse(expiresRaw) : null,
      enrolled: s['enrolled'] as bool? ?? false,
      enrollRevoked: s['enroll_revoked'] as bool? ?? false,
    );
  }

  static Ticket _ticketFromJson(Map<String, dynamic> data) {
    final questions = (data['questions'] as List)
        .map((q) => Question(
              text: q['text'] as String,
              options: List<String>.from(q['options'] as List),
              correct: q['correct'] as int,
              hint: q['hint'] as String?,
            ))
        .toList();
    return Ticket(
      id: (data['id'] ??
              data['title'] ??
              'ticket_${DateTime.now().millisecondsSinceEpoch}')
          .toString(),
      title: data['title'] as String? ?? 'Билет',
      questions: questions,
      allowedGroups: (data['allowed_groups'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }
}

class _RemoteFile {
  final String name;
  final String path;
  const _RemoteFile({required this.name, required this.path});
}

class _PendingResult {
  final String studentLogin;
  final String studentName;
  final String ticketKey;
  final int score;
  final int total;
  final int? percent;
  final bool? passed;
  final bool isRetakeAllowed;
  final DateTime date;
  final String id;

  const _PendingResult({
    required this.studentLogin,
    required this.studentName,
    required this.ticketKey,
    required this.score,
    required this.total,
    this.percent,
    this.passed,
    this.isRetakeAllowed = false,
    required this.date,
    required this.id,
  });
}

class SyncStats {
  final int tickets;
  final int students;
  final int results;
  final int codes;
  final int lessons;
  const SyncStats({
    required this.tickets,
    required this.students,
    this.results = 0,
    this.codes = 0,
    this.lessons = 0,
  });
}
