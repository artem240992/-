/// Проходной балл, %
const int kPassPercent = 60;

/// Время на билет, секунды
const int kTimeLimit = 15 * 60;

// ============================================================================
// ВОПРОСЫ И БИЛЕТЫ
// ============================================================================

class Question {
  final String text;
  final List<String> options;
  final int correct;
  final String? hint;

  const Question({
    required this.text,
    required this.options,
    required this.correct,
    this.hint,
  });

  Question shuffled() {
    final indices = List<int>.generate(options.length, (i) => i)..shuffle();
    final newOptions = indices.map((i) => options[i]).toList();
    final newCorrect = indices.indexOf(correct);
    return Question(
      text: text,
      options: newOptions,
      correct: newCorrect,
      hint: hint,
    );
  }

  Map<String, dynamic> toJson() => {
        'text': text,
        'options': options,
        'correct': correct,
        if (hint != null && hint!.isNotEmpty) 'hint': hint,
      };

  factory Question.fromJson(Map<String, dynamic> j) => Question(
        text: j['text'] as String,
        options: List<String>.from(j['options'] as List),
        correct: j['correct'] as int,
        hint: j['hint'] as String?,
      );
}

class Ticket {
  final String id;
  final String title;
  final List<Question> questions;
  final List<String> allowedGroups;

  const Ticket({
    required this.id,
    required this.title,
    required this.questions,
    this.allowedGroups = const [],
  });

  Ticket shuffled() {
    final newQuestions = questions.map((q) => q.shuffled()).toList()..shuffle();
    return copyWith(questions: newQuestions);
  }

  Ticket copyWith({
    String? id,
    String? title,
    List<Question>? questions,
    List<String>? allowedGroups,
  }) =>
      Ticket(
        id: id ?? this.id,
        title: title ?? this.title,
        questions: questions ?? this.questions,
        allowedGroups: allowedGroups ?? this.allowedGroups,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'questions': questions.map((q) => q.toJson()).toList(),
        'allowed_groups': allowedGroups,
      };

  factory Ticket.fromJson(Map<String, dynamic> j) => Ticket(
        id: j['id'] as String,
        title: j['title'] as String,
        questions: (j['questions'] as List)
            .map((e) => Question.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        allowedGroups:
            (j['allowed_groups'] as List?)?.map((e) => e.toString()).toList() ??
                const [],
      );
}

// ============================================================================
// СТУДЕНТ / ПОЛЬЗОВАТЕЛЬ
// ============================================================================

/// Роли в системе.
enum UserRole { student, teacher, admin }

extension UserRoleX on UserRole {
  String get code => name;

  static UserRole fromCode(String? c) {
    switch (c) {
      case 'teacher':
        return UserRole.teacher;
      case 'admin':
        return UserRole.admin;
      default:
        return UserRole.student;
    }
  }
}

/// Учётная запись в приложении.
///
/// ВАЖНО: поля `password` здесь НЕТ. Пароль хранится только в локальной БД
/// как PBKDF2-хеш (см. `StudentRepository`), а приходит из 1С не пароль,
/// а одноразовый `enroll_token_hash`.
class Student {
  final String id;
  final String login;
  final String name;
  final String group;
  final UserRole role;
  final bool isPro;
  final List<String> allowedGroups;

  // Поля, актуальные только на этапе зачисления (приходят из students.json).
  // После успешного `completeEnrollment` их можно не сохранять.
  final String? enrollTokenHash;
  final DateTime? enrollExpiresAt;

  // Заполняется приложением после успешного зачисления/входа.
  final bool enrolled;

  const Student({
    required this.id,
    required this.login,
    required this.name,
    required this.group,
    required this.role,
    this.isPro = false,
    this.allowedGroups = const [],
    this.enrollTokenHash,
    this.enrollExpiresAt,
    this.enrolled = false,
  });

  bool get isTeacher => role == UserRole.teacher;
  bool get isAdmin => role == UserRole.admin;
  bool get isStudent => role == UserRole.student;

  /// Сериализация НЕ содержит пароля и не содержит токена.
  /// Эти данные нужны только внутри приложения; в JSON для Диска
  /// они не попадают.
  Map<String, dynamic> toJson() => {
        'id': id,
        'login': login,
        'name': name,
        'group': group,
        'role': role.code,
        'isPro': isPro,
        'allowed_groups': allowedGroups,
        'enrolled': enrolled,
      };

