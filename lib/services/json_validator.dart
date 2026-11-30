/// Валидация JSON при импорте билетов и студентов и при синхронизации
/// с Диска. Каждая функция возвращает null, если объект корректен,
/// либо текст ошибки с указанием, что именно не так.
class JsonValidator {
  /// Билет: title — непустая строка; questions — непустой список
  /// корректных вопросов; allowed_groups — опциональный список строк.
  static String? validateTicketJson(Map<String, dynamic> t) {
    final title = t['title'];
    if (title is! String || title.trim().isEmpty) {
      return 'отсутствует или пустое поле «title»';
    }

    final questions = t['questions'];
    if (questions is! List) return 'отсутствует поле «questions» (список)';
    if (questions.isEmpty) return 'список «questions» пуст';

    for (var i = 0; i < questions.length; i++) {
      final err = validateQuestionJson(questions[i]);
      if (err != null) return 'вопрос ${i + 1}: $err';
    }

    final groups = t['allowed_groups'];
    if (groups != null) {
      if (groups is! List) return 'поле «allowed_groups» должно быть списком';
      for (final g in groups) {
        if (g is! String) return 'в «allowed_groups» есть не строковые элементы';
      }
    }

    return null;
  }

  /// Вопрос: text — непустая строка; options — список минимум из двух
  /// непустых строк; correct — целое в диапазоне [0, options.length - 1];
  /// hint — строка или отсутствует.
  static String? validateQuestionJson(Object? q) {
    if (q is! Map) return 'вопрос должен быть объектом {...}';
    final map = Map<String, dynamic>.from(q);

    final text = map['text'];
    if (text is! String || text.trim().isEmpty) {
      return 'отсутствует или пустое поле «text»';
    }

    final options = map['options'];
    if (options is! List) return 'отсутствует поле «options» (список)';
    if (options.length < 2) {
      return 'в «options» должно быть минимум два варианта';
    }
    for (final o in options) {
      if (o is! String || o.trim().isEmpty) {
        return 'в «options» есть пустые или не строковые варианты';
      }
    }

    final correct = map['correct'];
    if (correct is! int) {
      return 'поле «correct» должно быть целым числом';
    }
    if (correct < 0 || correct >= options.length) {
      return '«correct» = $correct вне диапазона вариантов '
          '(0..${options.length - 1})';
    }

    final hint = map['hint'];
    if (hint != null && hint is! String) {
      return 'поле «hint» должно быть строкой';
    }

    return null;
  }

  /// Студент: login, name — непустые строки; group — строка (может быть
  /// пустой); password — опциональная строка (файлы нового формата
  /// без паролей корректны).
  static String? validateStudentJson(Map<String, dynamic> s) {
    final login = s['login'];
    if (login is! String || login.trim().isEmpty) {
      return 'отсутствует или пустое поле «login»';
    }

    final name = s['name'];
    if (name is! String || name.trim().isEmpty) {
      return 'отсутствует или пустое поле «name»';
    }

    final group = s['group'];
    if (group is! String) return 'поле «group» должно быть строкой';

    final password = s['password'];
    if (password != null && password is! String) {
      return 'поле «password» должно быть строкой';
    }

    return null;
  }
}
