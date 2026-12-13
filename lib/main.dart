import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'models.dart';
import 'screens/auth_screen.dart';
import 'screens/enroll_screen.dart';
import 'screens/lessons_list_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/student_home.dart';
import 'screens/teacher_home.dart';
import 'services/database_service.dart';
import 'services/enrollment_service.dart';
import 'services/notification_service.dart';
import 'services/yandex_disk_api.dart';
import 'data/repositories/student_repository.dart';
import 'storage.dart';
import 'theme.dart';

/// Глобальные сервисы, доступные из любого экрана.
/// Для простоты — без DI-контейнера; при желании можно завернуть
/// в `ServiceLocator` или `Provider`.
late final DatabaseService db;
late final StudentRepository studentRepository;
late final EnrollmentService enrollmentService;
late final YandexDiskApi yandexDiskApi;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await NotificationService.init();

  // Настольные платформы: sqflite работает только через FFI-бэкенд.
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  // Инициализация БД (миграция паролей → хеши выполнится автоматически
  // при открытии БД, т.к. версия поднята до 6).
  db = DatabaseService.instance;
  await db.database; // прогрев + миграция
  studentRepository = StudentRepository(db);

  // Yandex Disk API. Токен берём из --dart-define=YANDEX_OAUTH=...
  // (или из TokenStorage, если он сохранён после AccessCodeGate).
  yandexDiskApi = YandexDiskApi(
    accessToken: const String.fromEnvironment('YANDEX_OAUTH'),
  );

  enrollmentService = EnrollmentService(
    api: yandexDiskApi,
    repo: studentRepository,
    clock: DateTime.now,
  );

  // Тему грузим до runApp, чтобы заставка сразу была в правильных цветах
  await ThemeController.load();

  runApp(const ExamApp());
}

class ExamApp extends StatefulWidget {
  const ExamApp({super.key});

  @override
  State<ExamApp> createState() => _ExamAppState();
}

class _ExamAppState extends State<ExamApp> {
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    // Загружаем настройки пользователя и локальные данные.
    // Искусственная 10-секундная задержка удалена.
    await AppStorage.instance.load();

    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ThemeController.mode,
      builder: (context, _) => MaterialApp(
        title: 'Экзамен',
        debugShowCheckedModeBanner: false,
        theme: _buildTheme(Brightness.light),
        darkTheme: _buildTheme(Brightness.dark),
        themeMode: ThemeController.mode.value,
        routes: {
          LessonsListScreen.routeName: (_) => const LessonsListScreen(),
          EnrollScreen.routeName: (_) => EnrollScreen(
                enrollment: enrollmentService,
              ),
        },
        home: AnimatedSwitcher(
          duration: const Duration(milliseconds: 600),
          child: _isLoading
              ? const SplashScreen()
              : ValueListenableBuilder<Student?>(
                  valueListenable: AppStorage.instance.currentUserNotifier,
                  builder: (context, user, _) {
                    if (user == null) {
                      return const AuthScreen();
                    }
                    if (user.isTeacher || user.isAdmin) {
                      return const TeacherHome();
                    }
                    return const StudentHome();
                  },
                ),
        ),
      ),
    );
  }

  ThemeData _buildTheme(Brightness brightness) {
    final c = brightness == Brightness.dark ? AppColors.dark : AppColors.light;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.primary,
      onPrimary: Colors.white,
      secondary: c.primary,
      onSecondary: Colors.white,
      error: c.danger,
      onError: Colors.white,
      surface: c.surface,
      onSurface: c.textPrimary,
      surfaceContainerHighest: c.surfaceAlt,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.background,
      appBarTheme: AppBarTheme(
        backgroundColor: c.surface,
        foregroundColor: c.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: c.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: c.border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceAlt,
        hintStyle: TextStyle(color: c.textTertiary),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: c.primary, width: 1.5),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface,
        indicatorColor: c.primarySoft,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.all(
          TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: c.textPrimary),
        ),
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: TextStyle(
            fontSize: 18, fontWeight: FontWeight.w700, color: c.textPrimary),
        contentTextStyle:
            TextStyle(fontSize: 14, height: 1.4, color: c.textSecondary),
      ),
    );
  }
}