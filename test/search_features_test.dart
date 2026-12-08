import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:exam_app/models.dart';
import 'package:exam_app/storage.dart';
import 'package:exam_app/screens/student_home.dart';
import 'package:exam_app/screens/teacher_home.dart';
import 'package:exam_app/services/database_service.dart';
import 'package:exam_app/services/public_sync_service.dart'; // <--- Обязательно для isTestMode

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  setUp(() async {
    // Отключаем реальные сетевые запросы в тестах
    PublicSyncService.isTestMode = true;

    SharedPreferences.setMockInitialValues({});
    await AppStorage.instance.load();

    final db = await DatabaseService.instance.database;
    await db.delete('tickets');
    await db.delete('results');

    AppStorage.instance.db.students.clear();
    AppStorage.instance.db.tickets.clear();
    AppStorage.instance.db.results.clear();
  });

  testWidgets('Поиск билетов на экране студента', (tester) async {
    final student = const Student(id: 's1', login: 'student', password: '', name: 'Иванов', group: 'ИС-21', role: 'student');
    AppStorage.instance.currentUser = student;
    AppStorage.instance.currentUserNotifier.value = student;

    final t1 = const Ticket(id: 't1', title: 'Билет 1. Основы', questions: [], allowedGroups: ['ИС-21']);
    final t2 = const Ticket(id: 't2', title: 'Билет 2. Алгоритмы', questions: [], allowedGroups: ['ИС-21']);
    await DatabaseService.instance.saveTicket(t1);
    await DatabaseService.instance.saveTicket(t2);

    await tester.pumpWidget(const MaterialApp(home: StudentHome()));
    // Ждем загрузки билетов
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Билет 1. Основы'), findsOneWidget);
    expect(find.text('Билет 2. Алгоритмы'), findsOneWidget);

    // Вводим текст в поиск
    await tester.enterText(find.byType(TextField).first, 'Алгоритмы');
    await tester.pump(); // Обновляем UI

    expect(find.text('Билет 1. Основы'), findsNothing);
    expect(find.text('Билет 2. Алгоритмы'), findsOneWidget);
  });

  testWidgets('Поиск студентов на экране преподавателя', (tester) async {
    final teacher = const Student(id: 't1', login: 'teacher', password: '', name: 'Преподаватель', group: '', role: 'teacher');
    AppStorage.instance.currentUser = teacher;
    AppStorage.instance.currentUserNotifier.value = teacher;

    final s1 = const Student(id: 's1', login: 'ivanov', password: '', name: 'Иванов Иван', group: 'ИС-21', role: 'student');
    final s2 = const Student(id: 's2', login: 'petrov', password: '', name: 'Петров Пётр', group: 'ИС-21', role: 'student');
    AppStorage.instance.db.students.addAll([s1, s2]);

    await tester.pumpWidget(const MaterialApp(home: TeacherHome()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Вводим текст в поиск
    await tester.enterText(find.byType(TextField).first, 'Петров');
    await tester.pump(); // Обновляем UI

    expect(find.text('Иванов Иван'), findsNothing);
    expect(find.text('Петров Пётр'), findsOneWidget);
  });
}