import 'package:flutter_test/flutter_test.dart';
import 'package:exam_app/core/security/password_hasher.dart';

void main() {
  group('PasswordHasher.hash / verify', () {
    test('хэш имеет формат pbkdf2-sha256$<iters>$<b64salt>$<b64hash>', () {
      final h = PasswordHasher.hash('mypassword');
      final parts = h.split(r'$');

      expect(parts.length, equals(4),
          reason: 'формат должен быть pbkdf2-sha256$N$salt$hash');
      expect(parts[0], equals('pbkdf2-sha256'));
      expect(int.tryParse(parts[1]), equals(100000),
          reason: 'число итераций должно быть 100000');
      expect(parts[2], isNotEmpty, reason: 'соль не должна быть пустой');
      expect(parts[3], isNotEmpty, reason: 'хеш не должен быть пустым');
    });

    test('хэш не содержит исходного пароля', () {
      final h = PasswordHasher.hash('mypassword');
      expect(h, isNot(contains('mypassword')));
    });

    test('verify принимает правильный пароль', () {
      final h = PasswordHasher.hash('S3cret!');
      expect(PasswordHasher.verify('S3cret!', h), isTrue);
    });

    test('verify отклоняет неправильный пароль', () {
      final h = PasswordHasher.hash('S3cret!');
      expect(PasswordHasher.verify('s3cret!', h), isFalse,
          reason: 'регистр должен учитываться');
      expect(PasswordHasher.verify('', h), isFalse);
      expect(PasswordHasher.verify('S3cret! ', h), isFalse,
          reason: 'лишний пробел — уже другой пароль');
    });

    test('соль уникальна: два хэша одного пароля не совпадают', () {
      final h1 = PasswordHasher.hash('same');
      final h2 = PasswordHasher.hash('same');

      expect(h1, isNot(equals(h2)));
      expect(PasswordHasher.verify('same', h1), isTrue);
      expect(PasswordHasher.verify('same', h2), isTrue);
    });

    test('юникод и спецсимволы не ломают хэширование', () {
      const p = 'пароль💡ъ\\"\'';
      final h = PasswordHasher.hash(p);

      expect(PasswordHasher.verify(p, h), isTrue);
      expect(PasswordHasher.verify('пароль', h), isFalse);
    });

    test('verify на битом формате возвращает false (не бросает)', () {
      expect(PasswordHasher.verify('x', ''), isFalse);
      expect(PasswordHasher.verify('x', 'not-a-hash'), isFalse);
      expect(PasswordHasher.verify('x', 'pbkdf2-sha256\$notanumber\$s\$h'),
          isFalse);
      expect(PasswordHasher.verify('x', 'md5\$abc\$def\$ghi'), isFalse,
          reason: 'неизвестный алгоритм — отказ');
      expect(PasswordHasher.verify('x', 'pbkdf2-sha256\$100000\$onlysalt'),
          isFalse, reason: 'не хватает частей');
    });

    test('verify на пустом пароле с валидным хэшем — false', () {
      // Хешируем непустой пароль, проверяем, что пустой не подходит.
      final h = PasswordHasher.hash('nonempty');
      expect(PasswordHasher.verify('', h), isFalse);
    });
  });
}