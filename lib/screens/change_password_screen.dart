import 'package:material_ui/material_ui.dart';

import '../storage.dart';
import '../theme.dart';

/// Экран смены пароля текущего пользователя.
///
/// Логика целиком в AppStorage.changePassword: проверка текущего пароля —
/// тем же путём, что и вход в приложение (включая миграцию plaintext
/// до хэша), новый пароль хэшируется с солью.
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _repeatCtrl = TextEditingController();
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureRepeat = true;
  bool _saving = false;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _repeatCtrl.dispose();
    super.dispose();
  }

  void _showMessage(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error
            ? AppColors.of(context).danger
            : AppColors.of(context).success,
      ),
    );
  }

  /// Валидация полей до обращения к хранилищу. null — всё в порядке.
  String? _validate() {
    final current = _currentCtrl.text;
    final next = _newCtrl.text;
    final repeat = _repeatCtrl.text;
    if (current.isEmpty) return 'Введите текущий пароль';
    if (next.length < 8) return 'Новый пароль — не меньше 8 символов';
    if (next == current) return 'Новый пароль совпадает со старым';
    if (next != repeat) return 'Пароли не совпадают';
    return null;
  }

  Future<void> _submit() async {
    final error = _validate();
    if (error != null) {
      _showMessage(error, error: true);
      return;
    }

    setState(() => _saving = true);
    try {
      final result = await AppStorage.instance.changePassword(
        currentPassword: _currentCtrl.text,
        newPassword: _newCtrl.text,
      );
      if (!mounted) return;
      if (result != null) {
        _showMessage(result, error: true);
        return;
      }
      _showMessage('Пароль изменён');
      Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Не удалось сохранить пароль. Попробуйте ещё раз',
          error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ==================== UI ====================

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Сменить пароль')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Для смены пароля подтвердите текущий и задайте новый '
            '(не короче 8 символов).',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _currentCtrl,
            obscureText: _obscureCurrent,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Текущий пароль',
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _obscureCurrent = !_obscureCurrent),
                icon: Icon(_obscureCurrent
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _newCtrl,
            obscureText: _obscureNew,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Новый пароль',
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscureNew = !_obscureNew),
                icon: Icon(_obscureNew
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _repeatCtrl,
            obscureText: _obscureRepeat,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Повторите новый пароль',
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _obscureRepeat = !_obscureRepeat),
                icon: Icon(_obscureRepeat
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined),
              ),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _saving ? null : _submit,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.lock_reset_outlined),
            label: const Text('Сменить пароль'),
          ),
        ],
      ),
    );
  }
}
