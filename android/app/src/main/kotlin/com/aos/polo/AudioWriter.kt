package com.aos.polo

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Build
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Saves the sound of an audio or video file as WAV, FLAC or OGG (Opus), using
 * only the phone's own codecs.
 */
object AudioWriter {
    val cancelled = AtomicBoolean(false)

    class NoSound : Exception()
    class Cancelled : Exception()

    private const val WAIT_US = 10_000L

    /** Which of the extra formats this phone can write. */
    fun formats(): List<String> {
        val out = mutableListOf("wav")
        if (hasEncoder(MediaFormat.MIMETYPE_AUDIO_FLAC)) out.add("flac")
        if (Build.VERSION.SDK_INT >= 29 && hasEncoder("audio/opus")) out.add("ogg")
        if (hasEncoder(MediaFormat.MIMETYPE_VIDEO_HEVC)) out.add("h265")
        return out
    }

    private fun hasEncoder(type: String): Boolean =
        MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.any { info ->
            info.isEncoder && info.supportedTypes.any { it.equals(type, ignoreCase = true) }
        }

    fun convert(input: String, output: String, format: String, onProgress: (Int) -> Unit) {
        cancelled.set(false)
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        var sink: Sink? = null
        var done = false
        try {
            extractor.setDataSource(input)
            var source: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                if (f.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                    extractor.selectTrack(i)
                    source = f
                    break
                }
            }
            val track = source ?: throw NoSound()
            val durationUs =
                if (track.containsKey(MediaFormat.KEY_DURATION)) track.getLong(MediaFormat.KEY_DURATION) else 0L

            val codec = MediaCodec.createDecoderByType(track.getString(MediaFormat.KEY_MIME)!!)
            decoder = codec
            codec.configure(track, null, null, 0)
            codec.start()

            var rate = track.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = track.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var isFloat = false
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var lastPercent = -1

            while (!outputDone) {
                if (cancelled.get()) throw Cancelled()

                if (!inputDone) {
                    val index = codec.dequeueInputBuffer(WAIT_US)
                    if (index >= 0) {
                        val size = extractor.readSampleData(codec.getInputBuffer(index)!!, 0)
                        if (size < 0) {
                            codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }

                val index = codec.dequeueOutputBuffer(info, WAIT_US)
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val f = codec.outputFormat
                    rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    isFloat = f.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                        f.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                } else if (index >= 0) {
                    if (info.size > 0) {
                        val buffer = codec.getOutputBuffer(index)!!
                        buffer.position(info.offset)
                        buffer.limit(info.offset + info.size)
                        // Surround sound is cut down to the front two channels.
                        val kept = minOf(channels, 2)
                        val pcm = toShorts(buffer, isFloat, channels, kept)
                        val target = sink ?: newSink(format, output, rate, kept).also { sink = it }
                        target.write(pcm)
                        if (durationUs > 0) {
                            val percent = (info.presentationTimeUs * 100 / durationUs).toInt().coerceIn(0, 99)
                            if (percent != lastPercent) {
                                lastPercent = percent
                                onProgress(percent)
                            }
                        }
                    }
                    codec.releaseOutputBuffer(index, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outputDone = true
                }
            }

            (sink ?: throw NoSound()).finish()
            done = true
        } finally {
            try { decoder?.stop() } catch (e: Exception) {}
            try { decoder?.release() } catch (e: Exception) {}
            sink?.close()
            extractor.release()
            if (!done) File(output).delete()
        }
    }

    private fun toShorts(buffer: ByteBuffer, isFloat: Boolean, channels: Int, kept: Int): ShortArray {
        buffer.order(ByteOrder.nativeOrder())
        val total = buffer.remaining() / (if (isFloat) 4 else 2)
        val frames = total / channels
        val out = ShortArray(frames * kept)
        val start = buffer.position()
        for (frame in 0 until frames) {
            for (c in 0 until kept) {
                val at = frame * channels + c
                out[frame * kept + c] = if (isFloat) {
                    (buffer.getFloat(start + at * 4).coerceIn(-1f, 1f) * 32767f).toInt().toShort()
                } else {
                    buffer.getShort(start + at * 2)
                }
            }
        }
        return out
    }

    private fun newSink(format: String, output: String, rate: Int, channels: Int): Sink =
        when (format) {
            "flac" -> FlacSink(output, rate, channels)
            "ogg" -> OggSink(output, rate, channels)
            else -> WavSink(output, rate, channels)
        }

    private fun bytesOf(pcm: ShortArray): ByteArray {
        val bytes = ByteBuffer.allocate(pcm.size * 2).order(ByteOrder.LITTLE_ENDIAN)
        bytes.asShortBuffer().put(pcm)
        return bytes.array()
    }

    private interface Sink {
        fun write(pcm: ShortArray)
        fun finish()
        fun close()
    }

    private class WavSink(path: String, private val rate: Int, private val channels: Int) : Sink {
        private val file = RandomAccessFile(path, "rw")
        private var written = 0L
        private var closed = false

        init {
            file.setLength(0)
            file.write(ByteArray(44)) // The header is filled in at the end.
        }

        override fun write(pcm: ShortArray) {
            val bytes = bytesOf(pcm)
            written += bytes.size
            // A WAV file can't describe more than 4 GB.
            if (written > 0xFFFFFFFFL - 44) throw IllegalStateException("Too long for a WAV file")
            file.write(bytes)
        }

        override fun finish() {
            val h = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
            h.put("RIFF".toByteArray()).putInt((36 + written).toInt()).put("WAVE".toByteArray())
            h.put("fmt ".toByteArray()).putInt(16).putShort(1).putShort(channels.toShort())
            h.putInt(rate).putInt(rate * channels * 2).putShort((channels * 2).toShort()).putShort(16)
            h.put("data".toByteArray()).putInt(written.toInt())
            file.seek(0)
            file.write(h.array())
            close()
        }

        override fun close() {
            if (!closed) {
                closed = true
                file.close()
            }
        }
    }

    /** Shared by FLAC and OGG: feeds sound into an encoder and hands on what comes out. */
    private abstract class EncoderSink(format: MediaFormat, private val rate: Int, private val channels: Int) : Sink {
        private val encoder = MediaCodec.createEncoderByType(format.getString(MediaFormat.KEY_MIME)!!)
        private val info = MediaCodec.BufferInfo()
        private var released = false
        protected var framesIn = 0L

        init {
            encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            encoder.start()
        }

        abstract fun onFormat(format: MediaFormat)
        abstract fun onData(data: ByteBuffer, info: MediaCodec.BufferInfo)

        override fun write(pcm: ShortArray) {
            val bytes = bytesOf(pcm)
            var offset = 0
            while (offset < bytes.size) {
                if (cancelled.get()) throw Cancelled()
                val index = encoder.dequeueInputBuffer(WAIT_US)
                if (index >= 0) {
                    val buffer = encoder.getInputBuffer(index)!!
                    buffer.clear()
                    val frameSize = channels * 2
                    val size = minOf(buffer.capacity() / frameSize * frameSize, bytes.size - offset)
                    buffer.put(bytes, offset, size)
                    encoder.queueInputBuffer(index, 0, size, framesIn * 1_000_000L / rate, 0)
                    offset += size
                    framesIn += size / frameSize
                }
                drain(false)
            }
        }

        override fun finish() {
            var sent = false
            while (!sent) {
                if (cancelled.get()) throw Cancelled()
                val index = encoder.dequeueInputBuffer(WAIT_US)
                if (index >= 0) {
                    encoder.queueInputBuffer(
                        index, 0, 0, framesIn * 1_000_000L / rate, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                    )
                    sent = true
                }
                drain(false)
            }
            drain(true)
        }

        private fun drain(toEnd: Boolean) {
            var idle = 0
            while (true) {
                val index = encoder.dequeueOutputBuffer(info, WAIT_US)
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    onFormat(encoder.outputFormat)
                } else if (index >= 0) {
                    idle = 0
                    if (info.size > 0) {
                        val data = encoder.getOutputBuffer(index)!!
                        data.position(info.offset)
                        data.limit(info.offset + info.size)
                        onData(data, info)
                    }
                    encoder.releaseOutputBuffer(index, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                } else if (index == MediaCodec.INFO_TRY_AGAIN_LATER) {
                    if (!toEnd) return
                    if (cancelled.get()) throw Cancelled()
                    if (++idle > 500) throw IllegalStateException("The encoder stopped answering")
                }
            }
        }

        override fun close() {
            if (!released) {
                released = true
                try { encoder.stop() } catch (e: Exception) {}
                try { encoder.release() } catch (e: Exception) {}
            }
        }
    }

    private fun flacFormat(rate: Int, channels: Int) =
        MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_FLAC, rate, channels).apply {
            setInteger(MediaFormat.KEY_BIT_RATE, rate * channels * 16)
            setInteger(MediaFormat.KEY_FLAC_COMPRESSION_LEVEL, 5)
        }

