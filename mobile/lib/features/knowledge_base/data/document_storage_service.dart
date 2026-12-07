import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/app_exceptions.dart';
import '../domain/document_models.dart';

class DocumentFormatSpec {
  const DocumentFormatSpec(this.mimeType, this.category);
  final String mimeType;
  final DocumentIngestionCategory category;
}

/// Manages app-private storage and SHA-256 deduplication for imported learning
/// documents (PDF, Office, Text/CSV, Images, Audio including `.aac`).
///
/// Kept strictly separate from [MediaStorageService] so existing flashcard
/// attachment limits (5 MB images / 15 MB audio) remain untouched.
class DocumentStorageService {
  DocumentStorageService({
    Future<Directory> Function()? rootDirProvider,
    Uuid? uuid,
    this.maxDocumentBytes = defaultMaxDocumentBytes,
  })  : _rootDirProvider = rootDirProvider ?? getApplicationDocumentsDirectory,
        _uuid = uuid ?? const Uuid();

  final Future<Directory> Function() _rootDirProvider;
  final Uuid _uuid;
  final int maxDocumentBytes;

  static const int defaultMaxDocumentBytes = 100 * 1024 * 1024; // 100 MB

  static const Map<String, DocumentFormatSpec> supportedFormats = {
    '.pdf': DocumentFormatSpec('application/pdf', DocumentIngestionCategory.pdf),
    '.docx': DocumentFormatSpec(
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      DocumentIngestionCategory.docx,
    ),
    '.pptx': DocumentFormatSpec(
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      DocumentIngestionCategory.pptx,
    ),
    '.xlsx': DocumentFormatSpec(
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      DocumentIngestionCategory.xlsx,
    ),
    '.txt': DocumentFormatSpec('text/plain', DocumentIngestionCategory.textMarkdown),
    '.md': DocumentFormatSpec('text/markdown', DocumentIngestionCategory.textMarkdown),
    '.markdown':
        DocumentFormatSpec('text/markdown', DocumentIngestionCategory.textMarkdown),
    '.csv': DocumentFormatSpec('text/csv', DocumentIngestionCategory.csv),
    '.jpg': DocumentFormatSpec('image/jpeg', DocumentIngestionCategory.image),
    '.jpeg': DocumentFormatSpec('image/jpeg', DocumentIngestionCategory.image),
    '.png': DocumentFormatSpec('image/png', DocumentIngestionCategory.image),
    '.webp': DocumentFormatSpec('image/webp', DocumentIngestionCategory.image),
    '.mp3': DocumentFormatSpec('audio/mpeg', DocumentIngestionCategory.audio),
    '.wav': DocumentFormatSpec('audio/wav', DocumentIngestionCategory.audio),
    '.m4a': DocumentFormatSpec('audio/mp4', DocumentIngestionCategory.audio),
    '.aac': DocumentFormatSpec('audio/aac', DocumentIngestionCategory.audio),
    '.ogg': DocumentFormatSpec('audio/ogg', DocumentIngestionCategory.audio),
  };

  static bool isSupportedExtension(String pathOrExt) {
    final ext = pathOrExt.startsWith('.')
        ? pathOrExt.toLowerCase()
        : p.extension(pathOrExt).toLowerCase();
    return supportedFormats.containsKey(ext);
  }

  /// Streams the file to compute SHA-256 without loading large binaries into RAM.
  Future<String> computeFileSha256(String sourcePath) async {
    final file = File(sourcePath);
    if (!await file.exists()) {
      throw const DocumentStorageException('Selected document does not exist.');
    }
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  /// Validates extension and byte size, computes SHA-256, and copies the
  /// original file into `appDocuments/documents/originals/<hash12>_<uuid><ext>`.
  Future<StagedDocumentFile> stageDocument({
    required String sourcePath,
    String? precomputedSha256,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw const DocumentStorageException('Selected document does not exist.');
    }

    final ext = p.extension(sourcePath).toLowerCase();
    final spec = supportedFormats[ext];
    if (spec == null) {
      throw DocumentStorageException('Unsupported document format: $ext');
    }

    final sizeBytes = await sourceFile.length();
    if (sizeBytes <= 0) {
      throw const DocumentStorageException('Selected document file is empty.');
    }
    if (sizeBytes > maxDocumentBytes) {
      throw DocumentStorageException(
        'Document size ($sizeBytes bytes) exceeds limit ($maxDocumentBytes bytes).',
      );
    }

    final checksum = precomputedSha256 ?? await computeFileSha256(sourcePath);
    final rootDir = await _rootDirProvider();
    final targetDir = Directory(p.join(rootDir.path, 'documents', 'originals'));
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final hashPrefix = checksum.length >= 12 ? checksum.substring(0, 12) : checksum;
    final destPath = p.join(targetDir.path, '${hashPrefix}_${_uuid.v4()}$ext');
    await sourceFile.copy(destPath);

    return StagedDocumentFile(
      localPath: destPath,
      originalName: p.basename(sourcePath),
      fileExt: ext,
      mimeType: spec.mimeType,
      sizeBytes: sizeBytes,
      checksumSha256: checksum,
      category: spec.category,
    );
  }

  Future<void> deleteFileIfExists(String localPath) async {
    final file = File(localPath);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<void> clearAllDocuments() async {
    final rootDir = await _rootDirProvider();
    final docsDir = Directory(p.join(rootDir.path, 'documents'));
    if (await docsDir.exists()) {
      await docsDir.delete(recursive: true);
    }
  }
}
