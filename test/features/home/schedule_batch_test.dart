import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_batch.dart';

import 'schedule_fixtures.dart';

/// 환기팬 구간 한 쌍. 기기마다 pair_id가 다르다(서버 요청 S1).
List<Schedule> _span(
  String device, {
  String? batchId = 'b1',
  int start = 10,
  int end = 14,
  bool enabled = true,
  bool? offEnabled,
  ScheduleKind kind = ScheduleKind.daily,
  List<int> days = const [],
  String tag = '',
}) =>
    [
      fixtureSchedule(
              id: '$device$tag-on',
              action: ScheduleAction.fanOn,
              hour: start,
              kind: kind,
              days: days,
              enabled: enabled,
              pairId: 'pair-$device$tag')
          .copyWith(batchId: batchId),
      fixtureSchedule(
              id: '$device$tag-off',
              action: ScheduleAction.fanOff,
              hour: end,
              kind: kind,
              days: days,
              enabled: offEnabled ?? enabled,
              pairId: 'pair-$device$tag')
          .copyWith(batchId: batchId),
    ];

Schedule _single(
  String id,
  ScheduleAction action, {
  String? batchId = 'b1',
  int hour = 9,
  int? durationMs,
}) =>
    fixtureSchedule(
      id: id,
      action: action,
      hour: hour,
      kind: ScheduleKind.daily,
      days: const [],
      payload: durationMs == null ? null : {'duration_ms': durationMs},
    ).copyWith(batchId: batchId);

