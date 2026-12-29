import 'package:vivanaut/features/my_cage/data/highlight_read_store.dart';
import 'package:vivanaut/features/my_cage/presentation/highlight_read_providers.dart';
import 'package:vivanaut/shared/widgets/skeleton_loading.dart';
import 'package:vivanaut/features/my_cage/presentation/clip_visibility_providers.dart';
import 'package:vivanaut/features/my_cage/domain/clip_playlist_args.dart';
import 'package:vivanaut/features/my_cage/presentation/thumbnail_cache_providers.dart';
import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/clip_feed_controller.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/shared/widgets/redesign_tab_header.dart';
import 'package:vivanaut/shared/widgets/redesign_empty_state.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/home/domain/enclosure_set.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';
import 'package:vivanaut/features/my_cage/domain/favorite_clip.dart';
import 'package:vivanaut/features/my_cage/domain/motion_clip.dart';
import 'package:vivanaut/features/my_cage/domain/nightly_report.dart';
import 'package:vivanaut/features/my_cage/domain/terra_camera.dart';
import 'package:vivanaut/features/my_cage/presentation/crecam_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/clip_selection_widgets.dart';
import 'package:vivanaut/features/my_cage/presentation/my_cage_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/camera_live_area.dart';
import 'package:vivanaut/features/my_cage/presentation/webrtc_live_controller.dart';

import '../../helpers/inert_live_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/webrtc_live_view.dart';
import 'package:vivanaut/features/my_cage/domain/live_recording.dart';
import 'package:vivanaut/features/my_cage/presentation/live_recording_controller.dart';
import 'package:vivanaut/features/my_cage/domain/recording_item.dart';
import 'package:vivanaut/features/my_cage/presentation/clip_selection_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/recording_library_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/live_recording_upload_queue.dart';
import 'package:vivanaut/features/my_cage/data/live_recording_repository.dart';

/// Camera Home(카메라 탭 재설계 T2) 위젯 테스트.
///
/// 라이브는 [webrtcLiveControllerProvider]를 **시작하지 않는 컨트롤러**로
/// 오버라이드해 실피어를 차단한다(2026-09-07 A2 — 생성자 부작용 분리).
/// 활성 페인 식별은 WebRtcLiveView.cameraUuid로 한다.
/// 클립 그리드는 카메라 온라인 여부와 무관하게 로드된다.
const _cameraId = 'cam-1';

TerraCamera _offlineCamera({String id = _cameraId}) => TerraCamera(
      id: id,
      cameraId: 'p4cam-$id',
      name: '테스트캠',
      isOnline: false,
      createdAt: DateTime(2026, 1, 1),
    );

/// [camId] 카메라가 물린 사육장 세트 — 홈이 보고 있는 세트 픽스처.
EnclosureSet _setWithCamera(String camId) => EnclosureSet(
      enclosure: Enclosure(
          id: 'group-$camId', name: '사육 환경 1', createdAt: DateTime(2026, 1, 1)),
      device: Device(
          id: 'device-$camId',
          ownerId: 'owner-a',
          enclosureId: 'group-$camId',
          name: '사육장',
          isOnline: true,
          lastSeenAt: null),
      camera: _offlineCamera(id: camId),
      pet: null,
    );

final _day = DateTime(2026, 8, 31);

MotionClip _clip(String id, int hour, int minute) => MotionClip(
      id: id,
      cameraId: _cameraId,
      startedAt: DateTime(2026, 8, 31, hour, minute),
      durationSec: 8,
    );

/// 시간 내림차순 재생목록 기대값: c1(10:15) → c2(10:05) → c3(08:30).
final _clips = [_clip('c2', 10, 5), _clip('c3', 8, 30), _clip('c1', 10, 15)];

String? pushedClipId;
List<String>? pushedPlaylist;
ClipPlaylistArgs? pushedArgs;

/// 정착(활성) 페인의 라이브 뷰 — 비활성 페인은 SizedBox라 카메라당 최대 1개.
Finder _liveFor(String cameraId) => find
    .byWidgetPredicate((w) => w is WebRtcLiveView && w.cameraUuid == cameraId);

GoRouter _router() => GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => const CrecamScreen()),
        GoRoute(
          path: '/crecam/player/:clipId',
          builder: (_, state) {
            pushedClipId = state.pathParameters['clipId'];
            pushedArgs = state.extra is ClipPlaylistArgs
                ? state.extra as ClipPlaylistArgs
                : null;
            pushedPlaylist = pushedArgs != null
                ? pushedArgs!.playlist
                : (state.extra as List?)?.whereType<String>().toList();
            return const Scaffold(body: Center(child: Text('player-screen')));
          },
        ),
        GoRoute(
          path: '/crecam/highlights',
          builder: (_, __) =>
              const Scaffold(body: Center(child: Text('highlights-screen'))),
        ),
        GoRoute(
          path: '/crecam/bookmarks',
          builder: (_, __) =>
              const Scaffold(body: Center(child: Text('bookmarks-screen'))),
        ),
        GoRoute(
          path: '/crecam/cameras/:cameraId/live',
          builder: (_, state) => Scaffold(
            body: Center(
              child:
                  Text('live-fullscreen-${state.pathParameters['cameraId']}'),
            ),
          ),
        ),
        GoRoute(
          path: '/devices/add',
          builder: (_, __) =>
              const Scaffold(body: Center(child: Text('pair-screen'))),
        ),
        GoRoute(
          path: '/profile',
          builder: (_, __) =>
              const Scaffold(body: Center(child: Text('profile-screen'))),
        ),
        GoRoute(
          path: '/devices/network',
          builder: (_, state) => Scaffold(
              body: Center(child: Text('network-screen ${state.extra}'))),
        ),
      ],
    );

