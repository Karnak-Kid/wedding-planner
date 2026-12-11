package studio.everafter.everafter

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingExport: Pair<ByteArray, MethodChannel.Result>? = null
    private val exportRequest = 0x4773

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "studio.everafter/storage")
            .setMethodCallHandler { call, result ->
                if (call.method == "directory") result.success(filesDir.absolutePath)
                else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "studio.everafter/guest_csv")
            .setMethodCallHandler { call, result ->
                if (call.method != "save") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                saveDocument(call.arguments as? ByteArray, "everafter-guests.csv", "text/csv", result)
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "studio.everafter/plan_file")
            .setMethodCallHandler { call, result ->
                if (call.method != "save") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val name = call.argument<String>("name")
                if (name == null || !Regex("""everafter-plan-\d{4}-\d{2}-\d{2}\.json""").matches(name)) {
                    result.error("invalid_name", "Invalid plan file name.", null)
                    return@setMethodCallHandler
                }
                saveDocument(call.argument<ByteArray>("bytes"), name, "application/json", result)
            }
    }

    private fun saveDocument(bytes: ByteArray?, name: String, mime: String, result: MethodChannel.Result) {
        if (bytes == null || pendingExport != null) {
            result.error("export_unavailable", "A file export could not be started.", null)
            return
        }
        pendingExport = bytes to result
        try {
            val picker = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = mime
                putExtra(Intent.EXTRA_TITLE, name)
            }
            startActivityForResult(picker, exportRequest)
        } catch (error: Exception) {
            pendingExport = null
            result.error("no_picker", "The document picker could not open.", null)
        }
    }

    @Deprecated("Used with the document creation request")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != exportRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val (bytes, result) = pendingExport ?: return
        pendingExport = null
        if (resultCode == Activity.RESULT_CANCELED) {
            result.success(false)
            return
        }
        val destination = data?.data
        if (resultCode != Activity.RESULT_OK || destination == null) {
            result.error("no_destination", "No destination document was returned.", null)
            return
        }
        // Cloud-backed document providers may block. Do not block typing or
        // scrolling while the provider writes. No temporary file is needed.
        Thread {
            try {
                val stream = contentResolver.openOutputStream(destination, "wt")
                    ?: throw java.io.IOException("No output stream")
                stream.use { it.write(bytes) }
                runOnUiThread { result.success(true) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error("save_failed", "The file could not be written to that location.", null)
                }
            }
        }.start()
    }

    override fun onDestroy() {
        pendingExport?.second?.success(false)
        pendingExport = null
        super.onDestroy()
    }
}
