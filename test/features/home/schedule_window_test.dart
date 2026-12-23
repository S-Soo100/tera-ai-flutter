import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/domain/schedule_window.dart';

(int, int) _hm(String v) {
  final p = v.split(':');
  return (int.parse(p[0]), int.parse(p[1]));
}

Schedule _row(
  ScheduleAction action,
  String at, {
  ScheduleKind kind = ScheduleKind.daily,
  List<int> days = const [],
  String? pairId,
  Map<String, dynamic>? payload,
  bool enabled = true,
  DateTime? nextRunAt,
}) {
  final (h, m) = _hm(at);
  return Schedule(
    id: '${action.wire}-$at',
    deviceId: 'd1',
    action: action,
    payload: payload,
    kind: kind,
    hour: h,
    minute: m,
    daysOfWeek: days,
    enabled: enabled,
    pairId: pairId,
    nextRunAt: nextRunAt,
    lastRunAt: null,
  );
}

/// 앱이 저장하는 모양 그대로 만든다 — 자정을 넘으면 off 행의 요일이 하루 밀린다.
SchedulePair _pair(
  String start,
  String end, {
  ScheduleKind kind = ScheduleKind.daily,
  List<int> days = const [],
  ScheduleAction on = ScheduleAction.fanOn,
  ScheduleAction off = ScheduleAction.fanOff,
}) {
  final (sh, sm) = _hm(start);
  final (eh, em) = _hm(end);
  return SchedulePair(
    on: _row(on, start, kind: kind, days: days, pairId: 'p'),
    off: _row(off, end,
        kind: kind,
        days: Schedule.offLegDays(
          kind: kind,
          daysOfWeek: days,
          crossesMidnight: Schedule.spanCrossesMidnight(
              startHour: sh, startMinute: sm, endHour: eh, endMinute: em),
        ),
        pairId: 'p'),
  );
}

ScheduleWindow daily(String s, String e) => ScheduleWindow.of(_pair(s, e))!;
ScheduleWindow weekly(List<int> days, String s, String e) =>
    ScheduleWindow.of(_pair(s, e, kind: ScheduleKind.weekly, days: days))!;
ScheduleWindow fan(String s, String e) => daily(s, e);
ScheduleWindow led(String s, String e) => ScheduleWindow.of(
    _pair(s, e, on: ScheduleAction.ledOn, off: ScheduleAction.ledOff))!;
ScheduleWindow mist(String at) => ScheduleWindow.of(
    _row(ScheduleAction.mist, at, payload: const {'duration_ms': 3000}))!;
ScheduleWindow point(String wire, String at,
        {ScheduleKind kind = ScheduleKind.daily, List<int> days = const []}) =>
    ScheduleWindow.of(
        _row(ScheduleAction.fromWire(wire), at, kind: kind, days: days))!;
ScheduleWindow mat(String at,
        {required int hours,
        ScheduleKind kind = ScheduleKind.daily,
        List<int> days = const []}) =>
    ScheduleWindow.of(_row(ScheduleAction.fan2On, at,
        kind: kind, days: days, payload: {'duration_ms': hours * 3600000}))!;

/// 겹침은 누가 물어도 같은 답이어야 한다 — 늘 양쪽에서 확인한다.
void expectOverlap(ScheduleWindow a, ScheduleWindow b, bool expected) {
  expect(a.overlaps(b), expected, reason: 'a→b');
  expect(b.overlaps(a), expected, reason: 'b→a');
}

