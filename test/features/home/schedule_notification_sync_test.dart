import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/data/schedule_notification_sync.dart';
import 'package:vivanaut/features/home/domain/all_schedules.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/presentation/schedule_providers.dart';
import 'package:vivanaut/features/notification/presentation/push_providers.dart';

import '../notification/notification_repository_test.dart'
    show notificationUser;
import '../notification/push_lifecycle_controller_test.dart'
    show MemoryPushPreferences;

const _device = '4da7f48b-0000-4000-8000-111111111111';

Schedule _at(int hour) => Schedule(
    id: 's$hour',
    deviceId: _device,
    action: ScheduleAction.fanOn,
    payload: null,
    kind: ScheduleKind.daily,
    hour: hour,
    minute: 0,
    daysOfWeek: const [],
    enabled: true,
    nextRunAt: null,
    lastRunAt: null);

final _list = [_at(8), _at(9), _at(10)];
final _all = AllSchedules(byDevice: {_device: _list}, failed: const {});

/// 서버 푸시를 받는 폰에는 예약 시각 로컬 알림을 걸지 않는다(2026-12-27).
/// 가짜 플러그인이 대기 목록을 실제처럼 들고 있어 **남은 알림**으로 확인한다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory dir;
  late Map<int, String> pending;
  late List<String> methods;
  late void Function(int count) onScheduled;

  setUp(() async {
    // 박스가 열려 있어야 권한을 "아직 안 물음"으로 본다.
    dir = await Directory.systemTemp.createTemp('sched_notif_test');
    Hive.init(dir.path);
    await Hive.openBox<dynamic>('app_settings');
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    pending = {1: 'fan:$_device', 2: 'sched:$_device', 3: 'sched:other'};
    methods = [];
    onScheduled = (_) {};
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      final args = call.arguments;
      switch (call.method) {
        case 'initialize':
          return true;
        case 'canScheduleExactNotifications':
          return false;
        case 'pendingNotificationRequests':
          return [
            for (final MapEntry(key: id, value: payload) in pending.entries)
              {'id': id, 'title': 't', 'body': 'b', 'payload': payload}
          ];
        case 'cancel':
          pending.remove((args as Map<Object?, Object?>)['id']);
        case 'zonedSchedule':
          final map = args as Map<Object?, Object?>;
          pending[map['id']! as int] = map['payload']! as String;
          onScheduled(methods.where((m) => m == 'zonedSchedule').length);
      }
      return null;
    });
  });
  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Iterable<String> left() => pending.values.where((p) => p.startsWith('sched:'));
  int scheduled() => methods.where((m) => m == 'zonedSchedule').length;

  final runs = <String, Future<void> Function(ScheduleNotificationSync)>{
    'sync': (s) => s.sync(_device, _list),
    'syncAll': (s) => s.syncAll(_all),
  };
  for (final MapEntry(key: name, value: run) in runs.entries) {
    test('$name: 푸시를 받는 폰은 sched:를 모두 내리고 걸지도 묻지도 않는다', () async {
      await run(ScheduleNotificationSync(receivesPush: () => true));
      expect(pending, {1: 'fan:$_device'});
      expect(scheduled(), 0);
      expect(methods, isNot(contains('requestNotificationsPermission')));
    });

    test('$name: 푸시를 못 받는 폰은 지금처럼 권한을 묻고 건다', () async {
      await run(ScheduleNotificationSync(receivesPush: () => false));
      expect(scheduled(), 3);
      expect(left().where((p) => p == 'sched:$_device'), hasLength(3));
      expect(pending[1], 'fan:$_device');
      expect(methods, contains('requestNotificationsPermission'));
    });

    test('$name: 거는 도중 등록되면 멈추고 하나도 남기지 않는다', () async {
      var registered = false;
      onScheduled = (count) => registered = count == 2;
      await run(ScheduleNotificationSync(receivesPush: () => registered));
      expect(scheduled(), 2);
      expect(pending, {1: 'fan:$_device'});
    });

    test('$name: 마지막 알림을 거는 사이 등록돼도 남기지 않는다', () async {
      var registered = false;
      onScheduled = (count) => registered = count == 3;
      await run(ScheduleNotificationSync(receivesPush: () => registered));
      expect(pending, {1: 'fan:$_device'});
    });

    test('$name: 전체 취소는 돌던 동기화가 끝난 뒤 내린다', () async {
      final sync = ScheduleNotificationSync();
      final running = run(sync);
      await Future.wait([running, sync.cancelSchedules()]);
      expect(scheduled(), 3);
      expect(pending, {1: 'fan:$_device'});
    });
  }

  test('sync와 syncAll이 겹쳐도 차례로 돈다', () async {
    final sync = ScheduleNotificationSync();
    await Future.wait([sync.sync(_device, _list), sync.syncAll(_all)]);
    // syncAll이 sync가 건 3개를 자기 것으로 바꾼다. 섞이면 6개가 남는다.
    expect(left(), hasLength(3));
  });

  test('provider: 등록 기록이 지금 계정일 때만 푸시 받는 폰이다', () async {
    final prefs = MemoryPushPreferences()..registered = 'a';
    for (final (user, expected) in [('a', 0), ('b', 3), (null, 3)]) {
      methods.clear();
      final container = ProviderContainer(overrides: [
        currentUserProvider
            .overrideWithValue(user == null ? null : notificationUser(user)),
        pushPreferencesProvider.overrideWithValue(prefs),
      ]);
      await container
          .read(scheduleNotificationSyncProvider)
          .sync(_device, _list);
      expect(scheduled(), expected, reason: '계정 $user');
      container.dispose();
    }
  });
}
