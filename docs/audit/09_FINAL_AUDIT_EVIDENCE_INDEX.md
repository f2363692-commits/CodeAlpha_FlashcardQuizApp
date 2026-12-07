# 09 — فهرس الأدلة النهائي للتدقيق (Audit Evidence Index)

## 1. أدلة الملفات ومواضع العيوب

| الدليل / الملف | المواضع المفحوصة | ما يثبته |
|---|---|---|
| `mobile/lib/features/backup/data/backup_service.dart` | الأسطر `78–103`, `289–296`, `361–379`, `392–406`, `433–435`, `487–502`, `558–562` | `DEF-001` (ازدواج `data.json` وتسريب `_local_path`)، و`DEF-004` (غياب مطابقة SHA-256، تسريب ملفات `skip`، تكرار وسائط `overwrite`، وتخطي مجموعة محذوفة). |
| `mobile/lib/features/study/presentation/study_session_screen.dart` | الأسطر `56–62`, `64–91`, `102–129`, `178–194`, `327`, `501–523` | `DEF-002` (إعادة إدراج بطاقة `Again` بحالة `fsrsState` قديمة)، و`DEF-010` (إغلاق الجلسة، وحدات الزمن، وأسهم RTL). |
| `mobile/lib/features/spaced_repetition/domain/fsrs5_engine.dart` | الأسطر `14–15`, `63–69`, `126–141`, `180–220`, `250–310` | `DEF-003` (عدم تطبيق `_shortTermStability` في حالة `Review` عند `elapsedDays < 1.0`، وعدم فحص طول `weights`). |
| `mobile/lib/features/flashcards/data/flashcard_repository.dart` | الأسطر `29–31`, `270–298` | `DEF-005` (`watchFlashcards` يراقب `flashcards` فقط)، و`DEF-008` (`deleteFlashcard` لا يحذف ملفات الوسائط). |
| `mobile/lib/features/decks/data/deck_repository.dart` | السطر `40`، والأسطر `146–205` | `DEF-005` (`DateTime.now()` ثابت وقت الاشتراك)، وتأكيد تنفيذ `BR-05` بنقل البطاقات إلى `deckId = null` عند حذف المجموعة. |
| `mobile/android/app/src/main/AndroidManifest.xml` | السطر `4` و`6` | `DEF-006` (`android:usesCleartextTraffic="true"`)، و`DEF-015` (`android:label="flashcard_quiz_app"`). |
| `mobile/lib/features/media/data/media_storage_service.dart` | الأسطر `41–56`, `69–87`, `117–130` | تطبيق حدود 5MB / 15MB، و`DEF-007` (التحقق من الامتداد دون Magic Bytes). |
| `mobile/lib/features/flashcards/presentation/flashcard_form_screen.dart` | الأسطر `141–203` | تطبيق `BR-01/02/03`، و`DEF-008` (غياب `PopScope` لتنظيف المرفقات المؤقتة عند زر الرجوع). |
| `mobile/lib/features/flashcards/presentation/study_home_tab.dart` | الأسطر `26`, `124–138`, `178–213`, `397–402` | `DEF-009` (`TextField` بلا controller، تجاهل الفلتر عند دراسة بطاقة، وتسمية `All`). |
| `mobile/lib/core/database/tables.dart` و`app_database.dart` | `tables.dart` كاملًا؛ `app_database.dart` الأسطر `23–54` | تفعيل `PRAGMA foreign_keys = ON` والفهارس الخمسة، و`DEF-011` (غياب `onUpgrade`، عدم استخدام `user_preferences`، ونمو `sync_outbox`). |
| `mobile/lib/features/statistics/presentation/statistics_tab.dart` | الأسطر `206–220` | `DEF-012` (عشرية تدريج محور Y عند فراغ البيانات). |
| `mobile/lib/features/media/presentation/card_media_widgets.dart` | الأسطر `25`, `117–133` | `DEF-012` (`existsSync()` في `build()` وعدم مراقبة `onPlayerComplete`). |
| `mobile/lib/features/sync/data/sync_diagnostics_repository.dart` | الأسطر `58–71` | `DEF-013` (بقاء `backups/` و`SharedPreferences` بعد `clearAllLocalData`). |
| `mobile/android/gradle.properties` و`app/build.gradle.kts` | `gradle.properties` السطر `3`؛ `build.gradle.kts` السطر `27` و`37` | تأكيد `minSdk = 24`، و`DEF-015`/`DEF-016`. |
| `mobile/lib/core/errors/app_exceptions.dart` و`settings_tab.dart` | `app_exceptions.dart` السطر `30`؛ `settings_tab.dart` أسطر `370–397` | `DEF-017` (`AuthException` ميت، ونصوص Outbox سحابية). |
| `docs/01_DECISION_LOG...md` و`docs/02_ERD_AND_DATA_MODEL.md` | `01` أسطر `15–25`؛ `02` أسطر `14–25`, `189–204` | `DEF-014` (عدم تحديث الوثائق بعد استبعاد Laravel وتعارض `manifest.json`). |

---

## 2. أدلة الأوامر والاختبارات المنفذة أثناء التدقيق

- `flutter pub get --offline` -> Exit Code `0` (`E:\.pub-cache`).
- `dart run build_runner build --delete-conflicting-outputs` -> Exit Code `0` (`Built with build_runner in 37s; wrote 71 outputs`).
- `flutter gen-l10n` -> Exit Code `0`.
- `flutter analyze` -> Exit Code `0` (`No issues found! (ran in 6.0s)`).
- `flutter test --reporter expanded` (مع `NO_PROXY=127.0.0.1,localhost`) -> Exit Code `0` (`15 / 15 All tests passed!`).
- `dart run .../scratch/fsrs_verify.dart` -> تحقق عددي يثبت تطابق الصيغ الأساسية وتباين حالة `Review` في اليوم نفسه (`15.69105` مقابل `22.08941`).
- `flutter build apk --debug` -> Exit Code `0` (`√ Built build\app\outputs\flutter-apk\app-debug.apk` in `76.0s`).
- `adb devices -l` -> `R5CWC4KJJ2F device product:e3qxxx model:SM_S928B device:e3q`.
- `adb -s R5CWC4KJJ2F shell dumpsys package com.flashcardquiz.flashcard_quiz_app` -> `versionCode=1 minSdk=24 targetSdk=36`.
- `adb -s R5CWC4KJJ2F shell pidof com.flashcardquiz.flashcard_quiz_app` -> `1867`.
- `adb -s R5CWC4KJJ2F shell run-as com.flashcardquiz.flashcard_quiz_app ls -la app_flutter` -> `flashcard_quiz_app.sqlite` (`114688` bytes, `-rw-------`).
