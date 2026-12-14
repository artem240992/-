import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:exam_app/core/security/password_hasher.dart';
import 'package:exam_app/services/database_service.dart';
import 'package:exam_app/services/json_validator.dart';
import 'package:exam_app/storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  // ============================================================
  // JsonValidator.validateTicketJson
  // ============================================================
  group('JsonValidator.validateTicketJson', () {
    test('корректный билет проходит', () {
      final err = JsonValidator.validateTicketJson({
        'title': 'Билет 1',
        'questions': [
          {
            'text': '2+2?',
            'options': ['3', '4'],
            'correct': 1
          },
        ],
      });
      expect(err, isNull);
    });

    test('корректный билет с allowed_groups и hint проходит', () {
      final err = JsonValidator.validateTicketJson({
        'title': 'Билет 2',
        'allowed_groups': ['ИС-21', 'ИС-22'],
        'questions': [
          {
            'text': 'Столица РФ?',
            'options': ['Москва', 'Питер', 'Казань'],
            'correct': 0,
            'hint': 'Главный город',
          },
        ],
      });
      expect(err, isNull);
    });

    test('пустой или нестроковый title — ошибка', () {
      expect(
        JsonValidator.validateTicketJson({
          'questions': [
            {
              'text': '?',
              'options': ['a', 'b'],
              'correct': 0
            },
          ],
        }),
        contains('title'),
      );
      expect(
        JsonValidator.validateTicketJson({
          'title': '   ',
          'questions': [
            {
              'text': '?',
              'options': ['a', 'b'],
              'correct': 0
            },
          ],
        }),
        contains('title'),
      );
    });

    test('questions отсутствует или пуст — ошибка', () {
      expect(
        JsonValidator.validateTicketJson({'title': 'Билет'}),
        contains('questions'),
      );
      expect(
        JsonValidator.validateTicketJson({'title': 'Билет', 'questions': []}),
        contains('пуст'),
      );
    });

    test('correct вне диапазона — ошибка с номером вопроса', () {
      final err = JsonValidator.validateTicketJson({
        'title': 'Билет 1',
        'questions': [
          {
            'text': '2+2?',
            'options': ['3', '4'],
            'correct': 9
          },
        ],
      });
      expect(err, contains('вопрос 1'));
      expect(err, contains('correct'));
    });

    test('correct не целое (строка «1») — ошибка', () {
      final err = JsonValidator.validateTicketJson({
        'title': 'Билет 1',
        'questions': [
          {
            'text': '2+2?',
            'options': ['3', '4'],
            'correct': '1'
          },
        ],
      });
      expect(err, contains('correct'));
    });

    test('один вариант — ошибка', () {
      final err = JsonValidator.validateTicketJson({
        'title': 'Билет',
        'questions': [
          {
            'text': '2+2?',
            'options': ['4'],
            'correct': 0
          },
        ],
      });
      expect(err, contains('минимум два'));
    });

    test('пустой вариант в options — ошибка', () {
      final err = JsonValidator.validateTicketJson({
        'title': 'Билет',
        'questions': [
          {
            'text': '2+2?',
            'options': ['4', '  '],
            'correct': 0
          },
        ],
      });
      expect(err, contains('options'));
    });

    test('ошибка указывает на второй вопрос, не первый', () {
      final err = JsonValidator.validateTicketJson({
        'title': 'Билет',
        'questions': [
          {
            'text': '1+1?',
            'options': ['1', '2'],
            'correct': 1
          },
          {
            'text': '2+2?',
            'options': ['3', '4'],
            'correct': 5
          },
        ],
      });
      expect(err, contains('вопрос 2'));
    });

    test('allowed_groups не список — ошибка', () {
      final err = JsonValidator.validateTicketJson({
        'title': 'Билет',
        'allowed_groups': 'ИС-21',
        'questions': [
          {
            'text': '?',
            'options': ['a', 'b'],
            'correct': 0
          },
        ],
      });
      expect(err, contains('allowed_groups'));
    });

    test('hint не строка — ошибка', () {
      final err = JsonValidator.validateTicketJson({
        'title': 'Билет',
        'questions': [
          {
            'text': '?',
            'options': ['a', 'b'],
            'correct': 0,
            'hint': 123,
          },
        ],
      });
      expect(err, contains('hint'));
    });
  });

  group('JsonValidator.validateStudentJson', () {
    // ВАЖНО: этот блок проверяет старое поведение валидатора
    // (требует login+name). Для нового формата 1С (id + full_name +
    // enroll_token_hash) валидатор нужно расширить — см. примечание
    // в конце ответа.

    test('студент без пароля (старый «опциональный» формат) корректен', () {
      final err = JsonValidator.validateStudentJson(
          {'login': 'ivanov', 'name': 'Иванов И.', 'group': 'ИС-21'});
      expect(err, isNull);
    });

    test('студент с паролем корректен', () {
      final err = JsonValidator.validateStudentJson({
        'login': 'ivanov',
        'name': 'Иванов И.',
        'group': 'ИС-21',
        'password': 'qwerty',
      });
      expect(err, isNull);
    });

    test('студент без логина — ошибка', () {
      final err = JsonValidator.validateStudentJson(
          {'name': 'Иванов И.', 'group': 'ИС-21'});
      expect(err, contains('login'));
    });

    test('пустой логин — ошибка', () {
      final err = JsonValidator.validateStudentJson(
          {'login': '', 'name': 'Иванов И.', 'group': 'ИС-21'});
      expect(err, contains('login'));
    });

    test('пустое имя — ошибка', () {
      final err = JsonValidator.validateStudentJson(
          {'login': 'ivanov', 'name': '', 'group': 'ИС-21'});
      expect(err, contains('name'));
    });

    test('group не строка — ошибка', () {
      final err = JsonValidator.validateStudentJson(
          {'login': 'ivanov', 'name': 'Иванов И.', 'group': 21});
      expect(err, contains('group'));
    });

    test('password не строка — ошибка', () {
      final err = JsonValidator.validateStudentJson({
        'login': 'ivanov',
        'name': 'Иванов И.',
        'group': 'ИС-21',
        'password': 12345,
      });
      expect(err, contains('password'));
    });
  });

  // ============================================================
  // Импорт через AppStorage: частичный импорт и отчёт о пропусках
  // ============================================================

  group('importTicketsFromJson с валидацией', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final db = await DatabaseService.instance.database;
      await db.delete('students');
      await db.delete('tickets');
      await db.delete('results');
      await db.delete('lessons');
      await db.delete('attendance_records');

      final s = AppStorage.instance;
      s.currentUser = null;
      s.currentUserNotifier.value = null;
      s.db.students.clear();
      s.db.tickets.clear();
      s.db.results.clear();
      await s.load();
    });

    test('частичный импорт: валидные сохраняются, битые — в отчёт', () async {
      final storage = AppStorage.instance;

      const json = '''
      [
        {"title": "Хороший", "questions": [
          {"text": "1+1?", "options": ["1", "2"], "correct": 1}
        ]},
        {"title": "Битый", "questions": [
          {"text": "2+2?", "options": ["3", "4"], "correct": 9}
        ]},
        "не объект"
      ]
      ''';

      final err = await storage.importTicketsFromJson(json);
      expect(err, isNull, reason: 'частичный импорт — не ошибка');
      expect(storage.db.tickets.any((t) => t.title == 'Хороший'), isTrue);
      expect(storage.db.tickets.any((t) => t.title == 'Битый'), isFalse);
      expect(storage.lastImportSkipped.length, 2);
    });

    test('все билеты битые — ошибка со списком причин', () async {
      final storage = AppStorage.instance;

      const json = '''
      [
        {"title": "", "questions": [
          {"text": "?", "options": ["a", "b"], "correct": 0}
        ]}
      ]
      ''';

      final err = await storage.importTicketsFromJson(json);
      expect(err, isNotNull);
      expect(err, contains('Не удалось импортировать'));
      expect(err, contains('title'));
    });

    test('не массив — понятная ошибка', () async {
      final storage = AppStorage.instance;

      final err = await storage.importTicketsFromJson('{"title": "x"}');
      expect(err, contains('массив'));
    });
  });

  group('importStudentsFromJson с валидацией', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final db = await DatabaseService.instance.database;
      await db.delete('students');
      await db.delete('tickets');
      await db.delete('results');
      await db.delete('lessons');
      await db.delete('attendance_records');

      final s = AppStorage.instance;
      s.currentUser = null;
      s.currentUserNotifier.value = null;
      s.db.students.clear();
      s.db.tickets.clear();
      s.db.results.clear();
      await s.load();
    });

    test('файл без паролей: студент создаётся с пустым хешем', () async {
      final storage = AppStorage.instance;

      final err = await storage.importStudentsFromJson('''
      [{"login": "petrov", "name": "Петров П.", "group": "ИС-21"}]
      ''');

      expect(err, isNull);
      final s = storage.db.students.firstWhere((e) => e.login == 'petrov');

      // Поля password в модели больше нет — проверяем через БД.
      final hash = await DatabaseService.instance.getPasswordHash(s.id);
      expect(hash, anyOf(isNull, isEmpty));
    });

    test('plaintext-пароль хэшируется при импорте', () async {
      final storage = AppStorage.instance;

      final err = await storage.importStudentsFromJson('''
      [{"login": "sidorov", "name": "Сидоров С.", "group": "ИС-21",
        "password": "qwerty"}]
      ''');

      expect(err, isNull);
      final s = storage.db.students.firstWhere((e) => e.login == 'sidorov');

      final hash = await DatabaseService.instance.getPasswordHash(s.id);
      expect(hash, isNotNull);
      expect(hash, isNotEmpty);
      expect(hash, isNot(equals('qwerty')));
      expect(PasswordHasher.verify('qwerty', hash!), isTrue);
    });

    test('дубликат логина — пропуск с причиной, остальные импортируются',
        () async {
      final storage = AppStorage.instance;

      await storage.importStudentsFromJson('''
      [{"login": "ivanov", "name": "Иванов И.", "group": "ИС-21"}]
      ''');
      storage.lastImportSkipped.clear();

      final err = await storage.importStudentsFromJson('''
      [
        {"login": "ivanov", "name": "Дубль", "group": "ИС-21"},
        {"login": "petrov", "name": "Петров П.", "group": "ИС-21"}
      ]
      ''');

      expect(err, isNull);
      expect(storage.lastImportSkipped.length, 1);
      expect(storage.lastImportSkipped.first, contains('ivanov'));
      expect(storage.db.students.any((e) => e.login == 'petrov'), isTrue);
    });

    test('битый студент пропускается, валидный импортируется', () async {
      final storage = AppStorage.instance;

      final err = await storage.importStudentsFromJson('''
      [
        {"name": "Без логина", "group": "ИС-21"},
        {"login": "petrov", "name": "Петров П.", "group": "ИС-21"}
      ]
      ''');

      expect(err, isNull);
      expect(storage.lastImportSkipped.length, 1);
      expect(storage.db.students.any((e) => e.login == 'petrov'), isTrue);
    });
  });
}
