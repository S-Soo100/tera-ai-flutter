// 여러 사육장의 예약 저장·켜고 끄기·삭제(통합제어 Task 6). REST와 명령을 한
// 기록([ScheduleServer.log])에 모아 순서를 본다. 서버·기기로는 아무것도 안 간다.
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/data/schedule_notification_sync.dart';
import 'package:vivanaut/features/home/domain/actuator_activity.dart';
import 'package:vivanaut/features/home/domain/enclosure_set.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_batch.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/all_schedules_provider.dart';
import 'package:vivanaut/features/home/presentation/bulk_control.dart';
import 'package:vivanaut/features/home/presentation/control_pending.dart';
import 'package:vivanaut/features/home/presentation/device_run_providers.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/home/presentation/schedule_actions.dart';
import 'package:vivanaut/features/home/presentation/schedule_providers.dart';
import 'package:vivanaut/features/home/presentation/schedule_writer.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_editor_sheet.dart';
import 'package:vivanaut/features/my_cage/domain/actuator_state.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/device_command.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/shared/services/fan_timer_notification_service.dart';

import 'control_sheet_fixtures.dart' show NoopTimerNotifs, ackedOk, reading;
import 'schedule_server.dart';

class _Notifs implements ScheduleNotificationSync {
  final all = <AllSchedules>[];
  final single = <String>[];
  @override
  Future<void> syncAll(AllSchedules schedules) async => all.add(schedules);
  @override
  Future<void> sync(String deviceId, List<Schedule> schedules) async =>
      single.add(deviceId);
  @override
  Future<void> cancelSchedules() async {}
  @override
  Future<bool> pruneExcept(Set<String> deviceIds) async => false;
  @override
  Future<bool> isFull() async => false;
}

/// 끄기만 기록한다. 끊긴 기기는 진짜처럼 `offline`, [refuse]는 거절.
class _Bulk extends BulkControl {
  _Bulk(super.container, this.w);
  final _World w;
  @override
  Future<BulkResult> turnOff(ScheduleDevice d, List<String> ids) async {
    w.stops.add(ids);
    await Future<void>.value();
    final offline = [
      for (final id in ids)
        if (!w.online.contains(id)) id
    ];
    final sent = ids.where((id) => !offline.contains(id)).toList();
    w.server.log.addAll([for (final id in sent) '${d.offAction!.wire} $id']);
    return BulkResult(ok: [
      for (final id in sent)
        if (!w.refuse.contains(id)) id
    ], failed: {
      for (final id in sent)
        if (w.refuse.contains(id)) id: ControlOutcome.busy
    }, skipped: const [], offline: offline);
  }
}

class _World {
  _World(this.ids) : online = {...ids};
  final List<String> ids;
  final server = ScheduleServer();
  final notifs = _Notifs();
  final Set<String> online;
  final refuse = <String>{};

  /// [BulkControl.turnOff] 한 번에 넘긴 기기들.
  final stops = <List<String>>[];
  final on = <(String, ScheduleDevice)>{};

  /// 상태를 보고하지 않는 구 펌웨어 LED.
  final mute = <String>{};
  final activity = <(String, ScheduleDevice), ActuatorActivity>{};

  /// 기기별로 이력 읽기가 실패할 횟수.
  final historyFails = <String, int>{};
  final historyReads = <String, int>{};
  bool realBulk = false;
  bool released = true;

  /// 예약 [origin]이 [hoursAgo]시간 전에 켜서 돌고 있다.
  void running(String id, String origin,
      {ScheduleDevice device = ScheduleDevice.fan,
      double hoursAgo = 2,
      Duration? timer,
      ActivityOrigin by = ActivityOrigin.schedule}) {
    on.add((id, device));
    activity[(id, device)] = ActuatorActivity(
        turnedOn: true,
        origin: by,
        originId: origin,
        issuedAt:
            clock.now().subtract(Duration(minutes: (hoursAgo * 60).round())),
        duration: timer);
  }

