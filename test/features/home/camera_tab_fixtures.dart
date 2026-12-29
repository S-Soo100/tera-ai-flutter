// 카드 홈 테스트가 카메라 탭까지 갈 때 쓴다 — 영상 목록·녹화는 비워 둔다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vivanaut/features/my_cage/data/live_recording_repository.dart';
import 'package:vivanaut/features/my_cage/domain/motion_clip.dart';
import 'package:vivanaut/features/my_cage/domain/nightly_report.dart';
import 'package:vivanaut/features/my_cage/presentation/clip_feed_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/clip_visibility_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/live_recording_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/live_recording_upload_queue.dart';
import 'package:vivanaut/features/my_cage/presentation/my_cage_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/recording_library_providers.dart';

final cameraTabOverrides = <Override>[
  clipVisibilityAccountProvider.overrideWithValue(null),
  clipFeedProvider.overrideWith((ref, query) => ClipFeedController(
      (_) async => (
            items: const <MotionClip>[],
            nextCursor: null,
            hasMore: false
          ))),
  latestMotionClipAtProvider.overrideWith((ref, id) async => null),
  motionClipsProvider
      .overrideWith((ref, key) async => const <MotionClip>[]),
  latestHighlightAtProvider.overrideWith((ref) async => null),
  latestHighlightBatchProvider.overrideWith((ref) async => null),
  liveRecordingsProvider.overrideWith((ref) async => const []),
  liveRecordingUploadQueueProvider.overrideWith((ref) =>
      LiveRecordingUploadQueue(
          ownerId: null,
          local: LiveRecordingRepository(),
          api: () => throw UnimplementedError(),
          currentOwner: () => null)),
  serverLiveRecordingsProvider
      .overrideWith((ref) async => null),
  allFavoriteClipsProvider.overrideWith((ref) async => const []),
  nightlyReportProvider.overrideWith((ref) async =>
      const NightlyReport(activitySeconds: 0, highlights: [])),
];
