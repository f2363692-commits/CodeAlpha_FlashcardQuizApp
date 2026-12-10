package com.flashcardquiz.flashcard_quiz_app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Native Android PdfRenderer bridge for rasterizing scanned or font-garbled PDF
 * pages into high-resolution PNG images for [HybridOcrService] without bundling
 * any heavy native PDFium/C++ library into the APK.
 */
class PdfRendererChannel(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "com.flashcardquiz.flashcard_quiz_app/pdf_renderer"
        private const val MAX_BITMAP_EDGE_PX = 1500
        private const val MIN_BITMAP_EDGE_PX = 320
    }

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "renderPage" -> {
                val pdfPath = call.argument<String>("pdfPath")
                val pageNumber = call.argument<Int>("pageNumber") ?: 1 // 1-based
                val dpi = call.argument<Int>("dpi") ?: 200
                val outputPath = call.argument<String>("outputPath")
                if (pdfPath.isNullOrBlank() || outputPath.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "pdfPath and outputPath are required.", null)
                    return
                }
                executor.execute {
                    try {
                        val rendered = renderPageToPng(pdfPath, pageNumber, dpi, outputPath)
                        mainHandler.post { result.success(rendered) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("PDF_RENDER_FAILED", e.message ?: "PdfRenderer error", null)
                        }
                    }
                }
            }

            "getPageCount" -> {
                val pdfPath = call.argument<String>("pdfPath")
                if (pdfPath.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "pdfPath is required.", null)
                    return
                }
                executor.execute {
                    var pfd: ParcelFileDescriptor? = null
                    var renderer: PdfRenderer? = null
                    try {
                        val file = File(pdfPath)
                        pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
                        renderer = PdfRenderer(pfd)
                        val count = renderer.pageCount
                        mainHandler.post { result.success(count) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("PDF_COUNT_FAILED", e.message ?: "PdfRenderer error", null)
                        }
                    } finally {
                        try { renderer?.close() } catch (_: Exception) {}
                        try { pfd?.close() } catch (_: Exception) {}
                    }
                }
            }

            else -> result.notImplemented()
        }
    }

    private fun renderPageToPng(
        pdfPath: String,
        pageNumber: Int,
        dpi: Int,
        outputPath: String,
    ): Map<String, Any> {
        val file = File(pdfPath)
        if (!file.exists()) {
            throw IllegalArgumentException("PDF file does not exist: $pdfPath")
        }

        var pfd: ParcelFileDescriptor? = null
        var renderer: PdfRenderer? = null
        var page: PdfRenderer.Page? = null
        var bitmap: Bitmap? = null

        try {
            pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            renderer = PdfRenderer(pfd)
            val totalPages = renderer.pageCount
            val zeroIdx = pageNumber - 1
            if (zeroIdx < 0 || zeroIdx >= totalPages) {
                throw IndexOutOfBoundsException(
                    "Requested page $pageNumber out of range 1..$totalPages",
                )
            }

            page = renderer.openPage(zeroIdx)
            val clampedDpi = dpi.coerceIn(72, 300)
            var width = (page.width * clampedDpi / 72.0).roundToInt().coerceAtLeast(MIN_BITMAP_EDGE_PX)
            var height = (page.height * clampedDpi / 72.0).roundToInt().coerceAtLeast(MIN_BITMAP_EDGE_PX)

            val maxSide = maxOf(width, height)
            if (maxSide > MAX_BITMAP_EDGE_PX) {
                val scale = MAX_BITMAP_EDGE_PX.toDouble() / maxSide.toDouble()
                width = min(MAX_BITMAP_EDGE_PX, (width * scale).roundToInt().coerceAtLeast(1))
                height = min(MAX_BITMAP_EDGE_PX, (height * scale).roundToInt().coerceAtLeast(1))
            }

            bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            canvas.drawColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)

            val outFile = File(outputPath)
            outFile.parentFile?.mkdirs()
            val isJpeg = outputPath.endsWith(".jpg", ignoreCase = true) ||
                outputPath.endsWith(".jpeg", ignoreCase = true)
            FileOutputStream(outFile).use { fos ->
                if (isJpeg) {
                    bitmap.compress(Bitmap.CompressFormat.JPEG, 82, fos)
                } else {
                    bitmap.compress(Bitmap.CompressFormat.PNG, 95, fos)
                }
            }

            return mapOf(
                "outputPath" to outFile.absolutePath,
                "width" to width,
                "height" to height,
                "pageNumber" to pageNumber,
                "pageCount" to totalPages,
            )
        } finally {
            try { bitmap?.recycle() } catch (_: Exception) {}
            try { page?.close() } catch (_: Exception) {}
            try { renderer?.close() } catch (_: Exception) {}
            try { pfd?.close() } catch (_: Exception) {}
        }
    }
}
