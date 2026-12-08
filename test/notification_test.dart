import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:exam_app/models.dart';
import 'package:exam_app/storage.dart';
import 'package:exam_app/services/notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Заглушка для канала локальных уведомлений
  const MethodChannel channel = MethodChannel('dexterous.com/flutter/local_notifications');

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      return null;
    });
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppStorage.instance.load();

    AppStorage.instance.db.students.clear();
    AppStorage.instance.db.tickets.clear();
    AppStorage.instance.db.results.clear();
  });

  test('Логика applySyncResults обновляет флаг пересдачи', () async {
    final student = const Student(
        id: 's1', login: 'student', password: '',
        name: 'Иванов Иван', group: 'ИС-21', role: 'student');
    final ticket = const Ticket(id: 't1', title: 'Билет 1', questions: []);

    AppStorage.instance.db.students.add(student);
    AppStorage.instance.db.tickets.add(ticket);

    final incomingResult = ExamResult(
      id: 'res1',
      studentId: 's1',
      ticketId: 't1',
      score: 0,
      total: 1,
      percent: 0,
      passed: false,
      date: DateTime.now(),
      answers: [],
      isRetakeAllowed: true,
    );

    await AppStorage.instance.applySyncResults([incomingResult]);

    final updatedResult = AppStorage.instance.db.results.firstWhere((r) => r.id == 'res1');
    expect(updatedResult.isRetakeAllowed, isTrue);
  });
}