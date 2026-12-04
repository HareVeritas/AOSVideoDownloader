package com.personal.video_downloader

import android.content.ContentValues
import android.content.Context
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import androidx.core.content.FileProvider
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import com.yausername.youtubedl_android.mapper.VideoInfo
import io.flutter.plugin.common.EventChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.util.Locale
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

data class SavedMediaResult(
    val fileName: String,
    val displayPath: String,
    val contentUri: String,
    val mimeType: String,
    val fileSizeBytes: Long
) {
    fun toMap(): Map<String, Any> = mapOf(
        "fileName" to fileName,
        "displayPath" to displayPath,
        "contentUri" to contentUri,
        "mimeType" to mimeType,
        "fileSizeBytes" to fileSizeBytes
    )
}

class DownloaderEngine(private val appContext: Context) {

    companion object {
        private const val TAG = "DownloaderEngine"
    }

    private val initMutex = Mutex()
    private val updateMutex = Mutex()
    @Volatile
    private var isInitialized = false
    @Volatile
    var lastInitError: String? = null
        private set

    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile
    var eventSink: EventChannel.EventSink? = null
    @Volatile
    var onInitError: ((String) -> Unit)? = null

    private val isDownloading = AtomicBoolean(false)
    private val cancelRequested = AtomicBoolean(false)
    private val activeProcessId = AtomicReference<String?>(null)

    fun warmUp(scope: CoroutineScope) {
        scope.launch(Dispatchers.IO) {
            try {
                ensureInitialized()
            } catch (e: Throwable) {
                Log.e(TAG, "Background initialization failed", e)
            }
        }
    }

    private suspend fun ensureInitialized() {
        if (isInitialized) return
        initMutex.withLock {
            if (isInitialized) return
            withContext(Dispatchers.IO) {
                try {
                    YoutubeDL.getInstance().init(appContext)
                    FFmpeg.getInstance().init(appContext)
                    isInitialized = true
                    lastInitError = null
                } catch (e: Throwable) {
                    val detail = e.message?.takeIf { it.isNotBlank() }
                        ?: e::class.java.simpleName
                    val message = "Failed to initialize native downloader runtime: $detail"
                    Log.e(TAG, message, e)
                    lastInitError = message
                    emitInitError(message)
                    throw IllegalStateException(message, e)
                }
            }
        }
    }

    private fun emitInitError(message: String) {
        val payload = mapOf(
            "type" to "init_error",
            "progress" to -1.0,
            "etaInSeconds" to -1L,
            "line" to "INIT ERROR: $message",
            "error" to message
        )
        mainHandler.post {
            eventSink?.success(payload)
            onInitError?.invoke(message)
        }
    }

    private fun emitProgress(progress: Double, etaInSeconds: Long, line: String) {
        val payload = mapOf(
            "type" to "progress",
            "progress" to progress,
            "etaInSeconds" to etaInSeconds,
            "line" to line
        )
        mainHandler.post {
            eventSink?.success(payload)
        }
    }

    private fun configureRuntimeOptions(request: YoutubeDLRequest) {
        request.addOption("--no-playlist")

        val ytdlpCacheDir = File(appContext.cacheDir, "ytdlp-cache").apply {
            if (!exists()) mkdirs()
        }
        request.addOption("--cache-dir", ytdlpCacheDir.absolutePath)

        val qjsBinary = File(appContext.applicationInfo.nativeLibraryDir, "libqjs.so")
        if (qjsBinary.exists()) {
            request.addOption("--js-runtimes", "quickjs:${qjsBinary.absolutePath}")
        }

        request.addOption("--remote-components", "ejs:github")
    }

    suspend fun getYtDlpVersion(): String? {
        ensureInitialized()
        return withContext(Dispatchers.IO) {
            runCatching {
                YoutubeDL.getInstance().versionName(appContext)
                    ?: YoutubeDL.getInstance().version(appContext)
            }.getOrNull()?.takeIf { it.isNotBlank() }
        }
    }

