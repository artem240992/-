import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:pointycastle/export.dart';

class PasswordHasher {
  static const int _iterations = 100000;
  static const int _keyLength = 32;
  static const int _saltLength = 16;
  static const String _alg = 'pbkdf2-sha256';

  static String hash(String password) {
    final salt = _randomBytes(_saltLength);
    final derived = _derive(password, salt, _iterations);
    return '$_alg\$$_iterations\$${base64.encode(salt)}\$${base64.encode(derived)}';
  }

  static bool verify(String password, String stored) {
    try {
      final parts = stored.split(r'$');
      if (parts.length != 4 || parts[0] != _alg) return false;
      final iters = int.parse(parts[1]);
      final salt = base64.decode(parts[2]);
      final expected = base64.decode(parts[3]);
      return _constantTimeEquals(_derive(password, salt, iters), expected);
    } catch (_) {
      return false;
    }
  }

  static Uint8List _derive(String password, Uint8List salt, int iters) {
    final pbkdf2 = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, iters, _keyLength));
    return pbkdf2.process(Uint8List.fromList(utf8.encode(password)));
  }

  static Uint8List _randomBytes(int n) {
    final r = Random.secure();
    return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
