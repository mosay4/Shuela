package com.shuela.student

import android.content.ContentValues
import android.content.Intent
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import android.view.WindowManager
import androidx.annotation.RequiresApi
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var notes: PhoneNotes? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        notes?.opened(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        notes = PhoneNotes(this, flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shuela/native").setMethodCallHandler { call, result ->
            when (call.method) {
                // Blocks screenshots, screen recording and the recents preview while lessons play.
                "secure" -> {
                    if (call.arguments as? Boolean == true) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(null)
                }
                "awake" -> {
                    if (call.arguments as? Boolean == true) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    result.success(null)
                }
                "isCaptured" -> result.success(false) // FLAG_SECURE already blanks captures on Android
                "model" -> result.success("${Build.MANUFACTURER} ${Build.MODEL}".trim())
                // Stays the same through updates and reinstalls, so the student's phone is always recognised.
                "deviceId" -> result.success(Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID))
                // Puts a bought tool into the phone's own Downloads folder.
                "saveDownload" -> {
                    val path = call.argument<String>("path")!!; val name = call.argument<String>("name")!!; val mime = call.argument<String>("mime")!!
                    if (Build.VERSION.SDK_INT < 29) result.success(false)
                    else Thread {
                        val ok = try { save(File(path), name, mime); true } catch (e: Exception) { false }
                        runOnUiThread { result.success(ok) }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    @RequiresApi(29)
    private fun save(from: File, name: String, mime: String) {
        val v = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, name); put(MediaStore.Downloads.MIME_TYPE, mime)
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/Shuela"); put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v)!!
        try {
            contentResolver.openOutputStream(uri)!!.use { out -> from.inputStream().use { it.copyTo(out) } }
            contentResolver.update(uri, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) { contentResolver.delete(uri, null, null); throw e }
    }
}
