import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/core/database/app_database.dart';

void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.forTesting();
  });

  tearDown(() async {
    await database.close();
  });

  test('outbox stores a durable pending event', () async {
    await database.into(database.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            eventId: 'event-1',
            institutionId: 'institution-1',
            aggregateType: 'student',
            aggregateId: 'student-1',
            operation: 'upsert',
            payloadJson: '{"name":"Synthetic Student"}',
            idempotencyKey: 'idempotency-1',
          ),
        );

    final event = await database.select(database.syncOutbox).getSingle();
    expect(event.status, 'pending');
    expect(event.attemptCount, 0);
    expect(event.idempotencyKey, 'idempotency-1');
  });

  test('duplicate idempotency keys are rejected by SQLite uniqueness', () async {
    Future<int> insert(String eventId) {
      return database.into(database.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              eventId: eventId,
              institutionId: 'institution-1',
              aggregateType: 'fee_payment',
              aggregateId: 'payment-1',
              operation: 'insert',
              payloadJson: '{}',
              idempotencyKey: 'same-key',
            ),
          );
    }

    await insert('event-1');
    await expectLater(insert('event-2'), throwsA(anything));
  });
}
