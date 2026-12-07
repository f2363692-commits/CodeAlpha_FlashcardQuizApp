# 01 — تدقيق الامتثال لمتطلبات CodeAlpha الرسمية

## 1. مصفوفة الامتثال الرسمية (CA-01 .. CA-07)

| المعرف | المتطلب الرسمي | حالة التنفيذ | الدليل في الكود | التغطية بالاختبارات | الملاحظات / العيوب المرتبطة |
|---|---|---|---|---|---|
| **CA-01** | السؤال في الوجه الأمامي والإجابة في الوجه الخلفي | **مطابق** | `study_session_screen.dart` (الأسطر 360–425): يُعرض السؤال في البطاقة الأولى وتبقى بطاقة الإجابة مخفية حتى تفعيل `_answerVisible`. | `app_widget_test.dart` (الأسطر 40–66) | — |
| **CA-02** | توفير زر `Show Answer` لإظهار الإجابة | **مطابق** | `study_session_screen.dart` (الأسطر 397–402): `FilledButton.icon` بنص `l10n.showAnswer` يضبط `_answerVisible = true`. | `app_widget_test.dart` (الأسطر 60–62) | — |
| **CA-03** | التنقل بين البطاقات باستخدام `Next` و`Previous` | **مطابق مع ملاحظة RTL** | `study_session_screen.dart` (الأسطر 501–523): `_goToIndex(_currentIndex - 1)` و`_goToIndex(_currentIndex + 1)` مع تعطيل الحدود (`hasPrev`, `hasNext`). | `app_widget_test.dart` (الأسطر 55–73) | أيقونتا `Icons.chevron_left`/`right` لا تعكسان الاتجاه تلقائيًا في RTL (`DEF-010`). |
| **CA-04** | تمكين المستخدم من إضافة البطاقات وحفظها في SQLite | **مطابق** | `flashcard_form_screen.dart` (الأسطر 124–130) + `flashcard_repository.dart` (الأسطر 161–215) داخل معاملة Drift. | `repositories_and_backup_test.dart` + `app_widget_test.dart` (الأسطر 118–143) | — |
| **CA-05** | تمكين المستخدم من تعديل البطاقات دون فقدانها | **مطابق** | `flashcard_form_screen.dart` (الأسطر 115–122) + `flashcard_repository.dart` (الأسطر 217–288). | تحقُق جزئي (لا يوجد اختبار واجهة مستقل لتعديل البطاقة وحفظها عبر `StudySessionScreen`). | لا تُحفظ التعديلات قبل `Save` (`BR-02`)، و`Cancel` يتراجع بأمان (`BR-03`). |
| **CA-06** | تمكين المستخدم من حذف البطاقات بأمان وتأكيد | **مطابق مع ملاحظة** | `study_home_tab.dart` (الأسطر 434–457) و`study_session_screen.dart` (الأسطر 151–185) + `deleteFlashcard` في `flashcard_repository.dart`. | اختبار حذف بطاقة من `StudySessionScreen` غير مغطى في `app_widget_test.dart`. | حذف البطاقة لا ينظف ملفات الوسائط المرفقة (`DEF-008`). |
| **CA-07** | واجهة بسيطة ونظيفة وسهلة الاستخدام | **مطابق مع ملاحظات UX** | Material 3 (`app_theme.dart`)، تبويبات واضحة (`app.dart`)، وأزرار مباشرة في `study_home_tab.dart`. | `app_widget_test.dart` | مسح نص البحث برمجيًا لا يمسح حقل الإدخال (`DEF-009`). |

---

## 2. التحقق من قواعد العمل والسلوكيات الحرجة المرتبطة بـ CodeAlpha

| القاعدة / السلوك | النتيجة | الدليل التفصيلي |
|---|---|---|
| **منع السؤال والإجابة الفارغين بعد `trim` (`BR-01`)** | **ناجح** | تحقق مزدوج: في `TextFormField.validator` (`flashcard_form_screen.dart` أسطر 179–184، 197–202) وفي `FlashcardRepository` (`flashcard_repository.dart` أسطر 167–175) عبر `ValidationException`. مختبر في `repositories_and_backup_test.dart` و`app_widget_test.dart`. |
| **عدم إظهار الإجابة قبل الضغط على `Show Answer` (`BR-06`)** | **ناجح** | `_answerVisible` يبدأ بقيمة `false` في `_loadSession()` (سطر 86)، وتظهر الإجابة فقط في فرع `else` لـ `if (!_answerVisible)` (سطر 403). |
| **إخفاء الإجابة عند الانتقال لبطاقة أخرى (`BR-07`)** | **ناجح** | `_goToIndex` (سطر 98) يضبط `_answerVisible = false` عند كل انتقال. مختبر في `app_widget_test.dart` (السطر 68). |
| **تعطيل `Previous` في الأولى و`Next` في الأخيرة (`BR-08`)** | **ناجح** | `hasPrev = _currentIndex > 0` و`hasNext = _currentIndex < _cards.length - 1` (الأسطر 501–522)، تُمرر `null` إلى `onPressed` عند الحدود. مختبر في `app_widget_test.dart`. |
| **التعامل مع القائمة الفارغة (`FR-STUDY-05`)** | **ناجح** | `study_session_screen.dart` (الأسطر 268–319) و`study_home_tab.dart` (الأسطر 172–193) يعرضان واجهة حالة فارغة واضحة دون أزرار تنقل مكسورة. |
| **التعامل مع حذف البطاقة الحالية أثناء الدراسة (`FR-CARD-10`)** | **ناجح جزئيًا** | `study_session_screen.dart` (الأسطر 178–184) يزيل البطاقة ويضبط `_currentIndex = _cards.length - 1` عند الحذف من الأخيرة دون crash، لكن: (1) لا يوجد اختبار واجهة يغطي هذا المسار، و(2) إذا حُذفت آخر بطاقة متبقية في وضع `fsrsDue` بعد مراجعة بطاقات سابقة (`_reviewedCount > 0`) يظهر `emptyDueTitle` بدل شاشة إكمال الجلسة (`DEF-010`). |
| **الاحتفاظ بترتيب البطاقات أثناء التصفح** | **ناجح مع ملاحظة** | داخل `StudySessionScreen` يحتفظ `_cards` بترتيبه، لكن عند فتح بطاقة محددة من `StudyHomeTab` بعد تصفية أو بحث (`study_home_tab.dart` أسطر 204–213)، يتم تحميل جميع بطاقات المجموعة مع تجاهل `query` و`statusFilter` و`sortOrder` (`DEF-009`). |

---

## 3. الفصل بين متطلبات CodeAlpha والتوسعات الإضافية

- **نطاق CodeAlpha الأساسي:** مقتصر على `CA-01 .. CA-07` (`StudySessionScreen` الخطي + `FlashcardFormScreen` + `StudyHomeTab`).
- **التوسعات المعتمدة للمنتج:** المجموعات (`Decks`)، البحث والتصفية والترتيب، التكرار المتباعد (`FSRS-5`)، الإحصائيات (`fl_chart`)، الصور والصوت، النسخ الاحتياطي (`JSON/ZIP/Google Drive`)، والتدويل (`ar/en`). لم تُنسب هذه التوسعات إلى تكليف CodeAlpha في الوثائق أو التطبيق.
