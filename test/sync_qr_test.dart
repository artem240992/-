import 'package:flutter_test/flutter_test.dart';

import 'package:exam_app/services/sync_qr.dart';

void main() {
  group('encode', () {
    test('добавляет префикс и убирает пробелы', () {
      expect(SyncQr.encode(' https://x.ru/d/abc '),
          'EXAMSYNC1:https://x.ru/d/abc');
    });
  });

  group('decode', () {
    test('наш формат разбирается', () {
      expect(
          SyncQr.decode('EXAMSYNC1:https://x.ru/d/abc'), 'https://x.ru/d/abc');
    });

    test('сырая ссылка тоже принимается', () {
      expect(SyncQr.decode('https://cloud.mail.ru/public/a/b'),
          'https://cloud.mail.ru/public/a/b');
    });

    test('пробелы и переводы строк отсекаются', () {
      expect(SyncQr.decode('  EXAMSYNC1:https://x.ru/d/abc\n'),
          'https://x.ru/d/abc');
    });

    test('мусор возвращает null', () {
      expect(SyncQr.decode('случайный текст билета'), isNull);
      expect(SyncQr.decode(''), isNull);
      expect(SyncQr.decode('EXAMSYNC1:'), isNull,
          reason: 'префикс без ссылки — не валидный payload');
      expect(SyncQr.decode('EXAMSYNC1:не ссылка'), isNull);
    });

    test('перенос строки внутри «ссылки» отсекает payload', () {
      expect(SyncQr.decode('EXAMSYNC1:https://x.ru/a\nпример ещё'), isNull);
    });
  });
}
