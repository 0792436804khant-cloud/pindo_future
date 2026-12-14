package com.pindofuture.pindo_future_mobile

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.opengl.GLES20
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.Surface
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.audio.LocalAudioTrack
import com.cloudwebrtc.webrtc.utils.EglUtils
import org.webrtc.AudioTrackSink
import org.webrtc.EglBase
import org.webrtc.GlRectDrawer
import org.webrtc.GlTextureFrameBuffer
import org.webrtc.GlUtil
import org.webrtc.VideoFrame
import org.webrtc.VideoFrameDrawer
import org.webrtc.VideoSink
import org.webrtc.VideoTrack
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Records the whole class into one MP4: camera, shared screen, whiteboard and the teacher's voice.
 *
 * flutter_webrtc's own recorder stays tied to the video track it was started with, so a class that
 * moved to the shared screen was saved as camera only. Here every picture is composed on the GPU and
 * the encoder always receives the same 720p surface: changing the stage only changes what is drawn.
 *
 * Both clocks (picture and sound) follow real time, so muting the microphone or a still screen never
 * shifts the sound against the picture.
 *
 * Everything except the sinks and the public entry points runs on one thread, [thread].
 */
class ClassRecorder(private val plugin: FlutterWebRTCPlugin) {

    /** A rectangle of the recorded picture, top-left origin, in canvas pixels. */
    data class Area(val left: Double, val top: Double, val width: Double, val height: Double) {
        fun fit(aspect: Double): Area {
            var w = width
            var h = w / aspect
            if (h > height) {
                h = height
                w = h * aspect
            }
            return Area(left + (width - w) / 2, top + (height - h) / 2, w, h)
        }

        /** Same rule as RecordingLayout.penAreaAround in Dart. */
        fun penArea(aspect: Double): Area {
            val w = if (aspect > width / height) height * aspect else width
            val h = if (aspect > width / height) height else width / aspect
            return Area(left + (width - w) / 2, top + (height - h) / 2, w, h)
        }
    }

