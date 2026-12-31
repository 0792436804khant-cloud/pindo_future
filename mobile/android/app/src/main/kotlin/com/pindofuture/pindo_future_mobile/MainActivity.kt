package com.pindofuture.pindo_future_mobile

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "pindo_future/anti_piracy"
    private val SCREEN_CAPTURE_CHANNEL = "pindo_future/screen_capture"
    private val APP_INFO_CHANNEL = "pindo_future/app_info"
    private val APP_LINKS_CHANNEL = "pindo_future/app_links"
    private val CLASS_ALERT_CHANNEL = "pindo_future/class_alert"
    private var secureModeRequested = false
    private var appLinksChannel: MethodChannel? = null
    private var classRecorder: ClassRecorderChannel? = null
    private var classAlert: ClassAlert? = null

    /** `pindofuture://` link that started the app, handed to Flutter once it asks for it. */
    private var initialLink: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Saves the live class (camera, shared screen, whiteboard) as one video.
        classRecorder = ClassRecorderChannel(applicationContext, flutterEngine)

        // A student raised a hand: ring and vibrate on the teacher's phone.
        val alert = ClassAlert(applicationContext).also { classAlert = it }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CLASS_ALERT_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "handRaised" -> {
                    alert.ring()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // Links back into the app, e.g. pindofuture://payment-submitted from the website.
        appLinksChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_LINKS_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "initialLink" -> {
                        result.success(initialLink)
                        initialLink = null
                    }
                    else -> result.notImplemented()
                }
            }
        }

        // Installed version, compared with the published APK to offer updates.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_INFO_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "versionInfo" -> {
                    try {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            info.longVersionCode
                        } else {
                            @Suppress("DEPRECATION")
                            info.versionCode.toLong()
                        }
                        result.success(
                            mapOf(
                                "version_code" to code,
                                "version_name" to (info.versionName ?: ""),
                                "installer" to installerPackageName(),
                            )
                        )
                    } catch (e: Exception) {
                        result.error("unavailable", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SCREEN_CAPTURE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> startScreenCaptureService(result)
                "stop" -> {
                    ScreenCaptureService.stop(applicationContext)
                    result.success(true)
                }
                "isRunning" -> result.success(ScreenCaptureService.isRunning)
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "enableSecureMode" -> {
                    secureModeRequested = true
                    runOnUiThread {
                        applySecureFlag(true)
                    }
                    result.success(true)
                }
                "disableSecureMode" -> {
                    secureModeRequested = false
                    runOnUiThread {
                        applySecureFlag(false)
                    }
                    result.success(true)
                }
                "isSecureModeActive" -> {
                    val flags = window.attributes.flags
                    val isSecure = (flags and WindowManager.LayoutParams.FLAG_SECURE) != 0
                    result.success(isSecure)
                }
                "isScreenCaptureDetected" -> {
                    result.success(false)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    /** Package that installed this app ("com.android.vending" for Google Play), or null when unknown. */
    private fun installerPackageName(): String? = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            packageManager.getInstallSourceInfo(packageName).installingPackageName
        } else {
            @Suppress("DEPRECATION")
            packageManager.getInstallerPackageName(packageName)
        }
    } catch (e: Exception) {
        null
    }

    /** Starts the capture foreground service and answers once it is really in the foreground (max ~3 s). */
    private fun startScreenCaptureService(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            // Before Android 10 MediaProjection needs no foreground service.
            result.success(true)
            return
        }
        try {
            ScreenCaptureService.start(applicationContext)
        } catch (e: Exception) {
            result.error("start_failed", e.message, null)
            return
        }
        val handler = Handler(Looper.getMainLooper())
        val startedAt = SystemClock.elapsedRealtime()
        handler.post(object : Runnable {
            override fun run() {
                when {
                    ScreenCaptureService.isRunning -> result.success(true)
                    SystemClock.elapsedRealtime() - startedAt > 3000 -> result.success(false)
                    else -> handler.postDelayed(this, 50)
                }
            }
        })
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) initialLink = appLink(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = appLink(intent) ?: return
        val channel = appLinksChannel
        if (channel != null) channel.invokeMethod("onLink", link) else initialLink = link
    }

    private fun appLink(intent: Intent?): String? {
        val data = intent?.data ?: return null
        return if (intent.action == Intent.ACTION_VIEW && data.scheme == "pindofuture") data.toString() else null
    }

    override fun onDestroy() {
        classRecorder?.release()
        classRecorder = null
        classAlert?.release()
        classAlert = null
        ScreenCaptureService.stop(applicationContext)
        super.onDestroy()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (secureModeRequested) {
            applySecureFlag(true)
        }
    }

    override fun onResume() {
        super.onResume()
        if (secureModeRequested) {
            applySecureFlag(true)
        }
    }

    private fun applySecureFlag(enabled: Boolean) {
        if (enabled) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            setSurfaceViewsSecure(window.decorView, true)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            setSurfaceViewsSecure(window.decorView, false)
        }
    }

    private fun setSurfaceViewsSecure(view: View?, secure: Boolean) {
        if (view is SurfaceView) {
            view.setSecure(secure)
        } else if (view is ViewGroup) {
            for (i in 0 until view.childCount) {
                setSurfaceViewsSecure(view.getChildAt(i), secure)
            }
        }
    }
}