/// 읽음 저장소 대역 — 실제는 Hive라 테스트에선 모든 묶음이 안 읽음이 된다.
class _FakeReadStore extends HighlightReadStore {
  const _FakeReadStore(this.readBatches);
  final Set<String> readBatches;
  @override
  bool read(HighlightReadKey key) => readBatches.contains(key.batchId);
  @override
  Future<void> markRead(HighlightReadKey key) async {}
}

/// 하이라이트 재조회(숨김 목록 갱신 → 연쇄 재계산)를 흉내 내는 방아쇠.
final _highlightReloadTick = StateProvider<int>((ref) => 0);

final _homeCamerasReady = StateProvider<bool>((ref) => true);

Future<void> _pump(
  WidgetTester tester, {
  Completer<void>? highlightReloadGate,
  Completer<void>? favoritesReloadGate,
  LatestHighlightBatch? latestBatch,
  Set<String> readBatches = const {},
  List<TerraCamera>? cameras,
  List<MotionClip>? clips,
  DateTime? latestHighlightAt,
  List<FavoriteClip>? favorites,
  List<EnclosureSet> sets = const [],
  // 홈 사육장을 늦게 불러오는 상황.
  Completer<void>? homeSetsGate,
  // 카메라 탭을 열기 전에 이미 골라 둔 카메라.
  String? selectedCamera,
  // false면 기간 미선택(자동) — crecamResolvedDayProvider가 최근 클립
  // 날짜([latestClipAt])로 해석한다(2026-09-07).
  bool pickedDay = true,
  DateTime? latestClipAt,
  int nightActivitySec = 0,
  Stream<List<TerraCamera>>? cameraEvents,
  VoidCallback? onFeedLoad,
  VoidCallback? onLiveCreate,
  bool liveOffline = false,
  bool liveStreaming = false,
  List<LiveRecording> recordings = const [],
  List<ServerLiveRecording> serverRecordings = const [],
}) async {
  tester.view.physicalSize = const Size(393, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  pushedClipId = null;
  pushedPlaylist = null;
  pushedArgs = null;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        clipVisibilityAccountProvider.overrideWithValue(null),
        currentUserProvider.overrideWithValue(User(
            id: 'owner-a',
            appMetadata: {},
            userMetadata: {},
            aud: 'authenticated',
            createdAt: '2026-01-01')),
        clipFeedRangeProvider.overrideWith((ref) => pickedDay
            ? (start: _day, endExclusive: DateTime(2026, 9, 1))
            : null),
        clipFeedProvider.overrideWith((ref, query) {
          final controller = ClipFeedController((cursor) async {
            onFeedLoad?.call();
            return (items: clips ?? _clips, nextCursor: null, hasMore: false);
          });
          unawaited(controller.refresh());
          return controller;
        }),
        enclosureSetsProvider.overrideWith((ref) async => sets),
        homeDeviceSetsProvider.overrideWith((ref) async {
          await homeSetsGate?.future;
          // 앱을 막 켜면 카메라 없이 먼저 만들어지고 뒤에 채워진다.
          return ref.watch(_homeCamerasReady)
              ? sets
              : [
                  for (final s in sets)
                    EnclosureSet(
                        enclosure: s.enclosure,
                        device: s.device,
                        camera: null,
                        pet: s.pet)
                ];
        }),
        if (selectedCamera != null)
          selectedCrecamCameraProvider.overrideWith((ref) => selectedCamera),
        enclosuresProvider
            .overrideWith((ref) async => sets.map((s) => s.enclosure).toList()),
        camerasProvider.overrideWith((ref) =>
            cameraEvents ?? Stream.value(cameras ?? [_offlineCamera()])),
        // 실피어 차단 — startConnection()을 부르지 않은 inert 컨트롤러.
        webrtcLiveControllerProvider.overrideWith((ref, uuid) {
          onLiveCreate?.call();
          if (liveStreaming) return StreamingLiveController(ref, uuid);
          return liveOffline
              ? OfflineLiveController(ref, uuid)
              : InertLiveController(ref, uuid);
        }),
        crecamDayProvider.overrideWith((ref) => pickedDay ? _day : null),
        latestMotionClipAtProvider
            .overrideWith((ref, cameraId) async => latestClipAt),
        motionClipsProvider.overrideWith((ref, key) async => clips ?? _clips),
        motionThumbnailFileProvider.overrideWith((ref, clipId) async => null),
        latestHighlightAtProvider.overrideWith((ref) async {
          final tick = ref.watch(_highlightReloadTick);
          if (tick > 0 && highlightReloadGate != null) {
            await highlightReloadGate.future;
          }
          return latestHighlightAt;
        }),
        latestHighlightBatchProvider.overrideWith((ref) async => latestBatch),
        highlightReadStoreProvider
            .overrideWithValue(_FakeReadStore(readBatches)),
        liveRecordingsProvider.overrideWith((ref) async => recordings),
        // 실제 업로드 대기열(Hive·HTTP)은 돌리지 않는다.
        liveRecordingUploadQueueProvider.overrideWith((ref) =>
            LiveRecordingUploadQueue(
                ownerId: null,
                local: LiveRecordingRepository(),
                api: () => throw UnimplementedError(),
                currentOwner: () => null)),
        serverLiveRecordingsProvider.overrideWith(
            (ref) async => (ownerId: 'owner-a', items: serverRecordings)),
        allFavoriteClipsProvider.overrideWith((ref) async {
          final tick = ref.watch(_highlightReloadTick);
          if (tick > 0 && favoritesReloadGate != null) {
            await favoritesReloadGate.future;
          }
          return favorites ?? const [];
        }),
        // 셀 북마크 오버레이(2026-09-07) — 기본 즐겨찾기 없음.
        isFavoriteProvider.overrideWith((ref, id) => false),
        // 어젯밤 활동 병기(미결 S, 2026-09-07) — 기본 0(병기 없음).
        nightlyReportProvider.overrideWith((ref) async => NightlyReport(
            activitySeconds: nightActivitySec, highlights: const [])),
      ],
      child: MaterialApp.router(routerConfig: _router()),
    ),
  );
  if (cameraEvents == null) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

