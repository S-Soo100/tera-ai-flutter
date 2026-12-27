// 예약 provider — 스위치에 따른 폰 알림 경로, 화면이 닫힌 뒤의 쓰기, 기기별
// 마지막 실행 결과.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/core/supabase/supabase_provider.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/data/schedule_notification_sync.dart';
import 'package:vivanaut/features/home/domain/enclosure_set.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/presentation/all_schedules_provider.dart';
import 'package:vivanaut/features/home/data/fan_timer_notification_resync.dart';
import 'package:vivanaut/features/home/presentation/fan_timer_resync_observer.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/home/presentation/schedule_providers.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';

import 'schedule_server.dart';

class _Notifs implements ScheduleNotificationSync {
  final calls = <String>[];
  @override
  Future<void> syncAll(AllSchedules schedules) async =>
      calls.add('all:${schedules.byDevice.keys.join(',')}');
  @override
  Future<void> sync(String deviceId, List<Schedule> schedules) async =>
      calls.add('one:$deviceId');
  @override
  Future<void> cancelSchedules() async {}
  @override
  Future<bool> pruneExcept(Set<String> deviceIds) async => pruned;
  bool pruned = false;
  @override
  Future<bool> isFull() async => full;
  bool full = false;
}

class _NoResync implements FanTimerNotificationResync {
  @override
  Future<void> run(Iterable<String> deviceIds) async {}
}

void main() {
  late ScheduleServer server;
  late _Notifs notifs;
  late List<Uri> commandReads;

  ProviderContainer container({bool released = false}) {
    final c = ProviderContainer(overrides: [
      currentUserProvider.overrideWithValue(null),
      integratedControlProvider.overrideWithValue(released),
      currentDeviceIdProvider.overrideWith((ref) async => 'A'),
      scheduleRepositoryProvider.overrideWithValue(server),
      scheduleNotificationSyncProvider.overrideWithValue(notifs),
      supabaseClientProvider.overrideWithValue(SupabaseClient(
          'https://test.supabase.co', 'k',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((req) async {
        commandReads.add(req.url);
        final id = req.url.queryParameters['device_id']!.substring(3);
        return http.Response(
            jsonEncode([
              {
                'source_id': '$id-on',
                'status': 'acked',
                'result': 'busy',
                'issued_at': '2026-12-23T01:00:00Z'
              }
            ]),
            200,
            request: req,
            headers: {'content-type': 'application/json'});
      }))),
      deviceListProvider.overrideWith((ref) async => const []),
      fanTimerNotificationResyncProvider.overrideWithValue(_NoResync()),
      homeDeviceSetsProvider.overrideWith((ref) async => [
            for (final id in ['A', 'B'])
              EnclosureSet(
                  enclosure: Enclosure(
                      id: 'e-$id', name: id, createdAt: DateTime(2026)),
                  device: Device(
                      id: id,
                      ownerId: null,
                      enclosureId: null,
                      name: id,
                      isOnline: true,
                      lastSeenAt: null),
                  camera: null,
                  pet: null)
          ]),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    server = ScheduleServer();
    notifs = _Notifs();
    commandReads = [];
  });

  test('스위치 꺼짐: 지금처럼 보는 기기만 맞추고 전체 목록을 읽지 않는다', () async {
    server.addSpan('A', '10:00', '14:00');
    final c = container();
    c.listen(schedulesProvider, (_, __) {});
    final list = await c.read(schedulesProvider.future);
    await c.read(schedulesProvider.notifier).setEnabled(list.first, false);
    await pumpEventQueue();
    expect(notifs.calls, ['one:A', 'one:A']);
    expect(server.reads, ['A']);
  });

  test('스위치 켜짐: 읽을 때도 바꿀 때도 전체로만 맞춘다', () async {
    server.addSpan('A', '10:00', '14:00');
    final c = container(released: true);
    c.listen(schedulesProvider, (_, __) {});
    final list = await c.read(schedulesProvider.future);
    await pumpEventQueue();
    expect(notifs.calls, ['all:A,B']);
    await c.read(schedulesProvider.notifier).setEnabled(list.first, false);
    await pumpEventQueue();
    expect(notifs.calls, ['all:A,B', 'all:A,B']);
  });

  test('쓰는 중에 화면이 닫혀도 짝의 나머지 행까지 쓴다', () async {
    final pair = server.addSpan('A', '10:00', '14:00');
    server.delay = const Duration(milliseconds: 20);
    final c = container();
    final sub = c.listen(schedulesProvider, (_, __) {});
    await c.read(schedulesProvider.future);
    final write =
        c.read(schedulesProvider.notifier).setPairEnabled(pair, false);
    sub.close();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(c.exists(schedulesProvider), isTrue, reason: '쓰는 동안은 붙든다');
    await write;
    expect(server.log, ['PATCH A-on', 'PATCH A-off']);
    await pumpEventQueue();
    expect(c.exists(schedulesProvider), isFalse, reason: '쓰기가 끝나면 버린다');
  });

  test('기기별 마지막 실행은 그 기기 이력만 읽고, 목록이 바뀌면 다시 읽는다', () async {
    server.addSpan('B', '10:00', '14:00');
    final c = container(released: true);
    c.listen(scheduleLastRunsForProvider('B'), (_, __) {});
    final runs = await c.read(scheduleLastRunsForProvider('B').future);
    expect(runs['B-on']!.failureKey, 'schedule_run_busy');
    expect(commandReads.single.queryParameters['device_id'], 'eq.B');
    // 건너뛴 예약은 서버가 `source='guard'`로 남긴다. 스마트 조건으로 건너뛴
    // 기록(guard_skipped)은 지금처럼 읽지 않는다.
    expect(commandReads.single.queryParameters['or'],
        '(source.eq.schedule,and(source.eq.guard,result.eq.bulk_skipped))');
    c.invalidate(allSchedulesProvider);
    await pumpEventQueue();
    await c.read(scheduleLastRunsForProvider('B').future);
    expect(commandReads, hasLength(2));
  });

  test('현재 사육장의 마지막 실행은 다른 사육장 예약을 읽지 않는다', () async {
    final c = container();
    c.listen(scheduleLastRunsProvider, (_, __) {});
    final runs = await c.read(scheduleLastRunsProvider.future);
    expect(runs.keys, ['A-on']);
    expect(server.reads, ['A']);
  });

  testWidgets('알림을 한도까지 걸어 두었으면 앱을 열 때 다시 고른다', (tester) async {
    notifs.full = true;
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container(released: true),
        child: const FanTimerResyncObserver(child: SizedBox())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(notifs.calls, ['all:A,B']);
  });

  for (final released in [false, true]) {
    testWidgets('지운 기기의 알림을 내린 뒤 다시 걸기 — 스위치 $released', (tester) async {
      notifs.pruned = true;
      final c = container(released: released);
      await tester.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: const FanTimerResyncObserver(child: SizedBox())));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(notifs.calls, released ? ['all:A,B'] : isEmpty);
    });
  }
}
