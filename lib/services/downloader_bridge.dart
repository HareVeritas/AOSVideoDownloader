import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/downloader_models.dart';

class DownloaderBridge {
  DownloaderBridge();

  static const MethodChannel _methods =
      MethodChannel('com.personal.downloader/methods');
  static const EventChannel _progressEvents =
      EventChannel('com.personal.downloader/progress');

  Stream<DownloadProgressEvent>? _cachedProgressStream;

  Stream<DownloadProgressEvent> get progressStream {
    _cachedProgressStream ??= _progressEvents
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map((event) => DownloadProgressEvent.fromMap(event as Map<dynamic, dynamic>));
    return _cachedProgressStream!;
  }

  void setMethodHandlers({
    required void Function(String url) onSharedUrl,
    void Function(String errorMessage)? onInitError,
  }) {
    _methods.setMethodCallHandler((call) async {
      if (call.method == 'onSharedUrl') {
        final raw = call.arguments as String?;
        if (raw != null && raw.trim().isNotEmpty) {
          onSharedUrl(raw.trim());
        }
      } else if (call.method == 'onInitError') {
        final msg = call.arguments as String?;
        if (msg != null && msg.trim().isNotEmpty) {
          onInitError?.call(msg.trim());
        }
      }
    });
  }

  Future<String?> getInitError() async {
    final result = await _methods.invokeMethod<String>('getInitError');
    final trimmed = result?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  Future<String?> getInitialSharedUrl() async {
    final result = await _methods.invokeMethod<String>('getInitialSharedUrl');
    final trimmed = result?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  Future<VideoMetadata> fetchInfo(String url) async {
    final rawJson = await _methods.invokeMethod<String>(
      'fetchInfo',
      {'url': url},
    );
    if (rawJson == null || rawJson.isEmpty) {
      throw PlatformException(
        code: 'EMPTY_RESPONSE',
        message: 'No video metadata returned from native bridge.',
      );
    }
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    return VideoMetadata.fromJson(decoded);
  }

  Future<SavedDownloadItem> startDownload({
    required String url,
    required String title,
    required int maxHeight,
    required bool audioOnly,
    required String container,
    bool forceH264 = false,
  }) async {
    final result = await _methods.invokeMapMethod<String, dynamic>(
      'startDownload',
      {
        'url': url,
        'maxHeight': maxHeight,
        'audioOnly': audioOnly,
        'container': container,
        'forceH264': forceH264,
      },
    );
    if (result == null) {
      throw PlatformException(
        code: 'EMPTY_RESULT',
        message: 'Download finished without returning output file metadata.',
      );
    }

    final fileName = (result['fileName'] as String?) ?? 'download';
    final displayPath =
        (result['displayPath'] as String?) ?? 'Downloads/VideoDownloader/$fileName';
    final contentUri = (result['contentUri'] as String?) ?? '';
    final mimeType = (result['mimeType'] as String?) ?? '*/*';
    final fileSizeBytes = (result['fileSizeBytes'] as num?)?.toInt() ?? 0;

    final qualityLabel = audioOnly
        ? 'Audio Only'
        : (maxHeight <= 0 ? 'Best Available' : '${maxHeight}p');

    return SavedDownloadItem(
      title: title.isNotEmpty ? title : fileName,
      fileName: fileName,
      displayPath: displayPath,
      contentUri: contentUri,
      mimeType: mimeType,
      fileSizeBytes: fileSizeBytes,
      qualityLabel: qualityLabel,
      container: container.toUpperCase(),
      audioOnly: audioOnly,
      completedAt: DateTime.now(),
    );
  }

  Future<bool> cancelDownload() async {
    final canceled = await _methods.invokeMethod<bool>('cancelDownload');
    return canceled ?? false;
  }

  Future<String> updateYtDlp() async {
    final status = await _methods.invokeMethod<String>('updateYtDlp');
    return status ?? 'yt-dlp update check completed';
  }

  Future<String?> getYtDlpVersion() async {
    final version = await _methods.invokeMethod<String>('getYtDlpVersion');
    final trimmed = version?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  Future<void> openFile({
    required String contentUri,
    required String mimeType,
  }) async {
    await _methods.invokeMethod<bool>(
      'openFile',
      {
        'contentUri': contentUri,
        'mimeType': mimeType,
      },
    );
  }

  Future<void> shareFile({
    required String contentUri,
    required String mimeType,
    required String title,
  }) async {
    await _methods.invokeMethod<bool>(
      'shareFile',
      {
        'contentUri': contentUri,
        'mimeType': mimeType,
        'title': title,
      },
    );
  }
}
