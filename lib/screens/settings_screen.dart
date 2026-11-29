import 'package:flutter/material.dart';
import '../services/sync_settings.dart';
import '../storage.dart';
import '../services/yandex_disk_service.dart';
import 'teacher_codes_screen.dart';
import 'access_codes_screen.dart';
import 'teachers_list_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _urlCtrl = TextEditingController();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final url = await SyncSettings.getUrl();
    _urlCtrl.text = url ?? '';
    setState(() => _loading = false);
  }

  /// Сохранение ссылки теперь требует код доступа, выданный администратором.
  Future<void> _save() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Введите ссылку на папку')),
      );
      return;
    }

    final code = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final ctrl = TextEditingController();
        return AlertDialog(
          title: const Text('Код доступа'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Для подключения к папке введите код, выданный '
                    'администратором:',
                style: TextStyle(fontSize: 13.5, height: 1.4),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autocorrect: false,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(hintText: 'ACC-XXXX-XXXX'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Подключить'),
            ),
          ],
        );
      },
    );

    if (code == null || code.isEmpty || !mounted) return;

    if (!AppStorage.instance.isAccessCodeValid(code, url)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Код недействителен, просрочен или не подходит к этой ссылке'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    await SyncSettings.saveUrl(url);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Источник данных подключён'),
          backgroundColor: Colors.green),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final user = AppStorage.instance.currentUser;
    final isTeacher = user?.isTeacher ?? false;
    // Админский блок: только администратор.
    final isAdmin = user?.role == 'admin';

    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Папка данных на Яндекс.Диске',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'Опубликованная (общедоступная) ссылка на папку, где лежат файлы '
                'билетов и студентов в формате JSON. Подключение возможно '
                'только по коду доступа, выданному администратором.',
            style: TextStyle(fontSize: 13, color: Color(0xFF64748B), height: 1.5),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _urlCtrl,
            maxLines: 3,
            minLines: 1,
            decoration: const InputDecoration(
              hintText: 'https://disk.yandex.ru/d/xxxxxxxx',
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Сохранить'),
          ),

          if (isTeacher) ...[
            const SizedBox(height: 24),
            const Divider(color: Color(0xFFE6E9EF)),
            const SizedBox(height: 8),
            const Text(
              'Преподаватели',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: const Text('Коды регистрации'),
                subtitle: const Text(
                  'Создание одноразовых кодов для регистрации '
                      'новых преподавателей',
                  style: TextStyle(fontSize: 12.5),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const TeacherCodesScreen()),
                ),
              ),
            ),
          ],

          if (isAdmin) ...[
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.vpn_key_outlined),
                title: const Text('Коды доступа к папке'),
                subtitle: const Text(
                  'Выдача кодов для подключения к ссылке на Диск '
                      '(сроком или бессрочные)',
                  style: TextStyle(fontSize: 12.5),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AccessCodesScreen()),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.people_outline),
                title: const Text('Список преподавателей'),
                subtitle: const Text(
                  'Имена и логины зарегистрированных преподавателей',
                  style: TextStyle(fontSize: 12.5),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const TeachersListScreen()),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}