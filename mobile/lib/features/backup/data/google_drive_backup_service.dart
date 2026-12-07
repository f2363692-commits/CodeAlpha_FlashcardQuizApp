import 'dart:io';

import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/errors/app_exceptions.dart';
import 'backup_service.dart';

class GoogleAccountProfile {
  const GoogleAccountProfile({
    required this.id,
    required this.email,
    this.displayName,
  });

  final String id;
  final String email;
  final String? displayName;
}

class DriveBackupEntry {
  const DriveBackupEntry({
    required this.id,
    required this.name,
    required this.modifiedTime,
    required this.sizeBytes,
  });

  final String id;
  final String name;
  final DateTime? modifiedTime;
  final int sizeBytes;
}

/// Google Drive backup/restore service using Google Sign-In OAuth 2.0 +
/// Drive REST API (`drive.appdata`), with zero Firebase dependencies.
class GoogleDriveBackupService {
  GoogleDriveBackupService(
    this._backupService, {
    GoogleSignIn? googleSignIn,
    Future<Directory> Function()? tempDirProvider,
  })  : _googleSignIn = googleSignIn ??
            GoogleSignIn(
              scopes: const [
                drive.DriveApi.driveAppdataScope,
              ],
            ),
        _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  final BackupService _backupService;
  final GoogleSignIn _googleSignIn;
  final Future<Directory> Function() _tempDirProvider;

  GoogleAccountProfile? _toProfile(GoogleSignInAccount? account) {
    if (account == null) return null;
    return GoogleAccountProfile(
      id: account.id,
      email: account.email,
      displayName: account.displayName,
    );
  }

  Future<GoogleAccountProfile?> restoreSignInSilently() async {
    try {
      final account = await _googleSignIn.signInSilently();
      return _toProfile(account);
    } catch (_) {
      return null;
    }
  }

  Future<GoogleAccountProfile?> signIn() async {
    try {
      final account = await _googleSignIn.signIn();
      return _toProfile(account);
    } on PlatformException catch (e) {
      if (e.code == 'sign_in_failed' && (e.message?.contains('10') ?? false)) {
        throw GoogleBackupException(
          'Google Sign-In requires an Android OAuth Client ID (SHA-1) in Google Cloud Console. You can still use "Export ZIP" and "Save to Drive" via Android Share immediately.',
          e,
        );
      }
      throw GoogleBackupException(e.message ?? 'Google Sign-In failed.', e);
    } catch (e) {
      throw GoogleBackupException('Google Sign-In failed.', e);
    }
  }

  Future<void> signOut() async {
    await _googleSignIn.signOut();
  }

  Future<drive.DriveApi> _createDriveApi() async {
    final account =
        _googleSignIn.currentUser ?? await _googleSignIn.signInSilently();
    if (account == null) {
      throw const GoogleBackupException('Please sign in with Google first.');
    }
    final headers = await account.authHeaders;
    return drive.DriveApi(_GoogleAuthHttpClient(headers));
  }

  /// Exports a full ZIP backup (DB + media) and uploads it to the user's
  /// private Google Drive `appDataFolder`.
  Future<DriveBackupEntry> uploadBackup() async {
    final api = await _createDriveApi();
    final zipFile = await _backupService.exportZipFile();
    try {
      final bytes = await zipFile.readAsBytes();
      final driveFile = drive.File()
        ..name = p.basename(zipFile.path)
        ..parents = const ['appDataFolder']
        ..mimeType = 'application/zip';

      final media = drive.Media(
        Stream.value(bytes),
        bytes.length,
        contentType: 'application/zip',
      );

      final created = await api.files.create(
        driveFile,
        uploadMedia: media,
        $fields: 'id,name,modifiedTime,size',
      );

      return DriveBackupEntry(
        id: created.id ?? '',
        name: created.name ?? p.basename(zipFile.path),
        modifiedTime: created.modifiedTime,
        sizeBytes: int.tryParse(created.size ?? '') ?? bytes.length,
      );
    } catch (e) {
      throw GoogleBackupException('Failed to upload backup to Google Drive.', e);
    }
  }

  Future<List<DriveBackupEntry>> listBackups() async {
    final api = await _createDriveApi();
    try {
      final res = await api.files.list(
        spaces: 'appDataFolder',
        q: "trashed = false and mimeType = 'application/zip'",
        orderBy: 'modifiedTime desc',
        pageSize: 20,
        $fields: 'files(id,name,modifiedTime,size)',
      );

      return (res.files ?? const [])
          .where((f) => f.id != null)
          .map(
            (f) => DriveBackupEntry(
              id: f.id!,
              name: f.name ?? 'flashcards_backup.zip',
              modifiedTime: f.modifiedTime,
              sizeBytes: int.tryParse(f.size ?? '') ?? 0,
            ),
          )
          .toList();
    } catch (e) {
      throw GoogleBackupException('Failed to list Google Drive backups.', e);
    }
  }

  Future<BackupImportResult> restoreBackup({
    required String fileId,
    required DuplicateImportStrategy strategy,
  }) async {
    final api = await _createDriveApi();
    final tempDir = await _tempDirProvider();
    final tempZip = File(
      p.join(
        tempDir.path,
        'gdrive_restore_${DateTime.now().millisecondsSinceEpoch}.zip',
      ),
    );

    try {
      final media = await api.files.get(
        fileId,
        downloadOptions: drive.DownloadOptions.fullMedia,
      ) as drive.Media;

      final sink = tempZip.openWrite();
      await media.stream.pipe(sink);
      await sink.close();

      return await _backupService.importFromFile(
        filePath: tempZip.path,
        strategy: strategy,
      );
    } on BackupFormatException {
      rethrow;
    } on MediaValidationException {
      rethrow;
    } catch (e) {
      throw GoogleBackupException(
        'Failed to restore backup from Google Drive.',
        e,
      );
    } finally {
      if (await tempZip.exists()) {
        await tempZip.delete();
      }
    }
  }
}

class _GoogleAuthHttpClient extends http.BaseClient {
  _GoogleAuthHttpClient(this._headers);

  final Map<String, String> _headers;
  final http.Client _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers.addAll(_headers);
    return _inner.send(request);
  }
}
