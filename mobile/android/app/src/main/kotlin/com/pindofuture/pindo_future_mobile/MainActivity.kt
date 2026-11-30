package com.pindofuture.pindo_future_mobile

import android.os.Build
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "pindo_future/anti_piracy"
    private var secureModeRequested = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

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
