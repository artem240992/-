# Архитектура приложения

## Слои
┌────────────────────────────────────────────────────────┐
│ UI (screens/) │
│ AuthScreen, EnrollScreen, StudentHome, TeacherHome, │
│ ExamScreen, ResultScreen, SettingsScreen, AboutScreen │
└────────────────────────────────────────────────────────┘
│
▼
┌────────────────────────────────────────────────────────┐
│ AppStorage (storage.dart) │
│ Кэши, currentUser, сессия, коды доступа, импорт JSON │
└────────────────────────────────────────────────────────┘
│
▼
┌────────────────────────────────────────────────────────┐
│ Repositories / Services │
│ │
│ StudentRepository → DatabaseService (SQLite) │
│ EnrollmentService → YandexDiskApi + OutboxService │
│ PublicSyncService → YandexDiskApi + DatabaseService │
│ EnrollRateLimiter → SharedPreferences │
│ TokenStorage → flutter_secure_storage │
└────────────────────────────────────────────────────────┘
│
▼
┌────────────────────────────────────────────────────────┐
│ External / Storage │
│ │
│ SQLite (exam_app.db, версия 8) │
│ SharedPreferences (сессия, коды доступа) │
│ flutter_secure_storage (OAuth-токен Яндекса) │
│ Яндекс.Диск (публичная папка, обмен JSON) │
└────────────────────────────────────────────────────────┘

## Потоки данных

### Синхронизация с Диском
TeacherHome / StudentHome
└─ PublicSyncService.syncFromPublicUrl()
├─ walk() — обход папки (до 5 уровней вложенности)
├─ downloadFile() — скачивание с обработкой ошибок
├─ парсинг:
│ • tickets.json → Ticket
│ • students.json → Student (+ enroll_token_hash)
│ • lessons*.json → Lesson
│ • enrolled.json → AppStorage.applySyncStudents()
│ • result.json → ExamResult
├─ DatabaseService.saveTicket / upsertStudents / saveLesson
└─ AppStorage.applySync

### Зачисление студента

EnrollScreen
└─ EnrollmentService.resolveToken(token)
├─ EnrollRateLimiter.isAllowed() ? — 5 попыток/мин
├─ _loadRoster() — students.json с Диска
├─ sha256(token) == enroll_token_hash ?
├─ проверка срока (enroll_expires_at)
├─ проверка revoke (enroll_revoked)
├─ repo.isEnrolled(id) ?
└─ completeEnrollment()
├─ repo.createStudent() → PBKDF2(пароль) → SQLite
└─ OutboxService.enqueue(enrolled) → /students/enrolled.json

### Прохождение экзамена
StudentHome → _startExam()
├─ проверка: уже сдан → отказ
├─ проверка: пересдача разрешена?
├─ ticket.shuffled() — перемешивание вопросов и вариантов
└─ ExamScreen:
├─ таймер 30 сек/вопрос
├─ finish() → ExamResult
└─ AppStorage.addResult()
├─ SQLite saveResult
└─ OutboxService.enqueue(result) → /exam_results/result*.json

### Offline-first (OutboxService)
SQLite table: outbox
id, kind ('enrolled'|'result'), payload (JSON),
created_at, attempts, next_retry_at, last_error, status

- `enqueue()` при отсутствии сети или сразу.
- `processPending()` — раз в 5 минут и при старте приложения (`main.dart`).
- Backoff: `min(2^(attempts-1) * 60, 3600)` секунд.
- После 10 попыток — `status = 'failed'` (ручной `retryFailed()`).

## Схема БД
students
id TEXT PK, name, "group", login, role,
password_hash, is_pro, allowed_groups,
enrolled, enroll_token_hash, enroll_expires_at,
enroll_revoked

tickets
id TEXT PK, title, questions_json, allowed_groups

results
id TEXT PK, student_id, ticket_id,
score, total, percent, passed, date, answers_json,
is_retake_allowed, ticket_title

lessons
id TEXT PK, "group", subject, lesson_type, pair_count,
teacher, lesson_date, notes, created_at

attendance_records
id INTEGER PK AUTOINCREMENT, lesson_id, student_id,
student_name, status, grade, note

outbox
id INTEGER PK AUTOINCREMENT, kind, payload,
created_at, attempts, next_retry_at, last_error, status

## Схема обмена
/exam_data/ (или /students/, /tickets/, /exam_results/ — оба пути поддерживаются)
├── students/students.json (1С → app)
├── students/enrolled.json (app → 1С)
├── tickets/.json (1С → app)
├── lessons_.json (app → 1С, опционально)
└── exam_results/result_*.json (app → 1С)

Приложение поддерживает **оба** пути (`/students/...` и `/exam_data/...`),
если 1С ещё не переключилась на новую схему.
