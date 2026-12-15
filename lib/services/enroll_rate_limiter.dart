import 'package:shared_preferences/shared_preferences.dart';

class EnrollRateLimiter {
  static const _failCountKey = 'enroll_fail_count';
  static const _firstFailAtKey = 'enroll_fail_first_at';
  static const _lockUntilKey = 'enroll_lock_until';

  static const int maxFailures = 5;
  static const Duration window = Duration(minutes: 1);
  static const Duration lockDuration = Duration(minutes: 5);

  /// true — можно пытаться; false — заблокировано.
  Future<bool> isAllowed() async {
    final prefs = await SharedPreferences.getInstance();
    final lockUntilMs = prefs.getInt(_lockUntilKey);
    if (lockUntilMs == null) return true;
    final lockUntil = DateTime.fromMillisecondsSinceEpoch(lockUntilMs);
    if (DateTime.now().isAfter(lockUntil)) {
      await prefs.remove(_lockUntilKey);
      await prefs.remove(_failCountKey);
      await prefs.remove(_firstFailAtKey);
      return true;
    }
    return false;
  }

  /// Сколько ещё заблокировано (или null, если не заблокировано).
  Future<Duration?> remainingLock() async {
    final prefs = await SharedPreferences.getInstance();
    final lockUntilMs = prefs.getInt(_lockUntilKey);
    if (lockUntilMs == null) return null;
    final lockUntil = DateTime.fromMillisecondsSinceEpoch(lockUntilMs);
    final diff = lockUntil.difference(DateTime.now());
    return diff.isNegative ? null : diff;
  }

  /// Зафиксировать неудачную попытку.
  /// Возвращает Duration, если после этой попытки наступила блокировка,
  /// или null.
  Future<Duration?> recordFailure() async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final firstAtMs = prefs.getInt(_firstFailAtKey);
    final count = prefs.getInt(_failCountKey) ?? 0;

    if (firstAtMs == null ||
        now.difference(DateTime.fromMillisecondsSinceEpoch(firstAtMs)) >
            window) {
      // Начинаем новое окно.
      await prefs.setInt(_firstFailAtKey, now.millisecondsSinceEpoch);
      await prefs.setInt(_failCountKey, 1);
      return null;
    }

    final newCount = count + 1;
    await prefs.setInt(_failCountKey, newCount);

    if (newCount >= maxFailures) {
      final lockUntil = now.add(lockDuration);
      await prefs.setInt(_lockUntilKey, lockUntil.millisecondsSinceEpoch);
      await prefs.remove(_failCountKey);
      await prefs.remove(_firstFailAtKey);
      return lockDuration;
    }
    return null;
  }

  /// Сбросить счётчик после успешной попытки.
  Future<void> recordSuccess() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_failCountKey);
    await prefs.remove(_firstFailAtKey);
    await prefs.remove(_lockUntilKey);
  }
}