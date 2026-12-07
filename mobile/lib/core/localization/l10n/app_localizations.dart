import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Flashcard Quiz'**
  String get appTitle;

  /// No description provided for @navStudy.
  ///
  /// In en, this message translates to:
  /// **'Study'**
  String get navStudy;

  /// No description provided for @navDecks.
  ///
  /// In en, this message translates to:
  /// **'Decks'**
  String get navDecks;

  /// No description provided for @navStats.
  ///
  /// In en, this message translates to:
  /// **'Statistics'**
  String get navStats;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @studyAllCards.
  ///
  /// In en, this message translates to:
  /// **'Study All Cards'**
  String get studyAllCards;

  /// No description provided for @studyDueCards.
  ///
  /// In en, this message translates to:
  /// **'Review Due Cards'**
  String get studyDueCards;

  /// No description provided for @dueCountLabel.
  ///
  /// In en, this message translates to:
  /// **'{count} due'**
  String dueCountLabel(int count);

  /// No description provided for @cardsCountLabel.
  ///
  /// In en, this message translates to:
  /// **'{count} cards'**
  String cardsCountLabel(int count);

  /// No description provided for @addCard.
  ///
  /// In en, this message translates to:
  /// **'Add Card'**
  String get addCard;

  /// No description provided for @editCard.
  ///
  /// In en, this message translates to:
  /// **'Edit Card'**
  String get editCard;

  /// No description provided for @deleteCard.
  ///
  /// In en, this message translates to:
  /// **'Delete Card'**
  String get deleteCard;

  /// No description provided for @deleteCardConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete this flashcard? This action will remove it from active study.'**
  String get deleteCardConfirm;

  /// No description provided for @questionLabel.
  ///
  /// In en, this message translates to:
  /// **'Question (Front)'**
  String get questionLabel;

  /// No description provided for @answerLabel.
  ///
  /// In en, this message translates to:
  /// **'Answer (Back)'**
  String get answerLabel;

  /// No description provided for @questionHint.
  ///
  /// In en, this message translates to:
  /// **'Enter the question or prompt...'**
  String get questionHint;

  /// No description provided for @answerHint.
  ///
  /// In en, this message translates to:
  /// **'Enter the answer...'**
  String get answerHint;

  /// No description provided for @validationQuestionRequired.
  ///
  /// In en, this message translates to:
  /// **'Question cannot be empty.'**
  String get validationQuestionRequired;

  /// No description provided for @validationAnswerRequired.
  ///
  /// In en, this message translates to:
  /// **'Answer cannot be empty.'**
  String get validationAnswerRequired;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// No description provided for @showAnswer.
  ///
  /// In en, this message translates to:
  /// **'Show Answer'**
  String get showAnswer;

  /// No description provided for @hideAnswer.
  ///
  /// In en, this message translates to:
  /// **'Hide Answer'**
  String get hideAnswer;

  /// No description provided for @previous.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get previous;

  /// No description provided for @next.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get next;

  /// No description provided for @deckLabel.
  ///
  /// In en, this message translates to:
  /// **'Deck'**
  String get deckLabel;

  /// No description provided for @uncategorized.
  ///
  /// In en, this message translates to:
  /// **'Uncategorized'**
  String get uncategorized;

  /// No description provided for @allDecks.
  ///
  /// In en, this message translates to:
  /// **'All Decks'**
  String get allDecks;

  /// No description provided for @addDeck.
  ///
  /// In en, this message translates to:
  /// **'New Deck'**
  String get addDeck;

  /// No description provided for @editDeck.
  ///
  /// In en, this message translates to:
  /// **'Edit Deck'**
  String get editDeck;

  /// No description provided for @deleteDeck.
  ///
  /// In en, this message translates to:
  /// **'Delete Deck'**
  String get deleteDeck;

  /// No description provided for @deckNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Deck Name'**
  String get deckNameLabel;

  /// No description provided for @deckDescriptionLabel.
  ///
  /// In en, this message translates to:
  /// **'Description (Optional)'**
  String get deckDescriptionLabel;

  /// No description provided for @validationDeckNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Deck name cannot be empty.'**
  String get validationDeckNameRequired;

  /// No description provided for @deleteDeckConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this deck? Its cards will not be deleted — they will be moved to Uncategorized.'**
  String get deleteDeckConfirm;

  /// No description provided for @moveToDeck.
  ///
  /// In en, this message translates to:
  /// **'Move to Deck'**
  String get moveToDeck;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search questions and answers...'**
  String get searchHint;

  /// No description provided for @filterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filterAll;

  /// No description provided for @filterNew.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get filterNew;

  /// No description provided for @filterDue.
  ///
  /// In en, this message translates to:
  /// **'Due'**
  String get filterDue;

  /// No description provided for @filterOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get filterOverdue;

  /// No description provided for @filterLearning.
  ///
  /// In en, this message translates to:
  /// **'Learning'**
  String get filterLearning;

  /// No description provided for @sortNewest.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get sortNewest;

  /// No description provided for @sortOldest.
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get sortOldest;

  /// No description provided for @sortUpdated.
  ///
  /// In en, this message translates to:
  /// **'Recently Updated'**
  String get sortUpdated;

  /// No description provided for @sortDue.
  ///
  /// In en, this message translates to:
  /// **'Due Date'**
  String get sortDue;

  /// No description provided for @sortAlphabetical.
  ///
  /// In en, this message translates to:
  /// **'Alphabetical'**
  String get sortAlphabetical;

  /// No description provided for @emptyCardsTitle.
  ///
  /// In en, this message translates to:
  /// **'No flashcards yet'**
  String get emptyCardsTitle;

  /// No description provided for @emptyCardsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Create your first flashcard to start studying.'**
  String get emptyCardsSubtitle;

  /// No description provided for @emptySearchTitle.
  ///
  /// In en, this message translates to:
  /// **'No matching cards'**
  String get emptySearchTitle;

  /// No description provided for @emptySearchSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Try another search query or clear filters.'**
  String get emptySearchSubtitle;

  /// No description provided for @emptyDueTitle.
  ///
  /// In en, this message translates to:
  /// **'All caught up!'**
  String get emptyDueTitle;

  /// No description provided for @emptyDueSubtitle.
  ///
  /// In en, this message translates to:
  /// **'No cards are due right now. You can still run a free study session.'**
  String get emptyDueSubtitle;

  /// No description provided for @emptyDecksTitle.
  ///
  /// In en, this message translates to:
  /// **'No decks yet'**
  String get emptyDecksTitle;

  /// No description provided for @emptyDecksSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Organize your flashcards into decks by topic or subject.'**
  String get emptyDecksSubtitle;

  /// No description provided for @startLinearStudy.
  ///
  /// In en, this message translates to:
  /// **'Linear Study'**
  String get startLinearStudy;

  /// No description provided for @startFsrsReview.
  ///
  /// In en, this message translates to:
  /// **'Spaced Review (FSRS)'**
  String get startFsrsReview;

  /// No description provided for @ratingAgain.
  ///
  /// In en, this message translates to:
  /// **'Again'**
  String get ratingAgain;

  /// No description provided for @ratingHard.
  ///
  /// In en, this message translates to:
  /// **'Hard'**
  String get ratingHard;

  /// No description provided for @ratingGood.
  ///
  /// In en, this message translates to:
  /// **'Good'**
  String get ratingGood;

  /// No description provided for @ratingEasy.
  ///
  /// In en, this message translates to:
  /// **'Easy'**
  String get ratingEasy;

  /// No description provided for @sessionCompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Session Complete'**
  String get sessionCompleteTitle;

  /// No description provided for @sessionCompleteSubtitle.
  ///
  /// In en, this message translates to:
  /// **'You reviewed {count} cards in this session.'**
  String sessionCompleteSubtitle(int count);

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @statsOverview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get statsOverview;

  /// No description provided for @statsTotalCards.
  ///
  /// In en, this message translates to:
  /// **'Total Cards'**
  String get statsTotalCards;

  /// No description provided for @statsTotalDecks.
  ///
  /// In en, this message translates to:
  /// **'Decks'**
  String get statsTotalDecks;

  /// No description provided for @statsNewCards.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get statsNewCards;

  /// No description provided for @statsDueToday.
  ///
  /// In en, this message translates to:
  /// **'Due Today'**
  String get statsDueToday;

  /// No description provided for @statsOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get statsOverdue;

  /// No description provided for @statsReviewsToday.
  ///
  /// In en, this message translates to:
  /// **'Reviews Today'**
  String get statsReviewsToday;

  /// No description provided for @statsReviewsWeek.
  ///
  /// In en, this message translates to:
  /// **'Last 7 Days'**
  String get statsReviewsWeek;

  /// No description provided for @statsActivityTitle.
  ///
  /// In en, this message translates to:
  /// **'14-Day Review Activity'**
  String get statsActivityTitle;

  /// No description provided for @statsRatingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Rating Distribution'**
  String get statsRatingsTitle;

  /// No description provided for @statsNoReviews.
  ///
  /// In en, this message translates to:
  /// **'No reviews recorded yet.'**
  String get statsNoReviews;

  /// No description provided for @attachImage.
  ///
  /// In en, this message translates to:
  /// **'Attach Image'**
  String get attachImage;

  /// No description provided for @attachAudio.
  ///
  /// In en, this message translates to:
  /// **'Attach Audio'**
  String get attachAudio;

  /// No description provided for @removeMedia.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removeMedia;

  /// No description provided for @mediaPlay.
  ///
  /// In en, this message translates to:
  /// **'Play Audio'**
  String get mediaPlay;

  /// No description provided for @mediaPause.
  ///
  /// In en, this message translates to:
  /// **'Pause Audio'**
  String get mediaPause;

  /// No description provided for @mediaMissing.
  ///
  /// In en, this message translates to:
  /// **'Media file missing on device'**
  String get mediaMissing;

  /// No description provided for @mediaInvalidType.
  ///
  /// In en, this message translates to:
  /// **'Unsupported file type.'**
  String get mediaInvalidType;

  /// No description provided for @mediaTooLarge.
  ///
  /// In en, this message translates to:
  /// **'File exceeds maximum allowed size.'**
  String get mediaTooLarge;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow System'**
  String get languageSystem;

  /// No description provided for @languageArabic.
  ///
  /// In en, this message translates to:
  /// **'العربية (Arabic)'**
  String get languageArabic;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @settingsTheme.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsTheme;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System Default'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @settingsFsrsTitle.
  ///
  /// In en, this message translates to:
  /// **'Spaced Repetition (FSRS)'**
  String get settingsFsrsTitle;

  /// No description provided for @settingsDesiredRetention.
  ///
  /// In en, this message translates to:
  /// **'Desired Retention'**
  String get settingsDesiredRetention;

  /// No description provided for @settingsMaxInterval.
  ///
  /// In en, this message translates to:
  /// **'Maximum Interval (days)'**
  String get settingsMaxInterval;

  /// No description provided for @settingsBackupTitle.
  ///
  /// In en, this message translates to:
  /// **'Backup & Restore'**
  String get settingsBackupTitle;

  /// No description provided for @exportJson.
  ///
  /// In en, this message translates to:
  /// **'Export JSON Backup'**
  String get exportJson;

  /// No description provided for @exportZip.
  ///
  /// In en, this message translates to:
  /// **'Export ZIP (with Media)'**
  String get exportZip;

  /// No description provided for @importBackup.
  ///
  /// In en, this message translates to:
  /// **'Import Backup'**
  String get importBackup;

  /// No description provided for @importConflictTitle.
  ///
  /// In en, this message translates to:
  /// **'Duplicate Cards Policy'**
  String get importConflictTitle;

  /// No description provided for @importSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip Existing'**
  String get importSkip;

  /// No description provided for @importOverwrite.
  ///
  /// In en, this message translates to:
  /// **'Overwrite Existing'**
  String get importOverwrite;

  /// No description provided for @importCopy.
  ///
  /// In en, this message translates to:
  /// **'Import as New Copy'**
  String get importCopy;

  /// No description provided for @backupSuccess.
  ///
  /// In en, this message translates to:
  /// **'Backup exported successfully.'**
  String get backupSuccess;

  /// No description provided for @importSuccess.
  ///
  /// In en, this message translates to:
  /// **'Imported {cards} cards and {decks} decks.'**
  String importSuccess(int cards, int decks);

  /// No description provided for @importError.
  ///
  /// In en, this message translates to:
  /// **'Backup validation failed: {reason}'**
  String importError(String reason);

  /// No description provided for @settingsSyncDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Offline-First Sync Status'**
  String get settingsSyncDiagnostics;

  /// No description provided for @syncPendingCount.
  ///
  /// In en, this message translates to:
  /// **'{count} pending operations in Outbox'**
  String syncPendingCount(int count);

  /// No description provided for @syncModeLocalNote.
  ///
  /// In en, this message translates to:
  /// **'Running in Offline-First local mode. All edits are safely queued with UUIDs and revisions for future cloud sync.'**
  String get syncModeLocalNote;

  /// No description provided for @syncStatusLocalOnly.
  ///
  /// In en, this message translates to:
  /// **'Local Only'**
  String get syncStatusLocalOnly;

  /// No description provided for @syncStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Pending Sync'**
  String get syncStatusPending;

  /// No description provided for @syncStatusSynced.
  ///
  /// In en, this message translates to:
  /// **'Synced'**
  String get syncStatusSynced;

  /// No description provided for @syncStatusConflict.
  ///
  /// In en, this message translates to:
  /// **'Conflict'**
  String get syncStatusConflict;

  /// No description provided for @syncStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Retry Needed'**
  String get syncStatusFailed;

  /// No description provided for @clearAllData.
  ///
  /// In en, this message translates to:
  /// **'Reset All Local Data'**
  String get clearAllData;

  /// No description provided for @clearAllDataConfirm.
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete all local cards, decks, review logs, and attached media files.'**
  String get clearAllDataConfirm;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @errorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get errorGeneric;

  /// No description provided for @googleDriveTitle.
  ///
  /// In en, this message translates to:
  /// **'Google Account Backup (Google Drive)'**
  String get googleDriveTitle;

  /// No description provided for @googleSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Google'**
  String get googleSignIn;

  /// No description provided for @googleSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get googleSignOut;

  /// No description provided for @googleBackupNow.
  ///
  /// In en, this message translates to:
  /// **'Back Up to Google Drive'**
  String get googleBackupNow;

  /// No description provided for @googleRestoreFromDrive.
  ///
  /// In en, this message translates to:
  /// **'Restore from Google Drive'**
  String get googleRestoreFromDrive;

  /// No description provided for @googleBackupSuccess.
  ///
  /// In en, this message translates to:
  /// **'Uploaded backup to Google Drive: {fileName}'**
  String googleBackupSuccess(String fileName);

  /// No description provided for @googleNoBackups.
  ///
  /// In en, this message translates to:
  /// **'No backups found in Google Drive yet.'**
  String get googleNoBackups;

  /// No description provided for @googleSaveViaShareHint.
  ///
  /// In en, this message translates to:
  /// **'Tip: You can also tap Export ZIP and choose Save to Drive, or Import Backup to pick a file directly from Google Drive on your phone.'**
  String get googleSaveViaShareHint;

  /// No description provided for @statusScheduled.
  ///
  /// In en, this message translates to:
  /// **'Scheduled'**
  String get statusScheduled;

  /// No description provided for @darkModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Dark Mode'**
  String get darkModeLabel;

  /// No description provided for @darkModeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Quick toggle between Dark and Light appearance'**
  String get darkModeSubtitle;

  /// No description provided for @localStorageTitle.
  ///
  /// In en, this message translates to:
  /// **'Local Storage & Diagnostics'**
  String get localStorageTitle;

  /// No description provided for @localRecordsSummary.
  ///
  /// In en, this message translates to:
  /// **'{cards} active cards • {decks} decks stored offline on device'**
  String localRecordsSummary(int cards, int decks);

  /// No description provided for @localOfflineOnlyNote.
  ///
  /// In en, this message translates to:
  /// **'All cards, FSRS scheduling, media, and statistics are stored locally in SQLite without requiring an external server.'**
  String get localOfflineOnlyNote;

  /// No description provided for @deckColorLabel.
  ///
  /// In en, this message translates to:
  /// **'Deck Color'**
  String get deckColorLabel;

  /// No description provided for @discardChangesTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard unsaved changes?'**
  String get discardChangesTitle;

  /// No description provided for @discardChangesBody.
  ///
  /// In en, this message translates to:
  /// **'You have unsaved edits or attachments on this card.'**
  String get discardChangesBody;

  /// No description provided for @discard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get discard;

  /// No description provided for @unitMin.
  ///
  /// In en, this message translates to:
  /// **'{value}m'**
  String unitMin(int value);

  /// No description provided for @unitHour.
  ///
  /// In en, this message translates to:
  /// **'{value}h'**
  String unitHour(int value);

  /// No description provided for @unitDay.
  ///
  /// In en, this message translates to:
  /// **'{value}d'**
  String unitDay(int value);

  /// No description provided for @unitMonth.
  ///
  /// In en, this message translates to:
  /// **'{value}mo'**
  String unitMonth(int value);

  /// No description provided for @unitYear.
  ///
  /// In en, this message translates to:
  /// **'{value}y'**
  String unitYear(String value);

  /// No description provided for @copyText.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copyText;

  /// No description provided for @copiedLabel.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get copiedLabel;

  /// No description provided for @shareCard.
  ///
  /// In en, this message translates to:
  /// **'Share card'**
  String get shareCard;

  /// No description provided for @holdToDeleteHint.
  ///
  /// In en, this message translates to:
  /// **'Hold to Delete'**
  String get holdToDeleteHint;

  /// No description provided for @slideToConfirmLabel.
  ///
  /// In en, this message translates to:
  /// **'Slide to confirm'**
  String get slideToConfirmLabel;

  /// No description provided for @confirmedLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get confirmedLabel;

  /// No description provided for @matchesCountLabel.
  ///
  /// In en, this message translates to:
  /// **'{count} matches'**
  String matchesCountLabel(int count);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
