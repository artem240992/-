import 'package:material_ui/material_ui.dart';

import '../services/link_masker.dart';
import '../services/sync_settings.dart';
import 'access_code_gate.dart' show syncFromQrFlow;

/// Секция «Ссылка на папку по умолчанию» для экрана настроек.
///
/// Заменяет блок TextField + «Сохранить ссылку по умолчанию».
/// Поведение:
/// - ссылка показывается замаскированной (LinkMasker.maskForDisplay),
///   по кнопке с глазом раскрывается;
/// - «Изменить» открывает обычное поле ввода с сохранением;
/// - после сканирования QR ссылка перечитывается из SyncSettings —
///   поле не остаётся со старым значением.
class DefaultLinkSection extends StatefulWidget {
  const DefaultLinkSection({super.key, this.onChanged});

  /// Вызывается после сохранения или сканирования: текущая ссылка
  /// (null — не настроена). Нужен, если родителю надо обновить что-то ещё.
  final ValueChanged<String?>? onChanged;

  @override
  State<DefaultLinkSection> createState() => _DefaultLinkSectionState();
}

class _DefaultLinkSectionState extends State<DefaultLinkSection> {
  String _currentUrl = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final url = await SyncSettings.getUrl();
    if (!mounted) return;
    setState(() => _currentUrl = url ?? '');
    widget.onChanged?.call(url);
  }

  Future<void> _save(String value) async {
    await SyncSettings.saveUrl(value);
    await _load();
  }

  Future<void> _scanQr() async {
    final ok = await syncFromQrFlow(context);
    if (!ok) return;
    // Ссылка уже сохранена syncFromQrFlow — перечитываем её в поле.
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '3. Ссылка на папку по умолчанию',
          style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Эту папку приложение будет использовать при синхронизации, '
              'пока пользователь не подключил свою.',
          style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey),
        ),
        const SizedBox(height: 12),
        MaskedLinkField(
          // ValueKey заставляет поле пересоздаться с новой ссылкой после
          // сохранения или скана — без этого контроллер держит старый текст.
          key: ValueKey(_currentUrl),
          initialUrl: _currentUrl,
          onSave: _save,
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _scanQr,
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Сканировать QR'),
        ),
      ],
    );
  }
}

/// Поле ссылки с маской по умолчанию. Режимы: показ (маска + «Показать»)
/// и редактирование (обычный TextField + «Сохранить»).
class MaskedLinkField extends StatefulWidget {
  const MaskedLinkField({
    super.key,
    required this.initialUrl,
    required this.onSave,
  });

  /// Текущая ссылка (может быть пустой — тогда показывается «не настроена»).
  final String initialUrl;

  /// Вызывается с текстом поля при нажатии «Сохранить».
  final ValueChanged<String> onSave;

  @override
  State<MaskedLinkField> createState() => _MaskedLinkFieldState();
}

class _MaskedLinkFieldState extends State<MaskedLinkField> {
  late final TextEditingController _controller =
  TextEditingController(text: widget.initialUrl);
  bool _revealed = false; // false — маска, true — настоящая ссылка
  bool _editing = false;

  @override
  void didUpdateWidget(covariant MaskedLinkField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Родитель прислал новую ссылку (после скана) — обновляем поле.
    if (widget.initialUrl != oldWidget.initialUrl &&
        widget.initialUrl != _controller.text) {
      _controller.text = widget.initialUrl;
      _revealed = false;
      _editing = false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_editing) {
      return _buildDisplay(context);
    }
    return _buildEditing(context);
  }

  Widget _buildDisplay(BuildContext context) {
    final hasUrl = _controller.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  !hasUrl
                      ? 'Ссылка не настроена'
                      : _revealed
                      ? _controller.text
                      : LinkMasker.maskForDisplay(_controller.text),
                  style: const TextStyle(
                      fontFamily: 'monospace', fontSize: 14),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (hasUrl)
                IconButton(
                  // Глаз: раскрыть/скрыть настоящую ссылку.
                  onPressed: () => setState(() => _revealed = !_revealed),
                  icon: Icon(
                    _revealed
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 20,
                  ),
                  tooltip: _revealed ? 'Скрыть ссылку' : 'Показать ссылку',
                ),
            ],
          ),
        ),
        Row(
          children: [
            TextButton(
              onPressed: hasUrl ? () => setState(() => _editing = true) : null,
              child: const Text('Изменить'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEditing(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controller,
          autofocus: true,
          autocorrect: false,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'https://disk.yandex.ru/d/...',
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () {
            widget.onSave(_controller.text.trim());
            setState(() {
              _editing = false;
              _revealed = false; // вернулись к маске
            });
          },
          icon: const Icon(Icons.save_outlined),
          label: const Text('Сохранить'),
        ),
      ],
    );
  }
}
