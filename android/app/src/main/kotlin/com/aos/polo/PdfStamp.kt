package com.aos.polo

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.text.TextPaint
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.font.PDFont
import com.tom_roush.pdfbox.pdmodel.font.PDType1Font
import com.tom_roush.pdfbox.pdmodel.graphics.image.LosslessFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject
import com.tom_roush.pdfbox.pdmodel.graphics.state.PDExtendedGraphicsState
import com.tom_roush.pdfbox.util.Matrix
import java.io.File
import kotlin.math.ceil
import kotlin.math.min

/** Draws a watermark or page numbers on every page of a PDF, on the phone. */
object PdfStamp {
    private var ready = false

    private fun init(context: Context) {
        if (!ready) {
            PDFBoxResourceLoader.init(context.applicationContext)
            ready = true
        }
    }

    /** Text drawn as a picture, with its size on the page in points. */
    private class Picture(val image: PDImageXObject, val width: Float, val height: Float, val drop: Float)

    /** False for text the built-in PDF font has no letters for, such as Kannada or Hindi. */
    private fun builtIn(font: PDFont, text: String): Boolean = try {
        font.getStringWidth(text)
        true
    } catch (e: Exception) {
        false
    }

    /** Draws [text] with the phone's fonts, sharp enough to zoom into. */
    private fun picture(doc: PDDocument, text: String, size: Float, ink: Int, bold: Boolean): Picture {
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            textSize = size
            color = ink
            typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        }
        // Four pixels to a point, less for very long or very large text.
        val longest = maxOf(paint.measureText(text), size * 2)
        val scale = min(4f, 3000f / longest)
        paint.textSize = size * scale
        val metrics = paint.fontMetrics
        val pad = ceil(size * scale * 0.2f)
        val width = ceil(paint.measureText(text) + pad * 2).toInt().coerceAtLeast(1)
        val height = ceil(metrics.bottom - metrics.top).toInt().coerceAtLeast(1)
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        Canvas(bitmap).drawText(text, pad, -metrics.top, paint)
        val image = LosslessFactory.createFromImage(doc, bitmap)
        bitmap.recycle()
        return Picture(image, width / scale, height / scale, metrics.bottom / scale)
    }

    /** Diagonal (or any angle) text across the middle of every page. */
    fun watermark(
        context: Context, input: String, output: String,
        text: String, size: Float, opacity: Float, angle: Double
    ) {
        init(context)
        PDDocument.load(File(input)).use { doc ->
            val font = PDType1Font.HELVETICA_BOLD
            val state = PDExtendedGraphicsState()
            state.nonStrokingAlphaConstant = opacity
            val drawn =
                if (builtIn(font, text)) null
                else picture(doc, text, size, Color.rgb(128, 128, 128), true)
            val textWidth = if (drawn == null) font.getStringWidth(text) / 1000f * size else 0f
            val rad = Math.toRadians(angle)
            for (page in doc.pages) {
                val box = page.mediaBox
                val cx = box.lowerLeftX + box.width / 2f
                val cy = box.lowerLeftY + box.height / 2f
                PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true).use { cs ->
                    cs.setGraphicsStateParameters(state)
                    if (drawn == null) {
                        cs.setNonStrokingColor(128, 128, 128)
                        cs.beginText()
                        cs.setFont(font, size)
                        cs.setTextMatrix(Matrix.getRotateInstance(rad, cx, cy))
                        cs.newLineAtOffset(-textWidth / 2f, -size / 3f)
                        cs.showText(text)
                        cs.endText()
                    } else {
                        cs.transform(Matrix.getRotateInstance(rad, cx, cy))
                        cs.drawImage(
                            drawn.image, -drawn.width / 2f, -size / 3f - drawn.drop,
                            drawn.width, drawn.height
                        )
                    }
                }
            }
            doc.save(File(output))
        }
    }

    /**
     * Numbers every page. [format] may contain {n} and {total}.
     * [position] is 0 to 5: bottom left, bottom center, bottom right, top left, top center, top right.
     */
    fun pageNumbers(
        context: Context, input: String, output: String,
        format: String, position: Int, size: Float, start: Int
    ) {
        init(context)
        PDDocument.load(File(input)).use { doc ->
            val font = PDType1Font.HELVETICA
            val total = doc.numberOfPages
            val margin = 24f
            var index = 0
            for (page in doc.pages) {
                val label = format
                    .replace("{n}", (start + index).toString())
                    .replace("{total}", (total + start - 1).toString())
                index++
                val box = page.mediaBox
                val drawn =
                    if (builtIn(font, label)) null
                    else picture(doc, label, size, Color.BLACK, false)
                val w = drawn?.width ?: (font.getStringWidth(label) / 1000f * size)
                val x = when (position % 3) {
                    0 -> box.lowerLeftX + margin
                    1 -> box.lowerLeftX + box.width / 2f - w / 2f
                    else -> box.upperRightX - margin - w
                }
                val y = if (position < 3) box.lowerLeftY + margin else box.upperRightY - margin - size
                PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true).use { cs ->
                    if (drawn == null) {
                        cs.setNonStrokingColor(0, 0, 0)
                        cs.beginText()
                        cs.setFont(font, size)
                        cs.newLineAtOffset(x, y)
                        cs.showText(label)
                        cs.endText()
                    } else {
                        cs.drawImage(drawn.image, x, y - drawn.drop, drawn.width, drawn.height)
                    }
                }
            }
            doc.save(File(output))
        }
    }
}
