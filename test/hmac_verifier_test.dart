import 'package:flutter_test/flutter_test.dart';
import 'package:exam_app/core/security/hmac_verifier.dart';

void main() {
  const secret = 'my-super-secret-hmac-key-1234';
  const content = '{"version":2,"students":[]}';

  group('HmacVerifier', () {
    test('sign → verify', () {
      final sig = HmacVerifier.sign(content, secret);
      expect(sig.length, 64);
      expect(HmacVerifier.verify(
        content: content,
        signatureHex: sig,
        secret: secret,
      ), isTrue);
    });

    test('different content → false', () {
      final sig = HmacVerifier.sign(content, secret);
      expect(HmacVerifier.verify(
        content: '$content ', // лишний пробел
        signatureHex: sig,
        secret: secret,
      ), isFalse);
    });

    test('different secret → false', () {
      final sig = HmacVerifier.sign(content, secret);
      expect(HmacVerifier.verify(
        content: content,
        signatureHex: sig,
        secret: 'other-secret',
      ), isFalse);
    });

    test('пустой секрет → false', () {
      final sig = HmacVerifier.sign(content, secret);
      expect(HmacVerifier.verify(
        content: content,
        signatureHex: sig,
        secret: '',
      ), isFalse);
    });

    test('битый формат подписи → false, не бросает', () {
      expect(HmacVerifier.verify(
        content: content,
        signatureHex: 'not-a-hex',
        secret: secret,
      ), isFalse);
      expect(HmacVerifier.verify(
        content: content,
        signatureHex: '',
        secret: secret,
      ), isFalse);
    });
  });
}
