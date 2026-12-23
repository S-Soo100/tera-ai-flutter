// 카드 홈의 길 — `/home`·`/home/cage`·독·뒤로가기·알림. 앱 라우터를 그대로 쓴다.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/core/router/app_router.dart';
import 'package:vivanaut/core/router/router_top_path.dart';
import 'package:vivanaut/core/theme/app_text_scaler.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/app_update/presentation/app_update_providers.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/presentation/home_card_providers.dart';
import 'package:vivanaut/features/home/presentation/home_order_screen.dart';
import 'package:vivanaut/features/home/presentation/home_screen.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/home/presentation/integrated_home_view.dart';
import 'package:vivanaut/features/home/presentation/widgets/cage_control_grid.dart';
import 'package:vivanaut/features/home/presentation/widgets/home_card_view.dart';
import 'package:vivanaut/features/home/presentation/widgets/home_header_bar.dart';
import 'package:vivanaut/features/my_cage/data/live_recording_repository.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/motion_clip.dart';
import 'package:vivanaut/features/my_cage/domain/nightly_report.dart';
import 'package:vivanaut/features/my_cage/domain/terra_camera.dart';
import 'package:vivanaut/features/my_cage/presentation/camera_live_fullscreen_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/clip_feed_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/clip_visibility_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/live_recording_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/live_recording_upload_queue.dart';
import 'package:vivanaut/features/my_cage/presentation/my_cage_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/recording_library_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/webrtc_live_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/camera_live_area.dart';
import 'package:vivanaut/features/notification/domain/notification_route.dart';
import 'package:vivanaut/features/notification/presentation/push_lifecycle_observer.dart';
import 'package:vivanaut/features/notification/presentation/push_providers.dart';
import 'package:vivanaut/shared/services/local_notifications.dart';
import 'package:vivanaut/shared/widgets/glass_dock.dart';
import 'package:vivanaut/shared/widgets/skeleton_loading.dart';

import '../../helpers/inert_live_controller.dart';
import '../notification/notification_repository_test.dart'
    show notificationUser;
import '../notification/push_lifecycle_controller_test.dart'
    show FakePushMessaging;
import 'control/schedule_sheet_fixtures.dart';
import 'home_card_fixtures.dart';

const _a = '4da7f48b-0000-4000-8000-111111111111';
const _b = '4da7f48b-0000-4000-8000-222222222222';
const _other = '4da7f48b-0000-4000-8000-333333333333';

class _FcmOff extends FakePushMessaging {
  @override
  bool get supported => false;
}

class _App {
  _App(this.w, this.router);
  final ScheduleWorld w;
  final GoRouter router;

  String get path => routerTopPath(router);
  ProviderContainer get container => w.container;
  String? get selected => container.read(selectedHomeDeviceIdProvider);
}

void _mockChannels(WidgetTester tester) {
  AndroidFlutterLocalNotificationsPlugin.registerWith();
  final messenger = tester.binding.defaultBinaryMessenger;
  const local = MethodChannel('dexterous.com/flutter/local_notifications');
  const zone = MethodChannel('flutter_timezone');
  messenger
    ..setMockMethodCallHandler(zone, (_) async => 'Asia/Seoul')
    ..setMockMethodCallHandler(
        local,
        (call) async => switch (call.method) {
              'initialize' => true,
              'getNotificationAppLaunchDetails' => {
                  'notificationLaunchedApp': false
                },
              _ => null,
            });
  addTearDown(() => messenger
    ..setMockMethodCallHandler(zone, null)
    ..setMockMethodCallHandler(local, null));
}

Future<_App> _pump(
  WidgetTester tester, {
  List<String> ids = const [_a, _b],
  List<TerraCamera> cameras = const [],
  bool on = true,
  String location = '/home',
  bool observe = false,
  Size size = const Size(393, 852),
  double scale = 1,
  bool dark = false,
  Map<String, String> names = const {_a: '가', _b: '나'},
  Completer<void>? setsGate,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  if (observe) _mockChannels(tester);
  final w = ScheduleWorld([...ids]);
  w.bulk.names.addAll(names);
  w.bulk.setsGate = setsGate;
  final messaging = _FcmOff();
  addTearDown(messaging.close);
  final router = buildAppRouter(isAuthenticated: () => true)..go(location);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
      overrides: [
        ...w.overrides,
        currentUserProvider.overrideWithValue(notificationUser('u')),
        integratedControlProvider.overrideWithValue(on),
        homeSelectionStoreProvider.overrideWithValue(MemorySelectionStore()),
        homeCardOrderStoreProvider.overrideWithValue(MemoryOrderStore()),
        camerasProvider.overrideWith((ref) => Stream.value(cameras)),
        deviceLinkStatusProvider.overrideWith((ref, id) => Stream.value(
            const DeviceLinkStatus(isOnline: true, lastSeenAt: null))),
        webrtcLiveControllerProvider
            .overrideWith((ref, id) => InertLiveController(ref, id)),
        // 카메라 탭 — 영상 목록·녹화는 비워 둔다.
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
        pushMessagingProvider.overrideWithValue(messaging),
        updateRequiredProvider.overrideWith((ref) => false),
      ],
      child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: dark ? AppTheme.dark : AppTheme.light,
          routerConfig: router,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                  padding: const EdgeInsets.only(top: 62, bottom: 34),
                  textScaler: AppTextScaler(TextScaler.linear(scale))),
              child: observe
                  ? PushLifecycleObserver(router: router, child: child!)
                  : child!))));
  w.bulk.container =
      ProviderScope.containerOf(tester.element(find.byType(Router<Object>)));
  await waitWrites(tester, 1);
  return _App(w, router);
}

