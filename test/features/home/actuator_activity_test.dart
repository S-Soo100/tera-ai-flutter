// 명령 이력 → 지금 누가 켰는지(개별·일괄·예약·자동)와 끝나는 시각.
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/actuator_activity.dart';
import 'package:vivanaut/features/home/domain/running_timer.dart';
import 'package:vivanaut/features/my_cage/domain/actuator_state.dart';

extension on int {
  Duration get seconds => Duration(seconds: this);
  Duration get minutes => Duration(minutes: this);
}

final _now = DateTime.utc(2026, 12, 22, 3).toLocal();

Map<String, dynamic> row(
  String action, {
  String? source = 'manual',
  String? sourceId,
  String status = 'acked',
  String? result = 'ok',
  int? ms,
  required Duration ago,
}) =>
    {
      'id': '$action-${ago.inSeconds}',
      'device_id': 'd1',
      'action': action,
      'status': status,
      'result': result,
      'payload': ms == null ? null : {'duration_ms': ms},
      'issued_at': _now.subtract(ago).toUtc().toIso8601String(),
      'source': source,
      'source_id': sourceId,
    };

ActuatorActivity? latest(List<Map<String, dynamic>> rows,
        {String on = 'fan_on', String off = 'fan_off'}) =>
    ActuatorActivity.latestFrom(rows, _now, onAction: on, offAction: off);

DeviceRunState run(
  ActuatorActivity? activity, {
  ActuatorState? state = ActuatorState.on,
  bool known = true,
  bool linked = true,
}) =>
    DeviceRunState(
        linked: linked, state: state, activity: activity, activityKnown: known);