void main() {
  group('Schedule.batchId', () {
    test('batch_id를 읽고 copyWith가 지킨다', () {
      final s = Schedule.fromJson(const {
        'id': 's',
        'device_id': 'd',
        'action': 'fan_on',
        'kind': 'daily',
        'time_of_day': '08:00:00',
        'batch_id': 'b1',
      });
      expect(s.batchId, 'b1');
      expect(s.copyWith(enabled: false).batchId, 'b1');
      expect(s.copyWith(batchId: 'b2').batchId, 'b2');
    });

    test('batch_id가 없으면 null', () {
      expect(Schedule.fromJson(const {'id': 's', 'action': 'fan_on'}).batchId,
          isNull);
    });

    test('createBody는 있을 때만 batch_id를 싣는다', () {
      Map<String, dynamic> body(String? batchId) => Schedule.createBody(
          action: ScheduleAction.fanOn,
          kind: ScheduleKind.daily,
          hour: 8,
          minute: 0,
          daysOfWeek: const [],
          batchId: batchId);
      expect(body('b1')['batch_id'], 'b1');
      expect(body(null).containsKey('batch_id'), isFalse);
    });
  });

  group('groupSchedules', () {
    test('같은 batch_id의 세 기기 구간은 한 줄이다', () {
      final rows =
          groupSchedules({'A': _span('A'), 'B': _span('B'), 'C': _span('C')});
      expect(rows, hasLength(1));
      final row = rows.single;
      expect(row.batchId, 'b1');
      expect(row.byDevice.keys, ['A', 'B', 'C']);
      expect(row.byDevice.values, everyElement(isA<SchedulePair>()));
      expect(row.isBatch, isTrue);
      expect(row.enabled, isTrue);
      expect(row.isMixed, isFalse);
      expect(row.representative, same(row.byDevice['A']));
    });

    test('같은 batch_id가 1대뿐이면 일괄이 아니다', () {
      final row = groupSchedules({'A': _span('A'), 'B': const []}).single;
      expect(row.isBatch, isFalse);
      expect(row.byDevice.keys, ['A']);
    });

    test('B만 꺼지면 켜짐이고 섞임이다', () {
      final row =
          groupSchedules({'A': _span('A'), 'B': _span('B', enabled: false)})
              .single;
      expect(row.enabled, isTrue);
      expect(row.isMixed, isTrue);
    });

    test('모두 꺼지면 꺼짐이고 섞임이 아니다', () {
      final row = groupSchedules({
        'A': _span('A', enabled: false),
        'B': _span('B', enabled: false),
      }).single;
      expect(row.enabled, isFalse);
      expect(row.isMixed, isFalse);
    });

    test('짝의 on/off가 어긋난 기기가 있으면 섞임이다', () {
      final both = groupSchedules({
        'A': _span('A', offEnabled: false),
        'B': _span('B', offEnabled: false),
      }).single;
      expect(both.enabled, isTrue);
      expect(both.isMixed, isTrue);
      final alone = groupSchedules({'A': _span('A', offEnabled: false)}).single;
      expect(alone.isMixed, isTrue);
    });

    test('batch_id가 없으면 같은 시각이라도 기기마다 한 줄이다', () {
      final rows = groupSchedules(
          {'A': _span('A', batchId: null), 'B': _span('B', batchId: null)});
      expect(rows, hasLength(2));
      expect(rows.map((r) => r.byDevice.keys.single), ['A', 'B']);
      expect(rows.every((r) => !r.isBatch && r.batchId == null), isTrue);
    });

    test('같은 batch_id라도 종료 시각이 다르면 다른 줄이다', () {
      final rows = groupSchedules(
          {'A': _span('A'), 'B': _span('B'), 'C': _span('C', end: 16)});
      expect(rows.map((r) => r.byDevice.keys.toList()), [
        ['A', 'B'],
        ['C'],
      ]);
      expect(rows.map((r) => r.isBatch), [true, false]);
    });

    test('같은 batch_id라도 시작 시각이나 요일이 다르면 다른 줄이다', () {
      expect(groupSchedules({'A': _span('A'), 'B': _span('B', start: 11)}),
          hasLength(2));
      expect(
          groupSchedules({
            'A': _span('A', kind: ScheduleKind.weekly, days: [1, 2]),
            'B': _span('B', kind: ScheduleKind.weekly, days: [1, 3]),
          }),
          hasLength(2));
    });

    test('매일과 월~일 주간은 같은 요일이다', () {
      expect(
          groupSchedules({
            'A': _span('A'),
            'B': _span('B',
                kind: ScheduleKind.weekly, days: [1, 2, 3, 4, 5, 6, 7]),
          }),
          hasLength(1));
    });

    test('온열 매트 단건은 길이까지 같아야 한 줄이다', () {
      Schedule mat(String id, int hours) =>
          _single(id, ScheduleAction.fan2On, durationMs: hours * 3600000);
      expect(
          groupSchedules({
            'A': [mat('a', 6)],
            'B': [mat('b', 6)],
          }),
          hasLength(1));
      expect(
          groupSchedules({
            'A': [mat('a', 6)],
            'B': [mat('b', 8)],
          }),
          hasLength(2));
    });

    test('분무는 분사 시간까지 같아야 한 줄이다', () {
      Schedule mist(String id, int ms) =>
          _single(id, ScheduleAction.mist, durationMs: ms);
      expect(
          groupSchedules({
            'A': [mist('a', 3000)],
            'B': [mist('b', 3000)],
          }),
          hasLength(1));
      expect(
          groupSchedules({
            'A': [mist('a', 3000)],
            'B': [mist('b', 5000)],
          }),
          hasLength(2));
    });

    test('LED 밝기나 스마트 조건이 다르면 다른 줄이다', () {
      Schedule row(String id, {int? brightness, double? limit}) =>
          Schedule.fromJson({
            'id': id,
            'action': 'led_on',
            'kind': 'daily',
            'time_of_day': '09:00:00',
            'batch_id': 'b1',
            if (brightness != null) 'payload': {'brightness': brightness},
            if (limit != null)
              'guard': {
                'type': GuardType.humidityAbove.wire,
                'value': limit,
                'enabled': true,
              },
          });
      int lines(Schedule a, Schedule b) => groupSchedules({
            'A': [a],
            'B': [b],
          }).length;
      expect(lines(row('a', brightness: 50), row('b', brightness: 50)), 1);
      expect(lines(row('a', brightness: 50), row('b', brightness: 80)), 2);
      expect(lines(row('a', limit: 70), row('b', limit: 70)), 1);
      expect(lines(row('a', limit: 70), row('b', limit: 80)), 2);
      expect(lines(row('a', limit: 70), row('b')), 2);
    });

    test('기능이 다르거나 켜기·끄기 낱개가 섞이면 묶지 않는다', () {
      expect(
          groupSchedules({
            'A': [_single('a', ScheduleAction.fanOn)],
            'B': [_single('b', ScheduleAction.ledOn)],
            'C': [_single('c', ScheduleAction.fanOff)],
          }),
          hasLength(3));
    });

    test('모르는 동작은 묶지 않고 낱개로 남긴다', () {
      expect(
          groupSchedules({
            'A': [_single('a', ScheduleAction.unknown)],
            'B': [_single('b', ScheduleAction.unknown)],
          }),
          hasLength(2));
    });

    test('한 기기에 같은 묶음의 같은 예약이 두 번 있어도 잃지 않는다', () {
      final rows = groupSchedules({
        'A': [..._span('A'), ..._span('A', tag: '2')],
        'B': _span('B'),
      });
      expect(rows.map((r) => r.byDevice.keys.toList()), [
        ['A', 'B'],
        ['A'],
      ]);
    });

    test('시작 시각순이고 같은 시각은 들어온 순서를 지킨다', () {
      final rows = groupSchedules({
        'A': [
          ..._span('A', batchId: null, start: 20, end: 22),
          _single('a8', ScheduleAction.mist, batchId: null, hour: 8),
        ],
        'B': [
          _single('b8', ScheduleAction.mist, batchId: null, hour: 8),
          _single('b7', ScheduleAction.ledOn, batchId: null, hour: 7),
        ],
      });
      String idOf(Object row) =>
          row is SchedulePair ? row.on.id : (row as Schedule).id;
      expect(
          rows.map((r) => idOf(r.representative)), ['b7', 'a8', 'b8', 'A-on']);
    });

    test('예약이 없으면 빈 목록', () {
      expect(groupSchedules(const {}), isEmpty);
      expect(groupSchedules(const {'A': []}), isEmpty);
    });
  });
}
