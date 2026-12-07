import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../database/app_database.dart';

/// Shared transaction helper that persists Offline-First outbox events
/// atomically alongside local mutations (FR-SYNC-02, BR-10).
Future<void> enqueueOutboxEvent(
  AppDatabase db, {
  required Uuid uuid,
  required String entityType,
  required String entityId,
  required String operation,
  required Map<String, Object?> payload,
  required int nowMs,
}) async {
  await db.into(db.syncOutbox).insert(
        SyncOutboxCompanion.insert(
          id: uuid.v4(),
          entityType: entityType,
          entityId: entityId,
          operation: operation,
          payloadJson: jsonEncode(payload),
          idempotencyKey: uuid.v4(),
          createdAt: nowMs,
        ),
      );
}
