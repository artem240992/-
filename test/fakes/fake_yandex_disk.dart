import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:exam_app/storage.dart';

/// Фейковый публичный API Яндекс Диска: заменяет сеть в тестах
/// синхронизации. Подставляется через http.runWithClient, поэтому
/// PublicSyncService менять не нужно — все его http.get уходят
/// в мок вместо реальной сети.
///
/// Раскладка файлов как в реальной публичной папке:
///   /ticket_1.json    — билет
///   /students.json    — список студентов
///   /student_1.json   — одиночный студент
///   /code/*.ecod      — коды преподавателей (зашифрованные)
///   /code/*.acod      — коды доступа (зашифрованные)
///   /results/*.json   — результаты попыток
class FakeYandexDisk {
  /// Все файлы «публичной папки»: путь → содержимое.
  /// Корень — '/', подпапки — просто префиксы пути.
  final Map<String, String> files = {};

  /// Ссылка, которую PublicSyncService примет как есть
  /// (начинается с http — расшифровка не требуется).
  static const publicKey = 'https://fake-disk.yandex.ru/public/test-folder';

  static const _fileHost = 'fake-disk-files.local';

  /// Клиент для подстановки: http.runWithClient(body, () => disk.client()).
  http.Client client() => MockClient(_handler);

  Future<http.Response> _handler(http.Request request) async {
    final url = request.url;

    // 1. Скачивание по href, выданному эндпоинтом /download.
    if (url.host == _fileHost) {
      final content = files[url.path];
      if (content == null) return http.Response('not found', 404);
      return http.Response.bytes(utf8.encode(content), 200);
    }

    // 2. Эндпоинт выдачи ссылки на скачивание.
    if (url.path.endsWith('/download')) {
      final path = url.queryParameters['path'] ?? '/';
      if (!files.containsKey(path)) return http.Response('not found', 404);
      return http.Response(
        jsonEncode({'href': 'https://$_fileHost$path'}),
        200,
      );
    }

    // 3. Листинг папки (включая корень).
    if (url.path.endsWith('/public/resources')) {
      final dir = url.queryParameters['path'] ?? '';
      final prefix = dir.isEmpty || dir == '/' ? '/' : '$dir/';

      final items = <Map<String, dynamic>>[];
      final seenDirs = <String>{};
      for (final path in files.keys.toList()..sort()) {
        if (!path.startsWith(prefix)) continue;
        final rest = path.substring(prefix.length);
        if (rest.contains('/')) {
          // Файл лежит в подпапке — отдаём её как элемент типа dir.
          final dirName = rest.substring(0, rest.indexOf('/'));
          final dirPath = '$prefix$dirName';
          if (seenDirs.add(dirPath)) {
            items.add({'type': 'dir', 'name': dirName, 'path': dirPath});
          }
        } else {
          items.add({'type': 'file', 'name': rest, 'path': path});
        }
      }
      return http.Response(
        jsonEncode({'_embedded': {'items': items}}),
        200,
      );
    }

    return http.Response('FakeYandexDisk: неожиданный запрос $url', 400);
  }

  // ==================== ХЕЛПЕРЫ ДЛЯ РАСКЛАДКИ ФАЙЛОВ ====================

  void addFile(String path, String content) => files[path] = content;

  void addJson(String path, Map<String, dynamic> json) =>
      addFile(path, jsonEncode(json));

  /// Билет.
  void addTicket(String path, Map<String, dynamic> ticket) =>
      addJson(path, ticket);

  /// Список студентов: {'students': [...]}.
  void addStudentsList(List<Map<String, dynamic>> students,
      {String path = '/students.json'}) =>
      addJson(path, {'students': students});

  /// Одиночный студент.
  void addStudentFile(Map<String, dynamic> student,
      {String path = '/student_1.json'}) =>
      addJson(path, student);

  /// Файл результата: {student, ticket, result}.
  void addResultFile({
    required Map<String, dynamic> student,
    required Map<String, dynamic> ticket,
    required Map<String, dynamic> result,
    String path = '/results/r1.json',
  }) =>
      addJson(path, {
        'student': student,
        'ticket': ticket,
        'result': result,
      });

  /// Код преподавателя — зашифрованный .ecod, как пишет настоящий сервис.
  void addTeacherCode(TeacherCode c, {String? path}) =>
      addFile(path ?? '/code/${c.code}.ecod',
          AppStorage.encodeCode(jsonEncode(c.toJson())));

  /// Код доступа — зашифрованный .acod.
  void addAccessCode(AccessCode c, {String? path}) =>
      addFile(path ?? '/code/${c.code}.acod',
          AppStorage.encodeCode(jsonEncode(c.toJson())));

  bool contains(String path) => files.containsKey(path);
}
