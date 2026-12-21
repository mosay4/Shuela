package com.shuela.student

import android.os.Build
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shuela/native").setMethodCallHandler { call, result ->
            when (call.method) {
                // Blocks screenshots, screen recording and the recents preview while lessons play.
                "secure" -> {
                    if (call.arguments as? Boolean == true) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(null)
                }
                "isCaptured" -> result.success(false) // FLAG_SECURE already blanks captures on Android
                "model" -> result.success("${Build.MANUFACTURER} ${Build.MODEL}".trim())
                // Stays the same through updates and reinstalls, so the student's phone is always recognised.
                "deviceId" -> result.success(Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID))
                else -> result.notImplemented()
            }
        }
    }
}
