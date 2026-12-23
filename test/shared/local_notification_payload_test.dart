import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/data/schedule_notification_sync.dart';
import 'package:vivanaut/features/home/domain/all_schedules.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_notification_plan.dart';
import 'package:vivanaut/shared/domain/fan_timer_notification_plan.dart';
import 'package:vivanaut/shared/services/fan_timer_notification_service.dart';

const _device = '4da7f48b-0000-4000-8000-111111111111';
const _other = '4da7f48b-0000-4000-8000-222222222222';
const _gone = '4da7f48b-0000-4000-8000-999999999999';

/// 팬 타이머 알림은 `fan:<기기>`를 싣고(탭하면 그 사육장 홈), 예약 알림 정리
/// (`sched:` 접두)는 팬 알림을 건드리지 않는다(2026-11-16).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  late List<MethodCall> calls;
  late List<Map<String, Object?>> pending;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    calls = [];
    pending = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'initialize' => true,
        'pendingNotificationRequests' => pending,
        'canScheduleExactNotifications' => false,
        _ => null,
      };
    });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  List<Object?> scheduledPayloads() => calls
      .where((c) => c.method == 'zonedSchedule')
      .map((c) => (c.arguments as Map<Object?, Object?>)['payload'])
      .toList();
  List<Object?> cancelledIds() => calls
      .where((c) => c.method == 'cancel')
      // 아이폰은 id만 보낸다.
      .map((c) => switch (c.arguments) { {'id': final id} => id, final id => id })
      .toList();

  test('fan timer started from this phone carries fan:<device>', () async {
    await FanTimerNotificationService()
        .onFanCommandSent(_device, 'fan_on', 30 * 60000);
    expect(scheduledPayloads(), ['fan:$_device']);
  });

  test('fan timer resync (another phone started it) carries fan:<device>',
      () async {
    await FanTimerNotificationService().resyncTimer(_device,
        endsAt: DateTime.now().add(const Duration(minutes: 10)), minutes: 10);
    expect(scheduledPayloads(), ['fan:$_device']);
  });

  test('schedule prune removes only sched: alarms of devices no longer mine',
      () async {
    pending = [
      {'id': 1, 'title': 't', 'body': 'b', 'payload': 'fan:$_gone'},
      {'id': 2, 'title': 't', 'body': 'b', 'payload': 'sched:$_gone'},
      {'id': 3, 'title': 't', 'body': 'b', 'payload': 'sched:$_device'},
      {'id': 4, 'title': 't', 'body': 'b', 'payload': ''},
    ];
    await ScheduleNotificationSync().pruneExcept({_device});
    expect(cancelledIds(), [2]);
  });

  test('schedule re-sync of a device leaves its fan alarm alone', () async {
    pending = [
      {'id': 1, 'title': 't', 'body': 'b', 'payload': 'fan:$_device'},
      {'id': 2, 'title': 't', 'body': 'b', 'payload': 'sched:$_device'},
    ];
    await ScheduleNotificationSync().sync(_device, const []);
    expect(cancelledIds(), [2]);
  });

  group('syncAll — 전체 목록으로 한 번에(통합제어)', () {
    Schedule at(String id, {int hour = 10, bool enabled = true}) => Schedule(
        id: id,
        deviceId: 'x',
        action: ScheduleAction.fanOn,
        payload: null,
        kind: ScheduleKind.daily,
        hour: hour,
        minute: 0,
        daysOfWeek: const [],
        enabled: enabled,
        nextRunAt: null,
        lastRunAt: null);
    Map<String, Object?> alarm(int id, String payload) =>
        {'id': id, 'title': 't', 'body': 'b', 'payload': payload};
    List<Object?> scheduledIds() => [
          for (final c in calls)
            if (c.method == 'zonedSchedule')
              (c.arguments as Map<Object?, Object?>)['id']
        ];
    final shared = notificationIdFor('same:fan_on:10:00:0');

    test('두 대의 같은 예약은 하나로 걸고 옛 id는 내린다', () async {
      pending = [
        alarm(notificationIdFor('sched:s1:0'), 'sched:$_device'),
        alarm(notificationIdFor('sched:s2:0'), 'sched:$_other'),
        alarm(shared, 'sched:$_device'),
        alarm(9, 'fan:$_device'),
      ];
      await ScheduleNotificationSync().syncAll(AllSchedules(byDevice: {
        _device: [at('s1')],
        _other: [at('s2')],
      }, failed: const {}));
      expect(scheduledIds(), [shared]);
      expect(scheduledPayloads(), ['sched:$_device']);
      expect(cancelledIds(), [
        notificationIdFor('sched:s1:0'),
        notificationIdFor('sched:s2:0'),
      ]);
    });

    test('사라진 예약의 알림은 내린다', () async {
      pending = [alarm(shared, 'sched:$_device')];
      await ScheduleNotificationSync().syncAll(const AllSchedules(
          byDevice: {_device: []}, failed: {}));
      expect(cancelledIds(), [shared]);
      expect(scheduledIds(), isEmpty);
    });

    test('읽지 못한 기기가 있으면 누구 몫인지 모르는 알림을 지우지 않는다', () async {
      // 08:00은 두 대가 함께 쓰던 알림이다. payload에는 첫 기기만 남는다.
      final eight = notificationIdFor('same:fan_on:08:00:0');
      pending = [
        alarm(eight, 'sched:$_device'),
        alarm(notificationIdFor('sched:s1:0'), 'sched:$_device'),
        alarm(notificationIdFor('sched:s9:0'), 'sched:$_other'),
      ];
      await ScheduleNotificationSync().syncAll(AllSchedules(byDevice: {
        _device: [at('s1')],
      }, failed: const {_other}));
      // 읽은 예약의 옛 id만 확실히 새 알림으로 바뀐 것이다.
      expect(cancelledIds(), [notificationIdFor('sched:s1:0')]);
      expect(scheduledIds(), [shared]);
    });

    group('iOS 대기 한도(64개)', () {
      /// 켜기 예약 14개 × 주 5일 = 70건.
      AllSchedules many() => AllSchedules(byDevice: {
            _device: [
              for (var h = 0; h < 14; h++)
                Schedule(
                    id: 's$h',
                    deviceId: _device,
                    action: ScheduleAction.fanOn,
                    payload: null,
                    kind: ScheduleKind.weekly,
                    hour: h,
                    minute: 0,
                    daysOfWeek: const [1, 2, 3, 4, 5],
                    enabled: true,
                    nextRunAt: null,
                    lastRunAt: null)
            ],
          }, failed: const {});

      test('안드로이드는 모두 건다', () async {
        await ScheduleNotificationSync().syncAll(many());
        expect(scheduledIds(), hasLength(70));
        expect(await ScheduleNotificationSync().isFull(), isFalse);
      });

      test('아이폰은 한도만큼만 걸고 밀린 것은 내린다', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        IOSFlutterLocalNotificationsPlugin.registerWith();
        final sync = ScheduleNotificationSync();
        await sync.syncAll(many());
        final ids = scheduledIds();
        expect(ids, hasLength(kIosScheduleNotificationLimit));
        expect(await sync.isFull(), isFalse);
        final all = {
          for (final s in sharedNotificationSpecs(many())) s.spec.id
        };
        final dropped = all.difference(ids.toSet()).first;
        pending = [
          for (final id in ids) alarm(id! as int, 'sched:$_device'),
          alarm(9, 'fan:$_device'),
        ];
        expect(await sync.isFull(), isTrue);
        pending.add(alarm(dropped, 'sched:$_device'));
        calls.clear();
        await sync.syncAll(many());
        expect(cancelledIds(), [dropped]);
      });
    });

    test('겹친 요청은 차례로 돌고 마지막 목록만 남긴다', () async {
      final sync = ScheduleNotificationSync();
      await Future.wait([
        sync.syncAll(AllSchedules(byDevice: {
          _device: [at('s1', hour: 8)]
        }, failed: const {})),
        sync.syncAll(AllSchedules(byDevice: {
          _device: [at('s1')]
        }, failed: const {})),
      ]);
      expect(scheduledIds(), [shared]);
    });
  });

  test('pruneExcept tells whether anything was removed', () async {
    pending = [
      {'id': 2, 'title': 't', 'body': 'b', 'payload': 'sched:$_gone'},
    ];
    expect(await ScheduleNotificationSync().pruneExcept({_device}), isTrue);
    expect(
        await ScheduleNotificationSync().pruneExcept({_device, _gone}), isFalse);
  });
}
