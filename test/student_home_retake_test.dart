import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:exam_app/models.dart';
import 'package:exam_app/storage.dart';
import 'package:exam_app/screens/student_home.dart';
import 'package:exam_app/screens/exam_screen.dart';
import 'package:exam_app/services/database_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    // Инициализация SQLite БЕЗ фонового изолята.
    // Это критически важно для тестов, чтобы они не зависали.
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppStorage.instance.load();

    // Очищаем базу данных перед каждым тестом
    final db = await DatabaseService.instance.database;
    await db.delete('tickets');
    await db.delete('results');

    // Очищаем результаты в памяти
    AppStorage.instance.db.results.clear();
  });

  testWidgets('Студент получает отказ при попытке пересдачи без разрешения', (tester) async {
    final storage = AppStorage.instance;

    // 1. Подготавливаем студента
    final student = Student(
        id: 's1', login: 'student', password: '1234',
        name: 'Иванов Иван', group: 'ИС-21', role: 'student'
    );
    storage.currentUser = student;
    storage.currentUserNotifier.value = student;

    // 2. Сохраняем билет в SQLite
    final ticket = Ticket(
      id: 't1', title: 'Билет 1',
      questions: [const Question(text: 'Q', options: ['A','B'], correct: 0)],
      allowedGroups: ['ИС-21'],
    );
    await DatabaseService.instance.saveTicket(ticket);

    // 3. Добавляем заваленный результат БЕЗ разрешения
    storage.db.results.add(
        ExamResult(
          id: 'res1', studentId: 's1', ticketId: 't1',
          score: 0, total: 1, percent: 0, passed: false,
          date: DateTime.now(), answers: [], isRetakeAllowed: false,
        )
    );

    // 4. Запускаем экран
    await tester.pumpWidget(const MaterialApp(home: StudentHome()));
    // Один pump, чтобы завершился синхронный запрос к БД в NoIsolate режиме
    await tester.pump();

    // 5. Нажимаем на билет
    final ticketTile = find.text('Билет 1');
    expect(ticketTile, findsOneWidget);

    await tester.tap(ticketTile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // 6. Проверяем сообщение об отказе
    expect(
      find.text('Ожидайте разрешения преподавателя на пересдачу.'),
      findsOneWidget,
    );

    // 7. Проверяем, что на экран экзамена мы НЕ перешли
    expect(find.byType(ExamScreen), findsNothing);
  });

  testWidgets('Студент может зайти в билет, если пересдача разрешена', (tester) async {
    final storage = AppStorage.instance;

    // 1. Подготавливаем студента
    final student = Student(
        id: 's1', login: 'student', password: '1234',
        name: 'Иванов Иван', group: 'ИС-21', role: 'student'
    );
    storage.currentUser = student;
    storage.currentUserNotifier.value = student;

    // 2. Сохраняем билет
    final ticket = Ticket(
      id: 't1', title: 'Билет 1',
      questions: [const Question(text: 'Q', options: ['A','B'], correct: 0)],
      allowedGroups: ['ИС-21'],
    );
    await DatabaseService.instance.saveTicket(ticket);

    // 3. Добавляем заваленный результат С РАЗРЕШЕНИЕМ
    storage.db.results.add(
        ExamResult(
          id: 'res1', studentId: 's1', ticketId: 't1',
          score: 0, total: 1, percent: 0, passed: false,
          date: DateTime.now(), answers: [], isRetakeAllowed: true,
        )
    );

    await tester.pumpWidget(const MaterialApp(home: StudentHome()));
    await tester.pump(); // Обрабатываем загрузку из БД

    // Нажимаем на билет
    await tester.tap(find.text('Билет 1'));
    // Ждем анимации перехода
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Проверяем, что экран экзамена открылся
    expect(find.byType(ExamScreen), findsOneWidget);

    // ВАЖНО: Уничтожаем виджет, чтобы остановить таймеры ExamScreen
    await tester.pumpWidget(const SizedBox());
  });
}