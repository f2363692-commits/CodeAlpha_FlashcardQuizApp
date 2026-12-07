// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Flashcard Quiz';

  @override
  String get navStudy => 'Study';

  @override
  String get navDecks => 'Decks';

  @override
  String get navStats => 'Statistics';

  @override
  String get navSettings => 'Settings';

  @override
  String get studyAllCards => 'Study All Cards';

  @override
  String get studyDueCards => 'Review Due Cards';

  @override
  String dueCountLabel(int count) {
    return '$count due';
  }

  @override
  String cardsCountLabel(int count) {
    return '$count cards';
  }

  @override
  String get addCard => 'Add Card';

  @override
  String get editCard => 'Edit Card';

  @override
  String get deleteCard => 'Delete Card';

  @override
  String get deleteCardConfirm =>
      'Are you sure you want to delete this flashcard? This action will remove it from active study.';

  @override
  String get questionLabel => 'Question (Front)';

  @override
  String get answerLabel => 'Answer (Back)';

  @override
  String get questionHint => 'Enter the question or prompt...';

  @override
  String get answerHint => 'Enter the answer...';

  @override
  String get validationQuestionRequired => 'Question cannot be empty.';

  @override
  String get validationAnswerRequired => 'Answer cannot be empty.';

  @override
  String get save => 'Save';

  @override
  String get cancel => 'Cancel';

  @override
  String get delete => 'Delete';

  @override
  String get edit => 'Edit';

  @override
  String get confirm => 'Confirm';

  @override
  String get showAnswer => 'Show Answer';

  @override
  String get hideAnswer => 'Hide Answer';

  @override
  String get previous => 'Previous';

  @override
  String get next => 'Next';

  @override
  String get deckLabel => 'Deck';

  @override
  String get uncategorized => 'Uncategorized';

  @override
  String get allDecks => 'All Decks';

  @override
  String get addDeck => 'New Deck';

  @override
  String get editDeck => 'Edit Deck';

  @override
  String get deleteDeck => 'Delete Deck';

  @override
  String get deckNameLabel => 'Deck Name';

  @override
  String get deckDescriptionLabel => 'Description (Optional)';

  @override
  String get validationDeckNameRequired => 'Deck name cannot be empty.';

  @override
  String get deleteDeckConfirm =>
      'Delete this deck? Its cards will not be deleted — they will be moved to Uncategorized.';

  @override
  String get moveToDeck => 'Move to Deck';

  @override
  String get searchHint => 'Search questions and answers...';

  @override
  String get filterAll => 'All';

  @override
  String get filterNew => 'New';

  @override
  String get filterDue => 'Due';

  @override
  String get filterOverdue => 'Overdue';

  @override
  String get filterLearning => 'Learning';

  @override
  String get sortNewest => 'Newest';

  @override
  String get sortOldest => 'Oldest';

  @override
  String get sortUpdated => 'Recently Updated';

  @override
  String get sortDue => 'Due Date';

  @override
  String get sortAlphabetical => 'Alphabetical';

  @override
  String get emptyCardsTitle => 'No flashcards yet';

  @override
  String get emptyCardsSubtitle =>
      'Create your first flashcard to start studying.';

  @override
  String get emptySearchTitle => 'No matching cards';

  @override
  String get emptySearchSubtitle =>
      'Try another search query or clear filters.';

  @override
  String get emptyDueTitle => 'All caught up!';

  @override
  String get emptyDueSubtitle =>
      'No cards are due right now. You can still run a free study session.';

  @override
  String get emptyDecksTitle => 'No decks yet';

  @override
  String get emptyDecksSubtitle =>
      'Organize your flashcards into decks by topic or subject.';

  @override
  String get startLinearStudy => 'Linear Study';

  @override
  String get startFsrsReview => 'Spaced Review (FSRS)';

  @override
  String get ratingAgain => 'Again';

  @override
  String get ratingHard => 'Hard';

  @override
  String get ratingGood => 'Good';

  @override
  String get ratingEasy => 'Easy';

  @override
  String get sessionCompleteTitle => 'Session Complete';

  @override
  String sessionCompleteSubtitle(int count) {
    return 'You reviewed $count cards in this session.';
  }

  @override
  String get done => 'Done';

  @override
  String get statsOverview => 'Overview';

  @override
  String get statsTotalCards => 'Total Cards';

  @override
  String get statsTotalDecks => 'Decks';

  @override
  String get statsNewCards => 'New';

  @override
  String get statsDueToday => 'Due Today';

  @override
  String get statsOverdue => 'Overdue';

  @override
  String get statsReviewsToday => 'Reviews Today';

  @override
  String get statsReviewsWeek => 'Last 7 Days';

  @override
  String get statsActivityTitle => '14-Day Review Activity';

  @override
  String get statsRatingsTitle => 'Rating Distribution';

  @override
  String get statsNoReviews => 'No reviews recorded yet.';

  @override
  String get attachImage => 'Attach Image';

  @override
  String get attachAudio => 'Attach Audio';

  @override
  String get removeMedia => 'Remove';

  @override
  String get mediaPlay => 'Play Audio';

  @override
  String get mediaPause => 'Pause Audio';

  @override
  String get mediaMissing => 'Media file missing on device';

  @override
  String get mediaInvalidType => 'Unsupported file type.';

  @override
  String get mediaTooLarge => 'File exceeds maximum allowed size.';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get languageSystem => 'Follow System';

  @override
  String get languageArabic => 'العربية (Arabic)';

  @override
  String get languageEnglish => 'English';

  @override
  String get settingsTheme => 'Appearance';

  @override
  String get themeSystem => 'System Default';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get settingsFsrsTitle => 'Spaced Repetition (FSRS)';

  @override
  String get settingsDesiredRetention => 'Desired Retention';

  @override
  String get settingsMaxInterval => 'Maximum Interval (days)';

  @override
  String get settingsBackupTitle => 'Backup & Restore';

  @override
  String get exportJson => 'Export JSON Backup';

  @override
  String get exportZip => 'Export ZIP (with Media)';

  @override
  String get importBackup => 'Import Backup';

  @override
  String get importConflictTitle => 'Duplicate Cards Policy';

  @override
  String get importSkip => 'Skip Existing';

  @override
  String get importOverwrite => 'Overwrite Existing';

  @override
  String get importCopy => 'Import as New Copy';

  @override
  String get backupSuccess => 'Backup exported successfully.';

  @override
  String importSuccess(int cards, int decks) {
    return 'Imported $cards cards and $decks decks.';
  }

  @override
  String importError(String reason) {
    return 'Backup validation failed: $reason';
  }

  @override
  String get settingsSyncDiagnostics => 'Offline-First Sync Status';

  @override
  String syncPendingCount(int count) {
    return '$count pending operations in Outbox';
  }

  @override
  String get syncModeLocalNote =>
      'Running in Offline-First local mode. All edits are safely queued with UUIDs and revisions for future cloud sync.';

  @override
  String get syncStatusLocalOnly => 'Local Only';

  @override
  String get syncStatusPending => 'Pending Sync';

  @override
  String get syncStatusSynced => 'Synced';

  @override
  String get syncStatusConflict => 'Conflict';

  @override
  String get syncStatusFailed => 'Retry Needed';

  @override
  String get clearAllData => 'Reset All Local Data';

  @override
  String get clearAllDataConfirm =>
      'This will permanently delete all local cards, decks, review logs, and attached media files.';

  @override
  String get retry => 'Retry';

  @override
  String get errorGeneric => 'Something went wrong. Please try again.';

  @override
  String get googleDriveTitle => 'Google Account Backup (Google Drive)';

  @override
  String get googleSignIn => 'Sign in with Google';

  @override
  String get googleSignOut => 'Sign out';

  @override
  String get googleBackupNow => 'Back Up to Google Drive';

  @override
  String get googleRestoreFromDrive => 'Restore from Google Drive';

  @override
  String googleBackupSuccess(String fileName) {
    return 'Uploaded backup to Google Drive: $fileName';
  }

  @override
  String get googleNoBackups => 'No backups found in Google Drive yet.';

  @override
  String get googleSaveViaShareHint =>
      'Tip: You can also tap Export ZIP and choose Save to Drive, or Import Backup to pick a file directly from Google Drive on your phone.';

  @override
  String get statusScheduled => 'Scheduled';

  @override
  String get darkModeLabel => 'Dark Mode';

  @override
  String get darkModeSubtitle =>
      'Quick toggle between Dark and Light appearance';

  @override
  String get localStorageTitle => 'Local Storage & Diagnostics';

  @override
  String localRecordsSummary(int cards, int decks) {
    return '$cards active cards • $decks decks stored offline on device';
  }

  @override
  String get localOfflineOnlyNote =>
      'All cards, FSRS scheduling, media, and statistics are stored locally in SQLite without requiring an external server.';

  @override
  String get deckColorLabel => 'Deck Color';

  @override
  String get discardChangesTitle => 'Discard unsaved changes?';

  @override
  String get discardChangesBody =>
      'You have unsaved edits or attachments on this card.';

  @override
  String get discard => 'Discard';

  @override
  String unitMin(int value) {
    return '${value}m';
  }

  @override
  String unitHour(int value) {
    return '${value}h';
  }

  @override
  String unitDay(int value) {
    return '${value}d';
  }

  @override
  String unitMonth(int value) {
    return '${value}mo';
  }

  @override
  String unitYear(String value) {
    return '${value}y';
  }

  @override
  String get copyText => 'Copy';

  @override
  String get copiedLabel => 'Copied';

  @override
  String get shareCard => 'Share card';

  @override
  String get holdToDeleteHint => 'Hold to Delete';

  @override
  String get slideToConfirmLabel => 'Slide to confirm';

  @override
  String get confirmedLabel => 'Confirmed';

  @override
  String matchesCountLabel(int count) {
    return '$count matches';
  }
}
