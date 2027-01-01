package com.aos.polo

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.os.Build
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextPaint
import android.text.style.ForegroundColorSpan
import android.text.style.StyleSpan
import android.text.style.TypefaceSpan
import android.text.style.UnderlineSpan
import java.io.File

/**
 * Turns blocks of text into a PDF using the phone's own fonts, so any language
 * the phone can show (Kannada, Hindi, Tamil, Urdu, Chinese and so on) is drawn.
 * Sizes are in PDF points.
 */
object TextPdf {
    private const val MARGIN = 40
    private const val MAX_PAGES = 5000

    private class Writer(val doc: PdfDocument, val width: Int, val height: Int) {
        private var page: PdfDocument.Page? = null
        private var number = 0
        var y = MARGIN.toFloat()
        val bottom = (height - MARGIN).toFloat()

        val canvas: Canvas
            get() = (page ?: newPage()).canvas

        private fun newPage(): PdfDocument.Page {
            if (number >= MAX_PAGES) throw IllegalStateException("too_long")
            number++
            val p = doc.startPage(PdfDocument.PageInfo.Builder(width, height, number).create())
            page = p
            y = MARGIN.toFloat()
            return p
        }

        fun nextPage() {
            finish()
            newPage()
        }

        fun finish() {
            page?.let { doc.finishPage(it) }
            page = null
        }

        fun space(points: Float) {
            // A new page is only started when something has to be drawn on it,
            // so trailing blank lines don't add an empty page.
            canvas
            y += points
        }

        fun ensurePage() {
            canvas
        }
    }

    fun create(blocks: List<*>, output: String, width: Int, height: Int, size: Float) {
        val doc = PdfDocument()
        try {
            val w = Writer(doc, width, height)
            w.ensurePage()
            for (raw in blocks) {
                val block = raw as? Map<*, *> ?: continue
                when (block["type"]) {
                    "space" -> w.space((block["height"] as Number).toFloat())
                    "rule" -> rule(w)
                    else -> text(w, block, size)
                }
            }
            w.finish()
            File(output).outputStream().use { doc.writeTo(it) }
        } finally {
            doc.close()
        }
    }

    private fun rule(w: Writer) {
        w.space(6f)
        if (w.y >= w.bottom) w.nextPage()
        val line = Paint().apply {
            color = Color.GRAY
            strokeWidth = 0.8f
        }
        w.canvas.drawLine(MARGIN.toFloat(), w.y, (w.width - MARGIN).toFloat(), w.y, line)
        w.space(6f)
    }

    private fun newPaint(size: Float) =
        TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG or Paint.LINEAR_TEXT_FLAG).apply {
            textSize = size
            color = Color.BLACK
        }

    private fun layout(text: CharSequence, paint: TextPaint, width: Int): StaticLayout {
        val builder = StaticLayout.Builder.obtain(text, 0, text.length, paint, width)
            .setLineSpacing(2f, 1f)
        // Gives tall letters and vowel signs from other scripts enough room.
        if (Build.VERSION.SDK_INT >= 28) builder.setUseLineSpacingFromFallbacks(true)
        return builder.build()
    }

    private fun styled(spans: List<*>, quote: Boolean): CharSequence {
        val out = SpannableStringBuilder()
        for (raw in spans) {
            val span = raw as? Map<*, *> ?: continue
            val start = out.length
            out.append(span["text"] as? String ?: "")
            val end = out.length
            if (start == end) continue
            fun add(what: Any) = out.setSpan(what, start, end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            val bold = span["bold"] == true
            val italic = span["italic"] == true
            if (bold || italic) {
                add(
                    StyleSpan(
                        if (bold && italic) Typeface.BOLD_ITALIC
                        else if (bold) Typeface.BOLD else Typeface.ITALIC
                    )
                )
            }
            if (span["mono"] == true) add(TypefaceSpan("monospace"))
            if (span["link"] == true) {
                add(ForegroundColorSpan(Color.rgb(25, 118, 210)))
                add(UnderlineSpan())
            } else if (quote) {
                add(ForegroundColorSpan(Color.rgb(97, 97, 97)))
            }
        }
        return out
    }

    private fun text(w: Writer, block: Map<*, *>, base: Float) {
        val quote = block["quote"] == true
        val code = block["code"] == true
        val size = base * ((block["scale"] as? Number)?.toFloat() ?: 1f)
        val indent = (block["indent"] as? Number)?.toFloat() ?: 0f
        val before = (block["before"] as? Number)?.toFloat() ?: 0f
        val after = (block["after"] as? Number)?.toFloat() ?: 0f
        val marker = block["marker"] as? String

        val paint = newPaint(size)
        if (code) paint.typeface = Typeface.MONOSPACE

        val inset = when {
            marker != null -> 18f
            quote -> 10f
            code -> 8f
            else -> 0f
        }
        val left = MARGIN + indent + inset
        val room = (w.width - MARGIN - left - if (code) 8f else 0f).toInt().coerceAtLeast(40)
        val layout = layout(styled(block["spans"] as? List<*> ?: emptyList<Any>(), quote), paint, room)

        if (before > 0) w.space(before)
        if (code) w.space(8f)

        // A long block carries on over as many pages as it needs, split between lines.
        var line = 0
        while (line < layout.lineCount) {
            w.ensurePage()
            val top = layout.getLineTop(line)
            var end = line
            while (end < layout.lineCount && w.y + layout.getLineBottom(end) - top <= w.bottom) end++
            if (end == line) {
                if (w.y > MARGIN) {
                    w.nextPage()
                    continue
                }
                end = line + 1
            }
            val tall = (layout.getLineBottom(end - 1) - top).toFloat()
            val canvas = w.canvas

            if (code) {
                val fill = Paint().apply { color = Color.rgb(238, 238, 238) }
                canvas.drawRect(
                    left - 8f, w.y - if (line == 0) 8f else 0f,
                    (w.width - MARGIN).toFloat(),
                    w.y + tall + if (end == layout.lineCount) 8f else 0f,
                    fill
                )
            }
            if (quote) {
                val bar = Paint().apply { color = Color.rgb(158, 158, 158) }
                val x = MARGIN + indent
                canvas.drawRect(x, w.y, x + 2.5f, w.y + tall, bar)
            }
            if (marker != null && line == 0) {
                canvas.drawText(
                    marker, MARGIN + indent,
                    w.y + layout.getLineBaseline(0) - top, newPaint(size)
                )
            }

            canvas.save()
            canvas.translate(left, w.y - top)
            canvas.clipRect(-4f, top.toFloat(), room + 4f, top + tall)
            layout.draw(canvas)
            canvas.restore()

            w.y += tall
            line = end
            if (line < layout.lineCount) w.nextPage()
        }

        if (code) w.space(8f)
        if (after > 0) w.space(after)
    }
}