void main() {
  group('ScheduleWindow.of', () {
    test('구간 짝은 시작과 길이로 읽는다', () {
      final w = daily('10:00', '12:30');
      expect(w.device, ScheduleDevice.fan);
      expect(w.startMinute, 600);
      expect(w.lengthMinutes, 150);
    });

    test('자정을 넘는 짝의 요일은 on 행 기준이다', () {
      final w = weekly([6], '22:00', '06:00');
      expect(w.daysOfWeek, [6]);
      expect(w.lengthMinutes, 480);
    });

    test('시작과 종료가 같으면 다음날 같은 시각까지 24시간이다', () {
      expect(daily('10:00', '10:00').lengthMinutes, 1440);
    });

    test('00:00 종료는 그날 밤 자정이다', () {
      expect(daily('22:00', '00:00').lengthMinutes, 120);
    });

    test('시점 예약은 길이가 없다 — 분무의 duration_ms는 구간이 아니다', () {
      expect(mist('10:00').lengthMinutes, isNull);
      expect(point('fan_on', '10:00').lengthMinutes, isNull);
      expect(point('fan_off', '10:00').lengthMinutes, isNull);
      expect(point('led_on', '10:00').lengthMinutes, isNull);
    });

    test('온열 매트와 duration_ms가 있는 다른 켜기 단건은 길이를 가진다', () {
      expect(mat('20:00', hours: 6).device, ScheduleDevice.cool);
      expect(mat('20:00', hours: 6).lengthMinutes, 360);
      final fanTimer = ScheduleWindow.of(_row(ScheduleAction.fanOn, '10:00',
          payload: const {'duration_ms': 1800000}))!;
      expect(fanTimer.lengthMinutes, 30);
    });

    test('끄기 단건의 duration_ms와 0 이하 값은 길이로 보지 않는다', () {
      expect(
          ScheduleWindow.of(_row(ScheduleAction.fanOff, '10:00',
                  payload: const {'duration_ms': 1800000}))!
              .lengthMinutes,
          isNull);
      expect(
          ScheduleWindow.of(_row(ScheduleAction.fan2On, '10:00',
                  payload: const {'duration_ms': 0}))!
              .lengthMinutes,
          isNull);
    });

    test('분으로 나누어떨어지지 않는 길이는 올림한다', () {
      expect(
          ScheduleWindow.of(_row(ScheduleAction.fanOn, '10:00',
                  payload: const {'duration_ms': 90000}))!
              .lengthMinutes,
          2);
    });

    test('모르는 동작이나 예약이 아닌 값은 null', () {
      expect(ScheduleWindow.of(_row(ScheduleAction.unknown, '10:00')), isNull);
      expect(ScheduleWindow.of('x'), isNull);
    });
  });

  group('overlaps', () {
    test('토요일 밤 구간은 일요일 새벽과 겹친다', () {
      expectOverlap(
          weekly([6], '22:00', '06:00'), weekly([7], '05:00', '05:30'), true);
    });

    test('일요일 밤 구간은 월요일 새벽과 겹친다(주 경계)', () {
      expectOverlap(
          weekly([7], '22:00', '06:00'), weekly([1], '05:00', '05:30'), true);
    });

    test('일요일 밤 구간은 화요일·일요일 새벽과 겹치지 않는다', () {
      final sun = weekly([7], '22:00', '06:00');
      expectOverlap(sun, weekly([2], '05:00', '05:30'), false);
      expectOverlap(sun, weekly([7], '05:00', '05:30'), false);
    });

    test('일요일 밤 구간의 끝과 월요일 시작이 맞닿으면 겹침이 아니다', () {
      expectOverlap(
          weekly([7], '22:00', '06:00'), weekly([1], '06:00', '07:00'), false);
    });

    test('자정 정각에 끝나는 구간과 자정에 시작하는 구간은 맞닿기만 한다', () {
      expectOverlap(daily('22:00', '00:00'), daily('00:00', '02:00'), false);
      // 일 24:00 = 월 00:00 — 주의 이음매에서도 같다.
      expectOverlap(
          weekly([7], '22:00', '00:00'), weekly([1], '00:00', '02:00'), false);
      expectOverlap(
          weekly([7], '22:00', '00:01'), weekly([1], '00:00', '02:00'), true);
    });

    test('맞닿은 구간은 겹침이 아니고 1분이라도 물리면 겹침이다', () {
      expectOverlap(daily('10:00', '12:00'), daily('12:00', '14:00'), false);
      expectOverlap(daily('10:00', '12:01'), daily('12:00', '14:00'), true);
    });

    test('다른 요일이면 겹치지 않는다', () {
      expectOverlap(
          weekly([1], '10:00', '12:00'), weekly([2], '10:00', '12:00'), false);
    });

    test('여러 요일 중 하루만 물려도 겹침이다', () {
      expectOverlap(weekly([1, 3, 5], '10:00', '12:00'),
          weekly([2, 5], '11:00', '13:00'), true);
      expectOverlap(
          daily('10:00', '12:00'), weekly([4], '11:00', '11:30'), true);
    });

    test('다른 기능이면 겹치지 않는다', () {
      expectOverlap(fan('10:00', '12:00'), led('10:00', '12:00'), false);
    });

    test('똑같은 구간, 안에 완전히 들어가는 구간도 겹침이다', () {
      expectOverlap(daily('10:00', '14:00'), daily('10:00', '14:00'), true);
      expectOverlap(daily('10:00', '14:00'), daily('11:00', '12:00'), true);
      expectOverlap(
          weekly([7], '20:00', '10:00'), weekly([1], '01:00', '02:00'), true);
    });

    test('시작=종료 구간은 그 요일부터 24시간을 모두 덮는다', () {
      final allDay = weekly([7], '10:00', '10:00');
      expectOverlap(allDay, weekly([7], '23:00', '23:30'), true);
      expectOverlap(allDay, weekly([1], '09:00', '10:00'), true);
      expectOverlap(allDay, weekly([1], '10:00', '11:00'), false);
      expectOverlap(allDay, weekly([7], '09:00', '10:00'), false);
    });

    test('시점끼리는 같은 분이면 겹침이다', () {
      expectOverlap(mist('10:00'), mist('10:00'), true);
      expectOverlap(mist('10:00'), mist('10:10'), false);
      expectOverlap(mist('10:00'), mist('10:01'), false);
    });

    test('짝 없는 낱개는 구간 안(시작 포함, 끝 제외)이면 겹침이다', () {
      final w = daily('10:00', '14:00');
      expectOverlap(w, point('fan_off', '12:00'), true);
      expectOverlap(w, point('fan_on', '12:00'), true);
      expectOverlap(w, point('fan_off', '10:00'), true);
      expectOverlap(w, point('fan_off', '14:00'), false);
      expectOverlap(w, point('fan_off', '09:59'), false);
      expectOverlap(w, point('led_off', '12:00'), false);
    });

    test('일요일 밤 구간 안의 월요일 새벽 낱개', () {
      final w = weekly([7], '22:00', '06:00');
      ScheduleWindow off(int day, String at) =>
          point('fan_off', at, kind: ScheduleKind.weekly, days: [day]);
      expectOverlap(w, off(1, '00:00'), true);
      expectOverlap(w, off(1, '05:59'), true);
      expectOverlap(w, off(1, '06:00'), false);
      expectOverlap(w, off(7, '05:00'), false);
    });

    test('온열 매트 단건은 duration_ms만큼을 구간으로 본다', () {
      expectOverlap(mat('20:00', hours: 6), mat('01:00', hours: 6), true);
      expectOverlap(mat('20:00', hours: 6), mat('02:00', hours: 6), false);
      ScheduleWindow on(int day, String at) =>
          mat(at, hours: 6, kind: ScheduleKind.weekly, days: [day]);
      expectOverlap(on(7, '20:00'), on(1, '01:00'), true);
      expectOverlap(on(7, '20:00'), on(1, '02:00'), false);
    });

    test('요일이 빈 주간 예약은 도는 날이 없어 아무것과도 겹치지 않는다', () {
      expectOverlap(
          weekly([], '10:00', '12:00'), daily('10:00', '12:00'), false);
    });
  });

  group('overlappingDays — 이 구간의 시작 요일 중 겹치는 것', () {
    test('매일 구간은 상대가 도는 요일만 빠진다', () {
      expect(
          daily('10:00', '14:00')
              .overlappingDays(weekly([1], '12:00', '13:00')),
          [1]);
    });

    test('자정을 넘긴 구간은 시작한 날로 센다', () {
      expect(
          daily('22:00', '04:00')
              .overlappingDays(weekly([1], '02:00', '03:00')),
          [7]);
      expect(
          weekly([3], '22:00', '04:00')
              .overlappingDays(weekly([3], '02:00', '03:00')),
          isEmpty);
    });

    test('요일 지정은 자기 요일 안에서만 고른다', () {
      expect(
          weekly([1, 2], '10:00', '14:00')
              .overlappingDays(daily('12:00', '13:00')),
          [1, 2]);
    });

    test('맞닿은 구간·다른 기능은 비어 있다', () {
      expect(
          daily('10:00', '12:00').overlappingDays(daily('12:00', '14:00')),
          isEmpty);
      expect(fan('10:00', '12:00').overlappingDays(led('10:00', '12:00')),
          isEmpty);
    });

    test('시점 예약도 같은 규칙이다', () {
      expect(
          mist('10:00').overlappingDays(ScheduleWindow.of(_row(
              ScheduleAction.mist, '10:00',
              kind: ScheduleKind.weekly, days: const [2, 5]))!),
          [2, 5]);
      expect(
          point('fan_off', '01:00')
              .overlappingDays(weekly([7], '22:00', '06:00')),
          [1]);
    });
  });

  group('lastStartDay — 가장 최근에 시작한 회차의 요일', () {
    test('자정을 넘긴 회차는 시작한 요일이다', () {
      // 2026-12-24 = 목요일.
      final w = daily('22:00', '04:00');
      expect(w.lastStartDay(DateTime(2026, 12, 24, 2)), 3);
      expect(w.lastStartDay(DateTime(2026, 12, 24, 22)), 4);
    });

    test('요일 지정은 지난주까지 거슬러 간다', () {
      final w = weekly([5], '10:00', '12:00');
      expect(w.lastStartDay(DateTime(2026, 12, 24, 2)), 5);
    });

    test('도는 요일이 없으면 null', () {
      expect(weekly([], '10:00', '12:00').lastStartDay(DateTime(2026, 12, 24)),
          isNull);
    });
  });

  group('contains', () {
    test('자정을 넘는 매일 구간의 새벽', () {
      final w = daily('22:00', '06:00');
      expect(w.contains(DateTime(2026, 12, 22, 3)), isTrue);
      expect(w.contains(DateTime(2026, 12, 22, 12)), isFalse);
    });

    test('시작은 포함하고 끝은 제외한다 — 초 단위까지', () {
      final w = daily('10:00', '14:00');
      expect(w.contains(DateTime(2026, 12, 22, 9, 59, 59)), isFalse);
      expect(w.contains(DateTime(2026, 12, 22, 10)), isTrue);
      expect(w.contains(DateTime(2026, 12, 22, 13, 59, 59)), isTrue);
      expect(w.contains(DateTime(2026, 12, 22, 14)), isFalse);
    });

    test('일요일 밤 구간은 월요일 새벽을 포함하고 일요일 새벽은 아니다', () {
      final w = weekly([7], '22:00', '06:00');
      // 2026-12-27 = 일요일, 28 = 월요일.
      expect(w.contains(DateTime(2026, 12, 27, 23)), isTrue);
      expect(w.contains(DateTime(2026, 12, 28)), isTrue);
      expect(w.contains(DateTime(2026, 12, 28, 5, 59)), isTrue);
      expect(w.contains(DateTime(2026, 12, 28, 6)), isFalse);
      expect(w.contains(DateTime(2026, 12, 27, 5)), isFalse);
    });

    test('온열 매트 단건도 구간으로 판정한다', () {
      expect(mat('20:00', hours: 6).contains(DateTime(2026, 12, 22, 1, 59)),
          isTrue);
      expect(
          mat('20:00', hours: 6).contains(DateTime(2026, 12, 22, 2)), isFalse);
    });

    test('시점 예약은 이어지는 시간이 없어 언제나 false', () {
      expect(point('fan_on', '10:00').contains(DateTime(2026, 12, 22, 10)),
          isFalse);
      expect(mist('10:00').contains(DateTime(2026, 12, 22, 10)), isFalse);
    });
  });

  group('schedulesFiringWithin', () {
    final from = DateTime(2026, 12, 22, 12);
    final to = DateTime(2026, 12, 22, 14);
    Schedule at(DateTime? next,
            {ScheduleAction action = ScheduleAction.fanOn,
            bool enabled = true}) =>
        _row(action, '12:00', enabled: enabled, nextRunAt: next);

    List<Schedule> run(List<Schedule> list) =>
        schedulesFiringWithin(list, ScheduleDevice.fan, from, to);

    test('from은 포함하고 to는 제외한다', () {
      final first = at(from);
      final mid = at(DateTime(2026, 12, 22, 13));
      expect(
          run([
            at(from.subtract(const Duration(seconds: 1))),
            first,
            mid,
            at(to),
          ]),
          [first, mid]);
    });

    test('꺼진 예약·다른 기능·다음 실행을 모르는 예약은 뺀다', () {
      final mid = DateTime(2026, 12, 22, 13);
      expect(
          run([
            at(mid, enabled: false),
            at(mid, action: ScheduleAction.ledOn),
            at(null),
          ]),
          isEmpty);
    });

    test('같은 기능의 끄기 예약도 실행되는 예약이다', () {
      final off = at(DateTime(2026, 12, 22, 13), action: ScheduleAction.fanOff);
      expect(run([off]), [off]);
    });
  });
}
