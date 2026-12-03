import 'package:flutter/material.dart';

import '../models/downloader_models.dart';

class ProgressSection extends StatefulWidget {
  const ProgressSection({
    super.key,
    required this.state,
    required this.progress,
    required this.etaInSeconds,
    required this.statusLine,
    required this.logs,
    required this.onCancel,
    this.errorMessage,
    this.onUpdateAndRetry,
    this.isUpdatingYtDlp = false,
  });

  final DownloadState state;
  final double progress;
  final int etaInSeconds;
  final String statusLine;
  final List<String> logs;
  final VoidCallback onCancel;
  final String? errorMessage;
  final VoidCallback? onUpdateAndRetry;
  final bool isUpdatingYtDlp;

  @override
  State<ProgressSection> createState() => _ProgressSectionState();
}

class _ProgressSectionState extends State<ProgressSection> {
  bool _logsExpanded = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final isDownloading = widget.state == DownloadState.downloading;
    final hasKnownProgress = widget.progress >= 0;
    final errorText = widget.errorMessage ?? '';
    final suggestsYtDlpUpdate = widget.state == DownloadState.error &&
        widget.onUpdateAndRetry != null &&
        (errorText.contains('403') ||
            errorText.contains('Forbidden') ||
            errorText.contains('older than 90 days') ||
            errorText.contains('SABR'));

    final String headline;
    final Color accentColor;
    switch (widget.state) {
      case DownloadState.downloading:
        headline = hasKnownProgress
            ? 'Downloading (${widget.progress.clamp(0.0, 100.0).toStringAsFixed(1)}%)'
            : 'Processing...';
        accentColor = colorScheme.primary;
      case DownloadState.completed:
        headline = 'Download complete';
        accentColor = colorScheme.tertiary;
      case DownloadState.canceled:
        headline = 'Download canceled';
        accentColor = colorScheme.secondary;
      case DownloadState.error:
        headline = 'Download failed';
        accentColor = colorScheme.error;
      case DownloadState.idle:
        headline = 'Ready';
        accentColor = colorScheme.onSurfaceVariant;
    }

    final etaLabel = widget.etaInSeconds >= 0 && isDownloading
        ? 'ETA ${VideoMetadata.formatSeconds(widget.etaInSeconds)}'
        : '';

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    headline,
                    style: textTheme.titleSmall?.copyWith(
                      color: accentColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (etaLabel.isNotEmpty)
                  Text(
                    etaLabel,
                    style: textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            if (isDownloading) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: hasKnownProgress
                    ? (widget.progress / 100.0).clamp(0.0, 1.0)
                    : null,
                borderRadius: BorderRadius.circular(4),
              ),
            ],
            if (widget.statusLine.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                widget.statusLine,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (widget.errorMessage != null &&
                widget.errorMessage!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                widget.errorMessage!,
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      _logsExpanded = !_logsExpanded;
                    });
                  },
                  icon: Icon(
                    _logsExpanded
                        ? Icons.expand_less
                        : Icons.terminal_outlined,
                    size: 18,
                  ),
                  label: Text(
                    _logsExpanded
                        ? 'Hide Logs (${widget.logs.length})'
                        : 'Show Logs (${widget.logs.length})',
                  ),
                ),
                if (isDownloading)
                  OutlinedButton.icon(
                    onPressed: widget.onCancel,
                    icon: const Icon(Icons.close, size: 18),
                    label: const Text('Cancel'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colorScheme.error,
                    ),
                  ),
                if (suggestsYtDlpUpdate)
                  FilledButton.tonalIcon(
                    onPressed:
                        widget.isUpdatingYtDlp ? null : widget.onUpdateAndRetry,
                    icon: widget.isUpdatingYtDlp
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.system_update_alt, size: 18),
                    label: Text(
                      widget.isUpdatingYtDlp
                          ? 'Updating yt-dlp...'
                          : 'Update yt-dlp & Retry',
                    ),
                  ),
              ],
            ),
            if (_logsExpanded) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 160),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: widget.logs.isEmpty
                    ? Text(
                        'No log output yet.',
                        style: textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          color: colorScheme.onSurfaceVariant,
                        ),
                      )
                    : SingleChildScrollView(
                        reverse: true,
                        child: SelectableText(
                          widget.logs.join('\n'),
                          style: textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                            fontSize: 11.5,
                            height: 1.35,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
