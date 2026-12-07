import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/app_exceptions.dart';
import '../../flashcards/domain/flashcard_item.dart';

class StagedMediaFile {
  const StagedMediaFile({
    required this.mediaType,
    required this.localPath,
    required this.originalName,
    required this.mimeType,
    required this.sizeBytes,
    required this.checksumSha256,
  });

  final MediaType mediaType;
  final String localPath;
  final String originalName;
  final String mimeType;
  final int sizeBytes;
  final String checksumSha256;
}

/// Validates and stores card media attachments inside app-private storage
/// (FR-MEDIA-01..04). Never stores binary blobs inside SQLite.
class MediaStorageService {
  MediaStorageService({
    Future<Directory> Function()? rootDirProvider,
    Uuid? uuid,
  })  : _rootDirProvider = rootDirProvider ?? getApplicationDocumentsDirectory,
        _uuid = uuid ?? const Uuid();

  final Future<Directory> Function() _rootDirProvider;
  final Uuid _uuid;

  static const int maxImageBytes = 5 * 1024 * 1024; // 5 MB
  static const int maxAudioBytes = 15 * 1024 * 1024; // 15 MB

  static const Map<String, String> allowedImageExtensions = {
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.png': 'image/png',
    '.webp': 'image/webp',
  };

  static const Map<String, String> allowedAudioExtensions = {
    '.mp3': 'audio/mpeg',
    '.m4a': 'audio/mp4',
    '.wav': 'audio/wav',
    '.ogg': 'audio/ogg',
  };

  /// Validates extension/MIME and byte limit, then copies the file into
  /// `media/{images|audio}/<uuid><ext>`.
  Future<StagedMediaFile> importFile({
    required String sourcePath,
    required MediaType mediaType,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw const MediaValidationException('Selected file does not exist.');
    }

    final ext = p.extension(sourcePath).toLowerCase();
    final allowed = mediaType == MediaType.image
        ? allowedImageExtensions
        : allowedAudioExtensions;
    final mimeType = allowed[ext];
    if (mimeType == null) {
      throw MediaValidationException(
        'Unsupported ${mediaType.value} format: $ext',
      );
    }

    final sizeBytes = await sourceFile.length();
    final maxBytes =
        mediaType == MediaType.image ? maxImageBytes : maxAudioBytes;
    if (sizeBytes <= 0 || sizeBytes > maxBytes) {
      throw MediaValidationException(
        'File size ($sizeBytes bytes) exceeds allowed limit ($maxBytes bytes).',
      );
    }

    final bytes = await sourceFile.readAsBytes();
    validateBytes(
      bytes: bytes,
      originalName: sourcePath,
      mediaType: mediaType,
    );

    final rootDir = await _rootDirProvider();
    final subFolder = mediaType == MediaType.image ? 'images' : 'audio';
    final targetDir = Directory(p.join(rootDir.path, 'media', subFolder));
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final destPath = p.join(targetDir.path, '${_uuid.v4()}$ext');
    final checksum = sha256.convert(bytes).toString();
    await File(destPath).writeAsBytes(bytes, flush: true);

    return StagedMediaFile(
      mediaType: mediaType,
      localPath: destPath,
      originalName: p.basename(sourcePath),
      mimeType: mimeType,
      sizeBytes: sizeBytes,
      checksumSha256: checksum,
    );
  }

  /// Validates raw media bytes, extension, and size limit in memory without
  /// writing to disk.
  static void validateBytes({
    required List<int> bytes,
    required String originalName,
    required MediaType mediaType,
  }) {
    final ext = p.extension(originalName).toLowerCase();
    final allowed = mediaType == MediaType.image
        ? allowedImageExtensions
        : allowedAudioExtensions;
    if (!allowed.containsKey(ext)) {
      throw MediaValidationException('Unsupported media format: $ext');
    }

    final maxBytes =
        mediaType == MediaType.image ? maxImageBytes : maxAudioBytes;
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw MediaValidationException('Media file exceeds allowed size.');
    }

