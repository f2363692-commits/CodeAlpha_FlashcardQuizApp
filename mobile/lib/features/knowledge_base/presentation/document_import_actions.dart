import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../app/providers.dart';
import '../../privacy/data/privacy_consent_service.dart';

/// Shared UI helpers for importing real files (PDF, DOCX, PPTX, XLSX, TXT, MD,
/// images with OCR, audio with STT) or pasting study notes directly into the
/// local Knowledge Base.
///
/// Returns the imported `documentId` (or `null` if cancelled/failed) so callers
/// can link ONLY the newly imported document to the active conversation/session.
class DocumentImportActions {
  const DocumentImportActions._();

  static const Set<String> imageExtensions = <String>{
    'jpg',
    'jpeg',
    'png',
    'webp',
  };

  static const Set<String> audioExtensions = <String>{
    'mp3',
    'wav',
    'm4a',
    'aac',
    'ogg',
  };

  static const List<String> supportedExtensions = <String>[
    'pdf',
    'docx',
    'pptx',
    'xlsx',
    'txt',
    'md',
    'csv',
    'jpg',
    'jpeg',
    'png',
    'webp',
    'mp3',
    'wav',
    'm4a',
    'aac',
    'ogg',
  ];

  static String _mimeForExt(String ext) {
    return switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'mp3' => 'audio/mpeg',
      'wav' => 'audio/wav',
      'm4a' => 'audio/mp4',
      'aac' => 'audio/aac',
      'ogg' => 'audio/ogg',
      _ => 'application/octet-stream',
    };
  }

  /// Requests explicit privacy consent for cloud OCR or STT escalation.
  /// Returns `true` ONLY when all required consent scopes are active/granted.
  static Future<bool> _ensureMultimodalConsent({
    required BuildContext context,
    required WidgetRef ref,
    required bool isAudio,
  }) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final consent = ref.read(privacyConsentServiceProvider);
    final requiredScopes = <ConsentScope>[
      ConsentScope.aiProcessing,
      ConsentScope.externalProviderSharing,
      if (isAudio) ConsentScope.cloudSttProcessing else ConsentScope.cloudOcrProcessing,
      ConsentScope.googleAiStudioFreeTierDisclosure,
    ];
    final missing = <ConsentScope>[];
    for (final s in requiredScopes) {
      if (!await consent.isScopeActive(s)) {
        missing.add(s);
      }
    }
    if (missing.isEmpty) return true;
    if (!context.mounted) return false;

    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isAr
              ? (isAudio
                  ? 'موافقة تحويل الصوت إلى نص (مجاني)'
                  : 'موافقة استخراج النص من الصورة (مجاني)')
              : (isAudio
                  ? 'Audio-to-Text Consent (FREE_ONLY_MODE)'
                  : 'Image OCR Consent (FREE_ONLY_MODE)'),
        ),
        content: Text(
          isAr
              ? (isAudio
                  ? 'لاستخراج الكلام من الملف الصوتي عند عدم توفر محرك محلي، يحتاج التطبيق إلى موافقتك الصريحة لإرسال المقاطع الصوتية عبر البوابة السحابية المجانية فقط (Google AI Studio Free Tier). سيُحفظ الملف الأصلي محليًا في جميع الأحوال.'
                  : 'لاستخراج النص العربي والإنجليزي من الصورة عند عدم توفر محرك محلي، يحتاج التطبيق إلى موافقتك الصريحة لإرسال الصورة عبر البوابة السحابية المجانية فقط (Google AI Studio Free Tier). سيُحفظ الملف الأصلي محليًا في جميع الأحوال.')
              : (isAudio
                  ? 'To transcribe speech from this audio file when local STT is unavailable, explicit consent is required to send audio segments through the FREE_ONLY_MODE gateway (Google AI Studio Free Tier). Your original file is always kept locally.'
                  : 'To extract Arabic & English text from this image when local OCR is unavailable, explicit consent is required to send the image through the FREE_ONLY_MODE gateway (Google AI Studio Free Tier). Your original file is always kept locally.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(isAr ? 'حفظ محليًا فقط' : 'Keep Local Only'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isAr ? 'أوافق على المعالجة' : 'I Consent'),
          ),
        ],
      ),
    );
    if (accepted != true) return false;
    for (final s in missing) {
      await consent.grantConsent(s);
    }
    return true;
  }

  /// Runs OCR (for images) or STT (for audio) on an already-imported document
  /// using existing [HybridOcrService] / [HybridSttService] and [OcrSttIngestionService].
  /// Safe to invoke again on retry (idempotent — zero duplicate documents/chunks).
  static Future<bool> runMultimodalExtraction({
    required BuildContext context,
    required WidgetRef ref,
    required String documentId,
    required String filePath,
    required String ext,
  }) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final messenger = ScaffoldMessenger.of(context);
    final isImage = imageExtensions.contains(ext);
    final isAudio = audioExtensions.contains(ext);
    if (!isImage && !isAudio) return true;

    final allowCloud = await _ensureMultimodalConsent(
      context: context,
      ref: ref,
      isAudio: isAudio,
    );

    if (context.mounted) {
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          content: Text(
            isAr
                ? (isAudio
                    ? 'جارٍ تحويل الصوت إلى نص مع الطوابع الزمنية...'
                    : 'جارٍ استخراج النص من الصورة (OCR)...')
                : (isAudio
                    ? 'Transcribing audio to text with timestamps...'
                    : 'Extracting text from image (OCR)...'),
          ),
        ),
      );
    }

    final ingestion = ref.read(ocrSttIngestionServiceProvider);
    final mime = _mimeForExt(ext);
    try {
      if (isImage) {
        final batch = await ingestion.processImageDocument(
          documentId: documentId,
          filePath: filePath,
          mimeType: mime,
          ocrService: ref.read(hybridOcrServiceProvider),
          allowCloudEscalation: allowCloud,
        );
        if (batch.extractedUnits > 0) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                isAr
                    ? 'تم استخراج النص من الصورة وفهرسته بنجاح!'
                    : 'Image OCR text extracted and indexed successfully!',
              ),
            ),
          );
          return true;
        }
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 6),
            content: Text(
              isAr
                  ? 'تم حفظ الصورة محليًا، لكن لم يُستخرج نص (${allowCloud ? "فشل OCR أو دقة منخفضة" : "مطلوب موافقة المعالجة السحابية"}).'
                  : 'Image saved locally, but text extraction did not succeed (${allowCloud ? "OCR failed/low confidence" : "cloud consent required"}).',
            ),
            action: SnackBarAction(
              label: isAr ? 'إعادة المحاولة' : 'Retry',
              onPressed: () {
                if (context.mounted) {
                  runMultimodalExtraction(
                    context: context,
                    ref: ref,
                    documentId: documentId,
                    filePath: filePath,
                    ext: ext,
                  );
                }
              },
            ),
          ),
        );
        return false;
      } else {
        final batch = await ingestion.processAudioDocument(
          documentId: documentId,
          filePath: filePath,
          mimeType: mime,
          sttService: ref.read(hybridSttServiceProvider),
          allowCloudEscalation: allowCloud,
        );
        if (batch.extractedSegments > 0) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                isAr
                    ? 'تم تحويل الصوت إلى نص (${batch.extractedSegments}/${batch.totalSegments} مقاطع) وفهرسته بنجاح!'
                    : 'Audio transcribed (${batch.extractedSegments}/${batch.totalSegments} segments) and indexed!',
              ),
            ),
          );
          return true;
        }
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 6),
            content: Text(
              isAr
                  ? 'تم حفظ الملف الصوتي محليًا، لكن لم يُستخرج النص بعد (${allowCloud ? "تعذر STT حاليًا" : "مطلوب موافقة المعالجة السحابية"}).'
                  : 'Audio saved locally, but speech transcription did not succeed (${allowCloud ? "STT unavailable" : "cloud consent required"}).',
            ),
            action: SnackBarAction(
              label: isAr ? 'إعادة المحاولة' : 'Retry',
              onPressed: () {
                if (context.mounted) {
                  runMultimodalExtraction(
                    context: context,
                    ref: ref,
                    documentId: documentId,
                    filePath: filePath,
                    ext: ext,
                  );
                }
              },
            ),
          ),
        );
        return false;
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          content: Text(
            isAr
                ? 'تم حفظ الملف الأصلي محليًا وتعذرت المعالجة: $e'
                : 'Original file saved locally; extraction failed: $e',
          ),
          action: SnackBarAction(
            label: isAr ? 'إعادة المحاولة' : 'Retry',
            onPressed: () {
              if (context.mounted) {
                runMultimodalExtraction(
                  context: context,
                  ref: ref,
                  documentId: documentId,
                  filePath: filePath,
                  ext: ext,
                );
              }
            },
          ),
        ),
      );
      return false;
    }
  }

  /// Runs Android native `PdfRenderer` + [HybridOcrService] recovery on any
  /// `needs_ocr` pages of an imported PDF document and refreshes the search index.
  static Future<bool> runPdfOcrRecovery({
    required BuildContext context,
    required WidgetRef ref,
    required String documentId,
    required String pdfPath,
  }) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final messenger = ScaffoldMessenger.of(context);
    final rasterizer = ref.read(pdfPageRasterizerProvider);
    if (!rasterizer.isAvailable) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'تصيير صفحات PDF للـ OCR متاح على أجهزة Android فقط.'
                : 'PDF page rasterization for OCR is only supported on Android.',
          ),
        ),
      );
      return false;
    }

    final allowCloud = await _ensureMultimodalConsent(
      context: context,
      ref: ref,
      isAudio: false,
    );

    if (context.mounted) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 30),
          content: Text(
            isAr
                ? 'جارٍ تحويل صفحات PDF المتضررة/الممسوحة ضوئيًا وتشغيل OCR...'
                : 'Rasterizing scanned/damaged PDF pages for OCR recovery...',
          ),
        ),
      );
    }

    try {
      final batch =
          await ref.read(ocrSttIngestionServiceProvider).processPdfNeedsOcrPages(
                documentId: documentId,
                pdfPath: pdfPath,
                rasterizer: rasterizer,
                ocrService: ref.read(hybridOcrServiceProvider),
                allowCloudEscalation: allowCloud,
              );
      messenger.hideCurrentSnackBar();
      if (batch.extractedUnits > 0) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              isAr
                  ? 'تم استخراج نص ${batch.extractedUnits}/${batch.totalUnits} صفحات من ملف PDF عبر OCR بنجاح!'
                  : 'Recovered text from ${batch.extractedUnits}/${batch.totalUnits} PDF page(s) via OCR!',
            ),
          ),
        );
        return true;
      }
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          content: Text(
            isAr
                ? 'تعذر استخراج نص واضح من صفحات PDF (${allowCloud ? "دقة منخفضة أو فشل OCR" : "مطلوب موافقة المعالجة السحابية"}).'
                : 'Could not recover readable PDF text (${allowCloud ? "OCR failed/low confidence" : "cloud consent required"}).',
          ),
          action: SnackBarAction(
            label: isAr ? 'إعادة المحاولة' : 'Retry',
            onPressed: () {
              if (context.mounted) {
                runPdfOcrRecovery(
                  context: context,
                  ref: ref,
                  documentId: documentId,
                  pdfPath: pdfPath,
                );
              }
            },
          ),
        ),
      );
      return false;
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'تعذر تشغيل OCR لملف PDF: $e' : 'PDF OCR recovery failed: $e',
          ),
        ),
      );
      return false;
    }
  }

  /// Opens the native Android file picker, ingests the chosen file into
  /// [DocumentKnowledgeRepository], and automatically triggers OCR (images) or
  /// STT (audio). Returns the imported `documentId`, or `null` if cancelled.
  static Future<String?> pickAndImportFile(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: supportedExtensions,
        withData: false,
      );
      if (result == null || result.files.isEmpty) {
        return null;
      }
      final pickedPath = result.files.single.path;
      if (pickedPath == null || pickedPath.trim().isEmpty) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              isAr
                  ? 'تعذر قراءة مسار الملف المختار.'
                  : 'Could not access the selected file path.',
            ),
          ),
        );
        return null;
      }

      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            isAr
                ? 'جارٍ استيراد وفهرسة الملف محليًا...'
                : 'Importing and indexing document locally...',
          ),
        ),
      );

      final repo = ref.read(documentKnowledgeRepositoryProvider);
      final outcome = await repo.importAndExtractDocument(
        sourcePath: pickedPath,
      );

      final ext = p.extension(pickedPath).toLowerCase().replaceFirst('.', '');
      if (imageExtensions.contains(ext) || audioExtensions.contains(ext)) {
        final storedDoc = await repo.getDocument(outcome.documentId);
        final effectivePath = storedDoc?.localPath ?? pickedPath;
        if (context.mounted) {
          await runMultimodalExtraction(
            context: context,
            ref: ref,
            documentId: outcome.documentId,
            filePath: effectivePath,
            ext: ext,
          );
        }
      } else {
        final extResult = outcome.extractionResult;
        final status = extResult?.extractionStatus ?? '';
        final totalUnits = extResult?.totalUnits ?? 0;
        final extractedUnits = extResult?.extractedUnits ?? 0;
        final warnings = extResult?.warnings ?? const <String>[];
        final needsPdfOcr = ext == 'pdf' &&
            (status == 'needs_ocr' ||
                warnings.any(
                  (w) =>
                      w.contains('WARN_SCANNED_PAGE_NEEDS_OCR') ||
                      w.contains('WARN_ARABIC_FONT_GARBLE') ||
                      w.contains('WARN_QUARANTINED_UNIT'),
                ));
        final hasQualityIssue = status == 'needs_ocr' ||
            status == 'low_quality' ||
            status == 'partial' ||
            status == 'failed' ||
            warnings.any(
              (w) =>
                  w.contains('WARN_QUARANTINED_UNIT') ||
                  w.contains('WARN_ARABIC_FONT_GARBLE') ||
                  w.contains('WARN_SCANNED_PAGE_NEEDS_OCR'),
            );

        if (outcome.deduplicated) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                isAr
                    ? 'هذا الملف مرفوع مسبقًا وجاهز للتحليل.'
                    : 'This document is already imported and ready.',
              ),
            ),
          );
        } else if (hasQualityIssue) {
          final storedDoc = await repo.getDocument(outcome.documentId);
          final effectivePdfPath = storedDoc?.localPath ?? pickedPath;
          final allUnreadable = extractedUnits == 0;
          final canOfferPdfOcr =
              needsPdfOcr && ref.read(pdfPageRasterizerProvider).isAvailable;
          var autoRecovered = false;
          if (canOfferPdfOcr && context.mounted) {
            autoRecovered = await runPdfOcrRecovery(
              context: context,
              ref: ref,
              documentId: outcome.documentId,
              pdfPath: effectivePdfPath,
            );
          }
          if (!autoRecovered) {
            messenger.showSnackBar(
              SnackBar(
                duration: const Duration(seconds: 7),
                backgroundColor: Colors.orange.shade800,
                content: Text(
                  allUnreadable
                      ? (isAr
                          ? 'تم حفظ الملف، لكن لم يتم استخراج نص صالح للقراءة ($extractedUnits/$totalUnits). يلزم OCR أو إعادة الاستخراج قبل استخدامه في الأسئلة أو البطاقات.'
                          : 'Saved file, but no readable text could be extracted ($extractedUnits/$totalUnits). OCR or re-extraction is required before AI/Quiz use.')
                      : (isAr
                          ? 'تم استخراج جزء من الملف بنجاح ($extractedUnits/$totalUnits)، وتم عزل الوحدات التالفة أو الممسوحة ضوئيًا لحماية جودة الشرح والاختبارات.'
                          : 'Partially extracted ($extractedUnits/$totalUnits); damaged/scanned units were quarantined to protect AI & quiz quality.'),
                ),
                action: canOfferPdfOcr
                    ? SnackBarAction(
                        label: isAr ? 'تشغيل OCR' : 'Run OCR',
                        textColor: Colors.white,
                        onPressed: () {
                          if (context.mounted) {
                            runPdfOcrRecovery(
                              context: context,
                              ref: ref,
                              documentId: outcome.documentId,
                              pdfPath: effectivePdfPath,
                            );
                          }
                        },
                      )
                    : null,
              ),
            );
          }
        } else {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                isAr
                    ? 'تم رفع الملف وتحليله وفهرسته بنجاح!'
                    : 'Document imported, extracted, and indexed successfully!',
              ),
            ),
          );
        }
      }
      return outcome.documentId;
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'فشل استيراد الملف: $e' : 'Failed to import file: $e',
          ),
        ),
      );
      return null;
    }
  }

  /// Opens a dialog allowing the user to type or paste study text directly and
  /// ingest it through the exact same Knowledge Base pipeline.
  /// Returns the imported `documentId`, or `null` if cancelled.
  static Future<String?> showPasteNotesDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final titleCtrl = TextEditingController();
    final contentCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'إضافة نص دراسي مباشر' : 'Paste Study Notes'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: InputDecoration(
                  labelText: isAr ? 'عنوان الملاحظات' : 'Notes Title',
                  hintText: isAr ? 'مثال: ملخص الفصل الأول' : 'e.g. Chapter 1 Summary',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: contentCtrl,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: isAr ? 'الصق أو اكتب النص هنا' : 'Paste or type text here',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isAr ? 'حفظ وفهرسة' : 'Save & Index'),
          ),
        ],
      ),
    );

    final title = titleCtrl.text.trim();
    final body = contentCtrl.text.trim();
    titleCtrl.dispose();
    contentCtrl.dispose();

    if (confirmed != true || body.isEmpty) return null;

    try {
      final dir = await getTemporaryDirectory();
      final safeName = (title.isEmpty ? 'study_notes' : title)
          .replaceAll(RegExp(r'[^\w\u0600-\u06FF\-]+'), '_');
      final file = File(
        p.join(
          dir.path,
          '${safeName}_${DateTime.now().millisecondsSinceEpoch}.txt',
        ),
      );
      await file.writeAsString(body, flush: true);

      final repo = ref.read(documentKnowledgeRepositoryProvider);
      final outcome = await repo.importAndExtractDocument(
        sourcePath: file.path,
        titleOverride: title.isEmpty ? null : title,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isAr
                  ? 'تمت إضافة النص وفهرسته بنجاح!'
                  : 'Study notes added and indexed successfully!',
            ),
          ),
        );
      }
      return outcome.documentId;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isAr ? 'فشل حفظ النص: $e' : 'Failed to save notes: $e',
            ),
          ),
        );
      }
      return null;
    }
  }

  /// Maps internal extraction status codes (`completed`, `partial`, `needs_ocr`,
  /// `low_quality`, `failed`) into concise localized labels for UI badges.
  static String localizedExtractionStatus(String status, bool isAr) {
    return switch (status) {
      'completed' || 'extracted' => isAr ? 'جاهز' : 'Ready',
      'partial' => isAr ? 'مستخرج جزئيًا' : 'Partial',
      'needs_ocr' => isAr ? 'يحتاج OCR' : 'Needs OCR',
      'low_quality' => isAr ? 'جودة منخفضة' : 'Low Quality',
      'failed' => isAr ? 'تعذر الاستخراج' : 'Failed',
      _ => status,
    };
  }

  /// Whether a document is a PDF that could benefit from Android OCR recovery.
  static bool isPdfNeedingOcr(String fileExt, String extractionStatus) {
    final normalizedExt = fileExt.toLowerCase().replaceFirst('.', '');
    return normalizedExt == 'pdf' &&
        (extractionStatus == 'needs_ocr' ||
            extractionStatus == 'partial' ||
            extractionStatus == 'low_quality');
  }

  /// Automatically recovers any attached PDFs in [documentIds] that still have
  /// `pdf_page` units marked `needs_ocr` when Android `PdfRenderer` is available.
  /// Returns `true` if at least one PDF recovered readable text via OCR.
  static Future<bool> recoverPendingPdfOcrForDocuments({
    required BuildContext context,
    required WidgetRef ref,
    required Iterable<String> documentIds,
  }) async {
    final ids = documentIds.where((id) => id.trim().isNotEmpty).toSet().toList();
    if (ids.isEmpty || !ref.read(pdfPageRasterizerProvider).isAvailable) {
      return false;
    }

    final db = ref.read(appDatabaseProvider);
    final repo = ref.read(documentKnowledgeRepositoryProvider);
    var anyRecovered = false;

    for (final docId in ids) {
      if (!context.mounted) break;
      final doc = await repo.getDocument(docId);
      if (doc == null || !isPdfNeedingOcr(doc.fileExt, doc.extractionStatus)) {
        continue;
      }
      final docReports = await (db.select(db.documentUnitReports)
            ..where((r) => r.documentId.equals(docId)))
          .get();
      final hasPendingPages = docReports.any(
        (r) => r.unitType == 'pdf_page' && r.status == 'needs_ocr',
      );
      if (!hasPendingPages) continue;
      if (!context.mounted) break;
      final ok = await runPdfOcrRecovery(
        context: context,
        ref: ref,
        documentId: doc.id,
        pdfPath: doc.localPath,
      );
      if (ok) anyRecovered = true;
    }

    return anyRecovered;
  }
}