    suspend fun fetchInfo(url: String): String {
        val cleanUrl = url.trim()
        require(cleanUrl.isNotEmpty()) { "URL cannot be empty." }

        ensureInitialized()

        return withContext(Dispatchers.IO) {
            val request = YoutubeDLRequest(cleanUrl).apply {
                configureRuntimeOptions(this)
            }
            val info: VideoInfo = YoutubeDL.getInstance().getInfo(request)

            val resolutions = sortedSetOf<Int>(compareByDescending { it })
            info.formats?.forEach { format ->
                val height = format.height
                val vcodec = format.vcodec
                if (height > 0 && vcodec != "none") {
                    resolutions.add(height)
                }
            }

            JSONObject().apply {
                put("title", info.title?.takeIf { it.isNotBlank() } ?: "Untitled Video")
                put("uploader", info.uploader?.takeIf { it.isNotBlank() } ?: "Unknown")
                put("duration", info.duration)
                put("thumbnail", info.thumbnail ?: "")
                put("resolutions", JSONArray(resolutions.toList()))
                put("hasAudioOnly", true)
            }.toString()
        }
    }

    suspend fun startDownload(
        url: String,
        maxHeight: Int,
        audioOnly: Boolean,
        container: String,
        forceH264: Boolean = false
    ): Map<String, Any> {
        val cleanUrl = url.trim()
        require(cleanUrl.isNotEmpty()) { "URL cannot be empty." }

        if (!isDownloading.compareAndSet(false, true)) {
            throw IllegalStateException("Another download is already in progress.")
        }

        val processId = UUID.randomUUID().toString()
        activeProcessId.set(processId)
        cancelRequested.set(false)

        val tempDir = File(appContext.cacheDir, "dl_$processId")

        try {
            ensureInitialized()

            return withContext(Dispatchers.IO) {
                if (!tempDir.exists() && !tempDir.mkdirs()) {
                    throw IOException("Failed to create temporary cache directory.")
                }

                emitProgress(-1.0, -1L, "Preparing download...")

                val expectedExt: String
                val request = YoutubeDLRequest(cleanUrl).apply {
                    configureRuntimeOptions(this)
                    addOption("--newline")
                    addOption("-o", File(tempDir, "%(title).120B.%(ext)s").absolutePath)

                    if (audioOnly) {
                        val audioFormat = if (container.equals("m4a", ignoreCase = true)) {
                            "m4a"
                        } else {
                            "mp3"
                        }
                        expectedExt = audioFormat
                        addOption("-x")
                        addOption("--audio-format", audioFormat)
                    } else {
                        val mergeFormat = if (container.equals("mkv", ignoreCase = true)) {
                            "mkv"
                        } else {
                            "mp4"
                        }
                        val preferM4aAudio = mergeFormat == "mp4" && !forceH264

                        if (maxHeight <= 0) {
                            addOption(
                                "-f",
                                if (preferM4aAudio) {
                                    "bestvideo+bestaudio[ext=m4a]/bestvideo+bestaudio/best"
                                } else {
                                    "bestvideo+bestaudio/best"
                                }
                            )
                        } else {
                            addOption(
                                "-f",
                                if (preferM4aAudio) {
                                    "bestvideo[height<=$maxHeight]+bestaudio[ext=m4a]/bestvideo[height<=$maxHeight]+bestaudio/best[height<=$maxHeight]/best"
                                } else {
                                    "bestvideo[height<=$maxHeight]+bestaudio/best[height<=$maxHeight]/best"
                                }
                            )
                        }

                        expectedExt = mergeFormat

                        if (mergeFormat == "mp4" && forceH264) {
                            if (maxHeight in 1..1080) {
                                addOption("-S", "vcodec:h264,res,acodec:aac")
                            } else {
                                addOption("-S", "res,vcodec:vp9,acodec:aac")
                            }
                            addOption("--merge-output-format", "mkv")
                            addOption("--recode-video", "mp4")
                            addOption(
                                "--postprocessor-args",
                                "VideoConvertor+ffmpeg_o:-c:v libx264 -profile:v high -level:v 5.2 -preset veryfast -crf 20 -pix_fmt yuv420p -movflags +faststart -c:a aac -b:a 192k"
                            )
                        } else if (mergeFormat == "mp4") {
                            addOption("--merge-output-format", "mp4")
                            addOption("--remux-video", "mp4")
                            if (maxHeight in 1..1080) {
                                addOption("-S", "vcodec:h264,res,acodec:aac")
                            } else {
                                addOption("-S", "res,vcodec:vp9,acodec:aac")
                            }
                            addOption(
                                "--postprocessor-args",
                                "Merger+ffmpeg:-movflags +faststart"
                            )
                        } else {
                            addOption("--merge-output-format", "mkv")
                        }
                    }
                }

                YoutubeDL.getInstance().execute(request, processId) { progress, etaInSeconds, line ->
                    emitProgress(progress.toDouble(), etaInSeconds, line)
                }

                if (cancelRequested.get()) {
                    throw YoutubeDL.CanceledException()
                }

                val outputFile = findFinalOutputFile(tempDir, expectedExt)
                    ?: throw IOException("Download completed, but no output media file was produced.")

                emitProgress(100.0, 0L, "Saving to Downloads/VideoDownloader...")

                val saved = saveToPublicDownloads(outputFile)
                emitProgress(100.0, 0L, "Saved: ${saved.displayPath}")
                saved.toMap()
            }
        } finally {
            activeProcessId.set(null)
            tempDir.deleteRecursively()
            isDownloading.set(false)
        }
    }

