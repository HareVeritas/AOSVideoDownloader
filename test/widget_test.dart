import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:video_downloader/main.dart';
import 'package:video_downloader/models/downloader_models.dart';
import 'package:video_downloader/widgets/progress_section.dart';

void main() {
  testWidgets('VideoDownloaderApp renders home controls and H.264 switch for MP4',
      (WidgetTester tester) async {
    await tester.pumpWidget(const VideoDownloaderApp());

    expect(find.text('Video Downloader'), findsOneWidget);
    expect(find.text('Paste'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);
    expect(find.text('Fetch Formats'), findsOneWidget);
    expect(find.text('Best Available'), findsOneWidget);
    expect(find.text('Audio Only'), findsOneWidget);
    expect(find.text('MP4'), findsOneWidget);
    expect(find.text('MKV'), findsOneWidget);
    expect(find.text('Convert to Gallery-Safe H.264 (slower)'), findsOneWidget);
    expect(
      find.descendant(
        of: find.bySubtype<FilledButton>(),
        matching: find.text('Download'),
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('Update yt-dlp'), findsOneWidget);

    await tester.tap(find.text('MKV'));
    await tester.pump();
    expect(find.text('Convert to Gallery-Safe H.264 (slower)'), findsNothing);

    await tester.tap(find.text('MP4'));
    await tester.pump();
    expect(find.text('Convert to Gallery-Safe H.264 (slower)'), findsOneWidget);

    await tester.tap(find.text('Audio Only'));
    await tester.pump();
    expect(find.text('Convert to Gallery-Safe H.264 (slower)'), findsNothing);
  });

  testWidgets('ProgressSection surfaces Update yt-dlp & Retry on HTTP 403 error',
      (WidgetTester tester) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(
          body: ProgressSection(
            state: DownloadState.error,
            progress: -1,
            etaInSeconds: -1,
            statusLine: 'Failed',
            logs: const ['ERROR: unable to download video data: HTTP Error 403: Forbidden'],
            errorMessage: 'ERROR: unable to download video data: HTTP Error 403: Forbidden',
            onCancel: () {},
            onUpdateAndRetry: () => retried = true,
          ),
        ),
      ),
    );

    final retryButton = find.text('Update yt-dlp & Retry');
    expect(retryButton, findsOneWidget);
    await tester.tap(retryButton);
    expect(retried, isTrue);
  });

  test('VideoMetadata parses and deduplicates resolutions descending', () {
    final metadata = VideoMetadata.fromJson({
      'title': 'Sample Video',
      'uploader': 'Channel',
      'duration': 3665,
      'thumbnail': 'https://example.com/thumb.jpg',
      'resolutions': [720, 1080, 720, 2160, 0, -1],
      'hasAudioOnly': true,
    });

    expect(metadata.title, 'Sample Video');
    expect(metadata.uploader, 'Channel');
    expect(metadata.formattedDuration, '1:01:05');
    expect(metadata.resolutions, [2160, 1080, 720]);
    expect(metadata.hasAudioOnly, isTrue);
  });
}
