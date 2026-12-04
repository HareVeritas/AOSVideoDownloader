class VideoMetadata {
  const VideoMetadata({
    required this.title,
    required this.uploader,
    required this.durationSeconds,
    required this.thumbnailUrl,
    required this.resolutions,
    required this.hasAudioOnly,
  });

  final String title;
  final String uploader;
  final int durationSeconds;
  final String thumbnailUrl;
  final List<int> resolutions;
  final bool hasAudioOnly;

  factory VideoMetadata.fromJson(Map<String, dynamic> json) {
    final rawResolutions = json['resolutions'] as List<dynamic>? ?? const [];
    final parsedResolutions = rawResolutions
        .whereType<num>()
        .map((value) => value.toInt())
        .where((height) => height > 0)
        .toSet()
        .toList()
      ..sort((a, b) => b.compareTo(a));

    return VideoMetadata(
      title: (json['title'] as String?)?.trim().isNotEmpty == true
          ? (json['title'] as String).trim()
          : 'Untitled Video',
      uploader: (json['uploader'] as String?)?.trim().isNotEmpty == true
          ? (json['uploader'] as String).trim()
          : 'Unknown',
      durationSeconds: (json['duration'] as num?)?.toInt() ?? 0,
      thumbnailUrl: (json['thumbnail'] as String?)?.trim() ?? '',
      resolutions: parsedResolutions,
      hasAudioOnly: (json['hasAudioOnly'] as bool?) ?? true,
    );
  }

  String get formattedDuration => formatSeconds(durationSeconds);

  static String formatSeconds(int totalSeconds) {
    if (totalSeconds <= 0) return '--:--';
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;

    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mm:$ss';
    }
    return '$minutes:$ss';
  }
}

class DownloadProgressEvent {
  const DownloadProgressEvent({
    required this.progress,
    required this.etaInSeconds,
    required this.line,
    this.type = 'progress',
    this.error,
  });

  final double progress;
  final int etaInSeconds;
  final String line;
  final String type;
  final String? error;

  factory DownloadProgressEvent.fromMap(Map<dynamic, dynamic> map) {
    return DownloadProgressEvent(
      progress: (map['progress'] as num?)?.toDouble() ?? -1.0,
      etaInSeconds: (map['etaInSeconds'] as num?)?.toInt() ?? -1,
      line: (map['line'] as String?) ?? '',
      type: (map['type'] as String?) ?? 'progress',
      error: map['error'] as String?,
    );
  }
}

class SavedDownloadItem {
  const SavedDownloadItem({
    required this.title,
    required this.fileName,
    required this.displayPath,
    required this.contentUri,
    required this.mimeType,
    required this.fileSizeBytes,
    required this.qualityLabel,
    required this.container,
    required this.audioOnly,
    required this.completedAt,
  });

  final String title;
  final String fileName;
  final String displayPath;
  final String contentUri;
  final String mimeType;
  final int fileSizeBytes;
  final String qualityLabel;
  final String container;
  final bool audioOnly;
  final DateTime completedAt;

  String get formattedSize {
    if (fileSizeBytes <= 0) return 'Unknown size';
    const units = ['B', 'KB', 'MB', 'GB'];
    double size = fileSizeBytes.toDouble();
    var unitIndex = 0;
    while (size >= 1024 && unitIndex < units.length - 1) {
      size /= 1024;
      unitIndex++;
    }
    final decimals = unitIndex == 0 ? 0 : 1;
    return '${size.toStringAsFixed(decimals)} ${units[unitIndex]}';
  }
}

enum DownloadState {
  idle,
  downloading,
  completed,
  canceled,
  error,
}
