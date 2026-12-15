import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:exam_app/services/enroll_rate_limiter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('после 5 неудач блокирует на 5 минут', () async {
    final limiter = EnrollRateLimiter();
    for (var i = 0; i < 5; i++) {
      await limiter.recordFailure();
    }
    expect(await limiter.isAllowed(), isFalse);
    expect(await limiter.remainingLock(), isNotNull);
  });

  test('успешная попытка сбрасывает счётчик', () async {
    final limiter = EnrollRateLimiter();
    for (var i = 0; i < 4; i++) {
      await limiter.recordFailure();
    }
    await limiter.recordSuccess();
    await limiter.recordFailure();
    expect(await limiter.isAllowed(), isTrue);
  });
}