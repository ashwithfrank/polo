package com.aos.polo

import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.File
import java.nio.ByteBuffer

/**
 * Reads subtitle tracks that are stored inside a video (MKV, MP4) and writes
 * one of them out as a normal .srt file. Uses Android's own MediaExtractor,
 * so no extra library is needed. Picture-based subtitles (PGS, DVD) can't be
 * turned into text and are not listed.
 */
object SubtitleExtractor {

    private fun isText(mime: String): Boolean {
        val m = mime.lowercase()
        return m.contains("subrip") || m.contains("ssa") || m.contains("ass") ||
            m.contains("vtt") || m.contains("3gpp") || m.contains("tx3g") ||
            m == "text/plain"
    }

    fun list(path: String): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        val ex = MediaExtractor()
        try {
            ex.setDataSource(path)
            for (i in 0 until ex.trackCount) {
                val f = ex.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: continue
                if (!isText(mime)) continue
                val lang = if (f.containsKey(MediaFormat.KEY_LANGUAGE)) f.getString(MediaFormat.KEY_LANGUAGE) ?: "" else ""
                out.add(mapOf("index" to i, "mime" to mime, "language" to lang))
            }
        } finally {
            ex.release()
        }
        return out
    }

    private class Cue(val startUs: Long, val text: String)

    /** Writes track [index] of [path] to [output] as SubRip. Returns the cue count. */
    fun extract(path: String, index: Int, output: String): Int {
        val ex = MediaExtractor()
        val cues = ArrayList<Cue>()
        try {
            ex.setDataSource(path)
            val mime = (ex.getTrackFormat(index).getString(MediaFormat.KEY_MIME) ?: "").lowercase()
            ex.selectTrack(index)
            var buf = ByteBuffer.allocate(64 * 1024)
            while (true) {
                val size = ex.sampleSize.toInt()
                if (size < 0) break
                if (size > buf.capacity()) buf = ByteBuffer.allocate(size)
                buf.clear()
                val n = ex.readSampleData(buf, 0)
                if (n < 0) break
                val bytes = ByteArray(n)
                buf.position(0)
                buf.get(bytes, 0, n)
                val text = decode(bytes, mime)
                if (text.isNotBlank()) cues.add(Cue(ex.sampleTime, text))
                if (!ex.advance()) break
            }
        } finally {
            ex.release()
        }

        val sb = StringBuilder()
        var n = 0
        for ((i, c) in cues.withIndex()) {
            val next = if (i + 1 < cues.size) cues[i + 1].startUs else Long.MAX_VALUE
            // The extractor gives start times only, so the end is estimated from
            // the reading time of the line, and never runs into the next one.
            val readUs = (c.text.length * 70_000L).coerceIn(1_500_000L, 6_000_000L)
            val end = minOf(c.startUs + readUs, if (next == Long.MAX_VALUE) Long.MAX_VALUE else next - 10_000L)
            if (end <= c.startUs) continue
            n++
            sb.append(n).append('\n')
                .append(stamp(c.startUs)).append(" --> ").append(stamp(end)).append('\n')
                .append(c.text).append("\n\n")
        }
        File(output).parentFile?.mkdirs()
        File(output).writeText(sb.toString(), Charsets.UTF_8)
        return n
    }

    private fun decode(bytes: ByteArray, mime: String): String {
        if (mime.contains("3gpp") || mime.contains("tx3g")) {
            if (bytes.size < 2) return ""
            val len = ((bytes[0].toInt() and 0xFF) shl 8) or (bytes[1].toInt() and 0xFF)
            val end = minOf(bytes.size, 2 + len)
            return String(bytes, 2, end - 2, Charsets.UTF_8).trim()
        }
        var s = String(bytes, Charsets.UTF_8).trim()
        if (mime.contains("ssa") || mime.contains("ass")) {
            // ReadOrder,Layer,Style,Name,MarginL,MarginR,MarginV,Effect,Text
            var commas = 0
            var cut = -1
            for ((i, ch) in s.withIndex()) {
                if (ch == ',') { commas++; if (commas == 8) { cut = i + 1; break } }
            }
            if (cut > 0) s = s.substring(cut)
            s = s.replace(Regex("\\{[^}]*\\}"), "").replace("\\N", "\n").replace("\\n", "\n").replace("\\h", " ")
        }
        return s.trim()
    }

    private fun stamp(us: Long): String {
        val ms = us / 1000
        val h = ms / 3_600_000
        val m = (ms / 60_000) % 60
        val s = (ms / 1000) % 60
        val x = ms % 1000
        return "%02d:%02d:%02d,%03d".format(h, m, s, x)
    }
}
