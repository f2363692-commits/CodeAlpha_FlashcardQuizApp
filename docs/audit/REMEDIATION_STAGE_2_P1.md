# تقرير تنفيذ المرحلة 2 — إغلاق عيوب P1 (`DEF-002` إلى `DEF-006`)

**التاريخ:** 2026-12-06  
**الحالة:** **ناجح ومعتمد للانتقال إلى المرحلة 3 (P2)**

---

## 1. العيوب التي أُصلحت

1. **`DEF-002` (P1):** فساد حالة FSRS عند إعادة إدراج بطاقة `Again` في جلسة المراجعة نفسها.
2. **`DEF-003` (P1):** غياب معالجة مراجعة اليوم نفسه (`elapsedDays < 1.0`) لحالة `Review` في `Fsrs5Engine` وعدم التحقق من طول مصفوفة المعاملات (`w.length >= 19`). *(تُبقى ملاحظة التحقق المتقاطع الخارجي مع مكتبة `fsrs` الرسمية معلقة حتى يتاح الوصول إلى `pub.dev`).*
3. **`DEF-004` (P1):** عدم التحقق من بصمة `checksum_sha256` عند استيراد وسائط ZIP، وتسريب ملفات يتيمة عند `skip`، وتكرار صفوف `card_media` عند `overwrite`، وربط البطاقات بمجموعات محذوفة عند `skip`.
4. **`DEF-005` (P1):** عدم تفاعل `FlashcardRepository.watchFlashcards` مع تحديثات `decks` و`fsrs_states` و`card_media`، وثبات `DateTime.now()` وقت الاشتراك في `DeckRepository.watchDecks`.
5. **`DEF-006` (P1):** إزالة `android:usesCleartextTraffic="true"` من `AndroidManifest.xml`.

---

## 2. الملفات التي تغيرت

1. `mobile/lib/features/flashcards/domain/flashcard_item.dart` — إضافة `FlashcardItem.copyWith`.
2. `mobile/lib/features/study/presentation/study_session_screen.dart` — استقبال `FsrsReviewOutcome` في `_rateCard` وتحديث `fsrsState` قبل إعادة إدراج البطاقة عند `Again`.
3. `mobile/lib/features/spaced_repetition/domain/fsrs5_engine.dart` — التحقق من `w.length >= 19` ومعالجة `isSameDay` (`elapsedDays < 1.0`) داخل فرع `Review` عبر `_shortTermStability`.
4. `mobile/lib/features/media/data/media_storage_service.dart` — استخراج دالة `MediaStorageService.validateBytes` للتحقق المسبق في الذاكرة قبل كتابة أي ملف على القرص.
5. `mobile/lib/features/backup/data/backup_service.dart` — التحقق من SHA-256 والملفات في الذاكرة أولًا، وكتابة الوسائط للبطاقات المقبولة فقط، وتنظيف الوسائط القديمة عند `overwrite`، ومعالجة المجموعات المحذوفة عند `skip`.
6. `mobile/lib/features/flashcards/data/flashcard_repository.dart` — تفعيل مراقبة الجداول الأربعة (`flashcards`, `decks`, `fsrs_states`, `card_media`) في `watchFlashcards`.
7. `mobile/lib/features/decks/data/deck_repository.dart` — إعادة احتساب `nowMs` ديناميكيًا عند كل بث في `watchDecks`.
8. `mobile/android/app/src/main/AndroidManifest.xml` — إزالة `android:usesCleartextTraffic="true"`.
9. `mobile/test/unit/fsrs5_engine_test.dart`, `mobile/test/unit/repositories_and_backup_test.dart`, `mobile/test/widget/app_widget_test.dart` — إضافة اختبارات انحدار مخصصة لجميع عيوب `DEF-002..005`.

---

## 3. ملخص الأسباب الجذرية والحلول

- **`DEF-002`:** كانت `_rateCard` تتجاهل `FsrsReviewOutcome` العائد من `recordReview` وتعيد إدراج الكائن القديم، فاستُبدل ذلك بتحديث `card.copyWith(fsrsState: outcome.nextState)`.
- **`DEF-003`:** كان فرع `Review` يحسب `_recallStability` بـ `R ≈ 1.0` عند `elapsedDays < 1.0` فينتج نموًا صفريًا؛ أُضيفت معالجة `isSameDay` باستخدام `_shortTermStability` (`w[17], w[18]`).
- **`DEF-004`:** كانت الملفات تُنسخ للقرص قبل فحص إستراتيجية `skip` ودون مطابقة SHA-256 ودون تنظيف مرفقات `overwrite` القديمة؛ أُعيد تنظيم المسار ليتم التحقق المسبق بالذاكرة ثم نسخ الملفات فقط للبطاقات المقبولة مع حذف المرفقات المستبدلة بعد نجاح المعاملة.
- **`DEF-005`:** كانت `watchFlashcards` تشترك في جدول `flashcards` وحده؛ تم توسيع `readsFrom` في Drift لتشمل الجداول المرتبطة كافة.
- **`DEF-006`:** بقايا إعداد تطوير HTTP محلي تم حذفها لاستعادة سياسة النقل الآمن.

---

## 4. الاختبارات التي نُفذت ونتائجها

- `flutter analyze` -> `No issues found! (ran in 5.5s)`
- `flutter test --reporter expanded` -> **19 / 19 اختبار ناجح** (15 اختبارًا سابقًا + 4 اختبارات انحدار جديدة لعيوب `DEF-002..005`).
- `flutter build apk --debug` -> **نجح (Exit 0):** `√ Built build\app\outputs\flutter-apk\app-debug.apk` خلال `32.9s` بعد إزالة `usesCleartextTraffic`.

---

## 5. العيوب المتبقية

- **P0:** `0`
- **P1:** `0` *(مع ملاحظة تقييد التحقق المتقاطع لـ FSRS-5 بمكتبة خارجية لحين توفر الوصول إلى `pub.dev`).*
- **P2:** `8` (`DEF-007` .. `DEF-014`)
- **P3:** `4` (`DEF-015` .. `DEF-018`)

---

## 6. قرار الجاهزية للمرحلة التالية

**تم إغلاق جميع عيوب `P0` و`P1` بنجاح واجتياز 19/19 اختبارًا. المشروع جاهز لاعتماد والانتقال إلى المرحلة 3 (`P2`: `DEF-007` .. `DEF-014`).**