  /// Парсинг из `students.json`, который выгружает 1С.
  factory Student.fromJson(Map<String, dynamic> j) => Student(
        id: j['id'] as String,
        // В новой схеме поле login может отсутствовать — берём name.
        login: (j['login'] as String?) ?? (j['name'] as String? ?? ''),
        name: (j['full_name'] as String?) ?? (j['name'] as String? ?? ''),
        group: (j['group'] as String?) ?? '',
        role: UserRoleX.fromCode(j['role'] as String?),
        isPro: j['isPro'] as bool? ?? false,
        allowedGroups: (j['allowed_groups'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        enrollTokenHash: j['enroll_token_hash'] as String?,
        enrollExpiresAt: j['enroll_expires_at'] != null
            ? DateTime.tryParse(j['enroll_expires_at'] as String)
            : null,
        enrolled: j['enrolled'] as bool? ?? false,
      );

  /// Для сохранения в локальную БД (без хеша пароля — он отдельной колонкой).
  Map<String, dynamic> toDbRow() => {
        'id': id,
        'login': login,
        'name': name,
        'group_name': group,
        'role': role.code,
        'is_pro': isPro ? 1 : 0,
        'allowed_groups': allowedGroups.join(','),
        'enrolled': enrolled ? 1 : 0,
      };

  factory Student.fromDbRow(Map<String, dynamic> r) => Student(
        id: r['id'] as String,
        login: r['login'] as String,
        name: r['name'] as String,
        group: r['group_name'] as String? ?? '',
        role: UserRoleX.fromCode(r['role'] as String?),
        isPro: (r['is_pro'] as int? ?? 0) == 1,
        allowedGroups: (r['allowed_groups'] as String?)
                ?.split(',')
                .where((s) => s.isNotEmpty)
                .toList() ??
            const [],
        enrolled: (r['enrolled'] as int? ?? 0) == 1,
      );

  Student copyWith({
    String? id,
    String? login,
    String? name,
    String? group,
    UserRole? role,
    bool? isPro,
    List<String>? allowedGroups,
    String? enrollTokenHash,
    DateTime? enrollExpiresAt,
    bool? enrolled,
  }) =>
      Student(
        id: id ?? this.id,
        login: login ?? this.login,
        name: name ?? this.name,
        group: group ?? this.group,
        role: role ?? this.role,
        isPro: isPro ?? this.isPro,
        allowedGroups: allowedGroups ?? this.allowedGroups,
        enrollTokenHash: enrollTokenHash ?? this.enrollTokenHash,
        enrollExpiresAt: enrollExpiresAt ?? this.enrollExpiresAt,
        enrolled: enrolled ?? this.enrolled,
      );
}

// ============================================================================
// РЕЗУЛЬТАТЫ ЭКЗАМЕНА
// ============================================================================

class ExamResult {
  final String id;
  final String studentId;
  final String ticketId;
  final int score;
  final int total;
  final int percent;
  final bool passed;
  final DateTime date;
  final List<int?> answers;
  final bool isRetakeAllowed;
  final String? ticketTitle;

  const ExamResult({
    required this.id,
    required this.studentId,
    required this.ticketId,
    required this.score,
    required this.total,
    required this.percent,
    required this.passed,
    required this.date,
    required this.answers,
    this.isRetakeAllowed = false,
    this.ticketTitle,
  });

  ExamResult copyWith({
    bool? isRetakeAllowed,
    String? ticketTitle,
  }) =>
      ExamResult(
        id: id,
        studentId: studentId,
        ticketId: ticketId,
        score: score,
        total: total,
        percent: percent,
        passed: passed,
        date: date,
        answers: answers,
        isRetakeAllowed: isRetakeAllowed ?? this.isRetakeAllowed,
        ticketTitle: ticketTitle ?? this.ticketTitle,
      );

  /// Структура для Диска (как ожидает 1С).
  Map<String, dynamic> toDiskJson() => {
        'student': {
          'id': studentId,
        },
        'ticket': {
          'id': ticketId,
          'title': ticketTitle ?? '',
        },
        'result': {
          'score': score,
          'total': total,
          'percent': percent,
          'passed': passed,
          'date': date.toIso8601String(),
        },
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'studentId': studentId,
        'ticketId': ticketId,
        'score': score,
        'total': total,
        'percent': percent,
        'passed': passed,
        'date': date.toIso8601String(),
        'answers': answers,
        'is_retake_allowed': isRetakeAllowed,
        if (ticketTitle != null) 'ticket_title': ticketTitle,
      };

  factory ExamResult.fromJson(Map<String, dynamic> j) => ExamResult(
        id: j['id'] as String,
        studentId: j['studentId'] as String,
        ticketId: j['ticketId'] as String,
        score: j['score'] as int,
        total: j['total'] as int,
        percent: j['percent'] as int,
        passed: j['passed'] as bool,
        date: DateTime.parse(j['date'] as String),
        answers: (j['answers'] as List).map((e) => e as int?).toList(),
        isRetakeAllowed: j['is_retake_allowed'] as bool? ?? false,
        ticketTitle: j['ticket_title'] as String?,
      );
}

// ============================================================================
// ЗАНЯТИЯ И ПОСЕЩАЕМОСТЬ
// ============================================================================

enum AttendanceStatus {
  present('present', 'Присутствовал'),
  absent('absent', 'Отсутствовал'),
  late('late', 'Опоздал'),
  excused('excused', 'Уважительная');

  final String code;
  final String label;
  const AttendanceStatus(this.code, this.label);

  static AttendanceStatus fromCode(String? c) =>
      AttendanceStatus.values.firstWhere(
        (s) => s.code == c,
        orElse: () => AttendanceStatus.absent,
      );
}

class AttendanceRecord {
  final String studentId;
  final String studentName;
  final AttendanceStatus status;
  final String? grade;
  final String? note;

  const AttendanceRecord({
    required this.studentId,
    required this.studentName,
    this.status = AttendanceStatus.absent,
    this.grade,
    this.note,
  });

  AttendanceRecord copyWith({
    AttendanceStatus? status,
    String? grade,
    String? note,
  }) =>
      AttendanceRecord(
        studentId: studentId,
        studentName: studentName,
        status: status ?? this.status,
        grade: grade ?? this.grade,
        note: note ?? this.note,
      );

  Map<String, dynamic> toJson() => {
        'student_id': studentId,
        'student_name': studentName,
        'status': status.code,
        if (grade != null && grade!.isNotEmpty) 'grade': grade,
        if (note != null && note!.isNotEmpty) 'note': note,
      };

  factory AttendanceRecord.fromJson(Map<String, dynamic> j) => AttendanceRecord(
        studentId: j['student_id'] as String,
        studentName: j['student_name'] as String,
        status: AttendanceStatus.fromCode(j['status'] as String?),
        grade: j['grade'] as String?,
        note: j['note'] as String?,
      );
}

class Lesson {
  final String id;
  final String group;
  final String subject;
  final String lessonType;
  final int pairCount;
  final String? teacher;
  final DateTime date;
  final String? notes;
  final List<AttendanceRecord> records;
  final DateTime createdAt;

  const Lesson({
    required this.id,
    required this.group,
    required this.subject,
    this.lessonType = 'Лекция',
    this.pairCount = 1,
    this.teacher,
    required this.date,
    this.notes,
    required this.records,
    required this.createdAt,
  });

  int get presentCount =>
      records.where((r) => r.status == AttendanceStatus.present).length;
  int get absentCount =>
      records.where((r) => r.status == AttendanceStatus.absent).length;
  int get lateCount =>
      records.where((r) => r.status == AttendanceStatus.late).length;
  int get excusedCount =>
      records.where((r) => r.status == AttendanceStatus.excused).length;

  Map<String, dynamic> toJson() => {
        'id': id,
        'group': group,
        'subject': subject,
        'lesson_type': lessonType,
        'pair_count': pairCount,
        if (teacher != null && teacher!.isNotEmpty) 'teacher': teacher,
        'date': date.toIso8601String(),
        if (notes != null && notes!.isNotEmpty) 'notes': notes,
        'records': records.map((r) => r.toJson()).toList(),
        'created_at': createdAt.toIso8601String(),
      };

  factory Lesson.fromJson(Map<String, dynamic> j) => Lesson(
        id: j['id'] as String,
        group: j['group'] as String,
        subject: j['subject'] as String,
        lessonType: j['lesson_type'] as String? ?? 'Лекция',
        pairCount: j['pair_count'] as int? ?? 1,
        teacher: j['teacher'] as String?,
        date: DateTime.parse(j['date'] as String),
        notes: j['notes'] as String?,
        records: (j['records'] as List)
            .map((e) =>
                AttendanceRecord.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        createdAt: DateTime.parse(j['created_at'] as String),
      );
}

// ============================================================================
// ЛОКАЛЬНАЯ БАЗА
// ============================================================================

class AppDatabase {
  List<Student> students;
  List<Ticket> tickets;
  List<ExamResult> results;

  AppDatabase({
    required this.students,
    required this.tickets,
    required this.results,
  });

  Map<String, dynamic> toJson() => {
        'students': students.map((s) => s.toJson()).toList(),
        'tickets': tickets.map((t) => t.toJson()).toList(),
        'results': results.map((r) => r.toJson()).toList(),
      };

  factory AppDatabase.fromJson(Map<String, dynamic> j) => AppDatabase(
        students: (j['students'] as List)
            .map((e) => Student.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        tickets: (j['tickets'] as List)
            .map((e) => Ticket.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        results: (j['results'] as List)
            .map((e) =>
                ExamResult.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  /// Пустая БД. Сидовые пользователи с паролями больше не создаются —
  /// администратор/преподаватель/студент должны прийти из 1С
  /// или быть созданы вручную через `StudentRepository`.
  factory AppDatabase.empty() => AppDatabase(
        students: const [],
        tickets: const [],
        results: const [],
      );
}