    fun cancelDownload(): Boolean {
        cancelRequested.set(true)
        val processId = activeProcessId.get() ?: return false
        emitProgress(-1.0, -1L, "Canceling download...")
        return YoutubeDL.getInstance().destroyProcessById(processId)
    }

    suspend fun updateYtDlp(): String {
        if (isDownloading.get()) {
            throw IllegalStateException("Cannot update yt-dlp while a download is in progress.")
        }
        ensureInitialized()
        return updateMutex.withLock {
            withContext(Dispatchers.IO) {
                val status = YoutubeDL.getInstance().updateYoutubeDL(
                    appContext,
                    YoutubeDL.UpdateChannel.NIGHTLY
                )
                val version = runCatching {
                    YoutubeDL.getInstance().versionName(appContext)
                        ?: YoutubeDL.getInstance().version(appContext)
                }.getOrNull()
                when (status) {
                    YoutubeDL.UpdateStatus.DONE ->
                        if (!version.isNullOrBlank()) {
                            "yt-dlp updated to nightly ($version)"
                        } else {
                            "yt-dlp updated to latest nightly"
                        }
                    YoutubeDL.UpdateStatus.ALREADY_UP_TO_DATE ->
                        if (!version.isNullOrBlank()) {
                            "yt-dlp is already up to date ($version)"
                        } else {
                            "yt-dlp is already up to date"
                        }
                    null -> "yt-dlp update check completed"
                }
            }
        }
    }

    private val unmergedTempFileRegex = Regex(
        """\.f(?:\d+|(?:hls|http|dash)[_-]?\d+)(?:[-_][a-z0-9]+)?\.[^.]+$""",
        RegexOption.IGNORE_CASE
    )
    private val tempSuffixRegex = Regex(
        """\.temp\.[^.]+$""",
        RegexOption.IGNORE_CASE
    )

    private fun findFinalOutputFile(tempDir: File, expectedExt: String): File? {
        val candidates = tempDir.listFiles()
            ?.filter { file ->
                val name = file.name
                file.isFile &&
                    file.length() > 0 &&
                    !name.endsWith(".part", ignoreCase = true) &&
                    !name.contains(".part-", ignoreCase = true) &&
                    !name.endsWith(".ytdl", ignoreCase = true) &&
                    !name.endsWith(".temp", ignoreCase = true) &&
                    !name.endsWith(".tmp", ignoreCase = true) &&
                    !unmergedTempFileRegex.containsMatchIn(name) &&
                    !tempSuffixRegex.containsMatchIn(name)
            }
            ?: return null

        val matchingExt = candidates.filter {
            it.extension.equals(expectedExt, ignoreCase = true)
        }
        return (if (matchingExt.isNotEmpty()) matchingExt else candidates)
            .maxByOrNull { it.length() }
    }

