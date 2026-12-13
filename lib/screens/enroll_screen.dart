import 'package:flutter/material.dart';
import '../services/enrollment_service.dart';
import '../services/yandex_disk_api.dart';

class EnrollScreen extends StatefulWidget {
  static const routeName = '/enroll';
  final EnrollmentService enrollment;
  const EnrollScreen({super.key, required this.enrollment});
  final EnrollmentService enrollment;
  const EnrollScreen({super.key, required this.enrollment});

  @override
  State<EnrollScreen> createState() => _EnrollScreenState();
}

class _EnrollScreenState extends State<EnrollScreen> {
  final _tokenCtrl = TextEditingController();
  final _pwdCtrl = TextEditingController();
  final _pwd2Ctrl = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    final token = _tokenCtrl.text.trim();
    if (token.isEmpty) {
      setState(() => _error = 'Введите токен из 1С');
      return;
    }
    if (_pwdCtrl.text.length < 8) {
      setState(() => _error = 'Пароль должен быть не короче 8 символов');
      return;
    }
    if (_pwdCtrl.text != _pwd2Ctrl.text) {
      setState(() => _error = 'Пароли не совпадают');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final student = await widget.enrollment.resolveToken(token);
      await widget.enrollment.completeEnrollment(
        studentId: student.id,
        fullName: student.fullName,
        group: student.group,
        examId: student.examId,
        password: _pwdCtrl.text,
      );
      if (!mounted) return;
      Navigator.pushReplacementNamed(context, '/login');
    } on EnrollError catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (e) {
          EnrollError.invalidToken => 'Токен не найден. Проверьте, что 1С выгрузила students.json.',
          EnrollError.expired => 'Срок действия токена истёк. Обратитесь к преподавателю.',
          EnrollError.alreadyEnrolled => 'Вы уже зарегистрированы. Войдите с паролем.',
          EnrollError.network => 'Нет связи с Яндекс.Диском.',
        };
      });
    } on YandexDiskException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Ошибка Яндекс.Диска: ${e.message} (${e.status ?? "—"})';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Ошибка: $e';
      });
    }
  }

  @override
  void dispose() {
    _tokenCtrl.dispose();
    _pwdCtrl.dispose();
    _pwd2Ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Зачисление')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Введите токен, который выдал преподаватель. '
              'Он одноразовый и действует 7 дней.',
              style: TextStyle(fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _tokenCtrl,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Токен зачисления',
                hintText: 'XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX',
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _pwdCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Новый пароль',
                helperText: 'Минимум 8 символов',
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _pwd2Ctrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Повторите пароль'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(
                      width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Зачислиться'),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => Navigator.pushReplacementNamed(context, '/login'),
              child: const Text('Уже зачислен — войти'),
            ),
          ],
        ),
      ),
    );
  }
}