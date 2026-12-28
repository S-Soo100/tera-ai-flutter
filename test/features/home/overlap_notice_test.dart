// 일괄 제어와 예약의 겹침 판단. 기준은 서버다 — terra-server의 bulk_resume(이어
// 가기)·schedule_runner(건너뛰기)와 같은 입력에서 같은 답이 나와야 한다.
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/overlap_notice.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';

const _mat = ScheduleDevice.cool;
const _fan = ScheduleDevice.fan;
const _led = ScheduleDevice.led;
const _h = Duration(hours: 1);

/// 2026-12-28은 월요일.
DateTime _t(int hour, [int minute = 0, int day = 28, int second = 0]) =>
    DateTime(2026, 12, day, hour, minute, second);

Schedule _row(ScheduleAction action, String at,
    {List<int>? days,
    bool enabled = true,
    int? ms,
    DateTime? next,
    DateTime? ran,
    String? pairId}) {
  final p = at.split(':');
  return Schedule(
    id: '${action.wire}-$at',
    deviceId: 'd',
    action: action,
    payload: ms == null ? null : {'duration_ms': ms},
    kind: days == null ? ScheduleKind.daily : ScheduleKind.weekly,
    hour: int.parse(p[0]),
    minute: int.parse(p[1]),
    daysOfWeek: days ?? const [],
    enabled: enabled,
    pairId: pairId,
    nextRunAt: next,
    lastRunAt: ran,
  );
}

Schedule _on(String at,
        {ScheduleDevice d = _mat,
        List<int>? days,
        bool enabled = true,
        int? ms,
        DateTime? next,
        DateTime? ran}) =>
    _row(d.onAction, at,
        days: days, enabled: enabled, ms: ms, next: next, ran: ran);
Schedule _off(String at,
        {ScheduleDevice d = _mat,
        List<int>? days,
        bool enabled = true,
        DateTime? next}) =>
    _row(d.offAction!, at, days: days, enabled: enabled, next: next);

OverlapNotice _n(OverlapKind kind, [DateTime? at, DateTime? endsAt]) =>
    OverlapNotice(deviceId: 'd', kind: kind, at: at, endsAt: endsAt);

List<OverlapNotice> _bulk(List<Schedule>? rows, DateTime now, Duration? time,
        {ScheduleDevice d = _mat, DateTime? spanStart}) =>
    bulkOverlaps('d', rows, d, now: now, duration: time, spanStart: spanStart);

