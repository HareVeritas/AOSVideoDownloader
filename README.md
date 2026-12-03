# AOSVideoDownloader (v1.0.0)

A standalone Android video and audio downloader built with **Flutter** (Material 3 dark UI) and **Kotlin** (`MethodChannel` + `EventChannel`), powered on-device by `youtubedl-android` (`yt-dlp` + `FFmpeg` + `QuickJS`).

No external server required — video/audio stream extraction, merging, and remuxing all run locally on the device.

## Features

- **Multi-site extraction**: Supports YouTube, X/Twitter, and other `yt-dlp`-supported sites.
- **High-resolution merging**: Downloads and merges separate video and audio streams on-device using FFmpeg (`Best Available`, `2160p`, `1440p`, `1080p`, `720p`, `480p`, etc., plus `Audio Only`).
- **Android-friendly codecs & containers**:
  - Video containers: `MP4` / `MKV`
  - `MP4` up to `1080p` prioritizes `H.264 + AAC` with `faststart` for stock Android Gallery playback.
  - `MP4` above `1080p` / `Best Available` prioritizes `VP9 + AAC` over AV1.
  - Audio extraction: `MP3` / `M4A`.
- **Scoped Storage safe**: Merges inside `cacheDir` first and exports finished files to `Downloads/VideoDownloader` via Android `MediaStore` (`IS_PENDING` lifecycle on Android 10+, `MediaScannerConnection` on Android 7–9).
- **Live progress & logs**: Real-time progress bar, percentage, ETA, cancellation (`destroyProcessById`), and expandable log output.
- **In-app `yt-dlp` updater**: Update `yt-dlp` to the latest nightly directly inside the app whenever extractors break.
- **Android Share Sheet integration**: Share a link from YouTube or X/Twitter directly to the app to auto-fill and fetch available formats.
- **Session history**: Lists completed downloads from the current session with **Open**, **Share**, and tap-to-copy saved path.

## Tech Stack

- **Flutter** (`Material 3`, dark mode default, no third-party Dart scraping packages)
- **Native Android (Kotlin)** via `com.personal.downloader/methods` & `com.personal.downloader/progress`
- **Dependencies**:
  - `io.github.junkfood02.youtubedl-android:library:0.18.1`
  - `io.github.junkfood02.youtubedl-android:ffmpeg:0.18.1`
  - `org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1`
- **Minimum SDK**: Android 7.0 (`minSdk = 24`)

## Building from Source

Prerequisites:
- Flutter SDK (`3.35+` recommended)
- Android SDK & JDK 21 (or JDK 17)

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64
```

The built APK will be output to `build/app/outputs/flutter-apk/app-release.apk`.

> Note: First-time users on YouTube should tap **Update** in the app if prompted so `yt-dlp` updates from the bundled build to the latest nightly.