  late final ProviderContainer container = ProviderContainer(overrides: [
    currentUserProvider.overrideWithValue(null),
    integratedControlProvider.overrideWithValue(released),
    currentDeviceIdProvider.overrideWith((ref) async => ids.first),
    scheduleRepositoryProvider.overrideWithValue(server),
    scheduleNotificationSyncProvider.overrideWithValue(notifs),
    homeDeviceSetsProvider.overrideWith((ref) async => [
          for (final id in ids)
            EnclosureSet(
                enclosure:
                    Enclosure(id: 'e-$id', name: id, createdAt: DateTime(2026)),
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
    moduleLinkProvider.overrideWith((ref, id) =>
        online.contains(id) ? ModuleLink.online : ModuleLink.offline),
    telemetryStreamProvider.overrideWith((ref, id) {
      ActuatorState at(ScheduleDevice d) =>
          on.contains((id, d)) ? ActuatorState.on : ActuatorState.off;
      return Stream.value(reading(
          fan: at(ScheduleDevice.fan),
          fan2: at(ScheduleDevice.cool),
          led: mute.contains(id)
              ? ActuatorState.unavailable
              : at(ScheduleDevice.led),
          heaterState: at(ScheduleDevice.heater)));
    }),
    deviceActivitiesProvider.overrideWith((ref, id) async {
      // 진짜처럼 상태가 처음 오면 다시 읽는다. 그 전의 읽기는 세지 않는다.
      if (!ref.watch(telemetryStreamProvider(id).select((t) => t.hasValue))) {
        return const {};
      }
      historyReads[id] = (historyReads[id] ?? 0) + 1;
      final left = historyFails[id] ?? 0;
      if (left > 0) {
        historyFails[id] = left - 1;
        throw StateError('history down');
      }
      return {
        for (final d in ScheduleDevice.values)
          if (activity[(id, d)] case final a?) d: a
      };
    }),
    if (!realBulk)
      bulkControlProvider.overrideWith((ref) => _Bulk(ref.container, this)),
    if (realBulk) ...[
      moduleCommandSenderProvider.overrideWith(() => _Sender(server.log)),
      commandStatusFetcherProvider.overrideWithValue(ackedOk),
      fanTimerNotificationServiceProvider.overrideWithValue(NoopTimerNotifs()),
      deviceListProvider.overrideWith((ref) async => const []),
    ],
  ]);

  ScheduleActions get actions => container.read(scheduleActionsProvider);

  /// 화면처럼 목록을 구독한다([ScheduleActions.overlaps]는 읽어 둔 것을 본다).
  Future<void> open() async {
    container.listen(allSchedulesProvider, (_, __) {});
    await container.read(allSchedulesProvider.future);
  }

  /// 지금 서버 목록에서 [deviceId]들만 담은 줄 중 첫 기기에 [headId]가 있는 줄.
  ScheduleGroupRow row(String headId, [List<String>? of]) => groupSchedules(
          {for (final id in of ?? ids) id: server.rows[id] ?? const []})
      .firstWhere(
          (r) => r.byDevice.values.any((e) => scheduleHead(e).id == headId));

  List<String> get log => server.log;
  int count(String verb) => log.where((c) => c.startsWith(verb)).length;
}

class _Sender extends ModuleCommandSender {
  _Sender(this.log);
  final List<String> log;
  @override
  Future<DeviceCommand> send(String deviceId, CommandAction action,
      {Map<String, dynamic>? payload,
      int? ttlSec,
      String? source,
      String? sourceId}) async {
    log.add('${action.toWire()} $deviceId');
    return DeviceCommand(
        id: 'c',
        deviceId: deviceId,
        issuedBy: 'u',
        action: action,
        payload: payload,
        status: CommandStatus.pending,
        result: null,
        issuedAt: clock.now(),
        ackedAt: null);
  }
}

/// 2026-12-23은 수요일. 기본 시각은 수요일 정오.
final _wedNoon = DateTime(2026, 12, 23, 12);

void _test(String name, Future<void> Function(_World w) body,
        {List<String> ids = const ['A', 'B', 'C'], DateTime? now}) =>
    test(name, () async {
      await withClock(Clock.fixed(now ?? _wedNoon), () async {
        final w = _World(ids);
        try {
          await body(w);
        } finally {
          await pumpEventQueue();
          w.container.dispose();
        }
      });
    });

const _guard =
    ScheduleGuard(type: GuardType.humidityAbove, value: 70, enabled: true);

void main() {
  group('새 예약 저장', () {
    _test('사육장마다 따로 만들고 짝 id도 따로다', (w) async {
      final r = await w.actions
          .save(spanDraft('10:00', '14:00'), const ['A', 'B', 'C']);
      expect(w.count('POST'), 6);
      expect(w.server.bodies.map((b) => b['pair_id']).toSet(), hasLength(3));
      expect(
          w.server.bodies.expand((b) => b.keys), isNot(contains('batch_id')));
      expect([
        r.saved,
        r.failed,
        r.overlapNotRemoved
      ], [
        ['A', 'B', 'C'],
        isEmpty,
        isEmpty
      ]);
      expect(w.stops, isEmpty);
    });

    _test('한 사육장의 끄기 생성이 실패하면 그 켜기만 지운다', (w) async {
      w.server.failWhen = (c) => c == 'POST B fan_off';
      final r = await w.actions
          .save(spanDraft('10:00', '14:00'), const ['A', 'B', 'C']);
      expect(r.saved, ['A', 'C']);
      expect(r.failed.keys, ['B']);
      expect(w.server.rows['B'], isEmpty);
      expect(w.server.rows['A'], hasLength(2));
    });

    _test('온열 매트는 켜기·끄기 한 쌍이고 시간을 싣지 않는다', (w) async {
      final r = await w.actions.save(
          spanDraft('16:35', '17:30',
              device: 'cool', payload: const {'duration_ms': 21600000}),
          const ['A', 'B']);
      expect(r.saved, ['A', 'B']);
      expect(w.server.bodies.map((b) => b['action']).toSet(),
          {'fan2_on', 'fan2_off'});
      expect(w.server.bodies.expand((b) => b.keys), isNot(contains('payload')));
    });

    _test('똑같은 켜진 예약이 이미 있으면 만들지 않고 저장된 것으로 친다', (w) async {
      w.server.addSpan('B', '10:00', '14:00', days: [1, 2, 3, 4, 5, 6, 7]);
      await w.open();
      final draft = spanDraft('10:00', '14:00');
      expect(w.actions.overlaps(draft, const ['A', 'B']), isEmpty);
      final r = await w.actions.save(draft, const ['A', 'B']);
      expect(r.saved, ['A', 'B']);
      expect(w.log, ['POST A fan_on', 'POST A fan_off']);
    });

    _test('똑같아 보여도 끄기만 꺼진 예약은 새 예약으로 바꾼다', (w) async {
      w.server.addSpan('A', '10:00', '14:00', offEnabled: false);
      final r = await w.actions.save(spanDraft('10:00', '14:00'), const ['A']);
      expect(r.saved, ['A']);
      expect(w.log, ['POST A fan_on', 'POST A fan_off', 'DELETE A-on']);
    });

    _test('목록을 읽지 못한 사육장이 있으면 아무것도 저장하지 않는다', (w) async {
      w.server.unreadable.add('B');
      await w.open();
      expect(w.actions.unread(const ['A', 'B']), {'B'});
      final r =
          await w.actions.save(spanDraft('10:00', '14:00'), const ['A', 'B']);
      expect(w.log, isEmpty);
      expect(r.saved, isEmpty);
      expect(r.failed.keys, ['B']);
      expect(r.failed['B'], isA<ScheduleListUnread>());
    });

    _test('대상이 아닌 사육장을 못 읽은 것은 막지 않는다', (w) async {
      w.server.unreadable.add('B');
      final r = await w.actions.save(spanDraft('10:00', '14:00'), const ['A']);
      expect(r.saved, ['A']);
    });

    _test('저장한 뒤 목록을 못 읽어도 저장은 저장이다', (w) async {
      await w.open();
      w.server.unreadable.addAll(w.ids);
      final r = await w.actions.save(spanDraft('10:00', '14:00'), const ['A']);
      expect([
        r.saved,
        r.failed
      ], [
        ['A'],
        isEmpty
      ]);
    });
  });

  group('겹친 옛 예약', () {
    _test('겹치는 요일만 빼고 시각·조건은 보내지 않는다', (w) async {
      w.server.addSpan('C', '10:00', '14:00', guard: _guard);
      final r = await w.actions
          .save(spanDraft('12:00', '13:00', days: [1]), const ['C']);
      expect(w.log,
          ['POST C fan_on', 'POST C fan_off', 'PATCH C-on', 'PATCH C-off']);
      final body = {
        'kind': 'weekly',
        'days_of_week': [2, 3, 4, 5, 6, 7]
      };
      expect(w.server.patchLog, [
        ['C-on', body],
        ['C-off', body]
      ]);
      expect([
        r.saved,
        r.overlapNotRemoved
      ], [
        ['C'],
        isEmpty
      ]);
    });

    _test('모든 요일이 겹치면 지운다', (w) async {
      w.server.addSpan('C', '10:00', '14:00');
      await w.actions.save(spanDraft('12:00', '13:00'), const ['C']);
      expect(w.log, ['POST C fan_on', 'POST C fan_off', 'DELETE C-on']);
    });

    _test('자정을 넘긴 옛 예약은 시작한 날을 뺀다', (w) async {
      w.server.addSpan('C', '22:00', '04:00');
      await w.actions.save(spanDraft('02:00', '03:00', days: [1]), const ['C']);
      expect(w.server.patches.map((p) => p.$2['days_of_week']), [
        [1, 2, 3, 4, 5, 6],
        [2, 3, 4, 5, 6, 7],
      ]);
    });

    _test('만들기에 실패한 사육장의 옛 예약은 그대로다', (w) async {
      w.server
        ..addSpan('B', '10:00', '14:00')
        ..addSpan('C', '10:00', '14:00')
        ..failWhen = (c) => c == 'POST C fan_on';
      final r =
          await w.actions.save(spanDraft('12:00', '13:00'), const ['B', 'C']);
      expect([
        r.saved,
        r.failed.keys
      ], [
        ['B'],
        ['C']
      ]);
      expect(w.log, contains('DELETE B-on'));
      expect(w.log, isNot(contains('DELETE C-on')));
    });

    _test('같은 예약이 여러 사육장에 있어도 대상 사육장 것만 지운다', (w) async {
      for (final id in w.ids) {
        w.server.addSpan(id, '10:00', '14:00');
      }
      await w.actions.save(spanDraft('12:00', '13:00'), const ['C']);
      expect(w.log.where((c) => c.startsWith('DELETE')), ['DELETE C-on']);
    });

    _test('꺼진 옛 예약과 다른 기능은 겹침이 아니다', (w) async {
      w.server
        ..addSpan('A', '10:00', '14:00', enabled: false)
        ..addSpan('A', '10:00', '14:00', device: 'led', tag: 'led');
      await w.open();
      final draft = spanDraft('12:00', '13:00');
      expect(w.actions.overlaps(draft, const ['A']), isEmpty);
      await w.actions.save(draft, const ['A']);
      expect(w.log, ['POST A fan_on', 'POST A fan_off']);
    });

    _test('한 사육장의 겹친 예약을 모두 돌려준다', (w) async {
      w.server
        ..addSpan('A', '09:00', '11:00', tag: 'x')
        ..addSpan('A', '11:30', '15:00', tag: 'y')
        ..addSpan('A', '20:00', '21:00', tag: 'z');
      await w.open();
      final o =
          w.actions.overlaps(spanDraft('10:00', '14:00'), const ['A', 'B']);
      expect(o.keys, ['A']);
      expect(o['A']!.map((r) => scheduleHead(r).id), ['x-on', 'y-on']);
    });

    _test('새 예약은 저장됐는데 옛 예약을 못 빼면 그 사실을 따로 준다', (w) async {
      for (final id in w.ids) {
        w.server.addSpan(id, '10:00', '14:00');
      }
      w.server.failWhen = (c) => c == 'POST B fan_on' || c == 'DELETE C-on';
      final r = await w.actions
          .save(spanDraft('12:00', '13:00'), const ['A', 'B', 'C']);
      expect(r.saved, ['A', 'C']);
      expect(r.failed.keys, ['B']);
      expect(r.overlapNotRemoved, ['C']);
      expect(w.log, contains('DELETE A-on'));
    });

    test('overlapEffect — 줄어듦·사라짐·섞임', () {
      final s = ScheduleServer();
      final daily = s.addSpan('A', '10:00', '14:00');
      final monday = s.addSpan('B', '10:00', '14:00', days: [1]);
      final draft = spanDraft('12:00', '13:00', days: [1]);
      OverlapEffect of(Map<String, List<Object>> o) => overlapEffect(draft, o);
      expect(
          of({
            'A': [daily]
          }),
          OverlapEffect.trimmed);
      expect(
          of({
            'B': [monday]
          }),
          OverlapEffect.removed);
      expect(
          of({
            'A': [daily],
            'B': [monday]
          }),
          OverlapEffect.mixed);
      expect(
          of({
            'A': [daily, monday]
          }),
          OverlapEffect.mixed);
    });
  });

  group('도는 예약 덮어쓰기', () {
    _test('새 시간이 지금을 포함하면 끄지 않는다', (w) async {
      w.server.addSpan('A', '10:00', '14:00');
      w.running('A', 'A-on');
      final r = await w.actions.save(spanDraft('10:00', '18:00'), const ['A']);
      expect(w.log, ['POST A fan_on', 'POST A fan_off', 'DELETE A-on']);
      expect(r.timerEndsAt, isEmpty);
    });

    _test('포함하지 않으면 저장 → 끄기 → 빼기', (w) async {
      w.server.addSpan('A', '10:00', '16:00');
      w.running('A', 'A-on');
      await w.actions.save(spanDraft('15:00', '18:00'), const ['A']);
      expect(w.log,
          ['POST A fan_on', 'POST A fan_off', 'fan_off A', 'DELETE A-on']);
    });

    _test('저장에 실패하면 기기도 옛 예약도 그대로다', (w) async {
      w.server
        ..addSpan('A', '10:00', '16:00')
        ..failWhen = (c) => c.startsWith('POST');
      w.running('A', 'A-on');
      final r = await w.actions.save(spanDraft('15:00', '18:00'), const ['A']);
      expect(w.log, ['POST A fan_on']);
      expect([
        r.saved,
        r.failed.keys
      ], [
        isEmpty,
        ['A']
      ]);
    });

    _test('끄지 못하면 옛 예약을 남긴다 — 도는 회차를 끝낼 끄기가 거기 있다', (w) async {
      w.server
        ..addSpan('A', '10:00', '16:00')
        ..addSpan('B', '10:00', '16:00');
      w
        ..running('A', 'A-on')
        ..running('B', 'B-on')
        ..refuse.add('A');
      final r =
          await w.actions.save(spanDraft('15:00', '18:00'), const ['A', 'B']);
      expect([
        r.saved,
        r.failed,
        r.overlapNotRemoved
      ], [
        ['A', 'B'],
        isEmpty,
        ['A']
      ]);
      expect(w.log, contains('DELETE B-on'));
      expect(w.log, isNot(contains('DELETE A-on')));
      expect(
          w.stops,
          [
            ['A', 'B']
          ],
          reason: '끄기는 한 번에 보낸다');
    });

    _test('지금 회차의 요일이 남으면 기기를 건드리지 않는다', (w) async {
      w.server.addSpan('A', '10:00', '16:00');
      w.running('A', 'A-on'); // 수요일 회차
      await w.actions.save(spanDraft('15:00', '18:00', days: [1]), const ['A']);
      expect(w.stops, isEmpty);
      expect(w.server.patches.first.$2['days_of_week'], [2, 3, 4, 5, 6, 7]);
    });

    _test('지금 회차의 요일이 빠지면 끈다', (w) async {
      w.server.addSpan('A', '10:00', '16:00');
      w.running('A', 'A-on');
      await w.actions.save(spanDraft('15:00', '18:00', days: [3]), const ['A']);
      expect(w.log.sublist(2), ['fan_off A', 'PATCH A-on', 'PATCH A-off']);
    });

    _test('자정을 넘긴 회차는 시작한 요일로 센다', (w) async {
      w.server.addSpan('A', '22:00', '04:00');
      w.running('A', 'A-on', hoursAgo: 4);
      // 목요일 02:00에 도는 것은 수요일 밤에 시작한 회차다.
      await w.actions.save(spanDraft('23:00', '01:00', days: [4]), const ['A']);
      expect(w.stops, isEmpty);
      await w.actions.save(spanDraft('22:30', '23:00', days: [3]), const ['A']);
      expect(w.stops, [
        ['A']
      ]);
    }, now: DateTime(2026, 12, 24, 2));

    _test('분무는 끄지 않는다', (w) async {
      w.server.addMist('A', '12:00');
      await w.actions.save(mistDraft('12:00', 5000), const ['A']);
      expect(w.log, ['POST A mist', 'DELETE A-mist']);
      expect(w.historyReads, isEmpty);
    });
  });

  group('작동 중 판정', () {
    _test('이력을 모르면 한 번 다시 읽는다', (w) async {
      w.server.addSpan('A', '10:00', '14:00');
      w
        ..running('A', 'manual', by: ActivityOrigin.manual)
        ..historyFails['A'] = 1;
      expect(await w.actions.runningIn(w.row('A-on')), isEmpty);
      expect(w.historyReads['A'], 2);
    });

    _test('그래도 모르면 켜져 있고 지금이 구간 안일 때 작동 중으로 본다', (w) async {
      w.server
        ..addSpan('A', '10:00', '14:00')
        ..addSpan('A', '18:00', '20:00', tag: 'eve');
      w
        ..on.add(('A', ScheduleDevice.fan))
        ..historyFails['A'] = 99;
      expect(await w.actions.runningIn(w.row('A-on')), {'A'});
      expect(await w.actions.runningIn(w.row('eve-on')), isEmpty);
    });

    _test('꺼져 있으면 이력을 몰라도 작동 중이 아니다', (w) async {
      w.server.addSpan('A', '10:00', '14:00');
      w.historyFails['A'] = 99;
      expect(await w.actions.runningIn(w.row('A-on')), isEmpty);
    });

    _test('상태를 보고하지 않는 LED는 이력으로 본다', (w) async {
      w.server.addSpan('A', '10:00', '14:00', device: 'led');
      w
        ..running('A', 'A-on', device: ScheduleDevice.led)
        ..mute.add('A');
      expect(await w.actions.runningIn(w.row('A-on')), {'A'});
    });

    _test('끝을 모르는 낱개 켜기도 켠 요일로 센다', (w) async {
      w.server.addSingle('A', 'solo', ScheduleAction.fanOn, '10:00');
      w.running('A', 'solo');
      await w.actions.save(spanDraft('09:30', '11:00', days: [1]), const ['A']);
      expect(w.stops, isEmpty);
      await w.actions.save(spanDraft('09:30', '11:00', days: [3]), const ['A']);
      expect(w.stops, [
        ['A']
      ]);
    });

    _test('오늘 회차를 건너뛴 낱개 켜기는 어제 켠 것으로 센다', (w) async {
      w.server.addSingle('A', 'solo', ScheduleAction.fanOn, '10:00');
      w.running('A', 'solo', hoursAgo: 26); // 화요일 10:00
      await w.actions.save(spanDraft('09:30', '11:00', days: [3]), const ['A']);
      expect(w.stops, isEmpty);
    });

    _test('꺼 줄 것이 없는 예약이 이어받으면 끈다', (w) async {
      // 시간을 실은 단건은 이미 켜진 기기의 타이머를 걸지 않는다.
      w.server.addSpan('A', '10:00', '14:00', device: 'cool');
      w.running('A', 'A-on', device: ScheduleDevice.cool);
      const timed = ScheduleDraft(
          action: ScheduleAction.fan2On,
          kind: ScheduleKind.daily,
          hour: 11,
          minute: 0,
          daysOfWeek: [],
          payload: {'duration_ms': 6 * 3600000});
      await w.actions.save(timed, const ['A']);
      expect(w.log, ['POST A fan2_on', 'fan2_off A', 'DELETE A-on']);
    });

    _test('다른 예약·개별 제어가 켠 것은 이 예약이 아니다', (w) async {
      w.server
        ..addSpan('A', '10:00', '14:00')
        ..addSpan('A', '11:00', '13:00', tag: 'other');
      w.running('A', 'other-on');
      expect(await w.actions.runningIn(w.row('A-on')), isEmpty);
      expect(await w.actions.runningIn(w.row('other-on')), {'A'});
    });

    _test('덮어써서 없어진 예약이 켠 것은 지금을 포함하는 예약의 것이다', (w) async {
      w.server.addSpan('A', '10:00', '18:00');
      w.running('A', 'gone');
      final r = await w.actions.setEnabled(w.row('A-on'), false);
      expect(w.log, ['fan_off A', 'PATCH A-on', 'PATCH A-off']);
      expect(r.saved, ['A']);
    });
  });

  group('끄기·삭제', () {
    _test('도는 예약은 기기를 먼저 끈다', (w) async {
      w.server.addSpan('A', '10:00', '14:00');
      w.running('A', 'A-on');
      await w.actions.setEnabled(w.row('A-on'), false);
      expect(w.log, ['fan_off A', 'PATCH A-on', 'PATCH A-off']);
      expect(w.server.patches.map((p) => p.$2), [
        {'enabled': false},
        {'enabled': false}
      ]);
    });

    _test('기기가 거절하면 예약을 바꾸지 않는다', (w) async {
      w.server
        ..addSpan('A', '10:00', '14:00')
        ..addSpan('B', '10:00', '14:00');
      w
        ..running('A', 'A-on')
        ..running('B', 'B-on')
        ..refuse.add('A');
      final r = await w.actions.setEnabled(w.row('A-on'), false);
      expect(w.log, ['fan_off A', 'fan_off B', 'PATCH B-on', 'PATCH B-off']);
      expect(r.saved, ['B']);
      final why = r.failed['A']! as DeviceNotStopped;
      expect([why.offline, why.outcome], [false, ControlOutcome.busy]);
    });

    _test('기기는 껐는데 예약 쓰기가 실패하면 그 사실을 준다', (w) async {
      w.server
        ..addSpan('A', '10:00', '14:00')
        ..failWhen = (c) => c.startsWith('PATCH');
      w.running('A', 'A-on');
      final r = await w.actions.setEnabled(w.row('A-on'), false);
      expect(r.failed['A'], isA<StoppedButNotSaved>());
    });

    _test('돌지 않는 예약은 명령 없이 끄고 지운다', (w) async {
      w.server.addSpan('A', '10:00', '14:00');
      await w.actions.setEnabled(w.row('A-on'), false);
      final r = await w.actions.remove(w.row('A-on'));
      expect(w.stops, isEmpty);
      expect(w.log.last, 'DELETE A-on');
      expect(r.saved, ['A']);
    });

    _test('도는 예약을 지울 때도 기기를 먼저 끈다', (w) async {
      w.server.addSpan('A', '10:00', '14:00');
      w.running('A', 'A-on');
      await w.actions.remove(w.row('A-on'));
      expect(w.log, ['fan_off A', 'DELETE A-on']);
    });

    _test('한 사육장 줄에서 끄면 그 사육장만 바뀌고 일괄 줄에서 빠진다', (w) async {
      for (final id in w.ids) {
        w.server.addSpan(id, '10:00', '14:00');
      }
      await w.actions.setEnabled(w.row('B-on', ['B']), false);
      expect(w.log, ['PATCH B-on', 'PATCH B-off']);
      expect(w.row('A-on').byDevice.keys, ['A', 'C']);
    });
  });

  _test('일괄로 끌 수 없는 옛 히터가 돌면 예약을 바꾸지 않는다', (w) async {
    w.realBulk = true;
    w.server.addSpan('A', '10:00', '14:00', device: 'heater');
    w.running('A', 'A-on', device: ScheduleDevice.heater);
    final r = await w.actions.setEnabled(w.row('A-on'), false);
    expect(w.log, isEmpty);
    expect(r.failed['A'], isA<DeviceNotStopped>());
  }, ids: const ['A']);

  group('연결이 끊긴 채 도는 기기', () {
    Future<void> set(_World w) async {
      w.server
        ..addSpan('A', '10:00', '16:00')
        ..addSpan('B', '10:00', '16:00');
      w
        ..running('A', 'A-on')
        ..running('B', 'B-on')
        ..online.remove('B');
    }

    _test('누구인지 알려 준다', (w) async {
      await set(w);
      expect(await w.actions.offlineRunning(w.row('A-on')), {'B'});
    });

    _test('묻지 않았으면 예약을 바꾸지 않는다', (w) async {
      await set(w);
      final r = await w.actions.setEnabled(w.row('A-on'), false);
      expect(r.saved, ['A']);
      expect((r.failed['B']! as DeviceNotStopped).offline, isTrue);
      expect(w.log, ['fan_off A', 'PATCH A-on', 'PATCH A-off']);
    });

    _test('예약만 중지하기로 했으면 끄기 명령 없이 예약만 바꾼다', (w) async {
      await set(w);
      final r = await w.actions
          .setEnabled(w.row('A-on'), false, withoutStop: const {'B'});
      expect(r.saved, ['A', 'B']);
      expect(w.stops, [
        ['A']
      ]);
      final gone = await w.actions
          .remove(w.row('B-on', ['B']), withoutStop: const {'B'});
      expect(gone.saved, ['B']);
      expect(w.stops, hasLength(1));
    });

    _test('덮어쓸 때도 같다 — 묻지 않았으면 새 예약도 만들지 않는다', (w) async {
      await set(w);
      final draft = spanDraft('15:00', '18:00');
      expect(
          await w.actions.offlineToStop(draft, const ['A', 'B', 'C']), {'B'});
      expect(
          await w.actions
              .offlineToStop(spanDraft('10:00', '18:00'), const ['A', 'B']),
          isEmpty);
      final r = await w.actions.save(draft, const ['A', 'B']);
      expect([
        r.saved,
        r.failed.keys
      ], [
        ['A'],
        ['B']
      ]);
      expect(w.log.where((c) => c.contains('B')), isEmpty);

      final again =
          await w.actions.save(draft, const ['B'], withoutStop: const {'B'});
      expect([
        again.saved,
        again.overlapNotRemoved
      ], [
        ['B'],
        isEmpty
      ]);
      expect(w.log.where((c) => c.contains(' B')),
          ['POST B fan_on', 'POST B fan_off', 'DELETE B-on']);
    });
  });

  group('수정', () {
    _test('있던 사육장은 고치고 더한 사육장은 새로 만든다', (w) async {
      w.server.addSpan('A', '10:00', '14:00', guard: _guard);
      final r = await w.actions.save(
          spanDraft('11:00', '15:00'), const ['A', 'B'],
          editing: w.row('A-on'));
      expect(r.saved, ['A', 'B']);
      expect(w.log.toSet(), {
        'PATCH A-on',
        'PATCH A-off',
        'POST B fan_on',
        'POST B fan_off',
      });
      // 편집기는 조건을 다루지 않는다 — 있던 곳은 두고 더한 곳에도 옮긴다.
      expect(w.server.patches.first.$2.keys, isNot(contains('guard')));
      expect(w.server.bodies.first['guard'], _guard.toJson());
    });

    _test('더한 사육장에 이미 같은 조건의 똑같은 예약이 있는지는 옮긴 조건으로 본다', (w) async {
      w.server
        ..addSpan('A', '10:00', '14:00', guard: _guard)
        ..addSpan('B', '11:00', '15:00', guard: _guard)
        ..addSpan('C', '11:00', '15:00');
      await w.open();
      final draft = spanDraft('11:00', '15:00');
      final row = w.row('A-on');
      // C의 것은 조건이 없어 다른 예약이다.
      expect(
          w.actions.overlaps(draft, const ['A', 'B', 'C'], editing: row).keys,
          ['C']);
      final r =
          await w.actions.save(draft, const ['A', 'B', 'C'], editing: row);
      expect(r.saved, ['A', 'B', 'C']);
      expect(w.log.where((c) => c.contains(' B')), isEmpty);
      expect(w.server.rows['C']!.first.guard?.value, 70);
    });

    _test('초안이 조건을 지우라고 하면 옮기지 않는다', (w) async {
      w.server.addSpan('A', '10:00', '14:00', guard: _guard);
      final d = spanDraft('11:00', '15:00');
      await w.actions.save(
          ScheduleDraft(
              action: d.action,
              offAction: d.offAction,
              kind: d.kind,
              hour: d.hour,
              minute: d.minute,
              endHour: d.endHour,
              endMinute: d.endMinute,
              daysOfWeek: d.daysOfWeek,
              payload: null,
              clearGuard: true),
          const ['A', 'B'],
          editing: w.row('A-on'));
      expect(w.server.rows['A']!.first.guard, isNull);
      expect(w.server.bodies.first.keys, isNot(contains('guard')));
    });

    _test('뺀 사육장 것만 지우고 그대로인 사육장에는 쓰지 않는다', (w) async {
      for (final id in w.ids) {
        w.server.addSpan(id, '10:00', '14:00');
      }
      final r = await w.actions.save(spanDraft('10:00', '14:00'), const ['A'],
          editing: w.row('A-on'));
      expect(w.log.toSet(), {'DELETE B-on', 'DELETE C-on'});
      expect([
        r.saved,
        r.failed
      ], [
        ['A'],
        isEmpty
      ]);
    });

    _test('뺀 사육장이 돌고 있으면 끄고 지운다', (w) async {
      w.server
        ..addSpan('A', '10:00', '14:00')
        ..addSpan('B', '10:00', '14:00');
      w.running('B', 'B-on');
      await w.actions.save(spanDraft('10:00', '14:00'), const ['A'],
          editing: w.row('A-on'));
      expect(w.log, ['fan_off B', 'DELETE B-on']);
    });

    _test('고치는 예약 자신은 겹침이 아니다', (w) async {
      w.server.addSpan('A', '10:00', '14:00');
      await w.open();
      expect(
          w.actions.overlaps(spanDraft('11:00', '15:00'), const ['A'],
              editing: w.row('A-on')),
          isEmpty);
    });

    _test('도는 예약의 시각을 바꿔 지금이 빠지면 끈다', (w) async {
      w.server.addSpan('A', '10:00', '14:00');
      w.running('A', 'A-on');
      await w.actions.save(spanDraft('15:00', '18:00'), const ['A'],
          editing: w.row('A-on'));
      expect(w.log, ['PATCH A-on', 'PATCH A-off', 'fan_off A']);
    });

    _test('그때 끄지 못하면 고친 시각을 되돌리고 실패로 둔다', (w) async {
      w.server.addSpan('A', '10:00', '14:00');
      w
        ..running('A', 'A-on')
        ..refuse.add('A');
      final r = await w.actions.save(spanDraft('15:00', '18:00'), const ['A'],
          editing: w.row('A-on'));
      expect([
        r.saved,
        r.failed.keys,
        r.overlapNotRemoved
      ], [
        isEmpty,
        ['A'],
        isEmpty
      ]);
      expect(w.server.rows['A']!.map((s) => s.hhmm), ['10:00', '14:00']);
    });

    _test('똑같은 켜진 예약이 있는 사육장에 더하면 만들지 않는다', (w) async {
      w.server
        ..addSpan('A', '10:00', '14:00')
        ..addSpan('B', '11:00', '15:00');
      await w.open();
      final draft = spanDraft('11:00', '15:00');
      final row = w.row('A-on');
      expect(
          w.actions.overlaps(draft, const ['A', 'B'], editing: row), isEmpty);
      final r = await w.actions.save(draft, const ['A', 'B'], editing: row);
      expect(w.count('POST'), 0);
      expect(r.saved, ['A', 'B']);
    });

    _test('고친 결과가 다른 켜진 예약과 똑같아지면 고치던 것을 지운다', (w) async {
      w.server
        ..addSpan('A', '10:00', '12:30')
        ..addSpan('A', '11:00', '15:00', tag: 'same')
        ..addSpan('A', '20:00', '21:00', tag: 'eve');
      w.running('A', 'A-on');
      // 똑같은 예약이 지금을 포함하므로 끄지 않는다.
      final r = await w.actions.save(spanDraft('11:00', '15:00'), const ['A'],
          editing: w.row('A-on'));
      expect(w.log, ['DELETE A-on']);
      expect([
        r.saved,
        r.failed
      ], [
        ['A'],
        isEmpty
      ]);
    });

    _test('그 예약이 지금을 포함하지 않으면 끄고 지운다', (w) async {
      w.server
        ..addSpan('A', '10:00', '12:30')
        ..addSpan('A', '20:00', '21:00', tag: 'same');
      w.running('A', 'A-on');
      await w.actions.save(spanDraft('20:00', '21:00'), const ['A'],
          editing: w.row('A-on'));
      expect(w.log, ['fan_off A', 'DELETE A-on']);
    });
  });

  group('꺼진 예약 수정', () {
    _test('꺼진 채 고치고 겹침을 보지 않는다', (w) async {
      w.server
        ..addSpan('A', '08:00', '09:00', enabled: false)
        ..addSpan('A', '10:00', '14:00', tag: 'live');
      await w.open();
      final draft = spanDraft('11:00', '15:00');
      final row = w.row('A-on');
      expect(w.actions.overlaps(draft, const ['A'], editing: row), isEmpty);
      await w.actions.save(draft, const ['A'], editing: row);
      expect(w.log, ['PATCH A-on', 'PATCH A-off']);
      expect(w.server.rows['A']!.map((s) => s.enabled),
          [false, false, true, true]);
    });

    _test('다른 켜진 예약과 똑같아져도 지우지 않고, 도는 기기도 끄지 않는다', (w) async {
      w.server
        ..addSpan('A', '08:00', '13:00', enabled: false)
        ..addSpan('A', '20:00', '21:00', tag: 'live');
      w.running('A', 'A-on');
      await w.actions.save(spanDraft('20:00', '21:00'), const ['A'],
          editing: w.row('A-on'));
      expect(w.log, ['PATCH A-on', 'PATCH A-off']);
    });

    _test('더한 사육장에는 만들고 곧바로 끈다', (w) async {
      w.server.addSpan('A', '08:00', '09:00', enabled: false);
      final r = await w.actions.save(
          spanDraft('08:00', '09:00'), const ['A', 'B'],
          editing: w.row('A-on'));
      expect(r.saved, ['A', 'B']);
      expect(w.server.rows['B']!.map((s) => s.enabled), [false, false]);
      expect(w.row('A-on').byDevice.keys, ['A', 'B']);
    });

    _test('끄지 못하면 만든 것을 지우고 실패로 둔다', (w) async {
      w.server
        ..addSpan('A', '08:00', '09:00', enabled: false)
        ..failWhen = (c) => c.startsWith('PATCH n');
      final r = await w.actions.save(
          spanDraft('08:00', '09:00'), const ['A', 'B'],
          editing: w.row('A-on'));
      expect([
        r.saved,
        r.failed.keys
      ], [
        ['A'],
        ['B']
      ]);
      expect(w.server.rows['B'], isEmpty);
    });
  });

  group('온열 매트 옛 단건', () {
    Schedule old(_World w, {ScheduleGuard? guard}) =>
        w.server.addSingle('A', 'old', ScheduleAction.fan2On, '10:00',
            ms: 6 * 3600000, guard: guard);

    _test('한 쌍을 만든 뒤 옛 단건을 지운다', (w) async {
      old(w);
      final r = await w.actions.save(
          spanDraft('16:35', '17:30', device: 'cool'), const ['A'],
          editing: w.row('old'));
      expect(w.log, ['POST A fan2_on', 'POST A fan2_off', 'DELETE old']);
      expect(w.server.bodies.expand((b) => b.keys), isNot(contains('payload')));
      expect(r.saved, ['A']);
    });

    _test('조건은 새 켜기 행으로 옮긴다 — 자기 행의 것, 더한 기기는 대표 행의 것', (w) async {
      final a = old(w, guard: _guard);
      final b = w.server.addSingle('B', 'old-b', ScheduleAction.fan2On, '10:00',
          ms: 6 * 3600000,
          guard: const ScheduleGuard(
              type: GuardType.humidityAbove, value: 50, enabled: true));
      await w.actions.save(
          spanDraft('16:35', '17:30', device: 'cool'), const ['A', 'B', 'C'],
          editing: ScheduleGroupRow(byDevice: {'A': a, 'B': b}));
      double? guardOf(String id) => w.server.rows[id]!
          .singleWhere((s) => !s.action.isOffAction)
          .guard
          ?.value;
      expect([for (final id in w.ids) guardOf(id)], [70, 50, 70]);
      expect(
          w.server.rows.values
              .expand((l) => l)
              .where((s) => s.action.isOffAction)
              .map((s) => s.guard),
          everyElement(isNull));
    });

    _test('꺼진 옛 단건을 고치면 꺼진 한 쌍이 되고, 도는 기기는 끄지 않는다', (w) async {
      w.server.addSingle('A', 'old', ScheduleAction.fan2On, '10:00',
          ms: 6 * 3600000, enabled: false);
      w.running('A', 'old',
          device: ScheduleDevice.cool, timer: const Duration(hours: 6));
      final r = await w.actions.save(
          spanDraft('16:35', '17:30', device: 'cool'), const ['A'],
          editing: w.row('old'));
      expect(w.stops, isEmpty);
      expect(w.log.last, 'DELETE old');
      expect(w.server.rows['A']!.map((s) => s.enabled), [false, false]);
      expect(r.saved, ['A']);
    });

    _test('만들지 못하면 지우지 않는다', (w) async {
      old(w);
      w.server.failWhen = (c) => c == 'POST A fan2_on';
      final r = await w.actions.save(
          spanDraft('16:35', '17:30', device: 'cool'), const ['A'],
          editing: w.row('old'));
      expect(w.count('DELETE'), 0);
      expect(r.failed.keys, ['A']);
    });

    _test('도는 중이면 기기 타이머가 끝나는 시각을 준다', (w) async {
      old(w);
      w.running('A', 'old',
          device: ScheduleDevice.cool, timer: const Duration(hours: 6));
      final r = await w.actions.save(
          spanDraft('10:00', '20:00', device: 'cool'), const ['A'],
          editing: w.row('old'));
      expect(w.stops, isEmpty);
      expect(r.timerEndsAt, {'A': DateTime(2026, 12, 23, 16)});
    });
  });

  group('꺼 둔 예약 켜기', () {
    _test('겹친 옛 예약에 저장할 때와 같은 규칙을 쓴다', (w) async {
      w.server
        ..addSpan('A', '12:00', '13:00', days: [1], enabled: false)
        ..addSpan('A', '10:00', '14:00', tag: 'live');
      await w.open();
      final row = w.row('A-on');
      final o = w.actions.overlapsForEnable(row);
      expect(o['A']!.map((r) => scheduleHead(r).id), ['live-on']);
      expect(overlapEffect(scheduleDraftOf(row.representative), o),
          OverlapEffect.trimmed);
      final r = await w.actions.setEnabled(row, true);
      expect(w.log,
          ['PATCH A-on', 'PATCH A-off', 'PATCH live-on', 'PATCH live-off']);
      expect(w.server.patches.last.$2['days_of_week'], [2, 3, 4, 5, 6, 7]);
      expect(r.saved, ['A']);
    });

    _test('똑같은 켜진 예약이 이미 있으면 두 개로 켜 두지 않는다', (w) async {
      w.server
        ..addSpan('A', '10:00', '14:00', enabled: false)
        ..addSpan('A', '10:00', '14:00', tag: 'live');
      await w.open();
      final row = w.row('A-on');
      expect(w.actions.overlapsForEnable(row), isEmpty);
      final r = await w.actions.setEnabled(row, true);
      expect(w.log, ['DELETE A-on']);
      expect(r.saved, ['A']);
    });

    _test('도는 옛 예약을 끌 수 없으면 켜지도 않는다', (w) async {
      w.server
        ..addSpan('A', '13:00', '15:00', enabled: false)
        ..addSpan('A', '10:00', '14:00', tag: 'live');
      w
        ..running('A', 'live-on')
        ..online.clear();
      final row = w.row('A-on');
      expect(await w.actions.offlineToStopForEnable(row), {'A'});
      final r = await w.actions.setEnabled(row, true);
      expect(w.log, isEmpty);
      expect(r.failed.keys, ['A']);
    });
  });

  group('쓰기 뒤', () {
    _test('목록을 다시 읽고 폰 알림을 전체로 한 번에 맞춘다', (w) async {
      await w.open();
      w.notifs.all.clear();
      await w.actions.save(spanDraft('10:00', '14:00'), const ['A', 'B', 'C']);
      expect(w.notifs.single, isEmpty);
      expect(w.notifs.all, hasLength(1));
      expect(w.notifs.all.single.byDevice.keys, ['A', 'B', 'C']);
      expect(w.container.read(allSchedulesProvider).value!.byDevice['C'],
          hasLength(2));
    });

    _test('아무것도 쓰지 않았으면 다시 읽지 않는다', (w) async {
      w.server.unreadable.add('A');
      await w.open();
      final before = w.server.reads.length;
      await w.actions.save(spanDraft('10:00', '14:00'), const ['A']);
      expect(w.server.reads, hasLength(before));
    });

    _test('스위치가 꺼진 앱은 기기별로 맞춘다', (w) async {
      w.released = false;
      await w.actions.save(spanDraft('10:00', '14:00'), const ['A', 'B']);
      expect(w.notifs.all, isEmpty);
      expect(w.notifs.single, ['A', 'B']);
    });
  });

  _test('진짜 끄기 경로 — 시트가 닫혀 아무도 구독하지 않아도 끝까지 간다', (w) async {
    w.realBulk = true;
    w.server.addSpan('A', '10:00', '14:00');
    w.running('A', 'A-on');
    final r = await w.actions
        .setEnabled(w.row('A-on'), false)
        .timeout(const Duration(seconds: 20));
    expect(w.log, ['fan_off A', 'PATCH A-on', 'PATCH A-off']);
    expect(r.saved, ['A']);
  }, ids: const ['A']);
}
