import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme.dart';
import '../utils.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  static const routeName = '/about';

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('О приложении')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
        children: [
          Column(
            children: [
              const Text('🎓', style: TextStyle(fontSize: 64)),
              const SizedBox(height: 8),
              Text(
                'Экзаменационное тестирование',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text('Версия $kAppVersion',
                  style: TextStyle(color: c.textSecondary, fontSize: 14)),
              Text('Дата релиза: $kReleaseDate',
                  style: TextStyle(color: c.textTertiary, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 24),
          Divider(color: c.border),
          const SizedBox(height: 8),
          _AboutTile(
            icon: Icons.description_outlined,
            title: 'Лицензии',
            subtitle: 'Сторонние библиотеки',
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'Экзаменационное тестирование',
              applicationVersion: '$kAppVersion ($kReleaseDate)',
              applicationIcon: const Padding(
                padding: EdgeInsets.all(16),
                child: Text('🎓', style: TextStyle(fontSize: 56)),
              ),
            ),
          ),
          _AboutTile(
            icon: Icons.menu_book_outlined,
            title: 'Инструкция пользователя',
            onTap: () => launchUrl(
              Uri.parse('https://github.com/artem240992/-'),
              mode: LaunchMode.externalApplication,
            ),
          ),
          _AboutTile(
            icon: Icons.bug_report_outlined,
            title: 'Сообщить об ошибке',
            onTap: () => launchUrl(
              Uri.parse('mailto:support@example.com'
                  '?subject=Баг%20exam_app%20$kAppVersion'),
              mode: LaunchMode.externalApplication,
            ),
          ),
          _AboutTile(
            icon: Icons.code_outlined,
            title: 'Исходный код',
            onTap: () => launchUrl(
              Uri.parse('https://github.com/artem240992/-'),
              mode: LaunchMode.externalApplication,
            ),
          ),
          const SizedBox(height: 24),
          Center(
            child: Text(
              '© ${DateTime.now().year} Экзаменационное тестирование',
              style: TextStyle(color: c.textTertiary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  const _AboutTile({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: subtitle != null ? Text(subtitle!) : null,
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
