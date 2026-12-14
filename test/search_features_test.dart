import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:exam_app/models.dart';
import 'package:exam_app/screens/student_home.dart';
import 'package:exam_app/screens/teacher_home.dart';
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
    // Отключаем сетевые запросы в тестах.
    PublicSyncService.isTestMode = true;

    SharedPreferences.setMockInitialValues({});

    // Очищаем БД перед каждым тестом.
    final db = await DatabaseService.instance.database;
    await db.delete('students');
    await db.delete('tickets');
    await db.delete('results');
    await db.delete('lessons');
    await db.delete('attendance_records');

    await AppStorage.instance.load();

    AppStorage.instance.currentUser = null;
    AppStorage.instance.currentUserNotifier.value = null;
    AppStorage.instance.db.students.clear();
    AppStorage.instance.db.tickets.clear();
    AppStorage.instance.db.results.clear();
  });

  testWidgets('Поиск билетов на экране студента', (tester) async {
    const student = Student(
      id: 's1',
      login: 'student',
      name: 'Иванов',
      group: 'ИС-21',
      role: UserRole.student,
    );
    AppStorage.instance.currentUser = student;
    AppStorage.instance.currentUserNotifier.value = student;

    const t1 = Ticket(
      id: 't1',
      title: 'Билет 1. Основы',
      questions: [],
      allowedGroups: ['ИС-21'],
    );
    const t2 = Ticket(
      id: 't2',
      title: 'Билет 2. Алгоритмы',
      questions: [],
      allowedGroups: ['ИС-21'],
    );

    // Пишем и в БД, и в in-memory список — чтобы widget точно увидел.
    await DatabaseService.instance.saveTicket(t1);
    await DatabaseService.instance.saveTicket(t2);
    AppStorage.instance.db.tickets.addAll([t1, t2]);

    await tester.pumpWidget(const MaterialApp(home: StudentHome()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Билет 1. Основы'), findsOneWidget);
    expect(find.text('Билет 2. Алгоритмы'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Алгоритмы');
    await tester.pump();

    expect(find.text('Билет 1. Основы'), findsNothing);
    expect(find.text('Билет 2. Алгоритмы'), findsOneWidget);
  });

  testWidgets('Поиск студентов на экране преподавателя', (tester) async {
    const teacher = Student(
      id: 't1',
      login: 'teacher',
      name: 'Преподаватель',
      group: '',
      role: UserRole.teacher,
    );
    AppStorage.instance.currentUser = teacher;
    AppStorage.instance.currentUserNotifier.value = teacher;

    const s1 = Student(
      id: 's1',
      login: 'ivanov',
      name: 'Иванов Иван',
      group: 'ИС-21',
      role: UserRole.student,
    );
    const s2 = Student(
      id: 's2',
      login: 'petrov',
      name: 'Петров Пётр',
      group: 'ИС-21',
      role: UserRole.student,
    );

    // Пишем и в БД, и в память.
    await DatabaseService.instance.upsertStudents([s1, s2]);
    AppStorage.instance.db.students.addAll([s1, s2]);

    await tester.pumpWidget(const MaterialApp(home: TeacherHome()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.enterText(find.byType(TextField).first, 'Петров');
    await tester.pump();

    expect(find.text('Иванов Иван'), findsNothing);
    expect(find.text('Петров Пётр'), findsOneWidget);
  });
}
