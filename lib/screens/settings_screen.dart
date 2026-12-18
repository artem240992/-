import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import 'package:url_launcher/url_launcher.dart';
import '../services/connection_settings.dart';
import '../services/hmac_settings.dart';
import '../services/link_masker.dart';
import '../services/sync_settings.dart';
import '../services/token_storage.dart';
import '../storage.dart';
import '../theme.dart';
import 'access_code_gate.dart';
import 'qr_card_screen.dart';
import 'teacher_codes_screen.dart';
import 'access_codes_screen.dart';
import 'teachers_list_screen.dart';
import 'change_password_screen.dart';
import 'whats_new_dialog.dart';
import 'about_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _urlCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();
  final _clientIdCtrl = TextEditingController();
  final _defaultUrlCtrl = TextEditingController();
  final _hmacCtrl = TextEditingController();

  bool _loading = true;
  bool _hasToken = false;
  bool _hasClientId = false;
  bool _hasDefaultUrl = false;
  bool _hasHmacSecret = false;
  bool _hmacEnforced = false;

  // Маскировка ссылки для не-админа: false — показываем маску,
  // true — режим редактирования (поле всегда пустое, путь не виден).
  bool _urlRevealed = false;

  // Ссылка, загруженная из настроек: возвращается в поле, когда
  // пользователь выходит из редактирования, не сохранив новую.
  String _loadedUrl = '';

  @override
  void initState() {
    super.initState();
    _load();
    _loadHmac();
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _tokenCtrl.dispose();
    _clientIdCtrl.dispose();
    _defaultUrlCtrl.dispose();
    _hmacCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final url = await SyncSettings.getUrl();
    _urlCtrl.text = url ?? '';
    _loadedUrl = url ?? '';
    final token = await TokenStorage.read();
    final clientId = await ConnectionSettings.getClientId();
    final defaultUrl = await ConnectionSettings.getDefaultUrl();
    if (!mounted) return;
    setState(() {
      _hasToken = token != null;
      _hasClientId = clientId != null;
      _hasDefaultUrl = defaultUrl != null;
      if (clientId != null) _clientIdCtrl.text = clientId;
      if (defaultUrl != null) _defaultUrlCtrl.text = defaultUrl;
      _loading = false;
    });
  }

  Future<void> _loadHmac() async {
    final s = await HmacSettings.getSecret();
    final e = await HmacSettings.isEnforced();
    if (!mounted) return;
    setState(() {
      _hasHmacSecret = s != null && s.isNotEmpty;
      _hmacEnforced = e;
    });
  }

  Future<void> _saveHmacSecret() async {
    final s = _hmacCtrl.text.trim();
    if (s.length < 16) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('HMAC-секрет — минимум 16 символов')),
      );
      return;
    }
    await HmacSettings.saveSecret(s);
    if (!mounted) return;
    setState(() {
      _hasHmacSecret = true;
      _hmacCtrl.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('HMAC-секрет сохранён'),
        backgroundColor: AppColors.of(context).success,
      ),
    );
  }

  Future<void> _clearHmacSecret() async {
    await HmacSettings.clearSecret();
    if (!mounted) return;
    setState(() => _hasHmacSecret = false);
  }

  Future<void> _save() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Введите ссылку на папку')),
      );
      return;
    }

    final user = AppStorage.instance.currentUser;
    final isAdmin = user?.isAdmin ?? false;

    if (isAdmin) {
      await SyncSettings.saveUrl(url);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Ссылка обновлена'),
          backgroundColor: AppColors.of(context).success,
        ),
      );
      Navigator.pop(context);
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
        SnackBar(
          content: const Text(
              'Код недействителен, просрочен или не подходит к этой ссылке'),
          backgroundColor: AppColors.of(context).danger,
        ),
      );
      return;
    }

    await SyncSettings.saveUrl(url);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Источник данных подключён'),
        backgroundColor: AppColors.of(context).success,
      ),
    );
    Navigator.pop(context);
  }

  Future<void> _scanQr() async {
    final applied = await syncFromQrFlow(context);
    if (!applied || !mounted) return;
    setState(() => _loading = true);
    await _load();
    if (!mounted) return;

    if (_defaultUrlCtrl.text.trim().isEmpty) {
      setState(() {
        _defaultUrlCtrl.text = _urlCtrl.text.trim();
        _hasDefaultUrl = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ссылка подставлена в «Ссылка по умолчанию». '
              'Нажмите «Сохранить ссылку по умолчанию», чтобы закрепить её'),
        ),
      );
    }
  }

  Future<void> _showQr() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Сначала введите и сохраните ссылку'),
        ),
      );
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => QrCardScreen(link: url)),
    );
  }

  Future<void> _saveClientId() async {
    final id = _clientIdCtrl.text.trim();
    if (id.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Введите ClientID')),
      );
      return;
    }
    await ConnectionSettings.saveClientId(id);
    if (!mounted) return;
    setState(() => _hasClientId = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('ClientID сохранён'),
        backgroundColor: AppColors.of(context).success,
      ),
    );
  }

  Future<void> _openAuthorizePage() async {
    final url = await ConnectionSettings.buildAuthorizeUrl();
    if (!mounted) return;

    if (url == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Сначала введите и сохраните ClientID'),
          backgroundColor: AppColors.of(context).danger,
        ),
      );
      return;
    }
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Не удалось открыть браузер. Ссылка: $url'),
          backgroundColor: AppColors.of(context).danger,
        ),
      );
    }
  }

  Future<void> _saveToken() async {
    var token = _tokenCtrl.text.trim();
    if (token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Вставьте OAuth-токен')),
      );
      return;
    }

    final m = RegExp(r'access_token=([^&\s#]+)').firstMatch(token);
    if (m != null) token = m.group(1)!;
    token = Uri.decodeComponent(token);

    setState(() => _loading = true);
    final ok = await _checkToken(token);
    if (!mounted) return;
    setState(() => _loading = false);

    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              const Text('Токен не принят Яндексом. Проверьте его целиком'),
          backgroundColor: AppColors.of(context).danger,
        ),
      );
      return;
    }

    await TokenStorage.save(token);
    if (!mounted) return;
    setState(() {
      _hasToken = true;
      _tokenCtrl.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Токен сохранён'),
        backgroundColor: AppColors.of(context).success,
      ),
    );
  }

  Future<bool> _checkToken(String token) async {
    try {
      final resp = await http.get(
        Uri.parse('https://cloud-api.yandex.net/v1/disk'),
        headers: {'Authorization': 'OAuth $token'},
      ).timeout(const Duration(seconds: 15));
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> _clearToken() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить токен?'),
        content: const Text(
            'Выгрузка кодов и результатов на Диск перестанет работать, '
            'пока не будет сохранён новый токен.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Удалить',
                style: TextStyle(color: AppColors.of(ctx).danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await TokenStorage.clear();
    if (!mounted) return;
    setState(() => _hasToken = false);
  }

  Future<void> _saveDefaultUrl() async {
    final url = _defaultUrlCtrl.text.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Введите ссылку на папку')),
      );
      return;
    }
    await ConnectionSettings.saveDefaultUrl(url);
    if (!mounted) return;
    setState(() => _hasDefaultUrl = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Ссылка по умолчанию сохранена'),
        backgroundColor: AppColors.of(context).success,
      ),
    );
  }

  // ==================== BUILD ====================
  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final c = AppColors.of(context);
    final user = AppStorage.instance.currentUser;
    final isTeacher = user?.isTeacher ?? false;
    final isAdmin = user?.isAdmin ?? false;
    final canManageTeacherCodes = isAdmin || isTeacher;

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
          Text(
            isAdmin
                ? 'Опубликованная (общедоступная) ссылка на папку, где лежат '
                    'файлы билетов и студентов в формате JSON. Как '
                    'администратору, вам доступно изменение ссылки без кода '
                    'доступа.'
                : 'Опубликованная (общедоступная) ссылка на папку, где лежат '
                    'файлы билетов и студентов в формате JSON. Подключение '
                    'возможно только по коду доступа, выданному '
                    'администратором.',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
          const SizedBox(height: 14),

          if (!isAdmin && !_urlRevealed)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _urlCtrl.text.trim().isEmpty
                    ? 'Ссылка не настроена'
                    : LinkMasker.maskForDisplay(_urlCtrl.text),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            )
          else
            TextField(
              controller: _urlCtrl,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(
                hintText: 'https://disk.yandex.ru/d/xxxxxxxx',
              ),
            ),
          if (!isAdmin)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() {
                  if (_urlRevealed) {
                    _urlCtrl.text = _loadedUrl;
                  } else {
                    _urlCtrl.clear();
                  }
                  _urlRevealed = !_urlRevealed;
                }),
                child: Text(_urlRevealed
                    ? 'Скрыть ссылку'
                    : 'Изменить или ввести вручную'),
              ),
            ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Сохранить'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _scanQr,
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Сканировать QR'),
          ),
          if (isAdmin) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _showQr,
              icon: const Icon(Icons.qr_code),
              label: const Text('Показать QR текущей ссылки'),
            ),
          ],
          if (isAdmin) ...[
            // ---------- ПОДКЛЮЧЕНИЕ К ЯНДЕКСУ ----------
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 8),
            const Text(
              'Подключение к Яндексу',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Настройка выполняется один раз и хранится на устройстве.',
              style:
                  TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 12),

            const Text('1. ClientID приложения',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(
              _hasClientId
                  ? 'Сохранён. Можно получить токен (шаг 2).'
                  : 'Создайте приложение на oauth.yandex.ru (платформа '
                      '«Веб-сервисы», доступы cloud_api:disk.read и '
                      'cloud_api:disk.write) и вставьте его ClientID.',
              style:
                  TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _clientIdCtrl,
              maxLines: 1,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(hintText: 'ClientID'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _saveClientId,
              icon: const Icon(Icons.fingerprint),
              label: const Text('Сохранить ClientID'),
            ),

            const SizedBox(height: 16),
            const Text('2. OAuth-токен',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(
              _hasToken
                  ? 'Токен сохранён. Выгрузка кодов и результатов работает.'
                  : 'Нажмите кнопку ниже — откроется страница Яндекса. '
                      'Нажмите «Разрешить», скопируйте показанный токен '
                      '(y0_AgAAAA...) — или всю адресную строку целиком — '
                      'и вставьте в поле.',
              style:
                  TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _openAuthorizePage,
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Открыть страницу авторизации'),
            ),
            if (!_hasToken) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _tokenCtrl,
                maxLines: 1,
                autocorrect: false,
                enableSuggestions: false,
                obscureText: true,
                decoration: const InputDecoration(hintText: 'y0_AgAAAA...'),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _saveToken,
                icon: const Icon(Icons.vpn_key_outlined),
                label: const Text('Сохранить токен'),
              ),
            ],
            if (_hasToken)
              OutlinedButton.icon(
                onPressed: _clearToken,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Удалить токен'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.danger,
                  side: BorderSide(color: c.dangerBorder),
                  backgroundColor: c.dangerBg,
                ),
              ),

            const SizedBox(height: 16),
            const Text('3. Ссылка на папку по умолчанию',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(
              _hasDefaultUrl
                  ? 'Сохранена. Все новые устройства синхронизируются '
                      'с этой папкой без ручного ввода.'
                  : 'Эту папку приложение будет использовать при синхронизации, '
                      'пока пользователь не подключил свою.',
              style:
                  TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _defaultUrlCtrl,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(
                hintText: 'https://disk.yandex.ru/d/xxxxxxxx',
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _saveDefaultUrl,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Сохранить ссылку по умолчанию'),
            ),

            // ---------- HMAC-ПОДПИСЬ JSON ----------
            const SizedBox(height: 16),
            const Text('4. HMAC-подпись JSON',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(
              _hasHmacSecret
                  ? 'Секрет сохранён. При синхронизации будет проверяться '
                      'подпись файлов.'
                  : 'Секрет для HMAC-подписи JSON (тот же, что в '
                      'Константа.HMACСекрет в 1С). Нужен для защиты от '
                      'подмены students.json и tickets.json.',
              style:
                  TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 8),
            if (!_hasHmacSecret) ...[
              TextField(
                controller: _hmacCtrl,
                maxLines: 1,
                autocorrect: false,
                enableSuggestions: false,
                obscureText: true,
                decoration:
                    const InputDecoration(hintText: 'секрет ≥ 16 символов'),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _saveHmacSecret,
                icon: const Icon(Icons.vpn_key_outlined),
                label: const Text('Сохранить HMAC-секрет'),
              ),
            ],
            if (_hasHmacSecret)
              OutlinedButton.icon(
                onPressed: _clearHmacSecret,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Удалить HMAC-секрет'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.danger,
                  side: BorderSide(color: c.dangerBorder),
                  backgroundColor: c.dangerBg,
                ),
              ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Требовать подпись'),
              subtitle: const Text(
                'Отказывать в синхронизации, если .sig отсутствует',
                style: TextStyle(fontSize: 12.5),
              ),
              value: _hmacEnforced,
              onChanged: (v) async {
                await HmacSettings.setEnforced(v);
                if (mounted) setState(() => _hmacEnforced = v);
              },
            ),
          ],

          // ---------- О ПРИЛОЖЕНИИ (для всех) ----------
          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('О приложении'),
              subtitle: const Text(
                'Версия, лицензии, инструкция',
                style: TextStyle(fontSize: 12.5),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AboutScreen()),
              ),
            ),
          ),

          // ---------- БЕЗОПАСНОСТЬ ----------
          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 8),
          const Text(
            'Безопасность',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),

          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.brightness_6_outlined),
                    title: Text('Тема'),
                    subtitle: Text(
                      'Светлая, тёмная или как в системе',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                  SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                          value: ThemeMode.system, label: Text('Системная')),
                      ButtonSegment(
                          value: ThemeMode.light, label: Text('Светлая')),
                      ButtonSegment(
                          value: ThemeMode.dark, label: Text('Тёмная')),
                    ],
                    selected: {ThemeController.mode.value},
                    onSelectionChanged: (s) => ThemeController.set(s.first),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.lock_outline),
              title: const Text('Сменить пароль'),
              subtitle: const Text(
                'Текущий пароль и новый — не короче 8 символов',
                style: TextStyle(fontSize: 12.5),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ChangePasswordScreen()),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.auto_awesome),
              title: const Text('Что нового'),
              subtitle: const Text(
                'Изменения в текущей версии',
                style: TextStyle(fontSize: 12.5),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => WhatsNewDialog.show(context),
            ),
          ),

          if (canManageTeacherCodes) ...[
            const SizedBox(height: 24),
            const Divider(),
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
                  MaterialPageRoute(builder: (_) => const TeachersListScreen()),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