void main() {
  group('ActuatorActivity.latestFrom', () {
    test('예약이 켠 팬은 schedule이고 예약 id를 안다', () {
      final a = latest([
        row('fan_on', source: 'schedule', sourceId: 's1', ago: 5.minutes)
      ]);
      expect((a!.turnedOn, a.origin, a.originId),
          (true, ActivityOrigin.schedule, 's1'));
    });

    test(
        '재부팅 복원도 예약',
        () => expect(
            latest([
              row('fan_on', source: 'restore', sourceId: 's1', ago: 5.minutes)
            ])!
                .origin,
            ActivityOrigin.schedule));

    test('manual + source_id = 일괄, 없으면 개별', () {
      final bulk = latest([row('fan_on', sourceId: 'r1', ago: 1.minutes)])!;
      expect((bulk.origin, bulk.originId), (ActivityOrigin.bulk, 'r1'));
      expect(latest([row('fan_on', ago: 1.minutes)])!.origin,
          ActivityOrigin.manual);
    });

    test('source=bulk도 일괄, auto는 자동, 출처 모름은 개별', () {
      expect(
          latest([
            row('fan_on', source: 'bulk', sourceId: 'r1', ago: 1.minutes)
          ])!
              .origin,
          ActivityOrigin.bulk);
      expect(latest([row('fan_on', source: 'auto', ago: 1.minutes)])!.origin,
          ActivityOrigin.auto);
      expect(latest([row('fan_on', source: null, ago: 1.minutes)])!.origin,
          ActivityOrigin.manual);
    });

    test('busy로 거절된 최신 명령은 건너뛴다', () {
      expect(
          latest([
            row('fan_off', result: 'busy', ago: 1.minutes),
            row('fan_on', sourceId: 'r1', ago: 9.minutes),
          ])!
              .originId,
          'r1');
    });

    test('미ACK 15초 초과는 없는 명령, 15초 안은 인정', () {
      expect(
          latest([
            row('fan_on', status: 'sent', result: null, ago: 16.seconds)
          ]),
          isNull);
      expect(
          latest([
            row('fan_on', status: 'sent', result: null, ago: 14.seconds)
          ])!
              .turnedOn,
          isTrue);
    });

    test('toggle이 최신이면 모름 — 아래의 켜기를 살리지 않는다', () {
      expect(latest([row('fan_toggle', ago: 1.minutes)]), isNull);
      expect(
          latest([
            row('fan_toggle', ago: 1.minutes),
            row('fan_on', ago: 2.minutes),
          ]),
          isNull);
    });

    test('끄기가 최신이면 turnedOn=false이고 끝나는 시각이 없다', () {
      final a = latest([
        row('fan_off', ago: 1.minutes),
        row('fan_on', ms: 7200000, ago: 9.minutes),
      ])!;
      expect((a.turnedOn, a.endsAt), (false, null));
    });

    test('끝나는 시각 = 발행 + duration_ms, 없으면 null', () {
      final a = latest([row('fan_on', ms: 7200000, ago: 30.minutes)])!;
      expect(a.duration, const Duration(hours: 2));
      expect(a.endsAt, _now.add(90.minutes));
      expect(latest([row('fan_on', ago: 30.minutes)])!.endsAt, isNull);
    });

    test('다른 액추에이터 명령은 보지 않는다', () {
      final rows = [
        row('fan_off', ago: 1.minutes),
        row('fan2_on', ago: 2.minutes),
        row('led_on', sourceId: 'r1', ago: 3.minutes),
      ];
      expect(latest(rows, on: 'fan2_on', off: 'fan2_off')!.turnedOn, isTrue);
      expect(latest(rows, on: 'led_on', off: 'led_off')!.originId, 'r1');
    });

    test('발행 시각을 못 읽으면 모름', () {
      expect(latest([row('fan_on', ago: 1.minutes)..['issued_at'] = null]),
          isNull);
    });
  });

  group('RunningTimer.latestEffective — 타이머와 같은 거르기', () {
    test('거절·만료·미ACK를 건너뛰고 첫 유효 명령을 준다', () {
      final ok = row('fan_on', ago: 9.minutes);
      expect(
          RunningTimer.latestEffective([
            row('fan_off', status: 'expired', result: null, ago: 1.minutes),
            row('fan_off', status: 'sent', result: null, ago: 2.minutes),
            row('fan_off', result: 'busy', ago: 3.minutes),
            row('led_off', ago: 4.minutes),
            ok,
          ], _now, actions: ['fan_on', 'fan_off', 'fan_toggle']),
          same(ok));
    });
  });

  group('DeviceRunState', () {
    ActuatorActivity on({String? source, String? id, int? ms, Duration? ago}) =>
        latest([
          row('fan_on',
              source: source ?? 'manual',
              sourceId: id,
              ms: ms,
              ago: ago ?? 30.minutes)
        ])!;

    test('예약 작동 중 = 켜짐 && 예약이 낸 켜기 && 끝나지 않음', () {
      final a = on(source: 'schedule', id: 's1');
      expect(run(a).isScheduleRunning(_now), isTrue);
      expect(run(a).timeLocked(_now), isTrue);
      expect(run(a, state: ActuatorState.off).isScheduleRunning(_now), isFalse);
      final ended = on(source: 'schedule', id: 's1', ms: 60000);
      expect(run(ended).isScheduleRunning(_now), isFalse);
      expect(run(ended).timeLocked(_now), isFalse);
    });

    test('끝난 타이머는 남은 시간 0 — null(계속)로 읽히지 않는다', () {
      expect(run(on(ms: 60000)).remaining(_now), Duration.zero);
      expect(run(on()).remaining(_now), isNull);
      expect(run(on(ms: 7200000), state: ActuatorState.off).remaining(_now),
          isNull);
    });

    test('일괄 실행 id는 켜져 있고 끝나지 않았을 때만', () {
      final a = on(id: 'r1', ms: 7200000);
      expect(run(a).bulkRunId(_now), 'r1');
      // 연결이 끊겨도 마지막 소속은 안다(끌 수 없는 구성원의 이름을 밝히려고).
      expect(run(a, linked: false).bulkRunId(_now), 'r1');
      expect(run(a, state: ActuatorState.off).bulkRunId(_now), isNull);
      expect(run(on(id: 'r1', ms: 60000)).bulkRunId(_now), isNull);
      expect(run(on(source: 'schedule', id: 's1')).bulkRunId(_now), isNull);
    });

    test('상태를 모르면 켜짐도 잠금도 아니다', () {
      expect(run(null, state: null, known: false).isOn, isFalse);
      expect(run(null, state: null, known: false).timeLocked(_now), isFalse);
    });
  });
}
