# 02 — نموذج البيانات (ERD) ومخطط SQLite/Drift وعقود المزامنة

## 1. مخطط العلاقات (ERD — Local Offline-First & Sync-Ready)

```mermaid
erDiagram
    DECKS ||--o{ FLASHCARDS : "contains (nullable ON DELETE SET NULL)"
    FLASHCARDS ||--o{ CARD_MEDIA : "has attachments"
    FLASHCARDS ||--|| FSRS_STATES : "has scheduling state"
    FLASHCARDS ||--o{ REVIEW_LOGS : "records history"
    DECKS ||--o{ STUDY_SESSIONS : "scoped to (nullable)"
    STUDY_SESSIONS ||--o{ REVIEW_LOGS : "groups (nullable)"

    DECKS {
        text id PK "UUID v4"
        text user_id "nullable until auth"
        text name
        text description
        integer color_value
        integer created_at "UTC epoch ms"
        integer updated_at "UTC epoch ms"
        integer revision "int >= 1"
        integer deleted_at "nullable tombstone"
        text sync_status "local_only|pending|synced|conflict|failed"
        text conflict_payload "nullable JSON"
    }

    FLASHCARDS {
        text id PK "UUID v4"
        text deck_id FK "nullable -> decks.id"
        text user_id "nullable until auth"
        text question
        text answer
        integer created_at "UTC epoch ms"
        integer updated_at "UTC epoch ms"
        integer revision "int >= 1"
        integer deleted_at "nullable tombstone"
        text sync_status
        text conflict_payload "nullable JSON"
    }

    CARD_MEDIA {
        text id PK "UUID v4"
        text card_id FK "-> flashcards.id"
        text media_type "image|audio"
        text local_path
        text original_name
        text remote_key "nullable"
        text mime_type
        integer size_bytes
        text checksum_sha256 "nullable"
        text upload_status "local_only|pending_upload|uploaded|failed"
        integer created_at
        integer deleted_at "nullable tombstone"
    }

    FSRS_STATES {
        text card_id PK,FK "-> flashcards.id"
        integer state "0:New, 1:Learning, 2:Review, 3:Relearning"
        real difficulty
        real stability
        integer reps
        integer lapses
        integer step "learning step index"
        integer due_at "UTC epoch ms"
        integer last_review_at "nullable UTC epoch ms"
        text algorithm_version "fsrs-5"
        text parameters_version "default-w19-v5"
        integer updated_at
        integer revision
    }

    REVIEW_LOGS {
        text id PK "UUID v4"
        text card_id FK "-> flashcards.id"
        text session_id FK "nullable -> study_sessions.id"
        text user_id "nullable"
        integer rating "1:Again, 2:Hard, 3:Good, 4:Easy"
        integer state_before
        integer state_after
        integer reviewed_at "UTC epoch ms"
        real elapsed_days
        real scheduled_days
        real stability_after
        real difficulty_after
        text algorithm_version
        text parameters_version
        integer created_at
    }

    STUDY_SESSIONS {
        text id PK "UUID v4"
        text deck_id FK "nullable -> decks.id"
        text mode "linear|fsrs_due"
        integer started_at
        integer ended_at "nullable"
        integer cards_reviewed
        integer correct_count
    }

    USER_PREFERENCES {
        text key PK
        text value
        integer updated_at
    }

    SYNC_OUTBOX {
        text id PK "UUID v4"
        text entity_type "deck|flashcard|card_media|review_log|fsrs_state"
        text entity_id
        text operation "upsert|delete|append"
        text payload_json
        text idempotency_key "UUID v4"
        integer attempt_count
        integer next_retry_at "nullable"
        text last_error "nullable"
        text status "pending|in_flight|failed|done"
        integer created_at
    }

    SYNC_CURSORS {
        text stream_name PK "main|media"
        text cursor_token
        integer updated_at
    }

    BACKUP_RECORDS {
        text id PK "UUID v4"
        text backup_type "export_json|export_zip|import"
        text file_name
        text schema_version
        integer card_count
        integer deck_count
        integer media_count
        integer created_at
    }
```

---

## 2. القواعد الهيكلية والترقية في قاعدة البيانات المحلية (SQLite + Drift v2)

