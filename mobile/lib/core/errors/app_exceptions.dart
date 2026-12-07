/// Base exception hierarchy for domain and data failures.
sealed class AppException implements Exception {
  const AppException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message';
}

final class ValidationException extends AppException {
  const ValidationException(super.message, [super.cause]);
}

final class StorageException extends AppException {
  const StorageException(super.message, [super.cause]);
}

final class MediaValidationException extends AppException {
  const MediaValidationException(super.message, [super.cause]);
}

final class BackupFormatException extends AppException {
  const BackupFormatException(super.message, [super.cause]);
}

final class GoogleBackupException extends AppException {
  const GoogleBackupException(super.message, [super.cause]);
}

final class DocumentStorageException extends AppException {
  const DocumentStorageException(super.message, [super.cause]);
}

final class ExtractionException extends AppException {
  const ExtractionException(super.message, [super.cause]);
}
