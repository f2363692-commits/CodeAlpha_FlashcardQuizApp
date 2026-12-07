// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get appTitle => 'تطبيق البطاقات التعليمية';

  @override
  String get navStudy => 'الدراسة';

  @override
  String get navDecks => 'المجموعات';

  @override
  String get navStats => 'الإحصائيات';

  @override
  String get navSettings => 'الإعدادات';

  @override
  String get studyAllCards => 'دراسة جميع البطاقات';

  @override
  String get studyDueCards => 'مراجعة المستحقات';

  @override
  String dueCountLabel(int count) {
    return '$count مستحقة';
  }

  @override
  String cardsCountLabel(int count) {
    return '$count بطاقة';
  }

  @override
  String get addCard => 'إضافة بطاقة';

  @override
  String get editCard => 'تعديل البطاقة';

  @override
  String get deleteCard => 'حذف البطاقة';

  @override
  String get deleteCardConfirm =>
      'هل أنت متأكد من حذف هذه البطاقة؟ سيتم إزالتها من الدراسة النشطة.';

  @override
  String get questionLabel => 'السؤال (الوجه الأمامي)';

  @override
  String get answerLabel => 'الإجابة (الوجه الخلفي)';

  @override
  String get questionHint => 'أدخل نص السؤال...';

  @override
  String get answerHint => 'أدخل نص الإجابة...';

  @override
  String get validationQuestionRequired =>
      'حقل السؤال مطلوب ولا يمكن أن يكون فارغًا.';

  @override
  String get validationAnswerRequired =>
      'حقل الإجابة مطلوب ولا يمكن أن يكون فارغًا.';

  @override
  String get save => 'حفظ';

  @override
  String get cancel => 'إلغاء';

  @override
  String get delete => 'حذف';

  @override
  String get edit => 'تعديل';

  @override
  String get confirm => 'تأكيد';

  @override
  String get showAnswer => 'إظهار الإجابة';

  @override
  String get hideAnswer => 'إخفاء الإجابة';

  @override
  String get previous => 'السابق';

  @override
  String get next => 'التالي';

  @override
  String get deckLabel => 'المجموعة';

  @override
  String get uncategorized => 'غير مصنفة';

  @override
  String get allDecks => 'جميع المجموعات';

  @override
  String get addDeck => 'مجموعة جديدة';

  @override
  String get editDeck => 'تعديل المجموعة';

  @override
  String get deleteDeck => 'حذف المجموعة';

  @override
  String get deckNameLabel => 'اسم المجموعة';

  @override
  String get deckDescriptionLabel => 'الوصف (اختياري)';

  @override
  String get validationDeckNameRequired =>
      'اسم المجموعة مطلوب ولا يمكن أن يكون فارغًا.';

  @override
  String get deleteDeckConfirm =>
      'هل تريد حذف هذه المجموعة؟ لن تُحذف البطاقات، بل ستُنقل إلى غير مصنفة.';

  @override
  String get moveToDeck => 'نقل إلى مجموعة';

  @override
  String get searchHint => 'ابحث في الأسئلة والإجابات...';

  @override
  String get filterAll => 'الكل';

  @override
  String get filterNew => 'جديدة';

  @override
  String get filterDue => 'مستحقة';

  @override
  String get filterOverdue => 'متأخرة';

  @override
  String get filterLearning => 'قيد التعلم';

  @override
  String get sortNewest => 'الأحدث';

  @override
  String get sortOldest => 'الأقدم';

  @override
  String get sortUpdated => 'آخر تعديل';

  @override
  String get sortDue => 'تاريخ الاستحقاق';

  @override
  String get sortAlphabetical => 'أبجديًا';

  @override
  String get emptyCardsTitle => 'لا توجد بطاقات بعد';

  @override
  String get emptyCardsSubtitle =>
      'أنشئ بطاقتك الأولى للبدء في الدراسة والمراجعة.';

  @override
  String get emptySearchTitle => 'لا توجد نتائج مطابقة';

  @override
  String get emptySearchSubtitle => 'جرّب كلمة بحث أخرى أو امسح عوامل التصفية.';

  @override
  String get emptyDueTitle => 'أنهيت جميع المستحقات!';

  @override
  String get emptyDueSubtitle =>
      'لا توجد بطاقات مستحقة الآن، ويمكنك بدء دراسة حرة لجميع البطاقات.';

  @override
  String get emptyDecksTitle => 'لا توجد مجموعات بعد';

  @override
  String get emptyDecksSubtitle =>
      'نظّم بطاقاتك داخل مجموعات حسب المادة أو الموضوع.';

  @override
  String get startLinearStudy => 'دراسة خطية';

  @override
  String get startFsrsReview => 'مراجعة متباعدة (FSRS)';

  @override
  String get ratingAgain => 'مجددًا';

  @override
  String get ratingHard => 'صعب';

  @override
  String get ratingGood => 'جيد';

  @override
  String get ratingEasy => 'سهل';

  @override
  String get sessionCompleteTitle => 'اكتملت الجلسة';

  @override
  String sessionCompleteSubtitle(int count) {
    return 'تمت مراجعة $count بطاقة في هذه الجلسة.';
  }

  @override
  String get done => 'تم';

  @override
  String get statsOverview => 'نظرة عامة';

  @override
  String get statsTotalCards => 'إجمالي البطاقات';

  @override
  String get statsTotalDecks => 'المجموعات';

  @override
  String get statsNewCards => 'جديدة';

  @override
  String get statsDueToday => 'مستحقة اليوم';

  @override
  String get statsOverdue => 'متأخرة';

  @override
  String get statsReviewsToday => 'مراجعات اليوم';

  @override
  String get statsReviewsWeek => 'آخر 7 أيام';

  @override
  String get statsActivityTitle => 'نشاط المراجعة (آخر 14 يومًا)';

  @override
  String get statsRatingsTitle => 'توزيع التقييمات';

  @override
  String get statsNoReviews => 'لا توجد سجلات مراجعة بعد.';

  @override
  String get attachImage => 'إرفاق صورة';

  @override
  String get attachAudio => 'إرفاق ملف صوتي';

  @override
  String get removeMedia => 'إزالة';

  @override
  String get mediaPlay => 'تشغيل الصوت';

  @override
  String get mediaPause => 'إيقاف مؤقت';

  @override
  String get mediaMissing => 'ملف الوسائط غير موجود على الجهاز';

  @override
  String get mediaInvalidType => 'نوع الملف غير مدعوم.';

  @override
  String get mediaTooLarge => 'حجم الملف يتجاوز الحد المسموح.';

  @override
  String get settingsLanguage => 'اللغة';

  @override
  String get languageSystem => 'لغة النظام';

  @override
  String get languageArabic => 'العربية';

  @override
  String get languageEnglish => 'English (الإنجليزية)';

  @override
  String get settingsTheme => 'المظهر';

  @override
  String get themeSystem => 'اتباع النظام';

  @override
  String get themeLight => 'فاتح';

  @override
  String get themeDark => 'داكن';

  @override
  String get settingsFsrsTitle => 'التكرار المتباعد (FSRS)';

  @override
  String get settingsDesiredRetention => 'هدف الاحتفاظ بالذاكرة';

  @override
  String get settingsMaxInterval => 'الحد الأقصى للفاصل (أيام)';

  @override
  String get settingsBackupTitle => 'النسخ الاحتياطي والاستعادة';

  @override
  String get exportJson => 'تصدير نسخة JSON';

  @override
  String get exportZip => 'تصدير حزمة ZIP (مع الوسائط)';

  @override
  String get importBackup => 'استيراد نسخة احتياطية';

  @override
  String get importConflictTitle => 'سياسة البطاقات المكررة';

  @override
  String get importSkip => 'تخطي الموجود';

  @override
  String get importOverwrite => 'تحديث الموجود';

  @override
  String get importCopy => 'استيراد كنسخة جديدة';

  @override
  String get backupSuccess => 'تم تصدير النسخة الاحتياطية بنجاح.';

  @override
  String importSuccess(int cards, int decks) {
    return 'تم استيراد $cards بطاقة و$decks مجموعة.';
  }

  @override
  String importError(String reason) {
    return 'تعذر التحقق من النسخة الاحتياطية: $reason';
  }

  @override
  String get settingsSyncDiagnostics => 'حالة المزامنة (Offline-First)';

  @override
  String syncPendingCount(int count) {
    return '$count عملية بانتظار المزامنة في Outbox';
  }

  @override
  String get syncModeLocalNote =>
      'يعمل التطبيق محليًا بنهج Offline-First، وتُحفظ كل العمليات بمعرفات UUID وإصدارات للمزامنة السحابية لاحقًا.';

  @override
  String get syncStatusLocalOnly => 'محلي فقط';

  @override
  String get syncStatusPending => 'بانتظار المزامنة';

  @override
  String get syncStatusSynced => 'متزامن';

  @override
  String get syncStatusConflict => 'تعارض';

  @override
  String get syncStatusFailed => 'يحتاج إعادة محاولة';

  @override
  String get clearAllData => 'مسح جميع البيانات المحلية';

  @override
  String get clearAllDataConfirm =>
      'سيؤدي هذا إلى حذف جميع البطاقات والمجموعات وسجلات المراجعة والوسائط المحلية نهائيًا.';

  @override
  String get retry => 'إعادة المحاولة';

  @override
  String get errorGeneric => 'حدث خطأ غير متوقع. يرجى المحاولة مرة أخرى.';

  @override
  String get googleDriveTitle => 'النسخ الاحتياطي عبر حساب جوجل (Google Drive)';

  @override
  String get googleSignIn => 'تسجيل الدخول بحساب Google';

  @override
  String get googleSignOut => 'تسجيل الخروج';

  @override
  String get googleBackupNow => 'نسخ احتياطي الآن إلى Google Drive';

  @override
  String get googleRestoreFromDrive => 'استعادة من Google Drive';

  @override
  String googleBackupSuccess(String fileName) {
    return 'تم رفع النسخة إلى Google Drive: $fileName';
  }

  @override
  String get googleNoBackups => 'لا توجد نسخ احتياطية في Google Drive بعد.';

  @override
  String get googleSaveViaShareHint =>
      'ملاحظة: يمكنك أيضًا استخدام تصدير ZIP واختيار الحفظ في Drive، أو استيراد نسخة احتياطية لاختيار الملف من Google Drive على هاتفك مباشرة.';

  @override
  String get statusScheduled => 'مجدولة';

  @override
  String get darkModeLabel => 'الوضع الداكن';

  @override
  String get darkModeSubtitle => 'تبديل سريع بين المظهر الداكن والفاتح';

  @override
  String get localStorageTitle => 'التخزين المحلي والتشخيص';

  @override
  String localRecordsSummary(int cards, int decks) {
    return '$cards بطاقة نشطة • $decks مجموعة محفوظة محليًا على الجهاز';
  }

  @override
  String get localOfflineOnlyNote =>
      'تُحفظ جميع البطاقات وجدولة FSRS والوسائط والإحصائيات محليًا في SQLite دون الحاجة إلى خادم خارجي.';

  @override
  String get deckColorLabel => 'لون المجموعة';

  @override
  String get discardChangesTitle => 'تجاهل التغييرات غير المحفوظة؟';

  @override
  String get discardChangesBody =>
      'لديك تعديلات أو مرفقات لم تُحفظ في هذه البطاقة.';

  @override
  String get discard => 'تجاهل';

  @override
  String unitMin(int value) {
    return '$value د';
  }

  @override
  String unitHour(int value) {
    return '$value س';
  }

  @override
  String unitDay(int value) {
    return '$value ي';
  }

  @override
  String unitMonth(int value) {
    return '$value ش';
  }

  @override
  String unitYear(String value) {
    return '$value سنة';
  }

  @override
  String get copyText => 'نسخ';

  @override
  String get copiedLabel => 'تم النسخ';

  @override
  String get shareCard => 'مشاركة البطاقة';

  @override
  String get holdToDeleteHint => 'اضغط مطولًا للحذف';

  @override
  String get slideToConfirmLabel => 'اسحب للتأكيد';

  @override
  String get confirmedLabel => 'تم التأكيد';

  @override
  String matchesCountLabel(int count) {
    return '$count نتيجة';
  }
}
