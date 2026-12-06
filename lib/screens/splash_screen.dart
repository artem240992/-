import 'package:material_ui/material_ui.dart';
import '../theme.dart';
import '../utils.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  late Animation<double> _rotateAnimation;

  @override
  void initState() {
    super.initState();
    // Контроллер анимации, работает бесконечно
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();

    // Пульсация логотипа (от 0.85 до 1.05)
    _scaleAnimation = Tween<double>(begin: 0.85, end: 1.05).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine),
    );

    // Вращение внешнего кольца
    _rotateAnimation = Tween<double>(begin: 0, end: 2 * 3.14159).animate(
      CurvedAnimation(parent: _controller, curve: Curves.linear),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);

    return Scaffold(
      backgroundColor: c.background,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // --- Анимация логотипа ---
            Stack(
              alignment: Alignment.center,
              children: [
                // Внешнее вращающееся кольцо
                RotationTransition(
                  turns: _rotateAnimation,
                  child: Container(
                    width: 140,
                    height: 140,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: c.primary.withValues(alpha: 0.2),
                        width: 3,
                      ),
                    ),
                  ),
                ),
                // Внутренний пульсирующий квадрат с иконкой
                ScaleTransition(
                  scale: _scaleAnimation,
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      color: c.primarySoft,
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: [
                        BoxShadow(
                          color: c.primary.withValues(alpha: 0.15),
                          blurRadius: 25,
                          spreadRadius: 5,
                        ),
                      ],
                    ),
                    child: Icon(
                      Icons.school_rounded,
                      size: 50,
                      color: c.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 40),

            // --- Название приложения ---
            Text(
              'Экзамен',
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w900,
                color: c.textPrimary,
                letterSpacing: 2.0,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Проверка знаний',
              style: TextStyle(
                fontSize: 14,
                color: c.textSecondary,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 60),

            // --- Индикатор загрузки ---
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: c.primary,
              ),
            ),

            // --- Версия приложения (ИСПРАВЛЕНО) ---
            const SizedBox(height: 24),
            Text(
              'Версия $kAppVersion',
              style: TextStyle(
                fontSize: 12,
                color: c.textTertiary,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}