void main() {
  testWidgets('중간 스크롤 중 카메라 갱신은 목록/위치/라이브 수명을 유지한다', (tester) async {
    final events = StreamController<List<TerraCamera>>();
    addTearDown(events.close);
    var loads = 0;
    var lives = 0;
    final many = List.generate(
        300,
        (i) => MotionClip(
            id: 'clip-$i',
            cameraId: _cameraId,
            startedAt: DateTime(2026, 8, 31, 23).subtract(Duration(minutes: i)),
            durationSec: 8));
    await _pump(tester,
        clips: many,
        cameraEvents: events.stream,
        pickedDay: false,
        onFeedLoad: () => loads++,
        onLiveCreate: () => lives++);
    events.add([_offlineCamera()]);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1800));
    await tester.pumpAndSettle();
    final scroll = tester.state<ScrollableState>(find
        .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable))
        .first);
    final offset = scroll.position.pixels;
    final beforeLoads = loads;
    final beforeLives = lives;
    expect(offset, greaterThan(500));
    events.add([_offlineCamera()]);
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, closeTo(offset, 1));
    expect(loads, beforeLoads);
    expect(lives, beforeLives);
    expect(find.byKey(const ValueKey('crecam_clip_clip-299')), findsNothing);
  });

  testWidgets('헤더 + 엔트리 카드 2개(하이라이트/북마크) 렌더', (tester) async {
    await _pump(tester);
    expect(find.byType(RedesignTabHeader), findsOneWidget);
    expect(find.byKey(CrecamScreen.highlightCardKey), findsOneWidget);
    expect(find.byKey(CrecamScreen.bookmarkCardKey), findsOneWidget);
    expect(find.text('crecam_home_highlights'), findsOneWidget);
    expect(find.text('crecam_home_bookmarks'), findsOneWidget);
    // 하이라이트·북마크 둘 다 없음 → "아직 없어요" ×2.
    expect(find.text('crecam_home_no_updates'), findsOneWidget);
    expect(find.text('crecam_update_unknown'), findsOneWidget);
    // 기간 설정 버튼(선택일이 오늘이 아니면 날짜 라벨).
    expect(find.byKey(CrecamScreen.periodButtonKey), findsOneWidget);
    expect(find.text('2026. 8. 31'), findsWidgets);
  });

  testWidgets('엔트리 카드 탭 → 하이라이트/북마크 라우트', (tester) async {
    await _pump(tester);
    // 라이브 면(369:271)이 테스트 서피스 대부분을 차지해 카드가 폴드 밖이다.
    final card = find.byKey(CrecamScreen.highlightCardKey);
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.text('highlights-screen'), findsOneWidget);
  });

  testWidgets('카메라 0대 → 빈 상태 카드 + 페어링 진입', (tester) async {
    await _pump(tester, cameras: const []);
    expect(find.byType(RedesignEmptyState), findsOneWidget);
    expect(find.text('redesign_empty_camera'), findsOneWidget);
    await tester.tap(find.text('redesign_device_add'));
    await tester.pumpAndSettle();
    expect(find.text('pair-screen'), findsOneWidget);
  });

  // 네트워크 관리(2026-11-19) — 세 탭 공용 헤더라 카메라 탭 메뉴에도 4번째로 뜬다.
  testWidgets('관리 메뉴 4항목 — 마지막 네트워크 관리만 구분선 없음, 누르면 네트워크 관리',
      (tester) async {
    await _pump(tester);
    await tester.tap(find.byTooltip('redesign_manage'));
    await tester.pumpAndSettle();
    const labels = [
      'redesign_device_add',
      'redesign_device_manage',
      'redesign_pet_manage',
      'network_manage_title',
    ];
    for (final (i, label) in labels.indexed) {
      final item = find.ancestor(
          of: find.text(label), matching: find.byType(PopupMenuItem<String>));
      expect(item, findsOneWidget, reason: label);
      final box = tester.widget<Container>(find
          .ancestor(of: find.text(label), matching: find.byType(Container))
          .first);
      expect(box.decoration == null, i == labels.length - 1, reason: label);
    }
    await tester.tap(find.text('network_manage_title'));
    await tester.pumpAndSettle();
    expect(find.text('network-screen null'), findsOneWidget);
  });

  testWidgets('DB is_online=false여도 라이브를 시도한다 — 홈과 동일 계약', (tester) async {
    // is_online은 stale일 수 있다(2026-09-04 실증: 같은 카메라가 홈에선
    // 나오고 카메라 탭에서만 "오프라인"). 게이팅 없이 항상 시도하고, 실패
    // 표시는 WebRtcLiveView 몫이다.
    await _pump(tester); // 기본 카메라가 isOnline: false
    expect(_liveFor(_cameraId), findsOneWidget);
    // 확장 버튼은 항상 카메라 상세로 갈 수 있게 노출.
    expect(find.byKey(CameraLiveArea.expandButtonKey), findsOneWidget);
    // 어느 카메라인지 이름 배지로 밝힌다(리뷰 2026-09-04 — 구 그리드가 주던
    // 식별 정보의 복원).
    expect(find.text('테스트캠'), findsOneWidget);
  });

  testWidgets('카메라 오프라인 안내 중엔 확장 버튼을 숨긴다(Figma 1525:10689)', (tester) async {
    await _pump(tester, liveOffline: true);
    expect(find.byKey(WebRtcLiveView.offlineKey), findsOneWidget);
    expect(find.byKey(CameraLiveArea.expandButtonKey), findsNothing);
  });

  testWidgets('확장 버튼 탭 → 라이브 전체화면(가로, 영상만) 라우트', (tester) async {
    // 구 목적지는 카메라 상세였다 — "확대" 기대와 어긋나 라이브 전용
    // 전체화면으로 교체(2026-09-07 사용자 결정).
    await _pump(tester);
    await tester.tap(find.byKey(CameraLiveArea.expandButtonKey));
    await tester.pumpAndSettle();
    expect(find.text('live-fullscreen-$_cameraId'), findsOneWidget);
  });

  testWidgets('최초 진입은 홈 세트의 카메라에서 시작 — 목록 첫 카메라가 아니다', (tester) async {
    // 첫 카메라가 무응답이어도 홈이 보고 있는 카메라로 열려야 "홈에선
    // 보이는데 카메라 탭은 안 보임"이 안 된다(2026-09-04 사용자 제보).
    await _pump(
      tester,
      cameras: [_offlineCamera(id: 'other'), _offlineCamera(id: 'set-cam')],
      sets: [_setWithCamera('set-cam')],
    );
    await tester.pumpAndSettle();
    expect(_liveFor('set-cam'), findsOneWidget);
    expect(_liveFor('other'), findsNothing);
  });

  // ── 홈 ↔ 카메라 탭 슬라이드 동기화 (2026-09-07 사용자 제보) ──────────────

  testWidgets('카메라 스와이프 → 홈 세트 선택이 따라온다 + 순서는 세트 순서', (tester) async {
    // raw 목록은 [camB, camA]로 뒤섞어 둔다 — 세트 순서([camA, camB])로
    // 재정렬돼야 페이지 1 스와이프가 camB다.
    await _pump(
      tester,
      cameras: [_offlineCamera(id: 'camB'), _offlineCamera(id: 'camA')],
      sets: [_setWithCamera('camA'), _setWithCamera('camB')],
    );
    await tester.pumpAndSettle();
    // 홈 세트(index 0)의 camA에서 시작 — 정렬이 raw 순서였다면 camB.
    expect(_liveFor('camA'), findsOneWidget);

    await tester.fling(
        find.byKey(CameraLiveArea.pageViewKey), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    expect(_liveFor('camB'), findsOneWidget);

    final container = ProviderScope.containerOf(
        tester.element(find.byType(CrecamScreen)),
        listen: false);
    expect(container.read(selectedSetIndexProvider), 1);
    expect(container.read(selectedCrecamCameraProvider), 'camB');
  });

  testWidgets('홈에서 세트 변경 → 카메라 탭 현재 슬라이드가 따라간다', (tester) async {
    await _pump(
      tester,
      cameras: [_offlineCamera(id: 'camB'), _offlineCamera(id: 'camA')],
      sets: [_setWithCamera('camA'), _setWithCamera('camB')],
    );
    await tester.pumpAndSettle();
    expect(_liveFor('camA'), findsOneWidget);

    // 홈 헤더 드롭다운/스와이프에 해당하는 상태 변경.
    final container = ProviderScope.containerOf(
        tester.element(find.byType(CrecamScreen)),
        listen: false);
    container.read(selectedHomeDeviceIdProvider.notifier).state = 'device-camB';
    await tester.pumpAndSettle();

    expect(_liveFor('camB'), findsOneWidget);
    expect(_liveFor('camA'), findsNothing);
    expect(container.read(selectedCrecamCameraProvider), 'camB');
  });

  testWidgets('골라서 연 카메라는 홈 사육장을 늦게 불러와도 그대로다', (tester) async {
    final gate = Completer<void>();
    await _pump(
      tester,
      cameras: [_offlineCamera(id: 'camA'), _offlineCamera(id: 'free')],
      sets: [_setWithCamera('camA'), _setWithCamera('camB')],
      homeSetsGate: gate,
      selectedCamera: 'free',
    );
    gate.complete();
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
        tester.element(find.byType(CrecamScreen)),
        listen: false);
    expect(container.read(selectedCrecamCameraProvider), 'free');
    expect(_liveFor('free'), findsOneWidget);
    expect(_liveFor('camA'), findsNothing);
  });

  testWidgets('골라서 연 카메라는 홈 사육장에 카메라가 늦게 채워져도 그대로다', (tester) async {
    final gate = Completer<void>();
    await _pump(
      tester,
      cameras: [_offlineCamera(id: 'camA'), _offlineCamera(id: 'camB')],
      sets: [_setWithCamera('camA'), _setWithCamera('camB')],
      homeSetsGate: gate,
      selectedCamera: 'camB',
    );
    final container = ProviderScope.containerOf(
        tester.element(find.byType(CrecamScreen)),
        listen: false);
    container.read(_homeCamerasReady.notifier).state = false;
    gate.complete();
    await tester.pumpAndSettle();
    expect(container.read(selectedCrecamCameraProvider), 'camB');
    container.read(_homeCamerasReady.notifier).state = true;
    await tester.pumpAndSettle();
    expect(container.read(selectedCrecamCameraProvider), 'camB');
    expect(_liveFor('camB'), findsOneWidget);
  });

  group('orderCamerasBySets — 카메라 탭 슬라이드 순서', () {
    final camA = _offlineCamera(id: 'a');
    final camB = _offlineCamera(id: 'b');
    final free = _offlineCamera(id: 'free'); // 세트 밖

    test('세트 순서 먼저, 세트 밖 카메라는 뒤에 원래 순서대로', () {
      final ordered = orderCamerasBySets(
        [free, camB, camA],
        [_setWithCamera('a'), _setWithCamera('b')],
      );
      expect(ordered.map((c) => c.id), ['a', 'b', 'free']);
    });

    test('세트에만 있고 목록엔 없는 stale 카메라는 건너뛴다', () {
      final ordered = orderCamerasBySets(
        [camA],
        [_setWithCamera('ghost'), _setWithCamera('a')],
      );
      expect(ordered.map((c) => c.id), ['a']);
    });

    test('세트가 비어 있으면 원래 순서 그대로', () {
      final ordered = orderCamerasBySets([camB, camA], const []);
      expect(ordered.map((c) => c.id), ['b', 'a']);
    });
  });

  testWidgets('시간 그룹 헤더 — 최신 시간부터, 날짜는 첫 그룹만', (tester) async {
    await _pump(tester);
    // EasyLocalization 없이 tr()는 키 원문을 돌려준다(namedArgs 미치환) —
    // 시간 그룹 2개가 각각 헤더를 그린다.
    expect(find.text('time_am_fmt'), findsNWidgets(2));
    // 첫 그룹(10시)에만 날짜 라벨 — 기간 버튼 라벨과 합쳐 2개.
    expect(find.text('2026. 8. 31'), findsNWidgets(2));
  });

  testWidgets('날짜가 바뀌는 곳에만 1pt 구분선 — 위 23·아래 12(Figma 945:4147)',
      (tester) async {
    final prevDay = MotionClip(
        id: 'p1',
        cameraId: _cameraId,
        startedAt: DateTime(2026, 8, 30, 22, 10),
        durationSec: 8);
    await _pump(tester, clips: [..._clips, prevDay], pickedDay: false);
    // 첫 날짜(8/31) 앞엔 선이 없다.
    expect(find.byKey(const ValueKey('clip_day_divider_2026-08-31')),
        findsNothing);
    final divider = find.byKey(const ValueKey('clip_day_divider_2026-08-30'));
    await tester.scrollUntilVisible(divider, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(divider, findsOneWidget);
    final line = tester.getRect(divider);
    expect(line.height, 1);
    final deco =
        (tester.widget<Container>(divider).decoration as BoxDecoration);
    expect(deco.color, isNotNull);
    // 앞 날짜 마지막 칸(c3 08:30) 아래 23, 선 아래 12에 다음 시간 머리줄.
    final lastCell = tester.getRect(find.byKey(const ValueKey('clip_row_c3')));
    expect(line.top - lastCell.bottom, closeTo(23, 0.5));
    final header = tester.getRect(find.byKey(
        ValueKey('clip_hour_${DateTime(2026, 8, 30, 22).toIso8601String()}')));
    expect(header.top - line.bottom, closeTo(12, 0.5));
  });

  testWidgets('클립 0건 날짜 → 빈 상태 문구 (명시 선택은 자동으로 안 갈아탄다)', (tester) async {
    await _pump(tester, clips: const []);
    // 정책 v2: 통과분만 보이므로 "이 기간엔 뚜렷한 움직임이 없다"로 이유를 밝힌다.
    expect(find.text('crecam_home_empty_range'), findsOneWidget);
  });

  // ── 기간 미선택(자동) — 최근 영상 날짜 해석 (2026-09-07) ─────────────────

  testWidgets('기간 미선택이면 버튼은 기간 설정이고 목록은 전체 기간', (tester) async {
    // 오늘 클립이 없는 카메라(관식이 제보)가 "이 날짜에는 영상이 없어요"로
    // 열리면 안 된다 — 가장 최근 영상이 있는 날짜부터 보여준다.
    await _pump(
      tester,
      pickedDay: false,
      latestClipAt: DateTime(2026, 8, 31, 10, 15),
    );
    // 기간 버튼 라벨 + 첫 시간 그룹 날짜 라벨 — 해석된 같은 날짜.
    expect(find.text('2026. 8. 31'), findsOneWidget);
    expect(find.text('crecam_home_period'), findsOneWidget);
    expect(find.text('time_am_fmt'), findsNWidgets(2));
    expect(find.text('crecam_home_empty_range'), findsNothing);
  });

  testWidgets('기간 미선택 + 클립 0건 카메라 → 오늘(기본 라벨) + 빈 상태', (tester) async {
    await _pump(tester, pickedDay: false, latestClipAt: null, clips: const []);
    expect(find.text('crecam_home_period'), findsOneWidget);
    expect(find.text('crecam_home_empty_all'), findsOneWidget);
  });

  testWidgets('셀 탭 → 현재 피드 전체를 같은 순서로 플레이어에 전달한다', (tester) async {
    // 시간 헤더는 목록을 읽기 위한 시각적 그룹일 뿐 재생목록 경계가 아니다.
    // 08:30 영상을 열어도 현재 기간의 10시 영상까지 필름스트립에 이어진다.
    await _pump(tester);
    final cell = find.byKey(const ValueKey('crecam_clip_c3'));
    await tester.ensureVisible(cell);
    await tester.tap(cell);
    await tester.pumpAndSettle();
    expect(find.text('player-screen'), findsOneWidget);
    expect(pushedClipId, 'c3');
    expect(pushedPlaylist, ['c1', 'c2', 'c3']);
    expect(pushedArgs?.source, ClipPlaybackSource.feed);
    expect(pushedArgs?.cameraId, _cameraId);
    expect(pushedArgs?.rangeStart, _day);
    expect(pushedArgs?.rangeEndExclusive, DateTime(2026, 9, 1));
    expect(pushedArgs?.hasMore, isFalse);
    expect(pushedArgs?.nextCursor, isNull);
  });

  testWidgets('어느 시간대에서 열어도 전체 피드 재생목록은 최신순으로 같다', (tester) async {
    await _pump(tester);
    final cell = find.byKey(const ValueKey('crecam_clip_c2'));
    await tester.ensureVisible(cell);
    await tester.tap(cell);
    await tester.pumpAndSettle();
    expect(pushedClipId, 'c2');
    expect(pushedPlaylist, ['c1', 'c2', 'c3']);
  });

  testWidgets('업데이트 날짜 한 줄에 활동 시간을 덧붙이지 않는다', (tester) async {
    await _pump(tester, nightActivitySec: 300); // 5분
    // tr()는 키 원문 반환(namedArgs 미치환).
    expect(find.textContaining('crecam_home_night_activity'), findsNothing);
  });

  // 2026-09-19 사용자 결정: 하이라이트를 다 봤어도 마지막으로 올라온 날을
  // 북마크와 같은 "업데이트 N일 전" 형식으로 알린다(provider가 올라온 날을 준다).
  testWidgets('하이라이트 카드도 마지막으로 올라온 날을 업데이트 문구로 표시', (tester) async {
    final now = DateTime.now();
    await _pump(tester,
        latestHighlightAt: DateTime(now.year, now.month, now.day - 5, 7));

    expect(find.text('crecam_updated_days'), findsOneWidget);
    expect(find.text('crecam_update_unavailable'), findsNothing);
    expect(find.text('crecam_update_unknown'), findsNothing);
  });

  testWidgets('하이라이트가 오늘 올라왔으면 업데이트 오늘', (tester) async {
    final now = DateTime.now();
    await _pump(tester,
        latestHighlightAt: DateTime(now.year, now.month, now.day));

    expect(find.text('crecam_updated_today'), findsOneWidget);
  });

  testWidgets('최신 즐겨찾기 시각에 업데이트 접두사를 항상 표시', (tester) async {
    await _pump(tester, favorites: [
      FavoriteClip(
        clipId: 'c1',
        cameraId: _cameraId,
        startedAt: DateTime(2026, 8, 31, 10, 15),
        durationSec: 8,
        filePath: '/tmp/c1.mp4',
        sizeBytes: 1,
        favoritedAt: DateTime.now().subtract(const Duration(days: 14)),
        ownerId: 'u1',
      ),
    ]);
    expect(find.text('time_days_ago'), findsNothing);
    expect(find.text('crecam_updated_days'), findsOneWidget);
  });

  testWidgets('하이라이트 재조회 중에도 카드 문구를 스켈레톤으로 바꾸지 않는다', (tester) async {
    // 회귀(2026-09-19 실기기): 탭 진입·앱 복귀 때 숨김 목록 갱신이 하이라이트·
    // 북마크 조회를 연쇄로 다시 돌려, 카드 부제목이 한순간 스켈레톤으로 깜빡였다.
    final gate = Completer<void>();
    final now = DateTime.now();
    await _pump(tester,
        highlightReloadGate: gate,
        latestHighlightAt: DateTime(now.year, now.month, now.day));
    final container =
        ProviderScope.containerOf(tester.element(find.byType(CrecamScreen)));

    container.read(_highlightReloadTick.notifier).state = 1;
    await tester.pump();

    expect(container.read(latestHighlightAtProvider).isLoading, isTrue);
    expect(find.text('crecam_updated_today'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(CrecamScreen.highlightCardKey),
            matching: find.byType(SkeletonLoading)),
        findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('crecam_updated_today'), findsOneWidget);
  });

  LiveRecording rec(String id, DateTime at,
          {String camera = _cameraId,
          LiveRecordingUploadState state = LiveRecordingUploadState.ready}) =>
      LiveRecording(
          id: id,
          ownerId: 'owner-a',
          cameraId: camera,
          startedAt: at,
          durationMs: 42000,
          filePath: 'mem/$id.mp4',
          uploadState: state);

  testWidgets('시간대별 목록에 그 카메라 직접 녹화(폰·서버)가 시각순으로 — 열면 재생목록에 섞인다',
      (tester) async {
    await _pump(tester, recordings: [
      rec('r1', DateTime(2026, 8, 31, 10, 10)),
      rec('other', DateTime(2026, 8, 31, 10, 12), camera: 'cam-2'),
      rec('out', DateTime(2026, 9, 1, 9)),
    ], serverRecordings: [
      ServerLiveRecording(
          id: 's1',
          cameraId: _cameraId,
          startedAt: DateTime(2026, 8, 31, 9),
          durationMs: 61000,
          hasThumbnail: false),
    ]);
    expect(find.byKey(const ValueKey('crecam_rec_rec:r1')), findsOneWidget);
    expect(find.byKey(const ValueKey('crecam_rec_rec:srv:s1')), findsOneWidget);
    // 다른 카메라·기간 밖 녹화는 없다.
    expect(find.byKey(const ValueKey('crecam_rec_rec:other')), findsNothing);
    expect(find.byKey(const ValueKey('crecam_rec_rec:out')), findsNothing);
    expect(find.text('live_recording_badge'), findsNWidgets(2));

    final cell = find.byKey(const ValueKey('crecam_rec_rec:srv:s1'));
    await tester.ensureVisible(cell);
    await tester.pumpAndSettle();
    await tester.tap(cell);
    await tester.pumpAndSettle();
    expect(pushedClipId, 'rec:srv:s1');
    expect(pushedPlaylist, ['c1', 'rec:r1', 'c2', 'rec:srv:s1', 'c3']);
    expect(pushedArgs!.source, ClipPlaybackSource.feed);
    expect(pushedArgs!.feedFloor, DateTime(2026, 8, 31, 8, 30));
  });

  testWidgets('올리는 중인 녹화 칸은 흐리게·누를 수 없음 — 재생목록·전체 선택에서도 빠진다', (tester) async {
    await _pump(tester, recordings: [
      rec('up', DateTime(2026, 8, 31, 10, 10),
          state: LiveRecordingUploadState.uploading),
      rec('wait', DateTime(2026, 8, 31, 10, 11),
          state: LiveRecordingUploadState.pending),
    ]);
    final up = find.byKey(const ValueKey('crecam_rec_rec:up'));
    await tester.ensureVisible(up);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<Opacity>(
                find.descendant(of: up, matching: find.byType(Opacity)))
            .opacity,
        lessThan(1));
    // 대기는 흐리게 하지 않고 상태만.
    final wait = find.byKey(const ValueKey('crecam_rec_rec:wait'));
    expect(find.descendant(of: wait, matching: find.byType(Opacity)),
        findsNothing);
    expect(find.byKey(const ValueKey('crecam_rec_upload_rec:wait')),
        findsOneWidget);
    await tester.tap(up, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(pushedClipId, isNull);
    await tester.longPress(up, warnIfMissed: false);
    await tester.pumpAndSettle();
    final container =
        ProviderScope.containerOf(tester.element(find.byType(CrecamScreen)));
    expect(
        container.read(clipSelectionProvider(ClipSelectionScope.feed)).active,
        isFalse);

    await tester.tap(wait);
    await tester.pumpAndSettle();
    expect(pushedPlaylist, ['c1', 'rec:wait', 'c2', 'c3']);
    Navigator.of(tester.element(find.text('player-screen'))).pop();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(CrecamScreen.selectButtonKey));
    await tester.tap(find.byKey(CrecamScreen.selectButtonKey));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const Key('clip_select_action_clip_select_more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('clip_select_menu_all')));
    await tester.pumpAndSettle();
    expect(container.read(clipSelectionProvider(ClipSelectionScope.feed)).ids,
        ['c1', 'rec:wait', 'c2', 'c3']);
  });

  testWidgets('북마크 없이 직접 녹화만 있어도 북마크 카드 부제는 "업데이트 …"', (tester) async {
    await _pump(tester, recordings: [
      LiveRecording(
          id: 'r1',
          ownerId: 'u1',
          cameraId: _cameraId,
          startedAt: DateTime.now(),
          durationMs: 30000,
          filePath: 'mem/r1.mp4'),
    ]);
    expect(
        find.descendant(
            of: find.byKey(CrecamScreen.bookmarkCardKey),
            matching: find.text('crecam_updated_today')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(CrecamScreen.bookmarkCardKey),
            matching: find.text('crecam_home_no_updates')),
        findsNothing);
  });

  testWidgets('북마크 재조회 중에도 카드 문구를 스켈레톤으로 바꾸지 않는다', (tester) async {
    // 회귀(2026-09-19 실기기 앱 복귀): whenData는 로딩 중 이전 값을 버려
    // skipLoadingOnReload만으로는 북마크 부제목이 3프레임 스켈레톤이 됐다.
    final gate = Completer<void>();
    await _pump(tester, favoritesReloadGate: gate, favorites: [
      FavoriteClip(
        clipId: 'c1',
        cameraId: _cameraId,
        startedAt: DateTime(2026, 8, 31, 10, 15),
        durationSec: 8,
        filePath: '/tmp/c1.mp4',
        sizeBytes: 1,
        favoritedAt: DateTime.now().subtract(const Duration(days: 14)),
        ownerId: 'u1',
      ),
    ]);
    final container =
        ProviderScope.containerOf(tester.element(find.byType(CrecamScreen)));

    container.read(_highlightReloadTick.notifier).state = 1;
    await tester.pump();

    expect(container.read(allFavoriteClipsProvider).isLoading, isTrue);
    expect(find.text('crecam_updated_days'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(CrecamScreen.bookmarkCardKey),
            matching: find.byType(SkeletonLoading)),
        findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('crecam_updated_days'), findsOneWidget);
  });

  // 2026-09-19 사용자 결정: 안 본 최신 묶음이 있으면 카드가 "새 하이라이트",
  // 다 보면 원래대로 "업데이트 N일 전"(배너와 같은 읽음 기준).
  testWidgets('안 본 하이라이트 묶음이 있으면 카드에 새 하이라이트', (tester) async {
    final now = DateTime.now();
    await _pump(tester,
        latestHighlightAt: DateTime(now.year, now.month, now.day - 3),
        latestBatch: (cameraId: _cameraId, batchId: 'night:2026-09-14'));

    expect(find.text('crecam_highlights_new'), findsOneWidget);
    expect(find.text('crecam_updated_days'), findsNothing);
  });

  testWidgets('최신 묶음을 다 봤으면 업데이트 N일 전으로 돌아온다', (tester) async {
    final now = DateTime.now();
    await _pump(tester,
        latestHighlightAt: DateTime(now.year, now.month, now.day - 3),
        latestBatch: (cameraId: _cameraId, batchId: 'night:2026-09-14'),
        readBatches: {'night:2026-09-14'});

    expect(find.text('crecam_highlights_new'), findsNothing);
    expect(find.text('crecam_updated_days'), findsOneWidget);
  });

  // 2026-10-21 사용자 보고: 목록 맨 위 근처에서 꾹 누르면 라이브·카드가 접히며
  // 누른 영상이 위로 튀어(약 390pt) 손가락 아래 다른 영상이 끌기에 걸렸다.
  testWidgets('맨 위에서 꾹 눌러 선택을 시작해도 누른 영상은 손가락 아래 그대로', (tester) async {
    await _pump(tester);
    final thumb = find
        .byWidgetPredicate((w) => w is ClipSelectableThumb && w.clipId == 'c3');
    final before = tester.getCenter(thumb);
    final gesture = await tester.startGesture(before);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump();
    await tester.pump();
    expect(find.text('clip_select_count'), findsOneWidget, reason: '선택 모드');
    expect(tester.getCenter(thumb).dy, moreOrLessEquals(before.dy, epsilon: 4),
        reason: '손가락을 누르고 있는 동안 영상이 움직이지 않는다');

    // 손을 떼면 남은 빈자리가 걷히며 목록이 위로 붙는다.
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getCenter(thumb).dy, lessThan(before.dy - 100));
  });

  testWidgets('내려 둔 목록에서 꾹 눌러도, 선택을 끝내도 보던 영상이 제자리', (tester) async {
    final many = [
      for (var i = 0; i < 40; i++) _clip('m$i', 10 - i ~/ 12, 59 - i),
    ];
    await _pump(tester, clips: many);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    final thumb = find.byWidgetPredicate(
        (w) => w is ClipSelectableThumb && w.clipId == 'm16');
    final before = tester.getCenter(thumb);
    final gesture = await tester.startGesture(before);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump();
    await tester.pump();
    expect(tester.getCenter(thumb).dy, moreOrLessEquals(before.dy, epsilon: 4));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getCenter(thumb).dy, moreOrLessEquals(before.dy, epsilon: 4),
        reason: '스크롤로 메웠으니 손을 떼도 그대로');

    // 선택 종료 — 라이브·카드가 다시 펼쳐져도 보던 영상은 그 자리 근처.
    await tester
        .tap(find.byWidgetPredicate((w) => w is ClipSelectHeaderButton));
    await tester.pumpAndSettle();
    expect(find.text('clip_select_count'), findsNothing);
    expect(
        tester.getCenter(thumb).dy, moreOrLessEquals(before.dy, epsilon: 24));
  });

  testWidgets('영상을 탭하면 확대 라이브 화면으로 — 여기선 확대하지 않는다(2026-11-19)',
      (tester) async {
    await _pump(tester, liveStreaming: true);
    expect(find.byKey(WebRtcLiveView.zoomKey), findsNothing);
    await tester.tap(find.byKey(CameraLiveArea.liveTapKey));
    await tester.pumpAndSettle();
    expect(find.text('live-fullscreen-$_cameraId'), findsOneWidget);
  });

  testWidgets('오프라인 안내 중엔 영상을 탭해도 가지 않는다', (tester) async {
    await _pump(tester, liveOffline: true);
    await tester.tapAt(
        tester.getTopLeft(find.byKey(CameraLiveArea.liveTapKey)) +
            const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.textContaining('live-fullscreen'), findsNothing);
  });
}
