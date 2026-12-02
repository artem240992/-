import 'package:flutter_test/flutter_test.dart';

import 'package:exam_app/services/sync_qr.dart';

void main() {
  group('legacy: decodeLegacy', () {
    test('наш старый формат разбирается', () {
      expect(SyncQr.decodeLegacy('EXAMSYNC1:https://x.ru/d/abc'),
          'https://x.ru/d/abc');
    });

    test('сырая ссылка тоже принимается', () {
      expect(SyncQr.decodeLegacy('https://cloud.mail.ru/public/a/b'),
          'https://cloud.mail.ru/public/a/b');
    });

    test('пробелы и переводы строк отсекаются', () {
      expect(SyncQr.decodeLegacy('  EXAMSYNC1:https://x.ru/d/abc\n'),
          'https://x.ru/d/abc');
    });

    test('мусор возвращает null', () {
      expect(SyncQr.decodeLegacy('случайный текст билета'), isNull);
      expect(SyncQr.decodeLegacy(''), isNull);
      expect(SyncQr.decodeLegacy('EXAMSYNC1:'), isNull,
          reason: 'префикс без ссылки — не валидный payload');
      expect(SyncQr.decodeLegacy('EXAMSYNC1:не ссылка'), isNull);
    });

    test('перенос строки внутри «ссылки» отсекает payload', () {
      expect(SyncQr.decodeLegacy('EXAMSYNC1:https://x.ru/a\nпример ещё'),
          isNull);
    });
  });

  group('secure (EXAMSYNC2)', () {
    const key = 'ACC-TEST-1234';

    test('encode + decodeSecure: полный круг с токеном и ClientID', () {
      final payload = SyncQr.encodeSecure(
        url: 'https://disk.yandex.ru/d/abc',
        token: 'y0_AgAAAA',
        clientId: 'c123',
        key: key,
      );
      expect(payload.startsWith('EXAMSYNC2:'), isTrue);

      final decoded = SyncQr.decodeSecure(payload, key);
      expect(decoded, isNotNull);
      expect(decoded!.url, 'https://disk.yandex.ru/d/abc');
      expect(decoded.token, 'y0_AgAAAA');
      expect(decoded.clientId, 'c123');
    });

    test('пустые токен и ClientID сохраняются как пустые', () {
      final payload =
      SyncQr.encodeSecure(url: 'https://x.ru/d/a', key: key);
      final decoded = SyncQr.decodeSecure(payload, key);
      expect(decoded!.hasToken, isFalse);
      expect(decoded.hasClientId, isFalse);
    });

    test('неверный код даёт null, а не мусор', () {
      final payload = SyncQr.encodeSecure(
          url: 'https://disk.yandex.ru/d/abc', key: key);
      expect(SyncQr.decodeSecure(payload, 'ACC-WRNG-CODE'), isNull);
    });

    test('код в другом регистре/с пробелами — тот же ключ', () {
      final payload = SyncQr.encodeSecure(
          url: 'https://disk.yandex.ru/d/abc', key: ' acc-test-1234 ');
      expect(SyncQr.decodeSecure(payload, key), isNotNull);
    });

    test('битый base64 — null', () {
      expect(SyncQr.decodeSecure('EXAMSYNC2:%%%не-base64', key), isNull);
    });

    test('payload без префикса — null', () {
      expect(
          SyncQr.decodeSecure('https://disk.yandex.ru/d/abc', key), isNull);
    });

    test('шифротекст не содержит ни url, ни токена', () {
      final payload = SyncQr.encodeSecure(
        url: 'https://disk.yandex.ru/d/secret',
        token: 'y0_AgAAAA',
        key: key,
      );
      expect(payload.contains('disk.yandex.ru'), isFalse);
      expect(payload.contains('y0_AgAAAA'), isFalse);
    });
  });

  group('transport (EXAMSYNC3)', () {
    test('полный круг: url, токен, ClientID и код внутри', () {
      final raw = SyncQr.encodeTransport(
        url: 'https://disk.yandex.ru/d/abc',
        code: 'ACC-ABCD-EFGH',
        token: 'y0_AgAAAA',
        clientId: 'c1',
      );
      expect(SyncQr.isTransport(raw), isTrue);

      final p = SyncQr.decodeTransport(raw);
      expect(p, isNotNull);
      expect(p!.url, 'https://disk.yandex.ru/d/abc');
      expect(p.code, 'ACC-ABCD-EFGH');
      expect(p.token, 'y0_AgAAAA');
      expect(p.clientId, 'c1');
    });

    test('сырьё и мусор: null, isTransport false', () {
      expect(SyncQr.isTransport('EXAMSYNC2:AAA'), isFalse);
      expect(SyncQr.isTransport('https://x.ru'), isFalse);
      expect(SyncQr.decodeTransport('EXAMSYNC3:мусор'), isNull);
      expect(SyncQr.decodeTransport('EXAMSYNC3:'), isNull);
      expect(SyncQr.decodeTransport('https://x.ru'), isNull);
    });

    test('код не в формате ACC-XXXX-XXXX — null', () {
      final raw = SyncQr.encodeTransport(
          url: 'https://x.ru', code: 'TCH-ABCD-EFGH');
      expect(SyncQr.decodeTransport(raw), isNull);
    });

    test('шифротекст не содержит ни url, ни токена, ни кода', () {
      final raw = SyncQr.encodeTransport(
        url: 'https://disk.yandex.ru/d/secret',
        code: 'ACC-ABCD-EFGH',
        token: 'y0_AgAAAA',
      );
      expect(raw.contains('disk.yandex.ru'), isFalse);
      expect(raw.contains('y0_AgAAAA'), isFalse);
      expect(raw.contains('ACC-ABCD-EFGH'), isFalse);
    });
  });
}
