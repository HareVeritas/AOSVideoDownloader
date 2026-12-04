package com.personal.video_downloader

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.yausername.youtubedl_android.YoutubeDL
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

class MainActivity : FlutterActivity() {

    companion object {
        private const val TAG = "MainActivity"
        private const val METHOD_CHANNEL = "com.personal.downloader/methods"
        private const val EVENT_CHANNEL = "com.personal.downloader/progress"
        private const val STORAGE_PERMISSION_REQUEST_CODE = 2001
        private val URL_REGEX = Regex("""https?://\S+""")
    }

    private val scopeExceptionHandler = CoroutineExceptionHandler { _, throwable ->
        Log.e(TAG, "Unhandled coroutine failure", throwable)
    }
    private val activityScope =
        CoroutineScope(SupervisorJob() + Dispatchers.Main + scopeExceptionHandler)

    private var engine: DownloaderEngine? = null
    private var methodChannel: MethodChannel? = null

    private var pendingSharedUrl: String? = null
    private var pendingStorageCallback: ((Boolean) -> Unit)? = null

    private fun getOrCreateEngine(): DownloaderEngine {
        return engine ?: DownloaderEngine(applicationContext).also { created ->
            engine = created
            created.onInitError = { errorMsg ->
                methodChannel?.invokeMethod("onInitError", errorMsg)
            }
            created.warmUp(activityScope)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        getOrCreateEngine()
        if (pendingSharedUrl == null) {
            pendingSharedUrl = extractSharedUrl(intent)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val activeEngine = getOrCreateEngine()

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    activeEngine.eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    activeEngine.eventSink = null
                }
            })

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialSharedUrl" -> {
                    val shared = pendingSharedUrl
                    pendingSharedUrl = null
                    result.success(shared)
                }

                "getInitError" -> {
                    result.success(activeEngine.lastInitError)
                }

                "fetchInfo" -> {
                    val url = call.argument<String>("url")
                    if (url.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "A non-empty URL is required.", null)
                        return@setMethodCallHandler
                    }
                    activityScope.launch {
                        try {
                            val json = activeEngine.fetchInfo(url)
                            result.success(json)
                        } catch (t: Throwable) {
                            Log.e(TAG, "fetchInfo failed", t)
                            result.error(
                                "FETCH_INFO_ERROR",
                                t.message ?: "Failed to fetch video info.",
                                null
                            )
                        }
                    }
                }

                "startDownload" -> {
                    val url = call.argument<String>("url")
                    val maxHeight = call.argument<Int>("maxHeight") ?: 0
                    val audioOnly = call.argument<Boolean>("audioOnly") ?: false
                    val container = call.argument<String>("container") ?: "mp4"
                    val forceH264 = call.argument<Boolean>("forceH264") ?: false

                    if (url.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "A non-empty URL is required.", null)
                        return@setMethodCallHandler
                    }

                    ensureLegacyStoragePermission { granted ->
                        if (!granted) {
                            result.error(
                                "PERMISSION_DENIED",
                                "Storage permission is required to save downloads on Android 9 and below.",
                                null
                            )
                            return@ensureLegacyStoragePermission
                        }

                        activityScope.launch {
                            try {
                                val saved = activeEngine.startDownload(
                                    url,
                                    maxHeight,
                                    audioOnly,
                                    container,
                                    forceH264
                                )
                                result.success(saved)
                            } catch (_: YoutubeDL.CanceledException) {
                                result.error("CANCELED", "Download canceled.", null)
                            } catch (t: Throwable) {
                                Log.e(TAG, "startDownload failed", t)
                                result.error(
                                    "DOWNLOAD_ERROR",
                                    t.message ?: "Download failed.",
                                    null
                                )
                            }
                        }
                    }
                }

                "cancelDownload" -> {
                    val canceled = activeEngine.cancelDownload()
                    result.success(canceled)
                }

                "updateYtDlp" -> {
                    activityScope.launch {
                        try {
                            val status = activeEngine.updateYtDlp()
                            result.success(status)
                        } catch (t: Throwable) {
                            Log.e(TAG, "updateYtDlp failed", t)
                            result.error(
                                "UPDATE_ERROR",
                                t.message ?: "Failed to update yt-dlp.",
                                null
                            )
                        }
                    }
                }

                "getYtDlpVersion" -> {
                    activityScope.launch {
                        try {
                            val version = activeEngine.getYtDlpVersion()
                            result.success(version)
                        } catch (t: Throwable) {
                            Log.e(TAG, "getYtDlpVersion failed", t)
                            result.success(null)
                        }
                    }
                }

                "openFile" -> {
                    val uriString = call.argument<String>("contentUri")
                    val mimeType = call.argument<String>("mimeType") ?: "*/*"
                    if (uriString.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing content URI.", null)
                        return@setMethodCallHandler
                    }
                    openMediaUri(uriString, mimeType, result)
                }

                "shareFile" -> {
                    val uriString = call.argument<String>("contentUri")
                    val mimeType = call.argument<String>("mimeType") ?: "*/*"
                    val title = call.argument<String>("title") ?: "Share Video"
                    if (uriString.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing content URI.", null)
                        return@setMethodCallHandler
                    }
                    shareMediaUri(uriString, mimeType, title, result)
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val sharedUrl = extractSharedUrl(intent) ?: return
        val channel = methodChannel
        if (channel != null) {
            channel.invokeMethod("onSharedUrl", sharedUrl)
        } else {
            pendingSharedUrl = sharedUrl
        }
    }

    private fun extractSharedUrl(intent: Intent?): String? {
        if (intent == null) return null
        if (intent.action != Intent.ACTION_SEND) return null
        if (intent.type != "text/plain") return null

        val rawText = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim() ?: return null
        val match = URL_REGEX.find(rawText)?.value
        return (match ?: rawText)
            .trimEnd('.', ',', ';', ')', ']', '>')
            .takeIf { it.isNotBlank() }
    }

    private fun ensureLegacyStoragePermission(onResult: (Boolean) -> Unit) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            onResult(true)
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.WRITE_EXTERNAL_STORAGE
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            onResult(true)
            return
        }
        pendingStorageCallback = onResult
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
            STORAGE_PERMISSION_REQUEST_CODE
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == STORAGE_PERMISSION_REQUEST_CODE) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            val callback = pendingStorageCallback
            pendingStorageCallback = null
            callback?.invoke(granted)
        }
    }

    private fun openMediaUri(uriString: String, mimeType: String, result: MethodChannel.Result) {
        try {
            val uri = Uri.parse(uriString)
            val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, mimeType)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(viewIntent, "Open with"))
            result.success(true)
        } catch (_: ActivityNotFoundException) {
            result.error("NO_APP", "No compatible app found to open this file.", null)
        } catch (e: Exception) {
            result.error("OPEN_ERROR", e.message ?: "Failed to open file.", null)
        }
    }

    private fun shareMediaUri(
        uriString: String,
        mimeType: String,
        title: String,
        result: MethodChannel.Result
    ) {
        try {
            val uri = Uri.parse(uriString)
            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(shareIntent, title))
            result.success(true)
        } catch (e: Exception) {
            result.error("SHARE_ERROR", e.message ?: "Failed to share file.", null)
        }
    }

    override fun onDestroy() {
        activityScope.cancel()
        super.onDestroy()
    }
}
