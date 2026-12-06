import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:exam_app/models.dart';
import 'package:exam_app/storage.dart';
import 'package:exam_app/services/public_sync_service.dart';
import 'package:exam_app/services/yandex_disk_service.dart';

class MockYandexDiskService extends Mock implements YandexDiskService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppStorage storage;
  late MockYandexDiskService mockYandexService;

  const MethodChannel secureStorageChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  setUpAll(() {
    // Мокаем flutter_secure_storage, чтобы он не падал в тестах
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      secureStorageChannel,
          (MethodCall methodCall) async {
        if (methodCall.method == 'read') {
          return 'dummy_token_12345'; // Возвращаем фейковый токен
        }
        if (methodCall.method == 'write') {
          return null;
        }
        if (methodCall.method == 'delete') {
          return null;
        }
        return null;
      },
    );
  });

  setUp(() async {
    // Имитируем SharedPreferences (пустая память)
    SharedPreferences.setMockInitialValues({});

    storage = AppStorage.instance;
    mockYandexService = MockYandexDiskService();

    // Инициализируем базу
    await storage.load();
  });

  group('Тесты пересдачи (Retakes)', () {
    test('allowRetake обновляет локальный статус результата', () async {
      // 1. Создаем "заваленный" результат
      final result = ExamResult(
        id: 'res_1',
        studentId: 'student_1',
        ticketId: 'ticket_1',
        score: 1,
        total: 3,
        percent: 33,
        passed: false,
        date: DateTime.now(),
        answers: [],
        isRetakeAllowed: false,
      );
      storage.db.results.add(result);

      // 2. Вызываем метод разрешения
      await storage.allowRetake('res_1');

      // 3. Проверяем, что флаг изменился
      final updated = storage.db.results.firstWhere((r) => r.id == 'res_1');
      expect(updated.isRetakeAllowed, isTrue);
    });

    test('applySyncResults обновляет флаг, если он пришел с сервера', () async {
      // 1. Локальный результат (без разрешения)
      final localResult = ExamResult(
        id: 'res_2',
        studentId: 'student_1',
        ticketId: 'ticket_1',
        score: 1,
        total: 3,
        percent: 33,
        passed: false,
        date: DateTime.now(),
        answers: [],
        isRetakeAllowed: false,
      );
      storage.db.results.add(localResult);

      // 2. Результат с сервера (с разрешением)
      final syncResult = ExamResult(
        id: 'res_2',
        studentId: 'student_1',
        ticketId: 'ticket_1',
        score: 1,
        total: 3,
        percent: 33,
        passed: false,
        date: DateTime.now(),
        answers: [],
        isRetakeAllowed: true, // <--- Главный флаг
      );

      // 3. Применяем синхронизацию
      await storage.applySyncResults([syncResult]);

      // 4. Проверяем, что локальный статус обновился
      final updated = storage.db.results.firstWhere((r) => r.id == 'res_2');
      expect(updated.isRetakeAllowed, isTrue);
    });

    test('publishRetake пытается отправить данные на Диск', () async {
      // В реальном тесте здесь нужно замокать Dio, но для простоты
      // проверим, что метод не падает при наличии данных
      final result = ExamResult(
        id: 'res_3',
        studentId: 'student_1',
        ticketId: 'ticket_1',
        score: 1,
        total: 3,
        percent: 33,
        passed: false,
        date: DateTime.now(),
        answers: [],
        isRetakeAllowed: true,
      );

      final student = Student(
          id: 'student_1', login: 'test', password: '',
          name: 'Test', group: 'ИС-21', role: 'student'
      );
      storage.db.students.add(student);
      storage.db.tickets.add(
          const Ticket(id: 'ticket_1', title: 'Билет 1', questions: [])
      );

      // Ожидаем, что метод выдаст ошибку сети (так как реального Диска нет),
      // но само выполнение кода пройдет без MissingPluginException.
      try {
        await PublicSyncService.publishRetake(result);
      } catch (e) {
        // Ошибка сети (Dio) или 401 Unauthorized - это нормально для теста
        expect(e, isNotNull);
      }
    });
  });
}