/// 이름은 칩에도 있다 — 카드의 이름·온습도 자리로 찾는다.
Finder _card(String id) => find.byKey(HomeCardView.boxKey(id));
final _back = find.byKey(HomeHeaderBar.backButtonKey);
final _dock = find.byType(GlassDock);
final _pill = find.byKey(HomeHeaderBar.setPillKey);

Finder _tab(String label) =>
    find.descendant(of: _dock, matching: find.text(label));

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.tap(f);
  await waitWrites(tester, 1);
}

Future<void> _systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await waitWrites(tester, 1);
}

void _expectCardHome(_App app) {
  expect(app.path, '/home');
  expect(find.byType(IntegratedHomeView), findsOneWidget);
  expect(find.byType(CageControlGrid), findsNothing);
  expect(_dock, findsNothing);
}

void _expectCage(_App app, String name, {bool back = true}) {
  expect(find.byType(CageControlGrid), findsOneWidget);
  expect(_dock, findsOneWidget);
  expect(_back, back ? findsOneWidget : findsNothing);
  expect(find.descendant(of: _pill, matching: find.text(name)), findsOneWidget);
}

void main() {
  setUpAll(() async {
    // 카메라 탭이 주소를 읽는다. 위젯 테스트의 HTTP는 밖으로 나가지 않는다.
    dotenv.testLoad(
        fileInput: 'BACKEND_URL=http://localhost:1\n'
            'TERRA_SERVER_URL=http://localhost:1');
    await loadKo();
  });

  group('/home', () {
    scheduleTest('모듈 2대 — 카드 홈이고 독이 없다', (tester) async {
      final app = await _pump(tester);
      _expectCardHome(app);
      expect(find.text('Home'), findsOneWidget);
      expect(find.textContaining('히터'), findsNothing);
    });

    for (final (name, ids, on) in [
      ('모듈 1대', [_a], true),
      ('스위치 꺼짐', [_a, _b], false),
    ]) {
      scheduleTest('$name — 지금 홈 그대로, 독 있음·뒤로가기 없음', (tester) async {
        final app = await _pump(tester, ids: ids, on: on);
        expect(app.path, '/home');
        expect(find.byType(IntegratedHomeView), findsNothing);
        _expectCage(app, '가', back: false);
        expect(tester.getRect(_pill).left, 12);
      });
    }

    scheduleTest('목록을 처음 읽는 동안 지금 홈의 뼈대가 보이고 카드 홈으로 바뀐다',
        (tester) async {
      final gate = Completer<void>();
      final app = await _pump(tester, setsGate: gate);
      expect(find.byType(HomeHeaderBar), findsOneWidget);
      expect(find.byType(SkeletonLoading), findsOneWidget);
      expect(find.byType(IntegratedHomeView), findsNothing);
      expect(_dock, findsOneWidget);
      gate.complete();
      // 첫 프레임부터 카드 홈이다 — 기존 홈 본문이 스쳐 라이브를 열지 않는다.
      await tester.idle();
      await tester.pump();
      _expectCardHome(app);
    });
  });

  group('/home/cage', () {
    scheduleTest('카드를 누르면 그 사육장의 기존 홈이 독·뒤로가기와 함께 열린다', (tester) async {
      final app = await _pump(tester);
      await _tap(tester, _card(_b));
      expect(app.path, '/home/cage');
      expect(app.selected, _b);
      _expectCage(app, '나');
      expect(find.byKey(HomeScreen.scheduleRowKey), findsOneWidget);
      expect(find.byKey(HomeLcdRow.rowKey), findsOneWidget);
    });

    scheduleTest('뒤로가기와 안드로이드 뒤로 모두 새 홈으로 간다', (tester) async {
      final app = await _pump(tester);
      await _tap(tester, _card(_b));
      await _tap(tester, _back);
      _expectCardHome(app);
      await _tap(tester, _card(_a));
      _expectCage(app, '가');
      await _systemBack(tester);
      _expectCardHome(app);
    });

    scheduleTest('이름 목록에서 다른 사육장을 골라도 뒤로가기는 새 홈이다', (tester) async {
      final app = await _pump(tester);
      await _tap(tester, _card(_b));
      await _tap(tester, _pill);
      await _tap(tester, find.text('가').last);
      expect(app.path, '/home/cage');
      expect(app.selected, _a);
      _expectCage(app, '가');
      await _tap(tester, _back);
      _expectCardHome(app);
    });

    scheduleTest('여기 있는 동안 1대로 줄면 뒤로가기 없는 기존 홈이다', (tester) async {
      final popped = <MethodCall>[];
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.pop') popped.add(call);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      final app = await _pump(tester);
      await _tap(tester, _card(_b));
      app.w.bulk.ids.remove(_b);
      app.container.invalidate(homeDeviceSetsProvider);
      await waitWrites(tester, 1);
      _expectCage(app, '가', back: false);
      expect(tester.getRect(_pill).left, 12);
      // 아래 깔린 /home이 같은 화면(라이브 포함)을 하나 더 만들지 않는다.
      expect(find.byType(CageHomeView, skipOffstage: false), findsOneWidget);
      // 기존 홈처럼 뒤로는 앱을 나간다 — 똑같은 홈을 한 번 더 보이지 않는다.
      await _systemBack(tester);
      expect(popped, hasLength(1));
      // 다시 늘면 카드 홈으로 돌아갈 수 있다.
      app.w.bulk.ids.add(_b);
      app.container.invalidate(homeDeviceSetsProvider);
      await waitWrites(tester, 1);
      await _tap(tester, _back);
      _expectCardHome(app);
    });

    scheduleTest('예약 화면에 다녀와도 보던 기존 홈이다', (tester) async {
      final app = await _pump(tester);
      await _tap(tester, _card(_b));
      await _tap(tester, find.byKey(HomeScreen.scheduleRowKey));
      expect(app.path, '/home/routines');
      expect(_dock, findsNothing);
      await _systemBack(tester);
      expect(app.path, '/home/cage');
      _expectCage(app, '나');
    });

    scheduleTest('카메라 탭 → Home 탭은 보던 기존 홈, 한 번 더는 새 홈', (tester) async {
      final app = await _pump(tester, cameras: [cardCamera('c1', day: 1)]);
      await _tap(tester, _card(_b));
      await _tap(tester, _tab('Camera'));
      expect(app.path, '/crecam');
      expect(_dock, findsOneWidget);
      await _tap(tester, _tab('Home'));
      expect(app.path, '/home/cage');
      _expectCage(app, '나');
      await _tap(tester, _tab('Home'));
      _expectCardHome(app);
    });

    scheduleTest('카메라 탭에서 카메라를 넘겨도 경로는 그대로다', (tester) async {
      final app = await _pump(tester, cameras: [
        cardCamera('c1', day: 1),
        cardCamera('c2', day: 2),
      ]);
      await _tap(tester, _card(_b));
      await _tap(tester, _tab('Camera'));
      await tester.drag(
          find.byKey(CameraLiveArea.pageViewKey), const Offset(-380, 0));
      await waitWrites(tester, 1);
      expect(app.container.read(selectedCrecamCameraProvider), 'c2');
      expect(app.path, '/crecam');
      await _tap(tester, _tab('Home'));
      expect(app.path, '/home/cage');
    });
  });

  scheduleTest('크레캠만 있는 카드는 그 카메라의 확대 라이브로 간다', (tester) async {
    final app = await _pump(tester,
        cameras: [cardCamera('cam', day: 1, name: '거실 캠')]);
    // 셋째 카드라 일괄 제어 시트에 가려 있다.
    await Scrollable.ensureVisible(tester.element(_card('cam')), alignment: .3);
    await waitWrites(tester, 1);
    await _tap(tester, _card('cam'));
    expect(app.path, '/crecam/cameras/cam/live');
    expect(find.byType(CameraLiveFullscreenScreen), findsOneWidget);
    expect(app.selected, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  scheduleTest('순서 변경은 셸 밖이고 뒤로가면 바뀐 순서의 카드 홈이다', (tester) async {
    final app = await _pump(tester);
    app.router.push('/home/order');
    await waitWrites(tester, 1);
    expect(app.path, '/home/order');
    expect(find.byType(HomeOrderScreen), findsOneWidget);
    expect(_dock, findsNothing);
    final handle = tester.getCenter(find.byKey(HomeOrderScreen.handleKey(_a)));
    final drag = await tester.startGesture(handle);
    await tester.pump(const Duration(milliseconds: 50));
    for (var i = 0; i < 5; i++) {
      await drag.moveBy(const Offset(0, 16));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await waitWrites(tester, 1);
    await _systemBack(tester);
    _expectCardHome(app);
    expect(tester.getTopLeft(_card(_b)).dy,
        lessThan(tester.getTopLeft(_card(_a)).dy));
  });

  group('알림', () {
    Future<_App> open(WidgetTester tester, String payload,
        {String location = '/home', List<String> ids = const [_a, _b]}) async {
      final app =
          await _pump(tester, observe: true, location: location, ids: ids);
      LocalNotifications.instance.onTap!(payload);
      await waitWrites(tester, 1);
      return app;
    }

    scheduleTest('팬 타이머 — 카드 홈이면 그 사육장의 기존 홈', (tester) async {
      final app = await open(tester, 'fan:$_b');
      expect(app.path, '/home/cage');
      _expectCage(app, '나');
      // 이미 기존 홈이면 화면은 그대로 두고 사육장만 바꾼다.
      LocalNotifications.instance.onTap!('fan:$_a');
      await waitWrites(tester, 1);
      expect(app.path, '/home/cage');
      _expectCage(app, '가');
      await _systemBack(tester);
      _expectCardHome(app);
    });

    scheduleTest('팬 타이머 — 다른 탭에서도, 홈 목록을 그때 처음 읽어도 간다', (tester) async {
      final app = await open(tester, 'fan:$_b', location: '/community');
      expect(app.path, '/home/cage');
      _expectCage(app, '나');
      await _systemBack(tester);
      _expectCardHome(app);
    });

    scheduleTest('팬 타이머 — 내 사육장이 아니면 새 홈', (tester) async {
      final app = await open(tester, 'fan:$_other');
      expect(app.selected, isNull);
      _expectCardHome(app);
    });

    scheduleTest('팬 타이머 — 1대면 지금처럼 /home', (tester) async {
      final app = await open(tester, 'fan:$_a', ids: [_a]);
      expect(app.path, '/home');
      _expectCage(app, '가', back: false);
    });

    scheduleTest('예약 알림은 지금처럼 예약 화면으로 간다', (tester) async {
      final app = await open(tester, 'sched:$_b');
      expect(app.path, '/home/routines');
    });

    test('푸시가 열 수 있는 경로는 늘지 않았다', () {
      expect(sanitizeNotificationRoute('/home/cage'), '/notifications');
      expect(sanitizeNotificationRoute('/home/order'), '/notifications');
      expect(sanitizeNotificationRoute('/env-detail'), '/env-detail');
    });
  });

  group('기존 홈의 머리(Figma 2526:19221)', () {
    scheduleTest('좌표 — 뒤로 12, 이름 가운데 164, 관리 285, 계정 337', (tester) async {
      await _pump(tester, names: {_a: '가', _b: '열글자가넘는사육장이름'});
      await _tap(tester, _card(_b));
      expect(tester.getRect(_back), const Rect.fromLTWH(12, 62, 44, 44));
      expect(tester.getRect(_pill), const Rect.fromLTWH(114.5, 62, 164, 44));
      expect(tester.getRect(find.byKey(HomeHeaderBar.addButtonKey)),
          const Rect.fromLTWH(285, 62, 44, 44));
      expect(tester.getRect(find.byKey(HomeHeaderBar.personButtonKey)),
          const Rect.fromLTWH(337, 62, 44, 44));
    });

    scheduleTest('짧은 이름도 화면 가운데다', (tester) async {
      await _pump(tester);
      await _tap(tester, _card(_b));
      expect(tester.getRect(_pill).center.dx, closeTo(393 / 2, .01));
    });

    for (final dark in [false, true]) {
      scheduleTest('320 폭·글자 2배에서 넘치지 않는다 (다크 $dark)', (tester) async {
        final app = await _pump(tester,
            size: const Size(320, 700),
            scale: 2,
            dark: dark,
            names: {_a: '가', _b: '열글자가넘는사육장이름'});
        expect(tester.takeException(), isNull);
        app.container.read(selectedHomeDeviceIdProvider.notifier).state = _b;
        app.router.go('/home/cage');
        await waitWrites(tester, 1);
        expect(tester.takeException(), isNull);
        final pill = tester.getRect(_pill);
        expect(pill.left, greaterThanOrEqualTo(tester.getRect(_back).right));
        expect(pill.right,
            lessThan(tester.getRect(find.byKey(HomeHeaderBar.addButtonKey)).left));
        expect(pill.width, greaterThan(100));
      });
    }
  });
}