    private fun saveToPublicDownloads(sourceFile: File): SavedMediaResult {
        val actualExt = sourceFile.extension.lowercase(Locale.US)
        val safeBase = sanitizeBaseName(sourceFile.nameWithoutExtension)
        val safeName = if (actualExt.isNotEmpty()) "$safeBase.$actualExt" else safeBase
        val mimeType = detectMimeType(actualExt)
        val fileSize = sourceFile.length()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val relativeDir = "${Environment.DIRECTORY_DOWNLOADS}/VideoDownloader"
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, safeName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relativeDir)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }

            val resolver = appContext.contentResolver
            val itemUri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IOException("Could not create MediaStore record in Downloads/VideoDownloader.")

            try {
                resolver.openOutputStream(itemUri)?.use { output ->
                    sourceFile.inputStream().use { input ->
                        input.copyTo(output)
                    }
                    output.flush()
                } ?: throw IOException("Could not open MediaStore output stream.")

                val completeValues = ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                }
                resolver.update(itemUri, completeValues, null, null)
            } catch (e: Exception) {
                resolver.delete(itemUri, null, null)
                throw e
            }

            val finalName = queryDisplayName(itemUri) ?: safeName
            return SavedMediaResult(
                fileName = finalName,
                displayPath = "Downloads/VideoDownloader/$finalName",
                contentUri = itemUri.toString(),
                mimeType = mimeType,
                fileSizeBytes = fileSize
            )
        } else {
            @Suppress("DEPRECATION")
            val downloadsDir = Environment.getExternalStoragePublicDirectory(
                Environment.DIRECTORY_DOWNLOADS
            )
            val targetDir = File(downloadsDir, "VideoDownloader").apply {
                if (!exists() && !mkdirs()) {
                    throw IOException("Could not create $absolutePath")
                }
            }
            val targetFile = createUniqueFile(targetDir, safeName)
            sourceFile.inputStream().use { input ->
                targetFile.outputStream().use { output ->
                    input.copyTo(output)
                    output.flush()
                }
            }

            MediaScannerConnection.scanFile(
                appContext,
                arrayOf(targetFile.absolutePath),
                arrayOf(mimeType),
                null
            )

            val contentUri = FileProvider.getUriForFile(
                appContext,
                "${appContext.packageName}.fileprovider",
                targetFile
            )

            return SavedMediaResult(
                fileName = targetFile.name,
                displayPath = "Downloads/VideoDownloader/${targetFile.name}",
                contentUri = contentUri.toString(),
                mimeType = mimeType,
                fileSizeBytes = targetFile.length()
            )
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        return runCatching {
            appContext.contentResolver.query(
                uri,
                arrayOf(MediaStore.MediaColumns.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    cursor.getString(0)
                } else {
                    null
                }
            }
        }.getOrNull()
    }

    private fun createUniqueFile(directory: File, fileName: String): File {
        var candidate = File(directory, fileName)
        if (!candidate.exists()) return candidate

        val dotIndex = fileName.lastIndexOf('.')
        val base = if (dotIndex > 0) fileName.substring(0, dotIndex) else fileName
        val ext = if (dotIndex > 0) fileName.substring(dotIndex) else ""

        var counter = 1
        while (candidate.exists()) {
            candidate = File(directory, "$base ($counter)$ext")
            counter++
        }
        return candidate
    }

    private fun sanitizeBaseName(rawBase: String): String {
        val cleaned = rawBase
            .replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "_")
            .replace(Regex("\\s+"), " ")
            .trim()
        return cleaned.ifEmpty { "video_${System.currentTimeMillis()}" }
    }

    private fun detectMimeType(extension: String): String {
        return when (extension.lowercase(Locale.US)) {
            "mp4" -> "video/mp4"
            "mkv" -> "video/x-matroska"
            "webm" -> "video/webm"
            "mov" -> "video/quicktime"
            "mp3" -> "audio/mpeg"
            "m4a" -> "audio/mp4"
            "opus" -> "audio/opus"
            "aac" -> "audio/aac"
            "ogg" -> "audio/ogg"
            "flac" -> "audio/flac"
            else -> "application/octet-stream"
        }
    }
}