    if (!_matchesMagicBytes(bytes, ext)) {
      throw MediaValidationException(
        'File signature does not match declared extension ($ext).',
      );
    }
  }

  static bool _matchesMagicBytes(List<int> bytes, String ext) {
    switch (ext) {
      case '.jpg':
      case '.jpeg':
        return bytes.length >= 3 &&
            bytes[0] == 0xFF &&
            bytes[1] == 0xD8 &&
            bytes[2] == 0xFF;
      case '.png':
        return bytes.length >= 8 &&
            bytes[0] == 0x89 &&
            bytes[1] == 0x50 &&
            bytes[2] == 0x4E &&
            bytes[3] == 0x47 &&
            bytes[4] == 0x0D &&
            bytes[5] == 0x0A &&
            bytes[6] == 0x1A &&
            bytes[7] == 0x0A;
      case '.webp':
        return bytes.length >= 12 &&
            bytes[0] == 0x52 &&
            bytes[1] == 0x49 &&
            bytes[2] == 0x46 &&
            bytes[3] == 0x46 &&
            bytes[8] == 0x57 &&
            bytes[9] == 0x45 &&
            bytes[10] == 0x42 &&
            bytes[11] == 0x50;
      case '.mp3':
        final hasId3 = bytes.length >= 3 &&
            bytes[0] == 0x49 &&
            bytes[1] == 0x44 &&
            bytes[2] == 0x33;
        final hasFrameSync = bytes.length >= 2 &&
            bytes[0] == 0xFF &&
            (bytes[1] & 0xE0) == 0xE0;
        return hasId3 || hasFrameSync;
      case '.wav':
        return bytes.length >= 12 &&
            bytes[0] == 0x52 &&
            bytes[1] == 0x49 &&
            bytes[2] == 0x46 &&
            bytes[3] == 0x46 &&
            bytes[8] == 0x57 &&
            bytes[9] == 0x41 &&
            bytes[10] == 0x56 &&
            bytes[11] == 0x45;
      case '.ogg':
        return bytes.length >= 4 &&
            bytes[0] == 0x4F &&
            bytes[1] == 0x67 &&
            bytes[2] == 0x67 &&
            bytes[3] == 0x53;
      case '.m4a':
        return bytes.length >= 8 &&
            bytes[4] == 0x66 &&
            bytes[5] == 0x74 &&
            bytes[6] == 0x79 &&
            bytes[7] == 0x70;
      default:
        return false;
    }
  }

  /// Imports raw bytes from a backup ZIP archive after validating type & size.
  Future<StagedMediaFile> importFromBytes({
    required List<int> bytes,
    required String originalName,
    required MediaType mediaType,
  }) async {
    validateBytes(
      bytes: bytes,
      originalName: originalName,
      mediaType: mediaType,
    );
    final ext = p.extension(originalName).toLowerCase();
    final allowed = mediaType == MediaType.image
        ? allowedImageExtensions
        : allowedAudioExtensions;
    final mimeType = allowed[ext]!;

    final rootDir = await _rootDirProvider();
    final subFolder = mediaType == MediaType.image ? 'images' : 'audio';
    final targetDir = Directory(p.join(rootDir.path, 'media', subFolder));
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final destPath = p.join(targetDir.path, '${_uuid.v4()}$ext');
    await File(destPath).writeAsBytes(bytes, flush: true);
    final checksum = sha256.convert(bytes).toString();

    return StagedMediaFile(
      mediaType: mediaType,
      localPath: destPath,
      originalName: p.basename(originalName),
      mimeType: mimeType,
      sizeBytes: bytes.length,
      checksumSha256: checksum,
    );
  }

  Future<void> deleteLocalFileIfExists(String localPath) async {
    final file = File(localPath);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<void> clearAllMedia() async {
    final rootDir = await _rootDirProvider();
    final mediaDir = Directory(p.join(rootDir.path, 'media'));
    if (await mediaDir.exists()) {
      await mediaDir.delete(recursive: true);
    }
  }
}
