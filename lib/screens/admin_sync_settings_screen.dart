import 'package:material_ui/material_ui.dart';
import '../services/sync_settings.dart';

/// Экран администратора: смена ссылки на публичную папку Диска.
/// Принимает и обычную ссылку https://disk.yandex.ru/d/...,
/// и зашифрованный код (для совместимости со старым сценарием).
class AdminSyncSettingsScreen extends StatefulWidget {
  const AdminSyncSettingsScreen({super.key});

  @override
  State<AdminSyncSettingsScreen> createState() =>
      _AdminSyncSettingsScreenState();
}

class _AdminSyncSettingsScreenState extends State<AdminSyncSettingsScreen> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCurrent();
  }

  Future<void> _loadCurrent() async {
    final saved = await SyncSettings.getUrl();
    if (saved != null && mounted) {
      setState(() => _controller.text = saved);
    }
  }

  bool _isValid(String v) {
    final t = v.trim();
    // обычная ссылка на папку Диска
    if (t.startsWith('https://disk.yandex.') ||
        t.startsWith('http://disk.yandex.')) {
      return true;
    }
    // либо это зашифрованный код (не пустой, без http) — пропускаем,
    // валидность проверит _decodeLink при синхронизации
    return t.isNotEmpty && !t.contains(' ');
  }

  Future<void> _save() async {
    final value = _controller.text.trim();
    if (!_isValid(value)) {
      setState(() => _error =
          'Введите ссылку вида https://disk.yandex.ru/d/... или зашифрованный код');
      return;
    }
    await SyncSettings.saveUrl(value);
    if (!mounted) return;
    setState(() => _error = null);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Ссылка обновлена')),
    );
    Navigator.of(context).pop();
  }

  Future<void> _resetToDefault() async {
    await SyncSettings.clearUrl(); // вернёт встроенную дефолтную ссылку
    if (!mounted) return;
    _controller.clear();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Возвращена ссылка по умолчанию')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ссылка на папку (админ)')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _controller,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: 'Ссылка на публичную папку Диска',
                hintText: 'https://disk.yandex.ru/d/xxxxxxxx',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Вставьте обычную ссылку на опубликованную папку — '
              'шифровать её не нужно. Студенты эту настройку не видят.',
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _save, child: const Text('Сохранить')),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _resetToDefault,
              child: const Text('Сбросить к ссылке по умолчанию'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
