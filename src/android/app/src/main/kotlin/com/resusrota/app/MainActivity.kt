package com.resusrota.app

import android.app.Activity
import android.content.Intent
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private companion object {
        const val SAVE_BACKUP = 8417
    }

    private data class PendingBackup(
        val name: String,
        val bytes: ByteArray,
        val result: MethodChannel.Result,
    )

    private var pendingBackup: PendingBackup? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "resus_rota/backup")
            .setMethodCallHandler { call, result ->
                if (call.method != "saveBackup") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val name = call.argument<String>("name")
                val bytes = call.argument<ByteArray>("bytes")
                if (name.isNullOrBlank() || bytes == null || bytes.isEmpty() ||
                    bytes.size > 32 * 1024 * 1024 || pendingBackup != null
                ) {
                    result.error("backup_unavailable", "Cannot start the backup save", null)
                    return@setMethodCallHandler
                }
                pendingBackup = PendingBackup(name, bytes, result)
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "application/json"
                    putExtra(Intent.EXTRA_TITLE, name)
                }
                try {
                    startActivityForResult(intent, SAVE_BACKUP)
                } catch (_: Exception) {
                    pendingBackup = null
                    result.error("backup_picker_failed", "Cannot open the file picker", null)
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != SAVE_BACKUP) return
        val pending = pendingBackup ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pendingBackup = null
            pending.result.success(null)
            return
        }
        Thread {
            try {
                val stream = contentResolver.openOutputStream(uri, "wt")
                    ?: throw IllegalStateException("File provider returned no stream")
                stream.use { it.write(pending.bytes) }
                val displayName = try {
                    contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                        ?.use { if (it.moveToFirst()) it.getString(0) else null }
                } catch (_: Exception) {
                    null
                }
                runOnUiThread {
                    pendingBackup = null
                    pending.result.success(displayName ?: pending.name)
                }
            } catch (_: Exception) {
                runOnUiThread {
                    pendingBackup = null
                    pending.result.error("backup_write_failed", "Cannot write the backup", null)
                }
            }
        }.start()
    }
}
