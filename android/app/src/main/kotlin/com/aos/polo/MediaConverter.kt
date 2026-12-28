package com.aos.polo

import android.app.Activity
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.transformer.Effects
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.ChannelMixingAudioProcessor
import androidx.media3.common.audio.ChannelMixingMatrix
import androidx.media3.common.audio.SonicAudioProcessor
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Compresses video and turns video or audio into AAC (.m4a) using the phone's
 * own hardware codecs, so nothing is uploaded and no extra codec library is bundled.
 */
class MediaConverter(private val activity: Activity, private val channel: MethodChannel) {
    private val main = Handler(Looper.getMainLooper())
    private var transformer: Transformer? = null
    private var poll: Runnable? = null
    private var pending: MethodChannel.Result? = null

    fun convert(args: Map<*, *>, result: MethodChannel.Result) {
        if (transformer != null) {
            result.error("busy", "Another conversion is running", null)
            return
        }
        val input = args["input"] as? String
        val output = args["output"] as? String
        if (input == null || output == null) {
            result.error("args", "Missing file", null)
            return
        }
        val audio = args["audio"] == true
        val height = (args["height"] as? Number)?.toInt() ?: 0
        val kbps = (args["videoKbps"] as? Number)?.toInt() ?: 0
        val startMs = (args["startMs"] as? Number)?.toLong() ?: 0L
        val endMs = (args["endMs"] as? Number)?.toLong() ?: 0L

        if (audio && !hasSound(input)) {
            result.error("noaudio", "No sound", null)
            return
        }

        try {
            File(output).delete()
            val media = MediaItem.Builder().setUri(Uri.fromFile(File(input)))
            if (endMs > startMs) {
                media.setClippingConfiguration(
                    MediaItem.ClippingConfiguration.Builder()
                        .setStartPositionMs(startMs)
                        .setEndPositionMs(endMs)
                        .build()
                )
            }
            val item = EditedMediaItem.Builder(media.build())
            if (audio) {
                item.setRemoveVideo(true)
            } else if (height > 0) {
                item.setEffects(Effects(listOf(), listOf(Presentation.createForHeight(height))))
            }

            val builder = Transformer.Builder(activity)
                .setVideoMimeType(
                    if (args["h265"] == true) MimeTypes.VIDEO_H265 else MimeTypes.VIDEO_H264
                )
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
            if (!audio && kbps > 0) {
                builder.setEncoderFactory(
                    DefaultEncoderFactory.Builder(activity)
                        .setRequestedVideoEncoderSettings(
                            VideoEncoderSettings.Builder().setBitrate(kbps * 1000).build()
                        )
                        .build()
                )
            }
            val t = builder.addListener(listener(output)).build()
            transformer = t
            pending = result
            t.start(item.build(), output)
            watchProgress()
        } catch (e: Throwable) {
            finish()
            result.error("failed", "${e.javaClass.simpleName}: ${e.message}", null)
        }
    }

    /** Puts several videos, or several songs, one after another into a single file. */
    fun join(args: Map<*, *>, result: MethodChannel.Result) {
        if (transformer != null) {
            result.error("busy", "Another conversion is running", null)
            return
        }
        val inputs = (args["inputs"] as? List<*>)?.filterIsInstance<String>() ?: emptyList()
        val output = args["output"] as? String
        if (inputs.size < 2 || output == null) {
            result.error("args", "Missing file", null)
            return
        }
        val audio = args["audio"] == true

        try {
            File(output).delete()
            val sound = inputs.map { hasSound(it) }
            if (audio && sound.any { !it }) {
                result.error("noaudio", "No sound", null)
                return
            }
            // Every video is fitted into the shape of the first one, with black bars if needed.
            val size = if (audio) null else frameSize(inputs.first())

            val items = inputs.map { path ->
                // Songs and clips are recorded in different ways, so the sound is
                // brought to one speed and to stereo before joining.
                val speed = SonicAudioProcessor().apply { setOutputSampleRateHz(48_000) }
                val stereo = ChannelMixingAudioProcessor().apply {
                    putChannelMixingMatrix(ChannelMixingMatrix.createForConstantGain(1, 2))
                    putChannelMixingMatrix(ChannelMixingMatrix.createForConstantGain(2, 2))
                }
                val item = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(File(path))))
                if (audio) item.setRemoveVideo(true)
                val picture: List<Effect> = if (size == null) listOf() else listOf(
                    Presentation.createForWidthAndHeight(
                        size.first, size.second, Presentation.LAYOUT_SCALE_TO_FIT
                    )
                )
                // Added silence goes through the same steps, so it matches too.
                val soundSteps: List<AudioProcessor> = listOf(speed, stereo)
                item.setEffects(Effects(soundSteps, picture))
                item.build()
            }

