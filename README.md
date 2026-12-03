<div align="center">

# AOSVideoDownloader

A standalone Android video and audio downloader powered by Flutter, `yt-dlp`, and on-device FFmpeg stream muxing—no external server required.

[![Latest Release](https://img.shields.io/github/v/release/HareVeritas/AOSVideoDownloader?style=for-the-badge&color=brightgreen)](https://github.com/HareVeritas/AOSVideoDownloader/releases/latest)
[![Total Downloads](https://img.shields.io/github/downloads/HareVeritas/AOSVideoDownloader/total?style=for-the-badge&color=blue)](https://github.com/HareVeritas/AOSVideoDownloader/releases)
[![Android API 24+](https://img.shields.io/badge/Android-7.0%2B%20(API%2024)-3DDC84?style=for-the-badge&logo=android&logoColor=white)](#download--installation)
[![Flutter + Kotlin](https://img.shields.io/badge/Flutter_%2B_Kotlin-02569B?style=for-the-badge&logo=flutter&logoColor=white)](#architecture)

<br />

[![Download Latest APK](https://img.shields.io/badge/Download_Latest_APK-2EA44F?style=for-the-badge&logo=android&logoColor=white)](https://github.com/HareVeritas/AOSVideoDownloader/releases/latest)

</div>

---

## Features

- **Full-Resolution Downloads (up to 4K):** Fetches available stream resolutions (`2160p`, `1440p`, `1080p`, `720p`, `480p`, etc., plus **Best Available**) from YouTube, X/Twitter, and other `yt-dlp`-supported sites and merges adaptive video + audio streams on-device with FFmpeg.
- **Gallery-Compatible MP4 Codec Sorting:**
  - Up to `1080p` (`MP4`): Prioritizes `H.264 + AAC`, remuxes to MP4, and applies `-movflags +faststart` for stock Android Gallery playback.
  - Above `1080p` / **Best Available** (`MP4`): Prioritizes `VP9 + AAC` over AV1 for broader hardware decoder compatibility.
- **Container & Audio-Only Modes:** Choose between `MP4` and `MKV` for video, or switch to **Audio Only** (`MP3` / `M4A`).
- **Android Share Sheet Integration:** Registers an `ACTION_SEND` (`text/plain`) intent filter—sharing a link directly from YouTube or X/Twitter auto-fills the URL and fetches formats immediately.
- **In-App `yt-dlp` Nightly Updater & QuickJS EJS:** Includes a one-tap **Update yt-dlp** action (`UpdateChannel.NIGHTLY`) plus QuickJS (`libqjs.so`) and `ejs:github` support for YouTube challenge solving.
- **Scoped Storage Safe (`MediaStore`):** Downloads and merges inside the app's private `cacheDir` first, exports finished media to `Downloads/VideoDownloader` (`MediaStore.Downloads` with `IS_PENDING` on Android 10+ and `MediaScannerConnection` on Android 7–9), and cleans up temporary files in a `finally` block.
- **Live Progress, Cancellation & Logs:** Displays a Material 3 dark UI with Paste/Clear actions, thumbnail/metadata preview, real-time progress bar, ETA, active cancellation (`destroyProcessById`), expandable monospace logs, and a session **History** tab with Open/Share/Copy-Path actions.

---

## Download & Installation

1. Open the [**Latest Release**](https://github.com/HareVeritas/AOSVideoDownloader/releases/latest) page.
2. Download `app-arm64-v8a-release.apk` (recommended for modern 64-bit Android devices).
3. Install the APK on your Android device (`Android 7.0` / `API 24` or higher), allowing installation from your browser or file manager if prompted.
4. On first launch, allow a few seconds for the bundled Python and FFmpeg runtime to unpack into app storage, and tap **Update** in the app if prompted to pull the latest `yt-dlp` nightly build.

---

## Architecture

```text
Flutter UI (Material 3 Dark)
  │
  ├── MethodChannel ("com.personal.downloader/methods")
  │     └── fetchInfo, startDownload, cancelDownload, updateYtDlp,
  │         getYtDlpVersion, getInitialSharedUrl / onSharedUrl, openFile, shareFile
  │
  └── EventChannel ("com.personal.downloader/progress")
        └── Live progress %, ETA, and raw status/log lines
  │
  ▼
Native Android Kotlin (MainActivity.kt + DownloaderEngine.kt)
  └── youtubedl-android 0.18.1 (yt-dlp + Python + QuickJS) + FFmpeg 0.18.1
        ├── Temp download & FFmpeg merge in context.cacheDir
        └── Final export to Downloads/VideoDownloader via MediaStore
```

---

## Building from Source

Prerequisites: Flutter SDK (`3.35+`), Android SDK, and JDK 17 or JDK 21.

```bash
git clone https://github.com/HareVeritas/AOSVideoDownloader.git
cd AOSVideoDownloader
flutter pub get
flutter build apk --release --split-per-abi
```

The split APKs will be generated under `build/app/outputs/flutter-apk/` (including `app-arm64-v8a-release.apk`).

---

## Acknowledgements

- [yt-dlp](https://github.com/yt-dlp/yt-dlp) — Media extraction engine
- [youtubedl-android](https://github.com/junkfood02/youtubedl-android) — Android wrapper bundling `yt-dlp`, Python, QuickJS, and FFmpeg
- [FFmpeg](https://ffmpeg.org/) — On-device stream muxing and audio extraction
- [Flutter](https://flutter.dev/) — Cross-platform Material 3 UI toolkit

---

## Disclaimer

This application is intended for personal and educational use only (such as archiving your own uploads, public-domain content, or media you have permission to download). Users are solely responsible for complying with applicable copyright laws and the terms of service of supported platforms.
