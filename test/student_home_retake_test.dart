import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:exam_app/models.dart';
import 'package:exam_app/screens/exam_screen.dart';
import 'package:exam_app/screens/student_home.dart';
import 'package:exam_app/services/database_service.dart';
import 'package:exam_app/services/public_sync_service.dart';
import 'package:exam_app/storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  setUp(() async {
    PublicSyncService.isTestMode = true;
    SharedPreferences.setMockInitialValues({});

    // Чистим SQLite ДО load() — чтобы storage подхватил пустую БД.
    final db = await DatabaseService.instance.database;
    await db.delete('students');
    await db.delete('tickets');
    await db.delete('results');
    await db.delete('lessons');
    await db.delete('attendance_records');

    final storage = AppStorage.instance;
    storage.currentUser = null;
    storage.currentUserNotifier.value = null;

    await storage.load();

    storage.db.students.clear();
    storage.db.tickets.clear();
    storage.db.results.clear();
  });

  testWidgets('Студент получает отказ при попытке пересдачи без разрешения',
      (tester) async {
    final storage = AppStorage.instance;
    const student = Student(
      id: 's1',
      login: 'student',
      name: 'Иванов Иван',
      group: 'ИС-21',
      role: UserRole.student,
    );
    storage.currentUser = student;
    storage.currentUserNotifier.value = student;

    const ticket = Ticket(
      id: 't1',
      title: 'Билет 1',
      questions: [
        Question(text: 'Q', options: ['A', 'B'], correct: 0)
      ],
      allowedGroups: ['ИС-21'],
    );
    // Кладём и в SQLite, и в in-memory список (StudentHome читает in-memory).
    await DatabaseService.instance.saveTicket(ticket);
    storage.db.tickets.add(ticket);

    storage.db.results.add(
      ExamResult(
        id: 'res1',
        studentId: 's1',
        ticketId: 't1',
        score: 0,
        total: 1,
        percent: 0,
        passed: false,
        date: DateTime.now(),
        answers: const [],
        isRetakeAllowed: false,
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: StudentHome()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final ticketTile = find.text('Билет 1');
    expect(ticketTile, findsOneWidget);

    await tester.tap(ticketTile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Ожидайте разрешения преподавателя на пересдачу.'),
        findsOneWidget);
    expect(find.byType(ExamScreen), findsNothing);
  });

  testWidgets('Студент может зайти в билет, если пересдача разрешена',
      (tester) async {
    final storage = AppStorage.instance;
    const student = Student(
      id: 's1',
      login: 'student',
      name: 'Иванов Иван',
      group: 'ИС-21',
      role: UserRole.student,
    );
    storage.currentUser = student;
    storage.currentUserNotifier.value = student;

    const ticket = Ticket(
      id: 't1',
      title: 'Билет 1',
      questions: [
        Question(text: 'Q', options: ['A', 'B'], correct: 0)
      ],
      allowedGroups: ['ИС-21'],
    );
    await DatabaseService.instance.saveTicket(ticket);
    storage.db.tickets.add(ticket);

    storage.db.results.add(
      ExamResult(
        id: 'res1',
        studentId: 's1',
        ticketId: 't1',
        score: 0,
        total: 1,
        percent: 0,
        passed: false,
        date: DateTime.now(),
        answers: const [],
        isRetakeAllowed: true,
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: StudentHome()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Билет 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(ExamScreen), findsOneWidget);

    // Уничтожаем виджет, чтобы остановить таймеры экзамена.
    await tester.pumpWidget(const SizedBox());
  });
}
