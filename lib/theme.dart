import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Палитра приложения: светлая схема повторяет текущий дизайн,
/// тёмная построена по тем же ролям цвета. Доступ всегда через
/// AppColors.of(context) — вернёт схему активной темы.
class AppColors {
  final Color background; // фон экранов
  final Color surface; // карточки, шапки, диалоги
  final Color surfaceAlt; // поля ввода, вторичные плашки
  final Color segmentBg; // фон сегментных переключателей
  final Color border; // рамки и разделители
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color primary;
  final Color primarySoft; // фон выбранного варианта / индикатор
  final Color primarySoftBg; // мягкий фон иконок на primary
  final Color success;
  final Color successBg;
  final Color successBorder;
  final Color danger;
  final Color dangerBg;
  final Color dangerBorder;
  final Color warning;
  final Color warningBg;
  final List<Color> authGradient; // градиент экрана входа

  const AppColors({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.segmentBg,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.primary,
    required this.primarySoft,
    required this.primarySoftBg,
    required this.success,
    required this.successBg,
    required this.successBorder,
    required this.danger,
    required this.dangerBg,
    required this.dangerBorder,
    required this.warning,
    required this.warningBg,
    required this.authGradient,
  });

  static const light = AppColors(
    background: Color(0xFFF4F5F7),
    surface: Colors.white,
    surfaceAlt: Color(0xFFF1F5F9),
    segmentBg: Color(0xFFE9EDF3),
    border: Color(0xFFE6E9EF),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF64748B),
    textTertiary: Color(0xFF94A3B8),
    primary: Color(0xFF4F46E5),
    primarySoft: Color(0xFFEEF2FF),
    primarySoftBg: Color(0x1A4F46E5),
    success: Color(0xFF16A34A),
    successBg: Color(0xFFDCFCE7),
    successBorder: Color(0xFFBBF7D0),
    danger: Color(0xFFDC2626),
    dangerBg: Color(0xFFFEE2E2),
    dangerBorder: Color(0xFFFECACA),
    warning: Color(0xFFD97706),
    warningBg: Color(0xFFFEF3C7),
    authGradient: [Color(0xFFEEF2FF), Color(0xFFF4F5F7), Color(0xFFECFEFF)],
  );

  static const dark = AppColors(
    background: Color(0xFF0F1523),
    surface: Color(0xFF182032),
    surfaceAlt: Color(0xFF212B40),
    segmentBg: Color(0xFF141B2C),
    border: Color(0xFF2B3650),
    textPrimary: Color(0xFFE8ECF6),
    textSecondary: Color(0xFF9AA7BE),
    textTertiary: Color(0xFF6B7A99),
    primary: Color(0xFF8B93F8),
    primarySoft: Color(0xFF2A2F55),
    primarySoftBg: Color(0x338B93F8),
    success: Color(0xFF4ADE80),
    successBg: Color(0xFF12301F),
    successBorder: Color(0xFF1F5C3F),
    danger: Color(0xFFF87171),
    dangerBg: Color(0xFF391A1E),
    dangerBorder: Color(0xFF7F2A2A),
    warning: Color(0xFFFBBF24),
    warningBg: Color(0xFF39290E),
    authGradient: [Color(0xFF131A2B), Color(0xFF0F1523), Color(0xFF101B29)],
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

/// Хранение и переключение режима темы. Системный режим по умолчанию:
/// приложение следит за настройкой ОС, пока пользователь не выбрал своё.
class ThemeController {
  static const _key = 'theme_mode';
  static final ValueNotifier<ThemeMode> mode = ValueNotifier(ThemeMode.system);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    mode.value = switch (prefs.getString(_key)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  static Future<void> set(ThemeMode m) async {
    mode.value = m;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      switch (m) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        _ => 'system',
      },
    );
  }
}
