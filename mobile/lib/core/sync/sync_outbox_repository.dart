import 'dart:convert';

import 'package:drift/drift.dart';

import '../database/app_database.dart';

class SyncOutboxRepository {
  const SyncOutboxRepository(this.database);

  final AppDatabase database;

  Future<void> enqueue({
    required String eventId,
    required String institutionId,
    required String aggregateType,
    required String aggregateId,
    required String operation,
    required Map<String, Object?> payload,
    required String idempotencyKey,
  }) async {
    await database.into(database.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            eventId: eventId,
            institutionId: institutionId,
            aggregateType: aggregateType,
            aggregateId: aggregateId,
            operation: operation,
            payloadJson: jsonEncode(payload),
            idempotencyKey: idempotencyKey,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> markAcknowledged(String eventId) async {
    await (database.update(database.syncOutbox)
          ..where((row) => row.eventId.equals(eventId)))
        .write(
      SyncOutboxCompanion(
        status: const Value('synced'),
        acknowledgedAt: Value(DateTime.now().toUtc()),
        lastErrorCode: const Value(null),
      ),
    );
  }

  Future<void> recordRetryableFailure(String eventId, String safeErrorCode) async {
    await (database.update(database.syncOutbox)
          ..where((row) => row.eventId.equals(eventId)))
        .write(
      SyncOutboxCompanion(lastErrorCode: Value(safeErrorCode)),
    );
    await database.customStatement(
      'UPDATE sync_outbox SET attempt_count = attempt_count + 1, status = ? WHERE event_id = ?',
      ['pending', eventId],
    );
  }
}