    data class Scene(
        val mainTrackId: String?,
        val pipTrackId: String?,
        val micTrackId: String?,
        val micEnabled: Boolean,
        val overlayKind: String,
        val main: Area,
        val overlay: Area,
        val pip: Area?,
        val penAspect: Double?,
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("class-recorder").apply { start() }
    private val handler = Handler(thread.looper)

    private var canvasWidth = 0
    private var canvasHeight = 0
    private var outWidth = 0
    private var outHeight = 0
    private var frameMs = 40L
    private var startNs = 0L
    private var nextTickAt = 0L

    private var egl: EglBase? = null
    private var inputSurface: Surface? = null
    private var drawer: GlRectDrawer? = null
    private var video: MediaCodec? = null
    private var audio: MediaCodec? = null
    private var output: Output? = null

    private var scene: Scene? = null
    private var overlayTexture = 0
    private var overlayTextureWidth = 0
    private var overlayTextureHeight = 0
    private var overlayReady = false

    private val mainLayer = VideoLayer()
    private val pipLayer = VideoLayer()
    private val sound = SoundTimeline()
    private val bufferInfo = MediaCodec.BufferInfo()
    private var fedSamples = 0L

    // Only touched from the main thread.
    private var micTrackId: String? = null
    private var micTrack: LocalAudioTrack? = null

    private var running = false
    private var failure: Throwable? = null
    private var recordedMs: Long? = null

    // ------------------------------------------------------------------ entry points (main thread)

    fun start(
        path: String,
        width: Int,
        height: Int,
        fps: Int,
        videoBitrate: Int,
        audioBitrate: Int,
        first: Scene,
        done: (Throwable?) -> Unit,
    ) {
        handler.post {
            var error: Throwable? = null
            try {
                scene = first
                open(path, width, height, fps, videoBitrate, audioBitrate)
            } catch (e: Throwable) {
                Log.e(TAG, "Could not start the class recording", e)
                error = e
                close()
            }
            mainHandler.post {
                if (error == null) attachSources(first)
                done(error)
            }
        }
    }

    fun setScene(next: Scene) {
        handler.post {
            if (scene?.overlayKind != next.overlayKind) overlayReady = false
            scene = next
        }
        attachSources(next)
    }

    /** Premultiplied RGBA, top row first; null hides the layer. */
    fun setOverlay(rgba: ByteArray?, width: Int, height: Int) {
        handler.post {
            if (!running) return@post
            if (rgba == null) {
                overlayReady = false
            } else {
                guarded { uploadOverlay(rgba, width, height) }
            }
        }
    }

    /** Finishes the file. [done] receives the recorded length in ms, or null when nothing is usable. */
    fun stop(done: (Long?, Throwable?) -> Unit) {
        detachSources()
        handler.post {
            val length = finish()
            val error = failure
            mainHandler.post { done(length, error) }
            thread.quitSafely()
        }
    }

    // ------------------------------------------------------------------ sources (main thread)

    private fun attachSources(next: Scene) {
        mainLayer.follow(next.mainTrackId)
        pipLayer.follow(next.pipTrackId)
        sound.enabled = next.micEnabled
        if (micTrackId != next.micTrackId) {
            micTrack?.removeSink(sound)
            micTrack = next.micTrackId?.let { plugin.getLocalTrack(it) as? LocalAudioTrack }
            micTrack?.addSink(sound)
            micTrackId = if (micTrack != null) next.micTrackId else null
        }
    }

    private fun detachSources() {
        mainLayer.follow(null)
        pipLayer.follow(null)
        micTrack?.removeSink(sound)
        micTrack = null
        micTrackId = null
    }

    // ------------------------------------------------------------------ set-up and end

    private fun open(path: String, width: Int, height: Int, fps: Int, videoBitrate: Int, audioBitrate: Int) {
        canvasWidth = width
        canvasHeight = height
        frameMs = 1000L / fps

        // A few old phones cannot encode 720p: try smaller pictures rather than losing the class.
        var lastError: Exception? = null
        for (scale in doubleArrayOf(1.0, 0.75, 0.5)) {
            outWidth = even(width * scale)
            outHeight = even(height * scale)
            try {
                openVideoEncoder(fps, videoBitrate)
                lastError = null
                break
            } catch (e: Exception) {
                lastError = e
                Log.w(TAG, "Video encoder refused ${outWidth}x$outHeight", e)
                closeVideoEncoder()
            }
        }
        lastError?.let { throw it }

        val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, SAMPLE_RATE, 1).apply {
            setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            setInteger(MediaFormat.KEY_BIT_RATE, audioBitrate)
            setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
        }
        val encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        audio = encoder
        encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        encoder.start()
        output = Output(path)

        startNs = System.nanoTime()
        sound.begin(startNs)
        running = true
        nextTickAt = SystemClock.uptimeMillis()
        handler.post(tick)
    }