void main() {
  /// 매일 20:00~08:00.
  final night = [_on('20:00'), _off('08:00')];

  group('시간을 정해 켤 때', () {
    test('takesOver — 실행 전인 켜기는 실행되고 예약의 끄기로 꺼진다', () {
      final rows = [_on('20:00', next: _t(20)), _off('20:30')];
      expect(_bulk(rows, _t(20, 0, 28, 10), _h),
          [_n(OverlapKind.takesOver, _t(20), _t(20, 30))]);
    });

    test('takesOver — 뒤에 끄기가 없으면 끝 시각이 없다', () {
      expect(_bulk([_on('20:00', next: _t(20))], _t(20, 0, 28, 10), _h),
          [_n(OverlapKind.takesOver, _t(20))]);
    });

    test('takesOver가 있으면 다른 종류는 말하지 않는다', () {
      final rows = [
        _on('20:00', next: _t(20)),
        _off('20:30'),
        _on('20:40'),
        _off('22:00')
      ];
      expect(_bulk(rows, _t(20, 1), _h),
          [_n(OverlapKind.takesOver, _t(20), _t(20, 30))]);
    });

    test('takesOver — 켜기와 뒤의 끄기가 모두 밀려 있으면 그 끄기로 꺼진다', () {
      final rows = [
        _on('19:55', next: _t(19, 55)),
        _off('20:00', next: _t(20)),
      ];
      expect(_bulk(rows, _t(20, 0, 28, 10), _h),
          [_n(OverlapKind.takesOver, _t(19, 55), _t(20))]);
    });

    test('takesOver 경계 — 지금과 10분 전은 들고, 그보다 오래면 아니다', () {
      List<OverlapKind> kinds(DateTime now) => [
            for (final n
                in _bulk([_on('20:00', next: _t(20)), _off('08:00')], now, _h))
              n.kind
          ];
      expect(kinds(_t(20)), [OverlapKind.takesOver]);
      expect(kinds(_t(20, 10)), [OverlapKind.takesOver]);
      expect(kinds(_t(20, 10, 28, 1)), [OverlapKind.inside]);
    });

    test('resumes — 끝난 뒤에도 예약 시간이 남는다', () {
      expect(_bulk(night, _t(19, 50), _h), [_n(OverlapKind.resumes, _t(20))]);
    });

    test('resumes — 끄기 짝이 없는 켜기도 이어 간다', () {
      expect(
          _bulk([_on('20:00')], _t(19, 50), _h),
          [_n(OverlapKind.resumes, _t(20))]);
    });

    test('inside — 이미 예약 시간 안이면 이어 가지 않는다', () {
      expect(_bulk(night, _t(22), _h), [_n(OverlapKind.inside, _t(20))]);
    });

    test('inside — 방금 실행됐는데 아직 꺼짐으로 보이는 예약', () {
      final rows = [_on('20:00', next: _t(20, 0, 29)), _off('08:00')];
      for (final now in [_t(20), _t(20, 0, 28, 40)]) {
        expect(_bulk(rows, now, _h), [_n(OverlapKind.inside, _t(20))]);
      }
    });

    test('inside — 끄기 예약이 없으면 10분 안에 시작한 것만', () {
      final rows = [_on('20:00')];
      expect(_bulk(rows, _t(20, 10), _h), [_n(OverlapKind.inside, _t(20))]);
      expect(_bulk(rows, _t(20, 11), _h), isEmpty);
    });

    test('skipped — 끝나기 전에 예약 시간이 지나간다', () {
      expect(_bulk([_on('20:00'), _off('20:30')], _t(19, 50), _h),
          [_n(OverlapKind.skipped, _t(20))]);
    });

    test('skipped — 시간이 실린 옛 켜기는 이어 가지 않는다', () {
      final rows = [_on('20:00', ms: _h.inMilliseconds * 6)];
      expect(_bulk(rows, _t(19, 50), _h), [_n(OverlapKind.skipped, _t(20))]);
    });

    test('skipped — 실행 전인 시간 실린 켜기도 그대로 말한다', () {
      final rows = [_on('20:00', ms: 3600000, next: _t(20))];
      expect(_bulk(rows, _t(20, 1), _h), [_n(OverlapKind.skipped, _t(20))]);
      expect(_bulk([_on('20:00', ms: 3600000)], _t(20, 1), _h), isEmpty);
    });

    test('offSkipped — 끄기만 겹쳐도 말한다', () {
      expect(_bulk([_on('22:00'), _off('08:00')], _t(7, 30), _h),
          [_n(OverlapKind.offSkipped, _t(8))]);
    });

    test('offSkipped — 같은 구간의 켜기 뒤에 오는 끄기는 따로 말하지 않는다', () {
      final rows = [_on('20:00'), _off('20:20'), _off('20:40')];
      expect(_bulk(rows, _t(19, 50), _h), [_n(OverlapKind.skipped, _t(20))]);
    });

    test('여러 예약과 겹치면 종류마다 모두 말한다', () {
      final rows = [
        _off('19:55'),
        _on('20:00'),
        _off('20:30'),
        _on('21:00'),
        _off('21:20'),
        _on('21:30'),
        _off('08:00'),
      ];
      expect(_bulk(rows, _t(19, 50), _h * 2), [
        _n(OverlapKind.skipped, _t(20)),
        _n(OverlapKind.skipped, _t(21)),
        _n(OverlapKind.offSkipped, _t(19, 55)),
        _n(OverlapKind.resumes, _t(21, 30)),
      ]);
    });

    test('시작이 끝 시각과 같으면 겹치지 않는다', () {
      expect(_bulk(night, _t(19), _h), isEmpty);
      expect(_bulk(night, _t(19, 0, 28, 1), _h),
          [_n(OverlapKind.resumes, _t(20))]);
    });

    test('끄기가 끝 시각과 같으면 이어 가지 않는다', () {
      expect(_bulk([_on('20:00'), _off('20:50')], _t(19, 50), _h),
          [_n(OverlapKind.skipped, _t(20))]);
    });

    test('짝 표시 없는 옛 구간도 마지막 사건으로 본다', () {
      final rows = [_on('20:00'), _off('20:30')];
      expect(_bulk(rows, _t(19, 50), const Duration(minutes: 70)),
          [_n(OverlapKind.skipped, _t(20))]);
    });

    test('사이에 낀 별도 끄기가 있으면 이어 가지 않는다', () {
      expect(_bulk([...night, _off('20:30')], _t(19, 50), _h),
          [_n(OverlapKind.skipped, _t(20))]);
    });

    test('한쪽만 켜진 짝 — 꺼진 쪽은 없는 것이다', () {
      expect(
          _bulk([_on('20:00'), _off('20:30', enabled: false)], _t(19, 50), _h),
          [_n(OverlapKind.resumes, _t(20))]);
      expect(
          _bulk([_on('20:00', enabled: false), _off('20:30')], _t(19, 50), _h),
          [_n(OverlapKind.offSkipped, _t(20, 30))]);
    });

    test('꺼진 예약·다른 기능·토글·예약 없음은 겹치지 않는다', () {
      expect(
          _bulk([
            _on('20:00', enabled: false),
            _on('20:00', d: _led),
            _row(ScheduleAction.fanToggle, '20:00'),
          ], _t(19, 50), _h, d: _fan),
          isEmpty);
      expect(_bulk([], _t(19, 50), _h), isEmpty);
    });

    test('요일이 비었으면 실행되지 않는 예약이다', () {
      expect(_bulk([_on('20:00', days: [])], _t(19, 50), _h), isEmpty);
    });

    test('못 읽은 기기', () {
      expect(_bulk(null, _t(19, 50), _h), [_n(OverlapKind.unread)]);
      expect(_bulk(null, _t(19, 50), null), [_n(OverlapKind.unread)]);
    });
  });

  group('자정과 주말', () {
    test('자정을 넘겨 시작하는 예약', () {
      expect(_bulk([_on('00:30'), _off('06:00')], _t(23, 50), _h * 2),
          [_n(OverlapKind.resumes, _t(0, 30, 29))]);
    });

    test('자정 직전 예약을 자정 뒤에 본다', () {
      final rows = [_on('23:55', next: _t(23, 55, 27)), _off('06:00')];
      expect(_bulk(rows, _t(0, 2), _h),
          [_n(OverlapKind.takesOver, _t(23, 55, 27), _t(6))]);
    });

    test('일요일 밤 22시~월요일 06시 안에서 월요일 새벽에 켠다', () {
      final rows = [_on('22:00', days: [7]), _off('06:00', days: [1])];
      expect(_bulk(rows, _t(1), _h), [_n(OverlapKind.inside, _t(22, 0, 27))]);
      expect(_bulk(rows, _t(5, 30), _h), [_n(OverlapKind.offSkipped, _t(6))]);
      // 화요일 새벽은 예약 밖이다.
      expect(_bulk(rows, _t(1, 0, 29), _h), isEmpty);
    });

    test('일요일 밤에 켜면 월요일 새벽 예약과 겹친다', () {
      final rows = [_on('00:30', days: [1]), _off('06:00', days: [1])];
      expect(_bulk(rows, _t(23, 50, 27), _h),
          [_n(OverlapKind.resumes, _t(0, 30))]);
      expect(_bulk(rows, _t(23, 50), _h), isEmpty);
    });
  });

  group("'계속'으로 켤 때", () {
    test('endsBySchedule — 가장 이른 끄기에 꺼진다', () {
      expect(_bulk([...night, _off('23:00')], _t(19, 50), null),
          [_n(OverlapKind.endsBySchedule, null, _t(23))]);
      expect(_bulk(night, _t(19, 50), null),
          [_n(OverlapKind.endsBySchedule, null, _t(8, 0, 29))]);
    });

    test('일주일 뒤 같은 요일의 끄기까지 본다', () {
      expect(_bulk([_off('19:00', days: [1])], _t(19, 50), null),
          [_n(OverlapKind.endsBySchedule, null, DateTime(2027, 1, 4, 19))]);
    });

    test('끄기가 없으면 말할 것이 없다', () {
      expect(_bulk([_on('20:00', next: _t(20))], _t(20, 1), null), isEmpty);
    });

    test('시간이 실린 옛 켜기로는 꺼진다고 하지 않는다', () {
      expect(_bulk([_on('20:00', ms: 3600000)], _t(19, 50), null), isEmpty);
    });

    test('실행 전인 끄기는 곧 실행되어 꺼진다', () {
      final off = _off('20:00', next: _t(20));
      expect(_bulk([_on('08:00'), off], _t(20, 0, 28, 10), null),
          [_n(OverlapKind.endsBySchedule, null, _t(20))]);
      // 같은 시각의 켜기는 끄기 다음에 실행된다.
      expect(
          _bulk([_on('20:00', next: _t(20)), off, _off('23:00')],
              _t(20, 0, 28, 10), null),
          [_n(OverlapKind.endsBySchedule, null, _t(23))]);
    });
  });

  // 서버 tests/test_bulk_resume.py: 예약 20:00~08:00, 19:50부터 일괄 1시간.
  // '서버가 이어 간다'와 resumes가 같은 답이어야 한다.
  group('서버 test_bulk_resume와 대조', () {
    bool resumes(List<Schedule> rows,
            {ScheduleDevice d = _mat,
            DateTime? now,
            Duration time = _h,
            DateTime? spanStart}) =>
        _bulk(rows, now ?? _t(19, 50), time, d: d, spanStart: spanStart)
            .any((n) => n.kind == OverlapKind.resumes);

    test('test_resumes_once_when_timer_ends', () {
      for (final d in [_fan, _mat, _led]) {
        expect(resumes([_on('20:00', d: d), _off('08:00', d: d)], d: d), isTrue,
            reason: d.name);
      }
    });

    test('test_schedule_already_over', () {
      expect(resumes([_on('20:00'), _off('20:30')]), isFalse);
    });

    test('test_schedule_turned_off_during_timer', () {
      expect(resumes([_on('20:00', enabled: false), _off('08:00', enabled: false)]),
          isFalse);
      expect(resumes([]), isFalse);
    });

    test('test_timed_schedule_is_ignored', () {
      expect(resumes([_on('20:00', ms: 3600000), _off('08:00')]), isFalse);
    });

    test('test_adjacent_schedules_on_wins — 조회 순서와 상관없다', () {
      for (final rows in [
        [_off('20:00'), ...night],
        [...night, _off('20:00')],
      ]) {
        expect(resumes(rows), isTrue);
      }
    });

    // 20:30에 남은 30분을 다시 걸었다.
    List<Schedule> led({DateTime? ran}) =>
        [_on('20:00', d: _led, ran: ran), _off('08:00', d: _led)];

    test('test_brightness_change_keeps_window — 이어 보낸 LED는 한 구간이다', () {
      expect(
          _bulk(led(ran: _t(20, 0, 28, 20)), _t(20, 30), _h,
              d: _led, spanStart: _t(19, 50)),
          [_n(OverlapKind.resumes, _t(20))]);
    });

    test('구간이 끊기는 환기팬은 앞서 건너뛴 예약을 잃는다', () {
      expect(
          _bulk([_on('20:00', d: _fan, ran: _t(20)), _off('08:00', d: _fan)],
              _t(20, 30), _h, d: _fan),
          [_n(OverlapKind.inside, _t(20))]);
    });

    test('구간 시작보다 이른 켜기는 이어 가지 않는다', () {
      expect(
          resumes(led(ran: _t(20)),
              d: _led, now: _t(20, 30), spanStart: _t(20, 10)),
          isFalse);
    });

    test('test_schedule_not_skipped_is_not_resumed — 타이머 도중에 만든 예약', () {
      for (final ran in [null, _t(20, 0, 27)]) {
        expect(
            resumes(led(ran: ran),
                d: _led, now: _t(20, 30), spanStart: _t(19, 50)),
            isFalse);
      }
    });
  });

  group('예약을 저장할 때', () {
    SchedulePair span(String on, String off) => SchedulePair(
        on: _row(_fan.onAction, on, pairId: 'p'),
        off: _row(_fan.offAction!, off, pairId: 'p'));
    OverlapNotice? save(Object added, {List<Object> others = const []}) =>
        saveOverlap('d', [...others, added], added, _t(20, 50),
            now: _t(19, 50));

    test('끝난 뒤에도 시간이 남으면 이어진다', () {
      expect(save(span('20:00', '08:00')),
          _n(OverlapKind.resumes, _t(20), _t(20, 50)));
    });

    test('그 전에 지나가면 이번에는 실행되지 않는다', () {
      expect(save(span('20:00', '20:30')),
          _n(OverlapKind.skipped, _t(20), _t(20, 50)));
      expect(save(span('20:00', '20:50')),
          _n(OverlapKind.skipped, _t(20), _t(20, 50)));
    });

    test('다른 예약의 끄기가 사이에 있으면 실행되지 않는다', () {
      expect(
          save(span('20:00', '08:00'),
              others: [_off('20:30', d: _fan), _on('20:40', d: _led)]),
          _n(OverlapKind.skipped, _t(20), _t(20, 50)));
    });

    test('시간이 실린 켜기는 이어 가지 않는다', () {
      final on = _on('20:00', ms: 3600000);
      expect(saveOverlap('d', [on], on, _t(20, 50), now: _t(19, 50)),
          _n(OverlapKind.skipped, _t(20), _t(20, 50)));
    });

    test('켜기가 구간 밖이거나 끄기뿐이거나 분무면 말할 것이 없다', () {
      expect(save(span('20:50', '22:00')), isNull);
      expect(save(span('19:50', '22:00')), isNull);
      expect(save(_off('20:00', d: _fan)), isNull);
      expect(save(_row(ScheduleAction.mist, '20:00', ms: 3000)), isNull);
    });
  });
}
