import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../utils.dart';
import '../storage.dart';
import '../services/yandex_disk_service.dart';
import '../services/token_storage.dart';
import '../services/local_file_service.dart';
import '../theme.dart';
import 'yandex_auth_screen.dart';

class ResultScreen extends StatefulWidget {
  final ExamResult result;
  final Ticket ticket;

  const ResultScreen({super.key, required this.result, required this.ticket});

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  bool _isUploading = false;
  bool _saving = false; // <-- ДОБАВЛЕНО
  final _diskService = YandexDiskService();

  Future<void> _uploadToDisk() async {
    final hasToken = await TokenStorage.hasToken();

    if (!hasToken) {
      if (!mounted) return;
      final authenticated = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => const YandexAuthScreen()),
      );

      if (authenticated != true) return;
    }

    final user = AppStorage.instance.currentUser;
    if (user == null) return;

    setState(() => _isUploading = true);

    try {
      await _diskService.uploadResult(
        result: widget.result,
        ticket: widget.ticket,
        student: user,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Результат успешно сохранён на Яндекс.Диск!'),
          backgroundColor: AppColors.of(context).success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ошибка при выгрузке: $e'),
          backgroundColor: AppColors.of(context).danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _saveToDevice() async {
    final user = AppStorage.instance.currentUser;
    if (user == null) return;

    setState(() => _saving = true);
    try {
      final path = await LocalFileService.saveResultWithPicker(
        result: widget.result,
        ticket: widget.ticket,
        student: user,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Файл сохранён: $path')),
      );
    } catch (e) {
      if (!mounted) return;
      final cancelled = e.toString().contains('Сохранение отменено');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text(cancelled ? 'Сохранение отменено' : 'Ошибка сохранения: $e'),
          backgroundColor: cancelled
              ? AppColors.of(context).textSecondary
              : AppColors.of(context).danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final result = widget.result;
    final ticket = widget.ticket;

    final passed = result.passed;
    final accent = passed ? c.success : c.danger;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Результат'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
        children: [
          // ==================== ГЛАВНАЯ КАРТОЧКА РЕЗУЛЬТАТА ====================
          Container(
            padding: const EdgeInsets.fromLTRB(16, 26, 16, 26),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: passed ? c.successBorder : c.dangerBorder,
              ),
            ),
            child: Column(
              children: [
                SizedBox(
                  width: 158,
                  height: 158,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 158,
                        height: 158,
                        child: CircularProgressIndicator(
                          value: result.percent / 100,
                          strokeWidth: 13,
                          backgroundColor: c.border,
                          valueColor: AlwaysStoppedAnimation(accent),
                          strokeCap: StrokeCap.round,
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${result.score}/${result.total}',
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              height: 1,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${result.percent}%',
                            style: TextStyle(
                              fontSize: 13,
                              color: c.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  passed ? '✅ Экзамен сдан' : '❌ Экзамен не сдан',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  ticket.title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Проходной балл — $kPassPercent%',
                  style: TextStyle(
                    fontSize: 12,
                    color: c.textTertiary,
                  ),
                ),
              ],
            ),
          ),

          // ==================== РАЗБОР ОТВЕТОВ ====================
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              'РАЗБОР ОТВЕТОВ',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: c.textSecondary,
                letterSpacing: 0.6,
              ),
            ),
          ),
          ...List.generate(ticket.questions.length, (i) {
            final q = ticket.questions[i];
            final givenIndex =
                (i < result.answers.length) ? result.answers[i] : null;
            final ok = givenIndex == q.correct;

            String givenText = 'нет ответа';
            if (givenIndex != null && givenIndex < q.options.length) {
              givenText = q.options[givenIndex];
            }

            String correctText = 'Неизвестно';
            if (q.correct >= 0 && q.correct < q.options.length) {
              correctText = q.options[q.correct];
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 4,
                  decoration: BoxDecoration(
                    color: ok ? c.success : c.danger,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(14),
                      bottomLeft: Radius.circular(14),
                    ),
                  ),
                ),
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 9),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: const BorderRadius.only(
                        topRight: Radius.circular(14),
                        bottomRight: Radius.circular(14),
                      ),
                      border: Border(
                        top: BorderSide(color: c.border),
                        right: BorderSide(color: c.border),
                        bottom: BorderSide(color: c.border),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${i + 1}. ${q.text}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Ваш ответ: $givenText',
                          style: TextStyle(
                            fontSize: 13,
                            color: ok ? c.success : c.danger,
                          ),
                        ),
                        if (!ok) ...[
                          const SizedBox(height: 3),
                          Text(
                            'Правильный ответ: $correctText',
                            style: TextStyle(
                              fontSize: 13,
                              color: c.success,
                            ),
                          ),
                        ],
                        if (q.hint != null && q.hint!.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Подсказка: ${q.hint}',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: c.warning,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          }),

          // ==================== КНОПКИ ДЕЙСТВИЙ ====================
          const SizedBox(height: 14),
          ElevatedButton.icon(
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save),
            label: Text(_saving ? 'Сохранение...' : 'Сохранить на телефон'),
            onPressed: _saving ? null : _saveToDevice,
          ),
          OutlinedButton.icon(
            onPressed: _isUploading ? null : _uploadToDisk,
            icon: _isUploading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.cloud_upload_outlined),
            label:
                Text(_isUploading ? 'Отправка...' : 'Выгрузить на Яндекс.Диск'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              foregroundColor: c.primary,
              side: BorderSide(color: c.primary),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),

          const SizedBox(height: 10),

          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('К списку билетов'),
          ),
        ],
      ),
    );
  }
}
