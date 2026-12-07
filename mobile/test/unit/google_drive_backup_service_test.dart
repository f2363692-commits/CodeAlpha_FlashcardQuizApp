import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/core/errors/app_exceptions.dart';
import 'package:flashcard_quiz_app/features/backup/data/backup_service.dart';
import 'package:flashcard_quiz_app/features/backup/data/google_drive_backup_service.dart';
import 'package:flashcard_quiz_app/features/media/data/media_storage_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';

class _MockGoogleSignIn extends Mock implements GoogleSignIn {}

class _MockGoogleAccount extends Mock implements GoogleSignInAccount {}

void main() {
  late AppDatabase db;
  late BackupService backupService;
  late _MockGoogleSignIn mockSignIn;
  late GoogleDriveBackupService driveService;

  setUp(() {
    db = AppDatabase.forTesting();
    backupService = BackupService(db, MediaStorageService());
    mockSignIn = _MockGoogleSignIn();
    driveService = GoogleDriveBackupService(
      backupService,
      googleSignIn: mockSignIn,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('signIn returns profile on success and wraps ApiException 10 cleanly',
      () async {
    final account = _MockGoogleAccount();
    when(() => account.id).thenReturn('g-1');
    when(() => account.email).thenReturn('learner@gmail.com');
    when(() => account.displayName).thenReturn('Learner');
    when(() => mockSignIn.signIn()).thenAnswer((_) async => account);

    final profile = await driveService.signIn();
    expect(profile, isNotNull);
    expect(profile!.email, 'learner@gmail.com');

    when(() => mockSignIn.signIn()).thenThrow(
      PlatformException(code: 'sign_in_failed', message: 'ApiException: 10'),
    );

    await expectLater(
      () => driveService.signIn(),
      throwsA(isA<GoogleBackupException>()),
    );
  });

  test('uploadBackup requires signed-in Google account', () async {
    when(() => mockSignIn.currentUser).thenReturn(null);
    when(() => mockSignIn.signInSilently()).thenAnswer((_) async => null);

    await expectLater(
      () => driveService.uploadBackup(),
      throwsA(isA<GoogleBackupException>()),
    );
  });
}