    private fun openVideoEncoder(fps: Int, bitrate: Int) {
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, outWidth, outHeight).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
        }
        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        video = codec
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val surface = codec.createInputSurface()
        inputSurface = surface
        // Shares textures with the camera and screen capturers of WebRTC.
        val base = EglBase.create(EglUtils.getRootEglBaseContext(), EglBase.CONFIG_RECORDABLE)
        egl = base
        base.createSurface(surface)
        base.makeCurrent()
        drawer = GlRectDrawer()
        codec.start()
    }

    private fun closeVideoEncoder() {
        quietly { mainLayer.releaseGl() }
        quietly { pipLayer.releaseGl() }
        quietly {
            if (overlayTexture != 0) GLES20.glDeleteTextures(1, intArrayOf(overlayTexture), 0)
        }
        overlayTexture = 0
        overlayTextureWidth = 0
        overlayTextureHeight = 0
        overlayReady = false
        quietly { drawer?.release() }
        drawer = null
        quietly { video?.stop() }
        quietly { video?.release() }
        video = null
        quietly { egl?.release() }
        egl = null
        quietly { inputSurface?.release() }
        inputSurface = null
    }

    private fun close() {
        running = false
        handler.removeCallbacks(tick)
        closeVideoEncoder()
        quietly { audio?.stop() }
        quietly { audio?.release() }
        audio = null
        quietly { output?.close() }
        output = null
    }

    private fun finish(): Long? {
        if (!running) return recordedMs
        running = false
        handler.removeCallbacks(tick)
        val endNs = System.nanoTime()
        try {
            val deadline = SystemClock.elapsedRealtime() + 6000
            while (sound.padTo(endNs) && SystemClock.elapsedRealtime() < deadline) {
                feedAudio()
                drain(audio, false)
            }
            while (!feedAudio(last = true) && SystemClock.elapsedRealtime() < deadline) drain(audio, false)
            quietly { video?.signalEndOfInputStream() }
            var videoDone = false
            var audioDone = false
            while (!(videoDone && audioDone) && SystemClock.elapsedRealtime() < deadline) {
                videoDone = videoDone || drain(video, true)
                audioDone = audioDone || drain(audio, false)
                if (!(videoDone && audioDone)) Thread.sleep(5)
            }
        } catch (e: Throwable) {
            Log.e(TAG, "The end of the recording was cut", e)
            if (failure == null) failure = e
        }
        val usable = output?.hasVideo == true
        close()
        recordedMs = if (usable) (endNs - startNs) / 1_000_000 else null
        return recordedMs
    }

    /** An encoder or storage error ends the recording but keeps everything recorded before it. */
    private inline fun guarded(work: () -> Unit) {
        try {
            work()
        } catch (e: Throwable) {
            Log.e(TAG, "Recording interrupted", e)
            if (failure == null) failure = e
            finish()
        }
    }

    // ------------------------------------------------------------------ picture

    private val tick = object : Runnable {
        override fun run() {
            if (!running) return
            guarded {
                drawPicture()
                sound.keepUp(System.nanoTime())
                feedAudio()
                drain(video, true)
                drain(audio, false)
            }
            if (!running) return
            nextTickAt = max(nextTickAt + frameMs, SystemClock.uptimeMillis())
            handler.postAtTime(this, nextTickAt)
        }
    }

    private fun drawPicture() {
        val egl = egl ?: return
        val scene = scene ?: return
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
        GLES20.glClearColor(0x0B / 255f, 0x11 / 255f, 0x20 / 255f, 1f)
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)

        var shown = mainLayer.draw(scene.main)
        // A shared screen that has not moved yet has sent no picture: keep showing the teacher.
        val waitingForMain = shown == null && scene.mainTrackId != null
        if (waitingForMain) shown = pipLayer.draw(scene.main)

        if (overlayReady) {
            val area = if (scene.penAspect != null && shown != null) shown.penArea(scene.penAspect) else scene.overlay
            GLES20.glEnable(GLES20.GL_BLEND)
            GLES20.glBlendFunc(GLES20.GL_ONE, GLES20.GL_ONE_MINUS_SRC_ALPHA)
            drawTexture(overlayTexture, TOP_ROW_FIRST, area)
            GLES20.glDisable(GLES20.GL_BLEND)
        }

        // Android stops the camera of an app that is out of sight: hide the frozen picture.
        if (scene.pip != null && !waitingForMain && !pipLayer.isStale()) pipLayer.draw(scene.pip)
        egl.swapBuffers(System.nanoTime() - startNs)
    }

    private fun drawTexture(texture: Int, matrix: FloatArray, area: Area) {
        val sx = outWidth / canvasWidth.toDouble()
        val sy = outHeight / canvasHeight.toDouble()
        val x = (area.left * sx).roundToInt()
        val w = (area.width * sx).roundToInt()
        val h = (area.height * sy).roundToInt()
        val y = outHeight - (area.top * sy).roundToInt() - h
        drawer?.drawRgb(texture, matrix, w, h, x, y, w, h)
    }

    private fun uploadOverlay(rgba: ByteArray, width: Int, height: Int) {
        val size = width * height * 4
        if (size <= 0 || rgba.size < size) return
        val pixels = ByteBuffer.allocateDirect(size).order(ByteOrder.nativeOrder())
        pixels.put(rgba, 0, size).position(0)
        if (overlayTexture == 0) overlayTexture = GlUtil.generateTexture(GLES20.GL_TEXTURE_2D)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, overlayTexture)
        if (width != overlayTextureWidth || height != overlayTextureHeight) {
            GLES20.glTexImage2D(
                GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, width, height, 0,
                GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, pixels,
            )
            overlayTextureWidth = width
            overlayTextureHeight = height
        } else {
            GLES20.glTexSubImage2D(
                GLES20.GL_TEXTURE_2D, 0, 0, 0, width, height,
                GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, pixels,
            )
        }
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, 0)
        overlayReady = true
    }

    /**
     * One live track. Its latest picture is copied into our own texture at once, because WebRTC stops
     * the camera while somebody keeps one of its frames.
     */
    private inner class VideoLayer : VideoSink {
        private var trackId: String? = null // main thread
        private var track: VideoTrack? = null // main thread
        private val lock = Any()
        private var pending: VideoFrame? = null

        @Volatile
        private var generation = 0

        private var frameDrawer: VideoFrameDrawer? = null
        private var buffer: GlTextureFrameBuffer? = null
        private var aspect = 0.0
        private var lastFrameAt = 0L

        fun follow(id: String?) {
            if (id == trackId) return
            track?.let { old -> quietly { old.removeSink(this) } }
            trackId = null
            track = null
            synchronized(lock) {
                pending?.release()
                pending = null
                generation++
            }
            handler.post { aspect = 0.0 }
            if (id == null) return
            val next = plugin.getTrackForId(id, null) as? VideoTrack ?: return
            quietly {
                next.addSink(this)
                track = next
                trackId = id
            }
        }

        override fun onFrame(frame: VideoFrame) {
            frame.retain()
            val post: Boolean
            synchronized(lock) {
                post = pending == null
                pending?.release()
                pending = frame
            }
            if (post && !handler.post { copyPending() }) dropPending()
        }

        private fun dropPending() = synchronized(lock) {
            pending?.release()
            pending = null
        }

        private fun copyPending() {
            val frame: VideoFrame
            synchronized(lock) {
                frame = pending ?: return
                pending = null
            }
            try {
                val drawer = drawer
                if (!running || drawer == null) return
                val width = frame.rotatedWidth
                val height = frame.rotatedHeight
                if (width <= 0 || height <= 0) return
                // Never larger than the recorded picture: a 1440p screen is scaled down right here.
                val scale = min(1.0, max(outWidth, outHeight) / max(width, height).toDouble())
                val w = even(width * scale)
                val h = even(height * scale)
                val target = buffer ?: GlTextureFrameBuffer(GLES20.GL_RGBA).also { buffer = it }
                if (target.width != w || target.height != h) target.setSize(w, h)
                GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, target.frameBufferId)
                val source = frameDrawer ?: VideoFrameDrawer().also { frameDrawer = it }
                source.drawFrame(frame, drawer, null, 0, 0, w, h)
                GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
                aspect = width / height.toDouble()
                lastFrameAt = SystemClock.elapsedRealtime()
            } catch (e: Exception) {
                Log.w(TAG, "Video frame skipped", e)
            } finally {
                frame.release()
            }
        }

        fun draw(area: Area): Area? {
            val texture = buffer?.textureId ?: return null
            if (aspect <= 0.0) return null
            val place = area.fit(aspect)
            drawTexture(texture, IDENTITY, place)
            return place
        }

        fun isStale() = SystemClock.elapsedRealtime() - lastFrameAt > 3000

        fun releaseGl() {
            buffer?.release()
            buffer = null
            frameDrawer?.release()
            frameDrawer = null
            aspect = 0.0
        }
    }

    // ------------------------------------------------------------------ sound

    /** Turns the microphone chunks into a gap-free mono track that follows real time. */
    private inner class SoundTimeline : AudioTrackSink {
        @Volatile
        var enabled = true
        private var startNs = 0L

        @Volatile
        private var lastArrivalNs = 0L
        private val leveler = SpeechLeveler(SAMPLE_RATE)

        /** Samples handed over since the start, silence included. */
        private var written = 0L
        val queue = ArrayDeque<ShortArray>()
        var headOffset = 0

        fun begin(at: Long) {
            startNs = at
        }

        private fun samplesAt(ns: Long) = (ns - startNs) / 1000 * SAMPLE_RATE / 1_000_000

        override fun onData(
            data: ByteBuffer,
            bitsPerSample: Int,
            sampleRate: Int,
            channels: Int,
            frames: Int,
            timestamp: Long,
        ) {
            if (!enabled || bitsPerSample != 16 || channels < 1 || sampleRate <= 0) return
            val arrival = System.nanoTime()
            lastArrivalNs = arrival
            val shorts = data.duplicate().order(ByteOrder.nativeOrder()).asShortBuffer()
            val count = shorts.remaining() / channels
            val mono = ShortArray(count)
            for (i in 0 until count) {
                var sum = 0
                for (c in 0 until channels) sum += shorts.get(i * channels + c)
                mono[i] = (sum / channels).toShort()
            }
            handler.post { if (running) add(resample(mono, sampleRate), arrival) }
        }

        private fun add(chunk: ShortArray, arrival: Long) {
            val gap = samplesAt(arrival) - chunk.size - written
            // Far behind after a long pause (keepUp is filling it), or the microphone clock runs fast.
            if (gap > 2L * SAMPLE_RATE || gap < -SAMPLE_RATE / 4) return
            if (gap > SAMPLE_RATE / 7) silence(gap)
            push(leveler.process(chunk))
        }

        /** Nothing from the microphone (muted, or taken by a phone call): keep the time going. */
        fun keepUp(now: Long) {
            // Sound did arrive and is still waiting its turn on this thread: do not put silence over it.
            if (now - lastArrivalNs < 400_000_000L) return
            val late = samplesAt(now) - written
            if (late > SAMPLE_RATE / 2) silence(min(late - SAMPLE_RATE / 10, 2L * SAMPLE_RATE))
        }

        /** Returns true while there is still silence to add before [end]. */
        fun padTo(end: Long): Boolean {
            val late = samplesAt(end) - written
            if (late <= 0) return false
            silence(min(late, 2L * SAMPLE_RATE))
            return true
        }

        private fun silence(samples: Long) = push(ShortArray(samples.toInt()))

        private fun push(chunk: ShortArray) {
            if (chunk.isEmpty()) return
            queue.addLast(chunk)
            written += chunk.size
        }

        private fun resample(input: ShortArray, rate: Int): ShortArray {
            if (rate == SAMPLE_RATE || input.isEmpty()) return input
            val out = ShortArray((input.size.toLong() * SAMPLE_RATE / rate).toInt())
            val step = rate / SAMPLE_RATE.toDouble()
            for (i in out.indices) {
                val at = i * step
                val left = min(at.toInt(), input.size - 1)
                val right = min(left + 1, input.size - 1)
                out[i] = (input[left] + (input[right] - input[left]) * (at - left)).toInt().toShort()
            }
            return out
        }
    }

    /** Gives the queued sound to the AAC encoder. With [last], returns true once the end was sent. */
    private fun feedAudio(last: Boolean = false): Boolean {
        val codec = audio ?: return true
        while (sound.queue.isNotEmpty() || last) {
            val index = codec.dequeueInputBuffer(if (last) 5000L else 0L)
            if (index < 0) return false
            val buffer = codec.getInputBuffer(index) ?: return false
            buffer.clear()
            val target = buffer.order(ByteOrder.nativeOrder()).asShortBuffer()
            var count = 0
            while (target.hasRemaining() && sound.queue.isNotEmpty()) {
                val head = sound.queue.first()
                val n = min(target.remaining(), head.size - sound.headOffset)
                target.put(head, sound.headOffset, n)
                count += n
                sound.headOffset += n
                if (sound.headOffset >= head.size) {
                    sound.queue.removeFirst()
                    sound.headOffset = 0
                }
            }
            val end = last && sound.queue.isEmpty()
            codec.queueInputBuffer(
                index,
                0,
                count * 2,
                fedSamples * 1_000_000 / SAMPLE_RATE,
                if (end) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0,
            )
            fedSamples += count
            if (end) return true
        }
        return false
    }

    // ------------------------------------------------------------------ file

    /** Moves what an encoder has ready into the file; true once the encoder has finished. */
    private fun drain(codec: MediaCodec?, isVideo: Boolean): Boolean {
        val out = output ?: return true
        if (codec == null) return true
        while (true) {
            val index = codec.dequeueOutputBuffer(bufferInfo, 0)
            if (index == MediaCodec.INFO_TRY_AGAIN_LATER) return false
            if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                out.setFormat(isVideo, codec.outputFormat)
                continue
            }
            if (index < 0) continue
            val finished = bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
            val config = bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
            val data = codec.getOutputBuffer(index)
            if (data != null && bufferInfo.size > 0 && !config) out.write(isVideo, data, bufferInfo)
            codec.releaseOutputBuffer(index, false)
            if (finished) return true
        }
    }

    /** The MP4 file. It can only be started once both encoders announced their format. */
    private class Output(path: String) {
        private class Waiting(val isVideo: Boolean, val data: ByteArray, val info: MediaCodec.BufferInfo)

        private val muxer = MediaMuxer(path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        private val tracks = intArrayOf(-1, -1)
        private val lastPts = longArrayOf(-1, -1)
        private val waiting = ArrayList<Waiting>()
        private var started = false
        var hasVideo = false
            private set

        fun setFormat(isVideo: Boolean, format: MediaFormat) {
            val slot = if (isVideo) 0 else 1
            if (started || tracks[slot] >= 0) return
            tracks[slot] = muxer.addTrack(format)
            if (tracks.any { it < 0 }) return
            muxer.start()
            started = true
            for (w in waiting) put(w.isVideo, ByteBuffer.wrap(w.data), w.info)
            waiting.clear()
        }

        fun write(isVideo: Boolean, data: ByteBuffer, info: MediaCodec.BufferInfo) {
            if (started) {
                put(isVideo, data, info)
                return
            }
            data.position(info.offset)
            data.limit(info.offset + info.size)
            val copy = ByteArray(info.size)
            data.get(copy)
            val own = MediaCodec.BufferInfo()
            own.set(0, info.size, info.presentationTimeUs, info.flags)
            waiting += Waiting(isVideo, copy, own)
        }

        private fun put(isVideo: Boolean, data: ByteBuffer, info: MediaCodec.BufferInfo) {
            val slot = if (isVideo) 0 else 1
            if (info.presentationTimeUs <= lastPts[slot]) info.presentationTimeUs = lastPts[slot] + 1
            lastPts[slot] = info.presentationTimeUs
            muxer.writeSampleData(tracks[slot], data, info)
            if (isVideo) hasVideo = true
        }

        fun close() {
            try {
                if (started) muxer.stop()
            } finally {
                muxer.release()
            }
        }
    }

    private inline fun quietly(work: () -> Unit) {
        try {
            work()
        } catch (e: Exception) {
            Log.d(TAG, "Ignored while recording: $e")
        }
    }

    private companion object {
        const val TAG = "ClassRecorder"
        const val SAMPLE_RATE = 48000

        fun even(v: Double) = max(2, (v / 2).roundToInt() * 2)

        val IDENTITY = floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f)

        /** OpenGL starts pictures at the bottom row, Flutter at the top one. */
        val TOP_ROW_FIRST = floatArrayOf(1f, 0f, 0f, 0f, 0f, -1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 1f, 0f, 1f)
    }
}
