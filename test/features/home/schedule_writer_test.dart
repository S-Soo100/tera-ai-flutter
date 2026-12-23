// 기기 하나의 예약 쓰기 — 짝(켜기·끄기)이 반쪽으로 남지 않는지 본다.
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/data/schedule_repository.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/presentation/schedule_writer.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_editor_sheet.dart';

import 'schedule_server.dart';

const _guard =
    ScheduleGuard(type: GuardType.humidityAbove, value: 70, enabled: true);

void main() {
  late ScheduleServer server;
  late ScheduleWriter writer;

  setUp(() {
    server = ScheduleServer();
    writer = ScheduleWriter(server);
  });

  group('create', () {
    test('구간은 같은 pair_id의 켜기·끄기 두 건이고 밝기·조건은 켜기에만', () async {
      final made = await writer.create(
          'a',
          spanDraft('22:00', '04:00',
              device: 'led',
              days: [7],
              payload: {'brightness': 60},
              guard: _guard));
      expect(server.log, ['POST a led_on', 'POST a led_off']);
      final [on, off] = server.bodies;
      expect(on['pair_id'], isNotNull);
      expect(off['pair_id'], on['pair_id']);
      expect(on['payload'], {'brightness': 60});
      expect(on['guard'], _guard.toJson());
      expect(off.keys, isNot(contains('payload')));
      expect(off.keys, isNot(contains('guard')));
      expect([
        on['days_of_week'],
        off['days_of_week']
      ], [
        [7],
        [1]
      ]);
      expect(made.map((s) => s.action),
          [ScheduleAction.ledOn, ScheduleAction.ledOff]);
    });

    test('시점 예약은 한 건이고 pair_id가 없다', () async {
      await writer.create('a', mistDraft('10:00', 5000));
      expect(server.bodies.single['payload'], {'duration_ms': 5000});
      expect(server.bodies.single.keys, isNot(contains('pair_id')));
    });

    test('끄기 생성이 실패하면 켜기를 지우고 던진다', () async {
      server.failWhen = (c) => c == 'POST a fan_off';
      await expectLater(writer.create('a', spanDraft('10:00', '14:00')),
          throwsA(isA<ScheduleException>()));
      expect(server.log, ['POST a fan_on', 'POST a fan_off', 'DELETE n1']);
      expect(server.rows['a'], isEmpty);
    });

    test('지우기까지 실패하면 그 사실을 담아 던진다', () async {
      server.failWhen = (c) => c == 'POST a fan_off' || c == 'DELETE n1';
      await expectLater(
          writer.create('a', spanDraft('10:00', '14:00')),
          throwsA(isA<ScheduleException>()
              .having((e) => e.detail, 'detail', contains('롤백 실패'))));
    });
  });

  group('updateRow', () {
    test('구간은 두 행의 시각을 바꾸고 끄기 요일은 다시 민다', () async {
      final row = server.addSpan('a', '10:00', '14:00');
      await writer.updateRow(row, spanDraft('22:00', '04:00', days: [7]));
      expect(server.patchLog, [
        [
          'a-on',
          {
            'kind': 'weekly',
            'time_of_day': '22:00',
            'days_of_week': [7]
          }
        ],
        [
          'a-off',
          {
            'kind': 'weekly',
            'time_of_day': '04:00',
            'days_of_week': [1]
          }
        ],
      ]);
    });

    test('끄기 수정이 실패하면 켜기의 시각·밝기·조건을 모두 되돌린다', () async {
      final row = server.addSpan('a', '10:00', '14:00',
          device: 'led', payload: {'brightness': 30}, guard: _guard);
      server.failWhen = (c) => c.startsWith('PATCH a-off');
      await expectLater(
          writer.updateRow(
              row,
              spanDraft('11:00', '15:00',
                  device: 'led', payload: {'brightness': 90})),
          throwsA(isA<ScheduleException>()));
      final on = server.rows['a']!.first;
      expect([
        on.hhmm,
        on.payload,
        on.guard?.value
      ], [
        '10:00',
        {'brightness': 30},
        70
      ]);
    });

    test('밝기를 보낸 적이 없으면 되돌릴 때도 보내지 않는다', () async {
      final row = server.addSpan('a', '10:00', '14:00');
      server.failWhen = (c) => c.startsWith('PATCH a-off');
      await expectLater(writer.updateRow(row, spanDraft('11:00', '15:00')),
          throwsA(isA<ScheduleException>()));
      expect(server.patches.last.$2.keys, isNot(contains('payload')));
    });

    test('짝을 시점으로(또는 그 반대로) 바꿀 수는 없다', () async {
      final row = server.addSpan('a', '10:00', '14:00');
      await expectLater(
          writer.updateRow(row, mistDraft('10:00', 3000)), throwsArgumentError);
      expect(server.log, isEmpty);
    });
  });

  group('setDays', () {
    test('요일과 반복 종류만 보낸다', () async {
      final row = server.addSpan('a', '22:00', '04:00');
      await writer.setDays(row, const [1, 2, 3, 4, 5, 6]);
      expect(server.patchLog, [
        [
          'a-on',
          {
            'kind': 'weekly',
            'days_of_week': [1, 2, 3, 4, 5, 6]
          }
        ],
        [
          'a-off',
          {
            'kind': 'weekly',
            'days_of_week': [2, 3, 4, 5, 6, 7]
          }
        ],
      ]);
    });

    test('시점 예약은 한 행만', () async {
      final row = server.addMist('a', '10:00');
      await writer.setDays(row, const [2]);
      expect(server.patchLog, [
        [
          'a-mist',
          {
            'kind': 'weekly',
            'days_of_week': [2]
          }
        ]
      ]);
    });

    test('끄기가 실패하면 켜기 요일을 되돌린다 — 매일은 매일로', () async {
      final row = server.addSpan('a', '10:00', '14:00');
      server.failWhen = (c) => c.startsWith('PATCH a-off');
      await expectLater(
          writer.setDays(row, const [2]), throwsA(isA<ScheduleException>()));
      expect(server.patchLog.last, [
        'a-on',
        {'kind': 'daily', 'days_of_week': null}
      ]);
    });
  });

  group('setEnabled·remove', () {
    test('짝은 켜기 → 끄기 순서로 함께 바꾼다', () async {
      final row = server.addSpan('a', '10:00', '14:00');
      await writer.setEnabled(row, false);
      expect(server.patchLog, [
        [
          'a-on',
          {'enabled': false}
        ],
        [
          'a-off',
          {'enabled': false}
        ],
      ]);
    });

    test('끄기 행이 실패하면 켜기 행을 되돌린다', () async {
      final row = server.addSpan('a', '10:00', '14:00');
      server.failWhen = (c) => c.startsWith('PATCH a-off');
      await expectLater(
          writer.setEnabled(row, false), throwsA(isA<ScheduleException>()));
      expect(server.rows['a']!.map((s) => s.enabled), [true, true]);
    });

    test('되돌리기까지 실패하면 그 사실을 담아 던진다', () async {
      final row = server.addSpan('a', '10:00', '14:00');
      var n = 0;
      server.failWhen = (c) => c.startsWith('PATCH') && ++n > 1;
      await expectLater(
          writer.setEnabled(row, false),
          throwsA(isA<ScheduleException>()
              .having((e) => e.detail, 'detail', contains('복구 실패'))));
    });

    test('짝은 한 건만 지운다(서버가 짝을 지운다)', () async {
      final row = server.addSpan('a', '10:00', '14:00');
      await writer.remove(row);
      expect(server.log, ['DELETE a-on']);
      expect(server.rows['a'], isEmpty);
    });
  });

  test('PATCH가 끝날 때마다 알린다 — 되돌린 것까지', () async {
    final seen = <String>[];
    writer = ScheduleWriter(server,
        onPatched: (s) => seen.add('${s.id}:${s.enabled}'));
    final row = server.addSpan('a', '10:00', '14:00');
    await writer.setEnabled(row, false);
    expect(seen, ['a-on:false', 'a-off:false']);
  });

  test('scheduleDraftOf는 예약을 같은 내용의 초안으로 옮긴다', () {
    final span = server.addSpan('a', '22:00', '04:00',
        device: 'led', days: [7], payload: {'brightness': 30}, guard: _guard);
    final d = scheduleDraftOf(span);
    expect(
        [d.action, d.offAction], [ScheduleAction.ledOn, ScheduleAction.ledOff]);
    expect([d.hour, d.endHour, d.kind], [22, 4, ScheduleKind.weekly]);
    expect([
      d.daysOfWeek,
      d.payload,
      d.guard?.value
    ], [
      [7],
      {'brightness': 30},
      70
    ]);
    final ScheduleDraft point = scheduleDraftOf(server.addMist('a', '10:00'));
    expect(point.isSpan, isFalse);
  });
}
