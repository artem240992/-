import 'package:flutter_test/flutter_test.dart';

import 'package:exam_app/services/link_masker.dart';

void main() {
  group('maskForDisplay', () {
    test('видимы схема, хост, начало пути и последние 2 символа', () {
      final masked =
      LinkMasker.maskForDisplay('https://disk.yandex.ru/d/xYAxJmOPqR4');
      expect(masked, 'https://disk.yandex.ru/d/•••••••••R4');
    });

    test('середина ссылки не читается', () {
      final masked =
      LinkMasker.maskForDisplay('https://disk.yandex.ru/d/SECRETMIDDLE99');
      expect(masked.contains('SECRET'), isFalse);
      expect(masked.contains('MIDDLE'), isFalse);
    });

    test('запрос в URL тоже скрывается', () {
      final masked = LinkMasker.maskForDisplay(
          'https://disk.yandex.ru/d/xYAxJmOPqR4?secret=token');
      expect(masked.contains('secret'), isFalse);
      expect(masked.contains('token'), isFalse);
    });

    test('короткий путь маскируется целиком', () {
      expect(LinkMasker.maskForDisplay('https://ya.ru'),
          'https://ya.ru/••••••••');
    });

    test('не-ссылка возвращается как есть', () {
      expect(LinkMasker.maskForDisplay('какой-то текст'),
          'какой-то текст');
    });
  });

  group('wrapLinkForSharing / unwrapLink', () {
    const link = 'https://disk.yandex.ru/d/xYAxJmOPqR4';

    test('обёртка не содержит читаемой ссылки', () {
      final wrapped = LinkMasker.wrapLinkForSharing(link);
      expect(wrapped.startsWith('EXAMSYNC-V1:'), isTrue);
      // Точка не входит в алфавит base64url, так что домен не виден.
      expect(wrapped.contains('disk.yandex'), isFalse);
      expect(wrapped, isNot(link));
    });

    test('развёртка возвращает исходную ссылку', () {
      final wrapped = LinkMasker.wrapLinkForSharing(link);
      expect(LinkMasker.unwrapLink(wrapped), link);
    });

    test('roundtrip с запросом и кириллицей в параметрах', () {
      const withQuery =
          'https://disk.yandex.ru/d/xYAxJmOPqR4?extra=значение';
      final wrapped = LinkMasker.wrapLinkForSharing(withQuery);
      expect(LinkMasker.unwrapLink(wrapped), withQuery);
    });

    test('пробелы по краям не мешают', () {
      final wrapped = LinkMasker.wrapLinkForSharing('  $link  ');
      expect(LinkMasker.unwrapLink('  $wrapped  '), link);
    });

    test('чужая строка без префикса — null', () {
      expect(LinkMasker.unwrapLink('https://disk.yandex.ru/d/test'), isNull);
      expect(LinkMasker.unwrapLink('EXAMSYNC1:https://disk.yandex.ru/d/x'),
          isNull);
    });

    test('битый base64 после префикса — null, не исключение', () {
      expect(LinkMasker.unwrapLink('EXAMSYNC-V1:!!!невалидно!!!'), isNull);
      expect(LinkMasker.unwrapLink('EXAMSYNC-V1:'), isNull);
    });

    test('валидный base64 не-ссылки — null', () {
      // «не ссылка» в base64
      final wrapped = LinkMasker.wrapLinkForSharing('просто текст');
      expect(LinkMasker.unwrapLink(wrapped), isNull);
    });
  });
}
