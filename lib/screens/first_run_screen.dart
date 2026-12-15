import 'package:material_ui/material_ui.dart';

import '../storage.dart';
import '../theme.dart';

/// Экран первого запуска (release): создаёт администратора с паролем,
/// который вводит пользователь. Показывается только если в БД нет
/// ни одного пользователя.
class FirstRunScreen extends StatefulWidget {
  const FirstRunScreen({super.key});

  @override
  State<FirstRunScreen> createState() => _FirstRunScreenState();
}

class _FirstRunScreenState extends State<FirstRunScreen> {
  final _formKey = GlobalKey<FormState>();
  final _loginCtrl = TextEditingController(text: 'admin');
  final _passCtrl = TextEditingController();
  final _pass2Ctrl = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _create() async {
    if (!_formKey.currentState!.validate()) return;
    if (_passCtrl.text != _pass2Ctrl.text) {
      setState(() => _error = 'Пароли не совпадают');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });

    final err = await AppStorage.instance.createAdmin(
      login: _loginCtrl.text.trim(),
      password: _passCtrl.text,
    );

    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  @override
  void dispose() {
    _loginCtrl.dispose();
    _passCtrl.dispose();
    _pass2Ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('🔐',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 44)),
                    const SizedBox(height: 10),
                    Text(
                      'Первый запуск',
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Создайте учётную запись администратора. '
                          'Пароль хранится только в виде хеша.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.textSecondary, fontSize: 13),
                    ),
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: _loginCtrl,
                      autocorrect: false,
                      decoration: const InputDecoration(labelText: 'Логин'),
                      validator: (v) {
                        if (v == null || v.trim().length < 3) {
                          return 'Минимум 3 символа';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _passCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Пароль',
                        // ИСПРАВЛЕНО: подсказка отличается от текста ошибки,
                        // чтобы find.text('Минимум 8 символов') находил только
                        // сообщение валидатора.
                        helperText: 'Не менее 8 символов',
                      ),
                      validator: (v) {
                        if (v == null || v.length < 8) {
                          return 'Минимум 8 символов';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _pass2Ctrl,
                      obscureText: true,
                      decoration:
                      const InputDecoration(labelText: 'Повторите пароль'),
                      validator: (v) {
                        if (v != _passCtrl.text) return 'Пароли не совпадают';
                        return null;
                      },
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!,
                          style: TextStyle(color: c.danger, fontSize: 13)),
                    ],
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: _busy ? null : _create,
                      child: _busy
                          ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                          : const Text('Создать администратора'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}