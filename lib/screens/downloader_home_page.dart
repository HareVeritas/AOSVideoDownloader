import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/downloader_models.dart';
import '../services/downloader_bridge.dart';
import '../widgets/preview_card.dart';
import '../widgets/progress_section.dart';
import 'history_tab.dart';

class DownloaderHomePage extends StatefulWidget {
  const DownloaderHomePage({
    super.key,
    this.bridge,
  });

  final DownloaderBridge? bridge;

  @override
  State<DownloaderHomePage> createState() => _DownloaderHomePageState();
}

class _DownloaderHomePageState extends State<DownloaderHomePage> {
  static const int _maxLogLines = 250;

  late final DownloaderBridge _bridge;
  final TextEditingController _urlController = TextEditingController();
  StreamSubscription<DownloadProgressEvent>? _progressSubscription;

  int _currentTabIndex = 0;

  bool _isFetchingInfo = false;
  bool _isUpdatingYtDlp = false;
  bool _ytDlpVersionLoaded = false;
  bool _ytDlpUpdatedInSession = false;
  String? _ytDlpVersion;
  String? _fetchError;

  VideoMetadata? _metadata;
  int _selectedMaxHeight = 0;
  bool _audioOnly = false;
  String _videoContainer = 'mp4';
  String _audioContainer = 'mp3';
  bool _forceH264 = false;

  DownloadState _downloadState = DownloadState.idle;
  double _progress = -1.0;
  int _etaInSeconds = -1;
  String _statusLine = '';
  String? _downloadError;
  final List<String> _logs = <String>[];

  final List<SavedDownloadItem> _history = <SavedDownloadItem>[];

  @override
  void initState() {
    super.initState();
    _bridge = widget.bridge ?? DownloaderBridge();
    _urlController.addListener(_onUrlChanged);

    _progressSubscription = _bridge.progressStream.listen(
      _onProgressEvent,
      onError: (Object error) {
        if (!mounted) return;
        _appendLog('Progress stream error: $error');
      },
    );

    _bridge.setMethodHandlers(
      onSharedUrl: _handleIncomingSharedUrl,
      onInitError: _handleInitError,
    );
    _checkInitialSharedUrl();
    _checkInitError();
    _loadYtDlpVersion();
  }

  Future<void> _checkInitError() async {
    try {
      final err = await _bridge.getInitError();
      if (!mounted || err == null) return;
      _handleInitError(err);
    } on MissingPluginException {
      // Ignored in pure widget test environments without platform channels.
    } catch (_) {
      // Ignore startup lookup errors.
    }
  }

  void _handleInitError(String message) {
    if (!mounted) return;
    setState(() {
      _fetchError = message;
      _appendLog('INIT ERROR: $message');
    });
  }

