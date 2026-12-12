package com.pindofuture.pindo_future_mobile

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

/** Connects `LiveSessionRecorder` (Dart) to [ClassRecorder]. */
class ClassRecorderChannel(private val context: Context, private val engine: FlutterEngine) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "pindo_future/class_recorder")
    private var recorder: ClassRecorder? = null

    init {
        channel.setMethodCallHandler(::onCall)
    }

    fun release() {
        channel.setMethodCallHandler(null)
        recorder?.stop { _, _ -> }
        recorder = null
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> start(call, result)
            "scene" -> {
                recorder?.setScene(scene(call))
                result.success(null)
            }
            "overlay" -> {
                recorder?.setOverlay(call.argument("rgba"), call.argument("width") ?: 0, call.argument("height") ?: 0)
                result.success(null)
            }
            "stop" -> {
                val current = recorder
                recorder = null
                if (current == null) {
                    result.success(null)
                } else {
                    current.stop { lengthMs, error ->
                        result.success(mapOf("duration_ms" to lengthMs, "error" to error?.toString()))
                    }
                }
            }
            "saveToDownloads" -> saveToDownloads(call, result)
            else -> result.notImplemented()
        }
    }

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        val plugin = engine.plugins.get(FlutterWebRTCPlugin::class.java) as? FlutterWebRTCPlugin
        if (plugin == null || recorder != null) {
            result.error("unavailable", "Recorder not available", null)
            return
        }
        val next = ClassRecorder(plugin)
        recorder = next
        next.start(
            path = call.argument<String>("path")!!,
            width = call.argument<Int>("width")!!,
            height = call.argument<Int>("height")!!,
            fps = call.argument<Int>("fps")!!,
            videoBitrate = call.argument<Int>("video_bitrate")!!,
            audioBitrate = call.argument<Int>("audio_bitrate")!!,
            first = scene(call),
        ) { error ->
            if (error == null) {
                result.success(null)
            } else {
                if (recorder === next) recorder = null
                next.stop { _, _ -> }
                result.error("start_failed", error.toString(), null)
            }
        }
    }

    private fun scene(call: MethodCall) = ClassRecorder.Scene(
        mainTrackId = call.argument("main_track"),
        pipTrackId = call.argument("pip_track"),
        micTrackId = call.argument("mic_track"),
        micEnabled = call.argument<Boolean>("mic_enabled") ?: false,
        overlayKind = call.argument<String>("overlay_kind") ?: "none",
        main = area(call, "main")!!,
        overlay = area(call, "overlay")!!,
        pip = area(call, "pip"),
        penAspect = call.argument("pen_aspect"),
    )

    private fun area(call: MethodCall, key: String): ClassRecorder.Area? =
        call.argument<List<Double>>(key)?.let { ClassRecorder.Area(it[0], it[1], it[2], it[3]) }

    /**
     * Copies a recording to the phone's Download folder. Since Android 10 apps must go through
     * MediaStore for this; answers false on older versions, where Dart copies the file itself.
     */
    private fun saveToDownloads(call: MethodCall, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success(false)
            return
        }
        val source = File(call.argument<String>("path")!!)
        val name = call.argument<String>("name")!!
        val main = Handler(Looper.getMainLooper())
        thread(name = "save-recording") {
            val resolver = context.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, "video/mp4")
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = try {
                resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            } catch (e: Exception) {
                null
            }
            val saved = uri != null && try {
                resolver.openOutputStream(uri)!!.use { out ->
                    source.inputStream().use { it.copyTo(out, 1 shl 20) }
                }
                val ready = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
                resolver.update(uri, ready, null, null)
                true
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                false
            }
            main.post { result.success(saved) }
        }
    }
}
