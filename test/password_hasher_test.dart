import 'package:flutter_test/flutter_test.dart';
import 'package:exam_app/storage.dart';

void main() {
  group('PasswordHasher.isHashed', () {
    test('хэш распознаётся как хэш', () {
      final h = PasswordHasher.hash('qwerty123');
      expect(PasswordHasher.isHashed(h), isTrue);
    });

    test('plaintext не распознаётся как хэш', () {
      expect(PasswordHasher.isHashed('qwerty123'), isFalse);
      expect(PasswordHasher.isHashed(''), isFalse);
      expect(PasswordHasher.isHashed('abc:def'), isFalse);
      // «Похоже, но не hex» — не должен сойти за хэш
      expect(PasswordHasher.isHashed('zzzz:zzzz'), isFalse);
    });
  });

  group('PasswordHasher.hash / verify', () {
    test('хэш не равен паролю и не содержит его', () {
      final h = PasswordHasher.hash('mypassword');
      expect(h, isNot(contains('mypassword')));
      expect(h.length, equals(129)); // 64 hex + ':' + 64 hex
    });

    test('verify принимает правильный пароль', () {
      final h = PasswordHasher.hash('S3cret!');
      expect(PasswordHasher.verify('S3cret!', h), isTrue);
    });

    test('verify отклоняет неправильный пароль', () {
      final h = PasswordHasher.hash('S3cret!');
      expect(PasswordHasher.verify('s3cret!', h), isFalse);
      expect(PasswordHasher.verify('', h), isFalse);
    });

    test('соль уникальна: два хэша одного пароля не совпадают', () {
      final h1 = PasswordHasher.hash('same');
      final h2 = PasswordHasher.hash('same');
      expect(h1, isNot(equals(h2)));
      // но оба проверяются одним паролем
      expect(PasswordHasher.verify('same', h1), isTrue);
      expect(PasswordHasher.verify('same', h2), isTrue);
    });

    test('юникод и спецсимволы не ломают хэширование', () {
      const p = 'пароль💡ъ\\"\'';
      final h = PasswordHasher.hash(p);
      expect(PasswordHasher.verify(p, h), isTrue);
      expect(PasswordHasher.verify('пароль', h), isFalse);
    });
  });
}
