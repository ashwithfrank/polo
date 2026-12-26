package com.aos.polo

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.common.PDRectangle
import com.tom_roush.pdfbox.pdmodel.graphics.image.JPEGFactory
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Makes a PDF smaller by drawing every page as a JPEG picture and building a
 * new PDF from those pictures. Text can no longer be selected afterwards.
 */
object PdfCompress {
    private var ready = false

    private fun init(context: Context) {
        if (!ready) {
            PDFBoxResourceLoader.init(context.applicationContext)
            ready = true
        }
    }

    /**
     * [dpi] is how sharp the pages are drawn and [quality] the JPEG quality.
     * [onPage] is called with (page number, page count) before each page.
     * Throws SecurityException for a PDF that has a password.
     */
    fun compress(
        context: Context,
        input: String,
        output: String,
        dpi: Int,
        quality: Int,
        onPage: (Int, Int) -> Unit,
    ) {
        init(context)
        ParcelFileDescriptor.open(File(input), ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
            PdfRenderer(fd).use { renderer ->
                // Finished pages wait in temporary files, so long PDFs don't fill the memory.
                PDDocument(MemoryUsageSetting.setupTempFileOnly()).use { doc ->
                    for (i in 0 until renderer.pageCount) {
                        onPage(i + 1, renderer.pageCount)
                        renderer.openPage(i).use { page ->
                            // Page sizes are in points, 72 to an inch.
                            var scale = dpi / 72f
                            val longest = max(page.width, page.height) * scale
                            if (longest > 3000f) scale *= 3000f / longest

                            val bitmap = Bitmap.createBitmap(
                                max((page.width * scale).roundToInt(), 1),
                                max((page.height * scale).roundToInt(), 1),
                                Bitmap.Config.ARGB_8888
                            )
                            bitmap.eraseColor(Color.WHITE)
                            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_PRINT)

                            val jpeg = ByteArrayOutputStream()
                            bitmap.compress(Bitmap.CompressFormat.JPEG, quality, jpeg)
                            bitmap.recycle()

                            val width = page.width.toFloat()
                            val height = page.height.toFloat()
                            val copy = PDPage(PDRectangle(width, height))
                            doc.addPage(copy)
                            val image = JPEGFactory.createFromStream(
                                doc, ByteArrayInputStream(jpeg.toByteArray())
                            )
                            PDPageContentStream(doc, copy).use { it.drawImage(image, 0f, 0f, width, height) }
                        }
                    }
                    doc.save(File(output))
                }
            }
        }
    }
}
