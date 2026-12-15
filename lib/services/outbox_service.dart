import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'database_service.dart';
import 'yandex_disk_api.dart';

enum OutboxKind { enrolled, result }

class OutboxService {
  static final OutboxService instance = OutboxService._();
  OutboxService._();

  final _dbService = DatabaseService.instance;
  bool _processing = false;

  Future<int> enqueue(OutboxKind kind, Map<String, dynamic> payload) async {
    final db = await _dbService.database;
    final id = await db.insert('outbox', {
      'kind': kind.name,
      'payload': jsonEncode(payload),
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'attempts': 0,
      'next_retry_at': 0,
      'status': 'pending',
    });
    debugPrint('Outbox: enqueued ${kind.name} id=$id');
    return id;
  }

  Future<int> processPending(YandexDiskApi api) async {
    if (_processing) return 0;
    _processing = true;
    var sent = 0;
    try {
      final db = await _dbService.database;
      final now = DateTime.now().millisecondsSinceEpoch;

      final rows = await db.query(
        'outbox',
        where: "status = 'pending' AND next_retry_at <= ?",
        whereArgs: [now],
        orderBy: 'created_at ASC',
        limit: 50,
      );

      for (final row in rows) {
        final id = row['id'] as int;
        final kind = row['kind'] as String;
        final payload =
            jsonDecode(row['payload'] as String) as Map<String, dynamic>;

        try {
          switch (kind) {
            case 'enrolled':
              await _uploadEnrolled(api, payload);
              break;
            case 'result':
              await _uploadResult(api, payload);
              break;
            default:
              throw Exception('Unknown outbox kind: $kind');
          }
          await db.update(
            'outbox',
            {'status': 'sent'},
            where: 'id = ?',
            whereArgs: [id],
          );
          sent++;
          debugPrint('Outbox: sent id=$id kind=$kind');
        } catch (e) {
          final attempts = (row['attempts'] as int? ?? 0) + 1;
          final delaySec = min(pow(2, attempts - 1).toInt() * 60, 3600);
          final nextRetry = DateTime.now()
              .add(Duration(seconds: delaySec))
              .millisecondsSinceEpoch;
          await db.update(
            'outbox',
            {
              'attempts': attempts,
              'last_error': e.toString(),
              'next_retry_at': nextRetry,
              'status': attempts >= 10 ? 'failed' : 'pending',
            },
            where: 'id = ?',
            whereArgs: [id],
          );
          debugPrint('Outbox: send failed id=$id attempt=$attempts: $e');
        }
      }
    } finally {
      _processing = false;
    }
    return sent;
  }

  Future<void> _uploadEnrolled(
      YandexDiskApi api, Map<String, dynamic> payload) async {
    final studentId = payload['student_id'] as String;
    const path = '/students/enrolled.json';

    Map<String, dynamic> current = {'enrolled': <String>[]};
    final raw = await api.downloadText(path);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final parsed = jsonDecode(raw);
        if (parsed is Map<String, dynamic>) current = parsed;
      } catch (_) {}
    }
    final list = (current['enrolled'] as List? ?? const [])
        .map((e) => e.toString())
        .toList();
    if (!list.contains(studentId)) {
      list.add(studentId);
      current['enrolled'] = list;
      await api.uploadText(path, jsonEncode(current));
    }
  }

  Future<void> _uploadResult(
      YandexDiskApi api, Map<String, dynamic> payload) async {
    final result = payload['result'] as Map<String, dynamic>;
    final studentId = payload['student_id'] as String;
    final ticketId = payload['ticket_id'] as String;
    final dateIso = payload['date'] as String;

    final fileName = 'result_${studentId}_${ticketId}_'
        '${DateTime.parse(dateIso).millisecondsSinceEpoch}.json';
    final path = '/exam_results/$fileName';
    await api.uploadText(path, jsonEncode(result));
  }

  Future<int> pendingCount() async {
    final db = await _dbService.database;
    final rows = await db
        .rawQuery("SELECT COUNT(*) AS c FROM outbox WHERE status = 'pending'");
    return (rows.first['c'] as int?) ?? 0;
  }

  Future<void> retryFailed() async {
    final db = await _dbService.database;
    await db.update(
      'outbox',
      {'status': 'pending', 'attempts': 0, 'next_retry_at': 0},
      where: "status = 'failed'",
    );
  }
}