    private class FlacSink(private val path: String, rate: Int, channels: Int) :
        EncoderSink(flacFormat(rate, channels), rate, channels) {
        private val out = FileOutputStream(path)
        private var started = false

        override fun onFormat(format: MediaFormat) {}

        override fun onData(data: ByteBuffer, info: MediaCodec.BufferInfo) {
            val bytes = ByteArray(data.remaining())
            data.get(bytes)
            if (!started) {
                started = true
                // The first piece is the header. Some phones leave off its opening words.
                if (!(bytes.size >= 4 && String(bytes, 0, 4, Charsets.US_ASCII) == "fLaC")) {
                    if (bytes.size == 34) {
                        out.write(byteArrayOf(0x66, 0x4C, 0x61, 0x43, 0x80.toByte(), 0, 0, 34))
                    }
                }
            }
            out.write(bytes)
        }

        override fun finish() {
            super.finish()
            out.close()
            writeLength()
        }

        /** Stores the total length in the header, so players can show it and seek. */
        private fun writeLength() {
            RandomAccessFile(path, "rw").use { f ->
                if (f.length() < 42) return
                val head = ByteArray(8)
                f.readFully(head)
                if (String(head, 0, 4, Charsets.US_ASCII) != "fLaC" || (head[4].toInt() and 0x7F) != 0) return
                f.seek(21)
                val first = f.read()
                f.seek(21)
                f.write((first and 0xF0) or ((framesIn shr 32).toInt() and 0x0F))
                f.writeInt(framesIn.toInt())
            }
        }

        override fun close() {
            super.close()
            try { out.close() } catch (e: Exception) {}
        }
    }