1. **إصدار المخطط (`schemaVersion = 2`) والترقية (`onUpgrade`):** تتضمّن `AppDatabase` مسار ترقية صريحًا من الإصدار `1` إلى `2` يضمن وجود عمود `decks.conflict_payload` والفهارس الأساسية عند تحديث تثبيتات سابقة.
2. **التخزين بالتوقيت العالمي (UTC Epoch Milliseconds):** جميع الطوابع الزمنية تُخزن كـ `INTEGER` بالميلي ثانية UTC، وتُعرض بالتوقيت المحلي للمستخدم.
3. **معرّفات UUID v4 من العميل:** جميع الجداول الأساسية تستخدم `TEXT` UUID v4 مولدًا محليًا، مما يسمح بالإنشاء دون اتصال (FR-SYNC-04).
4. **سياسة حذف المجموعة (`BR-05`) والبطاقة (`DEF-008`):** جدول `flashcards.deck_id` يقبل `NULL`؛ وعند حذف بطاقة تُعلّم مرفقاتها في `card_media` كمحذوفة وتُمسح ملفاتها المحلية من `media/` بعد نجاح المعاملة.
5. **سجلات المراجعة Append-Only (`FR-FSRS-03`):** صفوف `review_logs` لا تُحدّث ولا تُستبدل بعد إنشائها.
6. **المعاملات الذرية (`NFR-04`):** أي إنشاء/تعديل/حذف لبطاقة أو مجموعة أو جلسة مراجعة يكتب السجل الأساسي داخل `transaction` واحدة في Drift.
7. **الفهارس الأساسية (`NFR-02`):**
   - `idx_flashcards_deck_deleted (deck_id, deleted_at)`
   - `idx_flashcards_updated (updated_at)`
   - `idx_fsrs_due (due_at, state)`
   - `idx_review_logs_card_reviewed (card_id, reviewed_at)`
   - `idx_outbox_status_retry (status, next_retry_at, created_at)`

---

## 3. صيغة النسخ الاحتياطي المعتمدة (`schema_version = "1.0.0"`)

```json
{
  "schema_version": "1.0.0",
  "exported_at": "2026-12-06T00:00:00.000Z",
  "app_version": "1.0.0+1",
  "algorithm_version": "fsrs-5",
  "decks": [],
  "flashcards": [],
  "fsrs_states": [],
  "review_logs": [],
  "card_media": [
    {
      "id": "...",
      "card_id": "...",
      "media_type": "image",
      "archive_path": "media/images/abc.jpg",
      "original_name": "diagram.jpg",
      "mime_type": "image/jpeg",
      "size_bytes": 124500,
      "checksum_sha256": "..."
    }
  ]
}
```
- **التحقق الأمني عند الاستيراد (`FR-BACKUP-02,05`, `DEF-004`, `DEF-007`):**
  - رفض أي `archive_path` يحتوي على `..` أو مسار مطلق (Path Traversal guard).
  - التحقق من `schema_version` وبنية الحقول المطلوبة (`question.trim().isNotEmpty`, `answer.trim().isNotEmpty`) ومن MIME والحجم وتواقيع **Magic Bytes** و**checksum SHA-256** لكل مرفق قبل لمس قاعدة البيانات أو حفظ أي ملف على القرص.
  - تنفيذ الاستيراد داخل معاملة Drift واحدة (Rollback كامل عند أي خطأ)، وعدم كتابة وسائط يتيمة عند اختيار `skip`، واستبدال المرفقات القديمة عند `overwrite`.

---

## 4. النسخ الاحتياطي السحابي عبر Google Drive (معمارية Flutter-Only المعتمدة)

> تم استبعاد Laravel وFirebase نهائيًا من الإصدار الحالي؛ ويعمل التطبيق بنظام 100% محلي مع مزامنة نسخ احتياطية اختيارية مباشرة إلى مجلد `appDataFolder` في Google Drive الخاص بالمستخدم عبر OAuth 2.0 (`google_sign_in` + `googleapis`).

- `GoogleDriveBackupService`:
  - `restoreSignInSilently()` / `signIn()` / `signOut()` عبر نطاق `DriveApi.driveAppdataScope`.
  - `uploadBackup()` يصدّر أرشيف `.zip` كامل (متضمنًا `data.json` و`manifest.json` والوسائط) ويرفعه إلى `appDataFolder`.
  - `listBackups()` و`restoreBackup(fileId, strategy)` لتحميل النسخة واستعادتها بنفس مسار التحقق الذري (SHA-256 + Magic Bytes + Transaction).
