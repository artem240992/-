import 'dart:io';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter/foundation.dart'
    show kDebugMode, kProfileMode, kReleaseMode;

import 'models.dart';
import 'screens/about_screen.dart';
import 'screens/auth_screen.dart';
import 'screens/enroll_screen.dart';
import 'screens/first_run_screen.dart';
import 'screens/lessons_list_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/student_home.dart';
import 'screens/teacher_home.dart';
import 'services/database_service.dart';
import 'services/enrollment_service.dart';
import 'services/notification_service.dart';
import 'services/outbox_service.dart';
import 'services/token_storage.dart';
import 'services/yandex_disk_api.dart';
import 'data/repositories/student_repository.dart';
import 'storage.dart';
import 'theme.dart';
import 'services/service_locator.dart';

late final DatabaseService db;
late final StudentRepository studentRepository;
late final EnrollmentService enrollmentService;
late final YandexDiskApi yandexDiskApi;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await NotificationService.init();

  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  db = DatabaseService.instance;
  await db.database;
  studentRepository = StudentRepository(db);

  yandexDiskApi = ServiceLocator.instance.yandexDiskApi;

  enrollmentService = EnrollmentService(
    api: yandexDiskApi,
    repo: studentRepository,
    clock: DateTime.now,
  );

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
  bool _needsFirstRun = false;
  Timer? _outboxTimer;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _outboxTimer?.cancel();
    super.dispose();
  }

  Future<void> _init() async {
    await AppStorage.instance.load();

    // Debug / Profile: создаём или чиним admin/admin (для отладки).
    if (kDebugMode || kProfileMode) {
      await AppStorage.instance.seedTestAdmin();
    }

    // Release: если в БД нет ни одного пользователя — показываем экран
    // создания первого администратора с паролем, который вводит пользователь.
    if (kReleaseMode) {
      final hasUsers = await AppStorage.instance.hasAnyUsers();
      _needsFirstRun = !hasUsers;
    }

    // Offline-first: отправляем «застрявшие» исходящие во ВСЕХ режимах.
    try {
      await OutboxService.instance.processPending(yandexDiskApi);
    } catch (_) {}

    _outboxTimer = Timer.periodic(const Duration(minutes: 5), (_) async {
      try {
        await OutboxService.instance.processPending(yandexDiskApi);
      } catch (_) {}
    });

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
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [
          Locale('ru', 'RU'),
          Locale('en', 'US'),
        ],
        locale: const Locale('ru', 'RU'),
        theme: _buildTheme(Brightness.light),
        darkTheme: _buildTheme(Brightness.dark),
        themeMode: ThemeController.mode.value,
        routes: {
          LessonsListScreen.routeName: (_) => const LessonsListScreen(),
          EnrollScreen.routeName: (_) => EnrollScreen(
                enrollment: enrollmentService,
              ),
          AboutScreen.routeName: (_) => const AboutScreen(),
        },
        home: _isLoading
            ? const SplashScreen()
            : _needsFirstRun
                ? const FirstRunScreen()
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
