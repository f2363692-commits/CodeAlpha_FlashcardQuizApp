import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

class PdfRasterizedPage {
  const PdfRasterizedPage({
    required this.pageNumber,
    required this.imagePath,
    required this.width,
    required this.height,
  });

  final int pageNumber;
  final String imagePath;
  final int width;
  final int height;
}

/// Thrown when Android native `PdfRenderer` is unavailable (e.g., Windows
/// desktop/test environment or missing platform channel).
class PdfRasterizationUnavailableException implements Exception {
  const PdfRasterizationUnavailableException(this.message);
  final String message;

  @override
  String toString() => 'PdfRasterizationUnavailableException: $message';
}

abstract class PdfPageRasterizerBridge {
  bool get isSupportedOnCurrentPlatform;

  Future<PdfRasterizedPage> renderPage({
    required String pdfPath,
    required int pageNumber,
    required String outputPath,
    int dpi = 200,
  });
}

/// Android `PdfRenderer` MethodChannel bridge (`com.flashcardquiz.flashcard_quiz_app/pdf_renderer`).
///
/// Degrades cleanly with [PdfRasterizationUnavailableException] on Windows and
/// headless test hosts where Android `PdfRenderer` is not registered.
class MethodChannelPdfPageRasterizerBridge implements PdfPageRasterizerBridge {
  const MethodChannelPdfPageRasterizerBridge({
    MethodChannel? channel,
  }) : _channel = channel ??
            const MethodChannel(
              'com.flashcardquiz.flashcard_quiz_app/pdf_renderer',
            );

  final MethodChannel _channel;

  @override
  bool get isSupportedOnCurrentPlatform => Platform.isAndroid;

  @override
  Future<PdfRasterizedPage> renderPage({
    required String pdfPath,
    required int pageNumber,
    required String outputPath,
    int dpi = 200,
  }) async {
    if (!isSupportedOnCurrentPlatform) {
      throw const PdfRasterizationUnavailableException(
        'Native PdfRenderer is only available on Android.',
      );
    }

    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'renderPage',
        <String, Object?>{
          'pdfPath': pdfPath,
          'pageNumber': pageNumber,
          'dpi': dpi,
          'outputPath': outputPath,
        },
      );
      if (raw == null || raw['outputPath'] == null) {
        throw StateError('PdfRenderer returned empty response for page $pageNumber.');
      }
      return PdfRasterizedPage(
        pageNumber: (raw['pageNumber'] as num?)?.toInt() ?? pageNumber,
        imagePath: raw['outputPath'].toString(),
        width: (raw['width'] as num?)?.toInt() ?? 0,
        height: (raw['height'] as num?)?.toInt() ?? 0,
      );
    } on MissingPluginException {
      throw const PdfRasterizationUnavailableException(
        'Android PdfRenderer channel is not registered in this host.',
      );
    }
  }
}

/// Coordinates safe page-by-page rasterization of damaged/scanned PDF pages
/// into temporary PNG files for [HybridOcrService] consumption.
class PdfPageRasterizer {
  PdfPageRasterizer({
    PdfPageRasterizerBridge? bridge,
  }) : _bridge = bridge ?? const MethodChannelPdfPageRasterizerBridge();

  final PdfPageRasterizerBridge _bridge;

  bool get isAvailable => _bridge.isSupportedOnCurrentPlatform;

  Future<List<PdfRasterizedPage>> rasterizePages({
    required String pdfPath,
    required List<int> pageNumbers,
    required Directory workDir,
    int dpi = 150,
    String imageFormat = 'jpg',
  }) async {
    if (pageNumbers.isEmpty) return const <PdfRasterizedPage>[];
    if (!await File(pdfPath).exists()) {
      throw FileSystemException('PDF file not found for rasterization.', pdfPath);
    }

    final ext = imageFormat.toLowerCase() == 'png' ? 'png' : 'jpg';
    final out = <PdfRasterizedPage>[];
    for (final pageNum in pageNumbers) {
      final outPath = p.join(workDir.path, 'pdf_page_$pageNum.$ext');
      final rendered = await _bridge.renderPage(
        pdfPath: pdfPath,
        pageNumber: pageNum,
        outputPath: outPath,
        dpi: dpi,
      );
      out.add(rendered);
    }
    return out;
  }
}
