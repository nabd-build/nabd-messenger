package app.nabd.nabd

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Nabd's Android entry point.
 *
 * Everything here is about a launch that goes wrong:
 *
 * 1. FLAG_SECURE is set before the first frame, so a screenshot, a screen
 *    recording or the recent-apps thumbnail cannot show a conversation.
 * 2. Plugin attach is wrapped in catch(Throwable), not catch(Exception). A
 *    plugin whose registration throws an Error used to kill the process before
 *    Dart ever ran, which looks exactly like a silent crash. Now the throwable
 *    is recorded, the plugins that did attach keep working, and the app starts
 *    with one feature missing instead of not starting at all.
 * 3. A native uncaught exception handler writes the throwable to a file before
 *    the process dies, so even a crash below Dart leaves a report.
 * 4. `ApplicationExitInfo` is read on the next launch: Android's own account of
 *    why the last process died, including a native crash, a low-memory kill or
 *    a watchdog, which no Dart handler can ever see.
 * 5. Whatever was caught, plus anything Dart asks to save or share, goes to a
 *    file in the phone's Downloads folder, where a file manager can reach it on
 *    Android 11 and later. Nothing here needs a cable or a debug build.
 */
class MainActivity : FlutterActivity() {
    private val attachErrors = mutableListOf<String>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE
        )
        installNativeCrashHandler()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // GeneratedPluginRegistrant runs inside this call. It catches Exception,
        // so an Error thrown by a plugin escapes and takes the process down.
        // Catching Throwable here keeps the app alive and names the plugin.
        try {
            super.configureFlutterEngine(flutterEngine)
        } catch (t: Throwable) {
            recordAttachError("plugin attach", t)
        }

        try {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.nabd/screen")
                .setMethodCallHandler { call, result ->
                    when (call.method) {
                        "secure" -> {
                            window.setFlags(
                                WindowManager.LayoutParams.FLAG_SECURE,
                                WindowManager.LayoutParams.FLAG_SECURE
                            )
                            result.success(true)
                        }
                        "clear" -> {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                }
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.nabd/diagnostics")
                .setMethodCallHandler { call, result ->
                    when (call.method) {
                        "saveText" -> {
                            val name = call.argument<String>("name") ?: DEFAULT_FILE
                            val text = call.argument<String>("text") ?: ""
                            try {
                                result.success(writeDownloads(name, text))
                            } catch (t: Throwable) {
                                result.error("save_failed", t.message ?: t.javaClass.name, null)
                            }
                        }
                        "attachErrors" -> result.success(attachErrors.toList())
                        "exitInfo" -> result.success(exitInfo())
                        "shareText" -> {
                            val text = call.argument<String>("text") ?: ""
                            val subject = call.argument<String>("subject") ?: "Nabd report"
                            try {
                                share(subject, text)
                                result.success(true)
                            } catch (t: Throwable) {
                                result.error("share_failed", t.message ?: t.javaClass.name, null)
                            }
                        }
                        "resetLocalData" -> {
                            try {
                                result.success(resetLocalData())
                            } catch (t: Throwable) {
                                result.error("reset_failed", t.message ?: t.javaClass.name, null)
                            }
                        }
                        "repair" -> {
                            try {
                                result.success(clearCaches())
                            } catch (t: Throwable) {
                                result.error("repair_failed", t.message ?: t.javaClass.name, null)
                            }
                        }
                        else -> result.notImplemented()
                    }
                }
        } catch (t: Throwable) {
            recordAttachError("channel setup", t)
        }
    }

    /** Writes a native crash down before the process dies, then lets Android handle it. */
    private fun installNativeCrashHandler() {
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            try {
                val stamp = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).format(Date())
                val body = "$stamp native crash on ${thread.name}: ${throwable.javaClass.name}: ${throwable.message}\n" +
                    throwable.stackTrace.joinToString("\n") { "    at $it" } + "\n"
                writeDownloads(NATIVE_FILE, body)
            } catch (ignored: Throwable) {
                // Nothing else can be done from here.
            }
            previous?.uncaughtException(thread, throwable)
        }
    }

    /** Android's own record of why earlier processes ended. API 30 and up. */
    private fun exitInfo(): List<String> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            return listOf("exit history needs Android 11 or newer")
        }
        return try {
            val manager = getSystemService(ActivityManager::class.java)
            val reasons = manager.getHistoricalProcessExitReasons(packageName, 0, 5)
            reasons.map { info ->
                val stamp = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US)
                    .format(Date(info.timestamp))
                "exit at $stamp: reason=${reasonName(info.reason)} " +
                    "importance=${info.importance} description=${info.description ?: "-"}"
            }
        } catch (t: Throwable) {
            listOf("exit history unavailable: ${t.javaClass.name}: ${t.message}")
        }
    }

    private fun reasonName(reason: Int): String = when (reason) {
        ApplicationExitInfo.REASON_CRASH -> "crash"
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "native crash"
        ApplicationExitInfo.REASON_ANR -> "not responding"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "low memory"
        ApplicationExitInfo.REASON_EXIT_SELF -> "exited itself"
        ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "initialization failure"
        ApplicationExitInfo.REASON_SIGNALED -> "killed by signal"
        ApplicationExitInfo.REASON_USER_REQUESTED -> "user stopped it"
        else -> "reason $reason"
    }

    /** Hands the report to whatever the user picks: mail, chat, notes, a file. */
    private fun share(subject: String, text: String) {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_SUBJECT, subject)
            putExtra(Intent.EXTRA_TEXT, text)
        }
        startActivity(Intent.createChooser(send, subject).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    /**
     * Deletes the app's own data: the encrypted database, the cache and the
     * preferences that hold the identity. The recovery phrase is the way back,
     * which is why the screen that calls this says so before it runs.
     */
    private fun resetLocalData(): Boolean {
        val roots = listOf(filesDir, cacheDir, getExternalFilesDir(null), noBackupFilesDir)
        for (root in roots) {
            if (root != null && root.exists()) root.listFiles()?.forEach { it.deleteRecursively() }
        }
        val dataDir = File(applicationInfo.dataDir)
        File(dataDir, "shared_prefs").deleteRecursively()
        File(dataDir, "databases").deleteRecursively()
        return true
    }

    /** Clears only what can be rebuilt, so a corrupt cache is not a lost identity. */
    private fun clearCaches(): Boolean {
        cacheDir.listFiles()?.forEach { it.deleteRecursively() }
        codeCacheDir.listFiles()?.forEach { it.deleteRecursively() }
        return true
    }

    /** Keeps the throwable for Dart to read and writes it where a user can find it. */
    private fun recordAttachError(where: String, t: Throwable) {
        val entry = "attach failed in $where: ${t.javaClass.name}: ${t.message}\n" +
            t.stackTrace.joinToString("\n") { "    at $it" }
        attachErrors.add(entry)
        try {
            val stamp = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).format(Date())
            val body = attachErrors.joinToString("\n\n") { "$stamp $it" } + "\n"
            writeDownloads(DEFAULT_FILE, body)
        } catch (ignored: Throwable) {
            // The Dart side writes its own copy; there is nothing else to try.
        }
    }

    /**
     * Writes [text] to Downloads/[name], replacing an earlier file of the same
     * name so repeated launches do not pile up copies.
     *
     * MediaStore on Android 10 and later needs no storage permission for a file
     * this app owns. Older versions have no scoped Downloads entry, so the file
     * goes to the app's external directory, which a file manager can still open.
     */
    private fun writeDownloads(name: String, text: String): String {
        val bytes = text.toByteArray(Charsets.UTF_8)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
            val resolver = contentResolver
            resolver.delete(
                collection,
                "${MediaStore.MediaColumns.DISPLAY_NAME} = ?",
                arrayOf(name)
            )
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, "text/plain")
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri: Uri = resolver.insert(collection, values)
                ?: throw IOException("Downloads refused the insert")
            resolver.openOutputStream(uri)?.use { it.write(bytes) }
                ?: throw IOException("Downloads gave no stream")
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "Downloads/$name"
        }
        val dir = getExternalFilesDir(null) ?: filesDir
        val file = File(dir, name)
        file.writeText(text)
        return file.absolutePath
    }

    private companion object {
        const val DEFAULT_FILE = "nabd-startup-error.txt"
        const val NATIVE_FILE = "nabd-native-crash.txt"
    }
}
