/// Проходной балл, %
const int kPassPercent = 60;

/// Время на билет, секунды
const int kTimeLimit = 15 * 60;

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

  // --- НОВЫЙ МЕТОД: Перемешивание вариантов ответа ---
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

  // --- НОВЫЙ МЕТОД: Перемешивание вопросов и вариантов ---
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

class Student {
  final String id;
  final String login;
  final String password;
  final String name;
  final String group;
  final String role;
  final bool isPro;
  final List<String> allowedGroups; // для преподавателей

  const Student({
    required this.id,
    required this.login,
    required this.password,
    required this.name,
    required this.group,
    required this.role,
    this.isPro = false,
    this.allowedGroups = const [],
  });

  bool get isTeacher => role == 'teacher';
  bool get isAdmin => role == 'admin';

  Map<String, dynamic> toJson() => {
    'id': id,
    'login': login,
    'password': password,
    'name': name,
    'group': group,
    'role': role,
    'isPro': isPro,
    'allowed_groups': allowedGroups,
  };

  factory Student.fromJson(Map<String, dynamic> j) => Student(
    id: j['id'] as String,
    login: j['login'] as String,
    password: j['password'] as String,
    name: j['name'] as String,
    group: j['group'] as String,
    role: j['role'] as String,
    isPro: j['isPro'] as bool? ?? false,
    allowedGroups: (j['allowed_groups'] as List?)
        ?.map((e) => e.toString())
        .toList() ??
        const [],
  );
}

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
  final bool isRetakeAllowed; // ← НОВОЕ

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
  });

  ExamResult copyWith({
    bool? isRetakeAllowed,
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
      );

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
            .map(
                (e) => ExamResult.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  factory AppDatabase.seed() => AppDatabase(
        students: [
          const Student(
            id: 'admin',
            login: 'admin',
            password: 'admin',
            name: 'Администратор системы',
            group: '—',
            role: 'admin',
          ),
          const Student(
            id: 'teacher',
            login: 'teacher',
            password: 'teacher',
            name: 'Преподаватель',
            group: '—',
            role: 'teacher',
          ),
          const Student(
            id: 's-demo',
            login: 'student',
            password: '1234',
            name: 'Иванов Иван Иванович',
            group: 'ИС-21',
            role: 'student',
          ),
        ],
        tickets: [
          const Ticket(
            id: 't1',
            title: 'Билет 1. Основы информатики',
            questions: [
              Question(
                text: 'Сколько бит содержится в одном байте?',
                options: ['4', '8', '16', '1024'],
                correct: 1,
                hint: '1 байт = 8 бит.',
              ),
              Question(
                text: 'Какое устройство является устройством ввода?',
                options: ['Монитор', 'Принтер', 'Клавиатура', 'Колонки'],
                correct: 2,
              ),
              Question(
                text: 'Что такое файл?',
                options: [
                  'Программа для работы с текстом',
                  'Поименованная область на носителе',
                  'Устройство хранения',
                  'Раздел оперативной памяти'
                ],
                correct: 1,
              ),
            ],
          ),
        ],
        results: [],
      );
}