  Future<void> _loadYtDlpVersion() async {
    try {
      final version = await _bridge.getYtDlpVersion();
      if (!mounted) return;
      setState(() {
        _ytDlpVersion = version;
        _ytDlpVersionLoaded = true;
      });
    } on MissingPluginException {
      // Ignored in pure widget test environments without platform channels.
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _ytDlpVersionLoaded = true;
      });
    }
  }

  @override
  void dispose() {
    _progressSubscription?.cancel();
    _urlController.removeListener(_onUrlChanged);
    _urlController.dispose();
    super.dispose();
  }

  void _onUrlChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _checkInitialSharedUrl() async {
    try {
      final sharedUrl = await _bridge.getInitialSharedUrl();
      if (!mounted || sharedUrl == null || sharedUrl.isEmpty) return;
      _handleIncomingSharedUrl(sharedUrl);
    } on MissingPluginException {
      // Ignored in pure widget test environments without platform channels.
    } catch (_) {
      // Ignore unexpected startup share lookup errors.
    }
  }

  void _handleIncomingSharedUrl(String url) {
    if (!mounted) return;
    setState(() {
      _currentTabIndex = 0;
      _urlController.text = url;
      _urlController.selection = TextSelection.collapsed(offset: url.length);
      _fetchError = null;
    });
    _fetchInfo();
  }

  void _onProgressEvent(DownloadProgressEvent event) {
    if (!mounted) return;
    if (event.type == 'init_error') {
      final errMsg = event.error ?? event.line;
      if (errMsg.isNotEmpty) {
        _handleInitError(errMsg);
      }
      return;
    }
    setState(() {
      if (event.progress >= 0) {
        _progress = event.progress;
      } else if (event.line.contains('[Merger]') ||
          event.line.contains('[VideoConvertor]') ||
          event.line.contains('[VideoRemuxer]') ||
          event.line.contains('[ExtractAudio]') ||
          event.line.contains('Saving to Downloads')) {
        _progress = -1.0;
      }
      _etaInSeconds = event.etaInSeconds;
      if (event.line.trim().isNotEmpty) {
        _statusLine = event.line.trim();
        _appendLog(event.line.trim());
      }
    });
  }

  void _appendLog(String line) {
    if (line.isEmpty) return;
    _logs.add(line);
    if (_logs.length > _maxLogLines) {
      _logs.removeRange(0, _logs.length - _maxLogLines);
    }
  }

  Future<void> _pasteUrl() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      _showSnackBar('Clipboard is empty');
      return;
    }
    setState(() {
      _urlController.text = text;
      _urlController.selection = TextSelection.collapsed(offset: text.length);
      _fetchError = null;
    });
  }

  void _clearUrl() {
    setState(() {
      _urlController.clear();
      _fetchError = null;
      _metadata = null;
      _selectedMaxHeight = 0;
      _audioOnly = false;
    });
  }

  Future<void> _fetchInfo() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      _showSnackBar('Please enter or paste a video URL');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isFetchingInfo = true;
      _fetchError = null;
    });

    try {
      final info = await _bridge.fetchInfo(url);
      if (!mounted) return;
      setState(() {
        _metadata = info;
        _selectedMaxHeight = 0;
        _audioOnly = false;
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _fetchError = e.message ?? 'Failed to fetch video info.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fetchError = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isFetchingInfo = false;
        });
      }
    }
  }

  Future<void> _startDownload() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      _showSnackBar('Please enter or paste a video URL');
      return;
    }

    FocusScope.of(context).unfocus();
    final container = _audioOnly ? _audioContainer : _videoContainer;
    final forceH264 = (!_audioOnly && _videoContainer == 'mp4') && _forceH264;
    final title = _metadata?.title ?? 'Video';

    setState(() {
      _downloadState = DownloadState.downloading;
      _progress = -1.0;
      _etaInSeconds = -1;
      _statusLine = 'Initializing download...';
      _downloadError = null;
      _logs.clear();
      _appendLog(
        'Request: ${_audioOnly ? "Audio ($container)" : "${_selectedMaxHeight == 0 ? "Best" : "${_selectedMaxHeight}p"} ($container${forceH264 ? ", H.264" : ""})"}',
      );
    });

    try {
      final savedItem = await _bridge.startDownload(
        url: url,
        title: title,
        maxHeight: _selectedMaxHeight,
        audioOnly: _audioOnly,
        container: container,
        forceH264: forceH264,
      );
      if (!mounted) return;
      setState(() {
        _downloadState = DownloadState.completed;
        _progress = 100.0;
        _etaInSeconds = 0;
        _statusLine = 'Saved to ${savedItem.displayPath}';
        _history.insert(0, savedItem);
      });
      _showSnackBar(
        'Saved ${savedItem.fileName} to Downloads/VideoDownloader',
        actionLabel: 'History',
        onAction: () {
          if (mounted) {
            setState(() => _currentTabIndex = 1);
          }
        },
      );
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (e.code == 'CANCELED') {
        setState(() {
          _downloadState = DownloadState.canceled;
          _statusLine = 'Canceled by user.';
          _appendLog('Download canceled.');
        });
      } else {
        final msg = e.message ?? 'Download failed.';
        setState(() {
          _downloadState = DownloadState.error;
          _downloadError = msg;
          _statusLine = 'Failed';
          _appendLog('ERROR [${e.code}]: $msg');
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloadState = DownloadState.error;
        _downloadError = e.toString();
        _statusLine = 'Failed';
        _appendLog('ERROR: $e');
      });
    }
  }

  Future<void> _cancelDownload() async {
    try {
      await _bridge.cancelDownload();
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Failed to cancel: $e');
    }
  }

  Future<bool> _updateYtDlp() async {
    if (_isUpdatingYtDlp) return false;
    setState(() {
      _isUpdatingYtDlp = true;
    });

    var updatedOk = false;
    try {
      final message = await _bridge.updateYtDlp();
      final version = await _bridge.getYtDlpVersion();
      if (!mounted) return false;
      setState(() {
        _ytDlpUpdatedInSession = true;
        _ytDlpVersionLoaded = true;
        if (version != null) {
          _ytDlpVersion = version;
        }
      });
      updatedOk = true;
      _showSnackBar(message);
    } on PlatformException catch (e) {
      if (!mounted) return false;
      _showSnackBar(e.message ?? 'Failed to update yt-dlp.');
    } catch (e) {
      if (!mounted) return false;
      _showSnackBar('Update error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isUpdatingYtDlp = false;
        });
      }
    }
    return updatedOk;
  }

  Future<void> _updateAndRetryDownload() async {
    final ok = await _updateYtDlp();
    if (!mounted || !ok) return;
    await _startDownload();
  }

  Future<void> _openSavedItem(SavedDownloadItem item) async {
    try {
      await _bridge.openFile(
        contentUri: item.contentUri,
        mimeType: item.mimeType,
      );
    } on PlatformException catch (e) {
      if (!mounted) return;
      _showSnackBar(e.message ?? 'Unable to open file.');
    }
  }

  Future<void> _shareSavedItem(SavedDownloadItem item) async {
    try {
      await _bridge.shareFile(
        contentUri: item.contentUri,
        mimeType: item.mimeType,
        title: item.title,
      );
    } on PlatformException catch (e) {
      if (!mounted) return;
      _showSnackBar(e.message ?? 'Unable to share file.');
    }
  }

  void _showSnackBar(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        action: (actionLabel != null && onAction != null)
            ? SnackBarAction(label: actionLabel, onPressed: onAction)
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDownloading = _downloadState == DownloadState.downloading;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Video Downloader'),
        actions: [
          IconButton(
            tooltip: _ytDlpVersion != null
                ? 'Update yt-dlp ($_ytDlpVersion)'
                : 'Update yt-dlp',
            onPressed: _isUpdatingYtDlp ? null : _updateYtDlp,
            icon: _isUpdatingYtDlp
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.system_update_alt),
          ),
        ],
      ),
      body: IndexedStack(
        index: _currentTabIndex,
        children: [
          _buildHomeTab(context, isDownloading),
          HistoryTab(
            items: _history,
            onOpenItem: _openSavedItem,
            onShareItem: _shareSavedItem,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentTabIndex,
        onDestinationSelected: (index) {
          setState(() {
            _currentTabIndex = index;
          });
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.download_outlined),
            selectedIcon: Icon(Icons.download),
            label: 'Download',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _history.isNotEmpty,
              label: Text('${_history.length}'),
              child: const Icon(Icons.history_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: _history.isNotEmpty,
              label: Text('${_history.length}'),
              child: const Icon(Icons.history),
            ),
            label: 'History',
          ),
        ],
      ),
    );
  }

  Widget _buildHomeTab(BuildContext context, bool isDownloading) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hasUrl = _urlController.text.trim().isNotEmpty;
    final showOutdatedBanner = _ytDlpVersionLoaded &&
        !_ytDlpUpdatedInSession &&
        (_ytDlpVersion == null || _ytDlpVersion!.contains('2025.'));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (showOutdatedBanner) ...[
          Card(
            margin: EdgeInsets.zero,
            color: colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    Icons.system_update_alt,
                    size: 20,
                    color: colorScheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Update yt-dlp to nightly for latest YouTube support.',
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: (_isUpdatingYtDlp || isDownloading)
                        ? null
                        : _updateYtDlp,
                    child: Text(_isUpdatingYtDlp ? 'Updating...' : 'Update'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _urlController,
          enabled: !isDownloading,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _fetchInfo(),
          decoration: InputDecoration(
            labelText: 'Video URL',
            hintText: 'https://youtube.com/watch?v=... or x.com/...',
            prefixIcon: const Icon(Icons.link),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: isDownloading ? null : _pasteUrl,
              icon: const Icon(Icons.content_paste, size: 18),
              label: const Text('Paste'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: (isDownloading || !hasUrl) ? null : _clearUrl,
              icon: const Icon(Icons.clear, size: 18),
              label: const Text('Clear'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed:
                    (_isFetchingInfo || isDownloading || !hasUrl) ? null : _fetchInfo,
                icon: _isFetchingInfo
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search, size: 18),
                label: Text(_isFetchingInfo ? 'Fetching...' : 'Fetch Formats'),
              ),
            ),
          ],
        ),
        if (_fetchError != null) ...[
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            color: colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    color: colorScheme.onErrorContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _fetchError!,
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (_metadata != null) ...[
          const SizedBox(height: 16),
          PreviewCard(metadata: _metadata!),
        ],
        const SizedBox(height: 16),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Quality',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Best Available'),
                      selected: !_audioOnly && _selectedMaxHeight == 0,
                      onSelected: isDownloading
                          ? null
                          : (_) {
                              setState(() {
                                _audioOnly = false;
                                _selectedMaxHeight = 0;
                              });
                            },
                    ),
                    ...(_metadata?.resolutions ?? const <int>[]).map(
                      (height) => ChoiceChip(
                        label: Text('${height}p'),
                        selected: !_audioOnly && _selectedMaxHeight == height,
                        onSelected: isDownloading
                            ? null
                            : (_) {
                                setState(() {
                                  _audioOnly = false;
                                  _selectedMaxHeight = height;
                                });
                              },
                      ),
                    ),
                    if (_metadata?.hasAudioOnly ?? true)
                      ChoiceChip(
                        label: const Text('Audio Only'),
                        selected: _audioOnly,
                        onSelected: isDownloading
                            ? null
                            : (_) {
                                setState(() {
                                  _audioOnly = true;
                                });
                              },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text(
                      _audioOnly ? 'Audio Format' : 'Container',
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    if (_audioOnly)
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'mp3', label: Text('MP3')),
                          ButtonSegment(value: 'm4a', label: Text('M4A')),
                        ],
                        selected: {_audioContainer},
                        onSelectionChanged: isDownloading
                            ? null
                            : (selection) {
                                setState(() {
                                  _audioContainer = selection.first;
                                });
                              },
                      )
                    else
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'mp4', label: Text('MP4')),
                          ButtonSegment(value: 'mkv', label: Text('MKV')),
                        ],
                        selected: {_videoContainer},
                        onSelectionChanged: isDownloading
                            ? null
                            : (selection) {
                                setState(() {
                                  _videoContainer = selection.first;
                                });
                              },
                      ),
                  ],
                ),
                if (!_audioOnly && _videoContainer == 'mp4') ...[
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Convert to Gallery-Safe H.264 (slower)'),
                    subtitle: const Text(
                      'Re-encodes VP9/AV1 (e.g. 1440p/4K) to 8-bit H.264 + AAC keeping original fps.',
                    ),
                    value: _forceH264,
                    onChanged: isDownloading
                        ? null
                        : (value) {
                            setState(() {
                              _forceH264 = value;
                            });
                          },
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 48,
          child: FilledButton.icon(
            onPressed:
                (isDownloading || _isFetchingInfo || !hasUrl) ? null : _startDownload,
            icon: const Icon(Icons.download),
            label: Text(isDownloading ? 'Downloading...' : 'Download'),
          ),
        ),
        if (_downloadState != DownloadState.idle || _logs.isNotEmpty) ...[
          const SizedBox(height: 16),
          ProgressSection(
            state: _downloadState,
            progress: _progress,
            etaInSeconds: _etaInSeconds,
            statusLine: _statusLine,
            logs: _logs,
            errorMessage: _downloadError,
            onCancel: _cancelDownload,
            onUpdateAndRetry: _updateAndRetryDownload,
            isUpdatingYtDlp: _isUpdatingYtDlp,
          ),
        ],
      ],
    );
  }
}
