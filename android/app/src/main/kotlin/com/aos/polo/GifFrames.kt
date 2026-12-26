package com.aos.polo

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max
import kotlin.math.roundToInt

/** Reads still frames out of a video, ready to be put together into a GIF. */
object GifFrames {
    val cancelled = AtomicBoolean(false)

    /**
     * Saves [count] frames, [fps] a second from [startMs], into [outDir] as raw
     * RGBA pixels named 0.rgba, 1.rgba and so on. [maxSide] limits the longest
     * side. Returns the frame width, height and number of frames saved.
     */
    fun extract(
        input: String,
        outDir: String,
        startMs: Long,
        count: Int,
        fps: Int,
        maxSide: Int,
        onFrame: (Int) -> Unit,
    ): Map<String, Int> {
        cancelled.set(false)
        val retriever = MediaMetadataRetriever()
        var width = 0
        var height = 0
        var saved = 0
        try {
            retriever.setDataSource(input)
            for (i in 0 until count) {
                if (cancelled.get()) break
                val timeUs = (startMs + i * 1000L / fps) * 1000L
                val frame = retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST)
                    ?: continue
                if (width == 0) {
                    val scale = minOf(1f, maxSide.toFloat() / max(frame.width, frame.height))
                    width = max((frame.width * scale).roundToInt(), 1)
                    height = max((frame.height * scale).roundToInt(), 1)
                }
                var small = Bitmap.createScaledBitmap(frame, width, height, true)
                if (small.config != Bitmap.Config.ARGB_8888) {
                    small = small.copy(Bitmap.Config.ARGB_8888, false)
                }
                val pixels = ByteBuffer.allocate(width * height * 4)
                small.copyPixelsToBuffer(pixels)
                FileOutputStream(File(outDir, "$saved.rgba")).use { it.write(pixels.array()) }
                saved++
                onFrame(saved)
            }
        } finally {
            retriever.release()
        }
        return mapOf("width" to width, "height" to height, "frames" to saved)
    }
}