            // With both kinds of track, silence is added for clips that have no sound.
            val sequence = when {
                audio -> EditedMediaItemSequence.withAudioFrom(items)
                sound.any { it } -> EditedMediaItemSequence.withAudioAndVideoFrom(items)
                else -> EditedMediaItemSequence.withVideoFrom(items)
            }
            val composition = Composition.Builder(listOf(sequence)).build()

            val t = Transformer.Builder(activity)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .addListener(listener(output))
                .build()
            transformer = t
            pending = result
            t.start(composition, output)
            watchProgress()
        } catch (e: Throwable) {
            finish()
            result.error("failed", "${e.javaClass.simpleName}: ${e.message}", null)
        }
    }

    /** The picture size of a video as it is shown, rounded to even numbers. */
    private fun frameSize(path: String): Pair<Int, Int>? {
        val r = MediaMetadataRetriever()
        return try {
            r.setDataSource(path)
            fun number(key: Int) = r.extractMetadata(key)?.toIntOrNull() ?: 0
            var w = number(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
            var h = number(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
            val turn = number(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
            if (turn == 90 || turn == 270) w = h.also { h = w }
            if (w > 1 && h > 1) Pair(w / 2 * 2, h / 2 * 2) else null
        } catch (e: Exception) {
            null
        } finally {
            try { r.release() } catch (e: Exception) {}
        }
    }

    private fun listener(output: String) = object : Transformer.Listener {
        override fun onCompleted(composition: Composition, exportResult: ExportResult) {
            val r = pending
            finish()
            r?.success(null)
        }

        override fun onError(
            composition: Composition,
            exportResult: ExportResult,
            exportException: ExportException
        ) {
            val r = pending
            finish()
            File(output).delete()
            r?.error("failed", "${exportException.errorCodeName}: ${exportException.message}", null)
        }
    }

    private fun watchProgress() {
        val holder = ProgressHolder()
        val tick = object : Runnable {
            override fun run() {
                val cur = transformer ?: return
                if (cur.getProgress(holder) != Transformer.PROGRESS_STATE_NOT_STARTED) {
                    channel.invokeMethod("progress", holder.progress)
                }
                main.postDelayed(this, 400)
            }
        }
        poll = tick
        main.postDelayed(tick, 400)
    }

    /** True when the file has a sound track (or can't be checked). */
    private fun hasSound(path: String): Boolean {
        val r = MediaMetadataRetriever()
        return try {
            r.setDataSource(path)
            r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) != null
        } catch (e: Exception) {
            true
        } finally {
            try { r.release() } catch (e: Exception) {}
        }
    }

    /** Length of a media file in milliseconds, or 0 when unknown. */
    fun duration(path: String): Long {
        val r = MediaMetadataRetriever()
        return try {
            r.setDataSource(path)
            r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
        } catch (e: Exception) {
            0L
        } finally {
            try { r.release() } catch (e: Exception) {}
        }
    }

    fun cancel() {
        val t = transformer ?: return
        val r = pending
        t.cancel()
        finish()
        r?.error("cancelled", "Cancelled", null)
    }

    private fun finish() {
        poll?.let { main.removeCallbacks(it) }
        poll = null
        transformer = null
        pending = null
    }
}