    /** Opus only works at a few speeds, so other sound is stretched to 48 kHz. */
    private class Resampler(private val from: Int, private val to: Int, private val channels: Int) {
        private var position = 0.0
        private var previous = ShortArray(channels)

        fun run(pcm: ShortArray): ShortArray {
            val frames = pcm.size / channels
            if (from == to || frames == 0) return pcm
            val step = from.toDouble() / to
            val out = ShortArray(((frames / step).toInt() + 2) * channels)
            var n = 0
            // Position 0 is the last frame of the piece before this one.
            while (position < frames && n + channels <= out.size) {
                val i = position.toInt()
                val part = position - i
                for (c in 0 until channels) {
                    val a = if (i == 0) previous[c] else pcm[(i - 1) * channels + c]
                    val b = pcm[i * channels + c]
                    out[n++] = (a + (b - a) * part).toInt().toShort()
                }
                position += step
            }
            position -= frames
            previous = pcm.copyOfRange((frames - 1) * channels, frames * channels)
            return out.copyOf(n)
        }
    }

    private fun opusRate(rate: Int) = if (rate in listOf(8000, 12000, 16000, 24000, 48000)) rate else 48000

    private fun opusFormat(rate: Int, channels: Int) =
        MediaFormat.createAudioFormat("audio/opus", opusRate(rate), channels).apply {
            setInteger(MediaFormat.KEY_BIT_RATE, if (channels == 1) 64_000 else 128_000)
        }

    @android.annotation.SuppressLint("NewApi") // Only offered on Android 10 and up.
    private class OggSink(path: String, rate: Int, channels: Int) :
        EncoderSink(opusFormat(rate, channels), opusRate(rate), channels) {
        private val resampler = Resampler(rate, opusRate(rate), channels)
        private val muxer = MediaMuxer(path, MediaMuxer.OutputFormat.MUXER_OUTPUT_OGG)
        private var track = -1
        private var released = false

        override fun write(pcm: ShortArray) = super.write(resampler.run(pcm))

        override fun onFormat(format: MediaFormat) {
            if (track < 0) {
                track = muxer.addTrack(format)
                muxer.start()
            }
        }

        override fun onData(data: ByteBuffer, info: MediaCodec.BufferInfo) {
            if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) return
            if (track >= 0) muxer.writeSampleData(track, data, info)
        }

        override fun finish() {
            super.finish()
            muxer.stop()
            released = true
            muxer.release()
        }

        override fun close() {
            super.close()
            if (!released) {
                released = true
                try { muxer.release() } catch (e: Exception) {}
            }
        }
    }
}
