package dev.tapiri.couchkit_remote

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Intent
import android.net.Uri
import java.io.File

class MainActivity : FlutterActivity() {
    private lateinit var shares: MethodChannel

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        shares = MethodChannel(engine.dartExecutor.binaryMessenger, "couchkit/share")
        shares.setMethodCallHandler { call, result ->
            if (call.method != "take") {
                result.notImplemented()
            } else {
                val share = intent
                val type = share.type.orEmpty()
                if (share.action == Intent.ACTION_SEND) {
                    setIntent(Intent())
                }
                if (share.action != Intent.ACTION_SEND) {
                    result.success(null)
                } else if (type == "text/plain") {
                    result.success(mapOf("text" to share.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString().orEmpty()))
                } else {
                    val uri = share.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
                    if (!(type.startsWith("image/") || type.startsWith("video/")) || uri?.scheme != "content" ||
                        checkUriPermission(uri, android.os.Process.myPid(), android.os.Process.myUid(),
                            Intent.FLAG_GRANT_READ_URI_PERMISSION) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                        result.error("media", "O aplicativo de origem não liberou a leitura da mídia.", null)
                    } else {
                        Thread {
                            var file: File? = null
                            try {
                                val copy = File.createTempFile("share-", ".media", cacheDir)
                                file = copy
                                contentResolver.openInputStream(uri)!!.use { input ->
                                    copy.outputStream().use { output -> input.copyTo(output) }
                                }
                                runOnUiThread { result.success(mapOf("path" to copy.path, "type" to type)) }
                            } catch (e: Exception) {
                                file?.delete()
                                runOnUiThread { result.error("media", "Não foi possível ler a mídia.", null) }
                            }
                        }.start()
                    }
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == Intent.ACTION_SEND) {
            setIntent(intent)
            shares.invokeMethod("available", null)
        }
    }
}
