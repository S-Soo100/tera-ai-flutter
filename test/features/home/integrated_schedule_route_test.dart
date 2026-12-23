// `/home/routines`가 스위치에 따라 여는 화면과 쿼리, 예약 알림을 눌렀을 때의 칩.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/core/router/app_router.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/app_update/presentation/app_update_providers.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/data/home_selection_store.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/home/presentation/integrated_schedule_screen.dart';
import 'package:vivanaut/features/home/presentation/routine_settings_screen.dart';
import 'package:vivanaut/features/notification/domain/notification_route.dart';
import 'package:vivanaut/features/notification/presentation/push_lifecycle_observer.dart';
import 'package:vivanaut/features/notification/presentation/push_providers.dart';
import 'package:vivanaut/shared/services/local_notifications.dart';

import '../notification/notification_repository_test.dart'
    show notificationUser;
import '../notification/push_lifecycle_controller_test.dart'
    show FakePushMessaging;
import 'control/schedule_sheet_fixtures.dart';

const _a = '4da7f48b-0000-4000-8000-111111111111';
const _b = '4da7f48b-0000-4000-8000-222222222222';

class _FcmOff extends FakePushMessaging {
  @override
  bool get supported => false;
}

class _NoStore implements HomeSelectionStore {
  @override
  String? load(String userId) => null;
  @override
  Future<void> save(String userId, String? deviceId) async {}
  @override
  Future<void> clearAll() async {}
}

/// 앱 라우터에서 그 줄만 꺼내 쓴다 — 여기서 고르는 화면이 앱이 여는 화면이다.
GoRoute _routines(WidgetTester tester) {
  final app = buildAppRouter(isAuthenticated: () => true);
  addTearDown(app.dispose);
  return app.configuration.routes
      .whereType<GoRoute>()
      .singleWhere((r) => r.path == '/home/routines');
}

Future<GoRouter> _pump(WidgetTester tester, ScheduleWorld w, String location,
    {bool on = true, bool observe = false}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(393, 852);
  addTearDown(tester.view.reset);
  final messaging = _FcmOff();
  addTearDown(messaging.close);
  final router = GoRouter(initialLocation: location, routes: [
    GoRoute(path: '/home', builder: (_, __) => const Text('home')),
    _routines(tester),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
      overrides: [
        ...w.overrides,
        // 알림은 로그인한 뒤에만 처리된다.
        if (observe)
          currentUserProvider.overrideWithValue(notificationUser('u')),
        homeSelectionStoreProvider.overrideWithValue(_NoStore()),
        integratedControlProvider.overrideWithValue(on),
        pushMessagingProvider.overrideWithValue(messaging),
        updateRequiredProvider.overrideWith((ref) => false),
        notificationDeviceIdsProvider.overrideWithValue(() async => w.bulk.ids),
      ],
      child: MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: router,
          builder: (_, child) => observe
              ? PushLifecycleObserver(router: router, child: child!)
              : child!)));
  w.bulk.container =
      ProviderScope.containerOf(tester.element(find.byType(Router<Object>)));
  await waitWrites(tester, 1);
  return router;
}

ScheduleWorld _world() {
  final w = ScheduleWorld([_a, _b]);
  w.bulk.names.addAll({_a: '가', _b: '나'});
  return w;
}

IntegratedScheduleScreen _screen(WidgetTester tester) =>
    tester.widget(find.byType(IntegratedScheduleScreen));

bool _selected(WidgetTester tester, String name) =>
    tester.widget<Text>(find.text(name)).style!.fontWeight == FontWeight.w700;

void main() {
  setUpAll(loadKo);

  scheduleTest('스위치가 꺼져 있으면 지금 화면이다', (tester) async {
    await _pump(tester, _world(), '/home/routines?scope=bulk', on: false);
    expect(find.byType(RoutineSettingsScreen), findsOneWidget);
    expect(find.byType(IntegratedScheduleScreen), findsNothing);
  });

  scheduleTest('스위치가 켜져 있으면 새 화면이고 쿼리를 넘긴다', (tester) async {
    final router = await _pump(tester, _world(), '/home/routines?scope=bulk');
    expect(find.byType(RoutineSettingsScreen), findsNothing);
    expect(_screen(tester).bulk, isTrue);
    expect(_selected(tester, '일괄 예약'), isTrue);
    router.go('/home');
    await waitWrites(tester, 1);
    router.go('/home/routines?device=$_b');
    await waitWrites(tester, 1);
    expect(_screen(tester).bulk, isFalse);
    expect(_selected(tester, '나'), isTrue);
    router.go('/home');
    await waitWrites(tester, 1);
    router.go('/home/routines');
    await waitWrites(tester, 1);
    expect(_screen(tester).deviceId, isNull);
    expect(_selected(tester, '가'), isTrue);
  });

  test('서버 푸시는 쿼리가 붙은 예약 경로를 열지 못한다', () {
    expect(sanitizeNotificationRoute('/home/routines'), '/home/routines');
    expect(sanitizeNotificationRoute('/home/routines?scope=bulk'),
        '/notifications');
  });

  group('예약 알림을 누르면', () {
    void mockChannels(WidgetTester tester) {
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

    scheduleTest('홈에서 — 그 사육장 칩으로 연다', (tester) async {
      mockChannels(tester);
      await _pump(tester, _world(), '/home', observe: true);
      LocalNotifications.instance.onTap!('sched:$_b');
      await waitWrites(tester, 1);
      expect(_selected(tester, '나'), isTrue);
    });

    scheduleTest('새 화면을 보다가 — 화면을 더 쌓지 않고 칩만 옮긴다', (tester) async {
      mockChannels(tester);
      final w = _world();
      final router =
          await _pump(tester, w, '/home/routines?scope=bulk', observe: true);
      LocalNotifications.instance.onTap!('sched:$_b');
      await waitWrites(tester, 1);
      expect(_selected(tester, '나'), isTrue);
      expect(router.routerDelegate.currentConfiguration.matches, hasLength(1));
      expect(w.container.read(selectedHomeDeviceIdProvider), _b);
      // 홈이 이미 그 사육장이어도 다른 칩을 보고 있었으면 옮긴다.
      await tapOn(tester, find.text('가'));
      expect(_selected(tester, '가'), isTrue);
      LocalNotifications.instance.onTap!('sched:$_b');
      await waitWrites(tester, 1);
      expect(_selected(tester, '나'), isTrue);
    });
  });
}
