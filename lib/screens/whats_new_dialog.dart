import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';
import '../utils.dart';

/// Диалог «Что нового». Показывается один раз на каждую версию
/// (при первом запуске после обновления) и вручную — из настроек.
class WhatsNewDialog {
  static const String _prefsKey = 'whats_new_shown_version';

  /// Заметки по версиям. Первая запись — текущая версия;
  /// при выходе новой версии добавляйте новую запись СВЕРХУ.
  static const List<({String version, String date, List<String> changes})>
  _entries = [
    (
    version: kAppVersion,
    date: kReleaseDate,
    changes: [
      // ==================== НОВОЕ: ЭКЗАМЕНЫ И ИНТЕРФЕЙС ====================
      '🎲 ЭКЗАМЕНЫ И ИНТЕРФЕЙС:',
      'Вопросы и варианты ответов теперь перемешиваются перед каждым экзаменом (защита от списывания)',
      'Исправлена уязвимость входа: теперь под случайным логином и паролем войти невозможно',
      'Новый красивый экран загрузки с анимацией и версией приложения',
      'Демо-доступ на экране входа скрыт за иконкой вопроса (чтобы не загромождать интерфейс)',

      // ==================== МОДУЛЬ ЗАНЯТИЙ ====================
      '📅 РАЗДЕЛ «ЗАНЯТИЯ»: Новая вкладка в нижнем меню преподавателя',
      'Удобный список проведённых занятий с быстрой статистикой (был / нет / опоздал / уважительная)',
      'Возможность редактировать и удалять созданные занятия',
      'Вид занятия (Лекция, Практика, Лабораторная и др.) и количество пар',
      'Выбор преподавателя из базы: выпадающий список (teacher и admin)',
      'Загрузка студентов из группы в один клик или добавление вручную',
      'Выставление оценок каждому студенту (5, 4, 3, 2, Зачёт, Н/А)',
      'Выгрузка журнала занятий в JSON через системный диалог',

      // ==================== БЕЗОПАСНОСТЬ И СИНХРОНИЗАЦИЯ ====================
      '🔒 БЕЗОПАСНОСТЬ И ЯНДЕКС.ДИСК:',
      'Тёмная тема: переключение в разделе «Безопасность» настроек',
      'Выгрузка результатов и кодов на Яндекс Диск',
      'Коды доступа к папке и одноразовые коды преподавателей',
      'Смена пароля — теперь доступна каждому пользователю в разделе «Безопасность» в настройках',
      'Ссылка на папку Яндекс.Диска скрыта за маской: путь виден только администратору',
      'Подключение по QR ускорено: ссылка по умолчанию подставляется автоматически, если она ещё не задана',
      'Окно «Что нового» — мы будем сообщать здесь о главных изменениях после каждого обновления',
      'Коды доступа к папке на Диске: выдача со сроком действия или бессрочные',
      'Отзыв кода распространяется на все устройства после синхронизации',
    ],
    ),
  ];

  /// Показать диалог вручную (из настроек).
  static Future<void> show(BuildContext context) {
    final c = AppColors.of(context);
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Что нового в версии ${_entries.first.version}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final e in _entries) ...[
                if (e != _entries.first) ...[
                  const SizedBox(height: 16),
                  Divider(color: c.border, height: 1),
                  const SizedBox(height: 12),
                ],
                Text(
                  '${e.version} — ${e.date}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: c.primary,
                  ),
                ),
                const SizedBox(height: 6),
                for (final ch in e.changes)
                  Padding(
                    padding: const EdgeInsets.only(left: 12, bottom: 6),
                    child: Text(
                      // Если строка начинается с эмодзи-заголовка, выводим её без маркера
                      ch.startsWith('📅') || ch.startsWith('🔒') || ch.startsWith('🎲')
                          ? ch
                          : '• $ch',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        // Делаем заголовки жирными
                        fontWeight: ch.startsWith('📅') || ch.startsWith('🔒') || ch.startsWith('🎲')
                            ? FontWeight.bold
                            : FontWeight.normal,
                        // Заголовки красим в основной цвет, а списки — во вторичный
                        color: ch.startsWith('📅') || ch.startsWith('🔒') || ch.startsWith('🎲')
                            ? c.textPrimary
                            : c.textSecondary,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Понятно'),
          ),
        ],
      ),
    );
  }

  /// Показ при первом запуске новой версии. Отмечает версию как
  /// показанную ДО открытия диалога: если пользователь закроет
  /// приложение, не прочитав, диалог не всплывёт повторно.
  static Future<void> showIfNeeded(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_prefsKey) == kAppVersion) return;
    await prefs.setString(_prefsKey, kAppVersion);
    if (!context.mounted) return;
    await show(context);
  }
}