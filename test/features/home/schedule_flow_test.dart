// 예약 저장·켜고 끄기·삭제의 화면 흐름 — 무엇을 묻고, 물음에 아니라고 하면
// 아무것도 나가지 않고, 결과를 어떤 순서로 알리는가. 쓰는 규칙 자체는
// schedule_actions_test가 본다.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_batch.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/all_schedules_provider.dart';
import 'package:vivanaut/features/home/presentation/schedule_flow.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_editor_sheet.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';

import 'control/schedule_sheet_fixtures.dart';

const _saveTitle = '예약을 저장할까요?';
const _onTitle = '예약을 켤까요?';
const _offlineTitle = '연결돼 있지 않아 지금은 기기를 끌 수 없어요. 예약만 중지할까요?';
const _busyAll = [kBusy, kBusy, kBusy, kBusy, kBusy, kBusy];

typedef _Call = Future<bool> Function(BuildContext context);

/// 화면처럼 목록을 구독한 채 [call]을 부른다. 반환값은 [result].
class _Run {
  _Run(this.w);
  final ScheduleWorld w;
  bool? result;

  Future<void> start(WidgetTester tester, _Call call) async {
    await pumpHost(tester, w, (context, _) async {
      result = await call(context);
    });
    w.container.listen(allSchedulesProvider, (_, __) {});
    await tester.pump(const Duration(milliseconds: 100));
    w.server.log.clear();
    await tester.tap(find.text('open'));
    await waitWrites(tester, 1);
  }
}

ScheduleGroupRow _row(ScheduleWorld w, String headId, [List<String>? of]) =>
    groupSchedules({
      for (final id in of ?? w.bulk.ids) id: w.server.rows[id] ?? const []
    }).firstWhere(
        (r) => r.byDevice.values.any((e) => scheduleHead(e).id == headId));

_Call _save(ScheduleDraft draft, List<String> ids,
        {ScheduleGroupRow? editing, bool announceSingle = false}) =>
    (context) => saveScheduleFlow(context,
        draft: draft,
        deviceIds: ids,
        names: kNames,
        editing: editing,
        announceSingle: announceSingle);
_Call _toggle(ScheduleGroupRow row, bool on) => (context) =>
    toggleScheduleFlow(context, row: row, enabled: on, names: kNames);
_Call _remove(List<ScheduleGroupRow> rows) =>
    (context) => removeScheduleFlow(context, rows: rows, names: kNames);

void main() {
  setUpAll(loadKo);

  group('저장', () {
    scheduleTest('물을 것이 없으면 바로 저장하고 조용하다', (tester) async {
      final run = _Run(ScheduleWorld());
      await run.start(tester, _save(spanDraft('10:00', '11:00'), ['a']));
      expect(run.result, isTrue);
      expect(run.w.log, ['POST a fan_on', 'POST a fan_off']);
      expect(feedbackText(tester), isNull);
    });

    for (final (what, days, effect) in [
      ('일부 요일', [1], '기존 예약은 겹치는 요일을 제외하고 유지되며'),
      ('모든 요일', null, '기존 예약은 모든 요일이 겹쳐 삭제되며'),
    ]) {
      scheduleTest('겹침 — $what이면 그 결과를 말하고 겹치는 기기를 모두 댄다', (tester) async {
        final w = ScheduleWorld();
        w.server
          ..addSpan('a', '10:00', '14:00')
          ..addSpan('c', '10:00', '14:00');
        final run = _Run(w);
        await run.start(tester,
            _save(spanDraft('12:00', '13:00', days: days), ['a', 'b', 'c']));
        expect(find.text(_saveTitle), findsOneWidget);
        expect(modalDetail(tester), startsWith("'크랑이 사육장', '거실'에 이미 등록된"));
        expect(modalDetail(tester), contains(effect));
        expect(find.text('예약 저장'), findsOneWidget);
        expect(w.log, isEmpty);
        await tester.tap(modalConfirm);
        await waitWrites(tester, 1);
        expect(run.result, isTrue);
        expect(w.log.where((c) => c.startsWith('POST')), hasLength(6));
      });
    }

    scheduleTest('다른 폰에서 지운 예약을 똑같이 다시 만들면 정말 만든다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('a', '12:00', '14:00');
      final run = _Run(w);
      await run.start(tester, (context) {
        w.server.rows['a']!.clear(); // 화면이 목록을 읽은 뒤 다른 폰이 지웠다.
        return _save(spanDraft('12:00', '14:00'), ['a'])(context);
      });
      expect(run.result, isTrue);
      expect(w.log, ['POST a fan_on', 'POST a fan_off']);
      expect(w.server.rows['a'], hasLength(2));
    });

    scheduleTest('다른 폰에서 만든 예약과 겹치면 묻는다', (tester) async {
      final w = ScheduleWorld();
      await _Run(w).start(tester, (context) {
        w.server.addSpan('a', '10:00', '14:00');
        return _save(spanDraft('12:00', '13:00'), ['a'])(context);
      });
      expect(find.text(_saveTitle), findsOneWidget);
      expect(w.log, isEmpty);
    });

    scheduleTest('겹침 — 줄어드는 것과 사라지는 것이 섞이면 둘 다 말한다', (tester) async {
      final w = ScheduleWorld();
      w.server
        ..addSpan('a', '10:00', '14:00')
        ..addSpan('b', '10:00', '14:00', days: [1]);
      await _Run(w).start(tester,
          _save(spanDraft('12:00', '13:00', days: [1]), const ['a', 'b']));
      expect(modalDetail(tester), contains('겹치는 요일이 빠지고, 모든 요일이 겹치면 삭제됩니다'));
    });

    for (final how in ['취소', '창 밖', '뒤로가기']) {
      scheduleTest('겹침 창 — $how이면 아무것도 보내지 않는다', (tester) async {
        final w = ScheduleWorld()..server.addSpan('a', '10:00', '14:00');
        final run = _Run(w);
        await run.start(tester, _save(spanDraft('12:00', '13:00'), ['a']));
        switch (how) {
          case '취소':
            await tester.tap(modalCancel);
          case '창 밖':
            await tester.tapAt(const Offset(5, 100));
          default:
            await tester.binding.handlePopRoute();
        }
        await waitWrites(tester, 1);
        expect(find.text(_saveTitle), findsNothing);
        expect(run.result, isFalse);
        expect(w.log, isEmpty);
        expect(feedbackText(tester), isNull);
      });
    }

    scheduleTest('목록을 못 읽은 기기가 있으면 묻지 않고 저장도 안 하고 다시 읽는다', (tester) async {
      final w = ScheduleWorld()
        ..server.addSpan('a', '10:00', '14:00')
        ..server.unreadable.add('b');
      final run = _Run(w);
      await run.start(tester, _save(spanDraft('12:00', '13:00'), ['a', 'b']));
      expect(find.text(_saveTitle), findsNothing);
      expect(run.result, isFalse);
      expect(w.log, isEmpty);
      expect(feedbackText(tester), "'레오파드 사육장' 예약을 불러오지 못했어요");
      expect(w.server.reads.where((id) => id == 'b'), hasLength(2));
    });

    scheduleTest('꺼야 하는 기기가 끊겼으면 묻고, 거절하면 전체를 그만둔다', (tester) async {
      final w = ScheduleWorld();
      w.server
        ..addSpan('a', '10:00', '14:00')
        ..addSpan('b', '10:00', '14:00');
      w
        ..running('b', 'b-on')
        ..bulk.link['b'] = ModuleLink.offline;
      final run = _Run(w);
      await run.start(tester, _save(spanDraft('13:00', '15:00'), ['a', 'b']));
      await tester.tap(modalConfirm);
      await waitWrites(tester, 1);
      expect(find.text(_offlineTitle), findsOneWidget);
      // 여러 대 중 하나라 누구인지 댄다.
      expect(modalDetail(tester), "'레오파드 사육장'");
      await tester.tap(modalCancel);
      await waitWrites(tester, 1);
      expect(run.result, isFalse);
      expect(w.log, isEmpty);
    });

    scheduleTest('예약만 중지하기로 하면 끄기 명령 없이 저장한다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('b', '10:00', '14:00');
      w
        ..running('b', 'b-on')
        ..bulk.link['b'] = ModuleLink.offline;
      final run = _Run(w);
      await run.start(tester, _save(spanDraft('13:00', '15:00'), ['b']));
      await tester.tap(modalConfirm);
      await waitWrites(tester, 1);
      expect(find.byKey(const Key('viva_modal_detail')), findsNothing,
          reason: '한 대뿐이면 이름을 덧붙이지 않는다');
      await tester.tap(find.text('예약만 중지'));
      await waitWrites(tester, 1);
      expect(run.result, isTrue);
      expect(w.log, ['POST b fan_on', 'POST b fan_off', 'DELETE b-on']);
    });

    scheduleTest('일부만 실패하면 이름을 밝히고 된 것으로 친다', (tester) async {
      final w = ScheduleWorld()
        ..server.failWhen = (c) => c.startsWith('POST b');
      final run = _Run(w);
      await run.start(
          tester, _save(spanDraft('10:00', '11:00'), ['a', 'b', 'c']));
      expect(run.result, isTrue);
      expect(feedbackText(tester), "'레오파드 사육장' 예약을 저장하지 못했어요");
    });

    scheduleTest('모두 실패하면 되지 않은 것이다', (tester) async {
      final w = ScheduleWorld()..server.failWhen = (_) => true;
      final run = _Run(w);
      await run.start(tester, _save(spanDraft('10:00', '11:00'), ['c', 'a']));
      expect(run.result, isFalse);
      // 이름은 홈 순서다.
      expect(feedbackText(tester), "'크랑이 사육장', '거실' 예약을 저장하지 못했어요");
    });

    scheduleTest('여러 종류가 섞이면 위험한 것부터 한 안내에 잇는다', (tester) async {
      final w = ScheduleWorld();
      final row = w.server;
      for (final id in ['a', 'b', 'c']) {
        row.addSpan(id, '10:00', '14:00');
      }
      // a: 끄지 못한다. b: 껐지만 지우지 못한다. c: 고치지 못한다.
      w
        ..running('a', 'a-on')
        ..running('b', 'b-on')
        ..bulk.script['a'] = [..._busyAll]
        ..server.failWhen = (c) => c == 'DELETE b-on' || c == 'DELETE c-on';
      final run = _Run(w);
      await run.start(tester, _remove([_row(w, 'a-on')]));
      await tester.tap(modalConfirm);
      await waitFeedback(tester);
      expect(run.result, isFalse);
      expect(
          feedbackText(tester),
          "'크랑이 사육장'의 기기를 끄지 못해 예약을 그대로 뒀어요\n"
          "'레오파드 사육장'의 기기는 껐지만 예약을 바꾸지 못했어요. 다음 예약 시각에 다시 켜질 수 있어요\n"
          "'거실' 예약을 지우지 못했어요");
    });

    scheduleTest('옛 예약이 남으면 기기가 켜져 있을 수 있음을 알린다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('a', '10:00', '14:00');
      w
        ..running('a', 'a-on')
        ..bulk.script['a'] = [..._busyAll];
      final run = _Run(w);
      await run.start(tester, _save(spanDraft('13:00', '15:00'), ['a']));
      await tester.tap(modalConfirm);
      await waitFeedback(tester);
      expect(run.result, isTrue);
      expect(w.log, isNot(contains('DELETE a-on')));
      expect(feedbackText(tester),
          "'크랑이 사육장'의 기존 예약을 바꾸지 못했어요. 기기가 계속 켜져 있을 수 있으니 예약 목록을 확인해 주세요");
    });

    scheduleTest('고친 시각을 되돌리지도 못했으면 목록을 보라고 한다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('a', '10:00', '14:00');
      w
        ..running('a', 'a-on')
        ..bulk.script['a'] = [..._busyAll];
      var patches = 0;
      w.server.failWhen = (c) => c.startsWith('PATCH') && ++patches > 2;
      await _Run(w).start(
          tester,
          _save(spanDraft('15:00', '16:00'), ['a'],
              editing: _row(w, 'a-on', ['a'])));
      await waitFeedback(tester);
      expect(feedbackText(tester),
          "'크랑이 사육장'의 기기를 끄지 못했고 예약도 되돌리지 못했어요. 예약 목록을 확인해 주세요");
    });

    scheduleTest('뺀 사육장 것을 못 지우면 "저장하지 못했다"고 하지 않는다', (tester) async {
      final w = ScheduleWorld();
      w.server
        ..addSpan('a', '10:00', '11:00')
        ..addSpan('b', '10:00', '11:00')
        ..failWhen = (c) => c.startsWith('DELETE');
      final run = _Run(w);
      await run.start(tester,
          _save(spanDraft('10:00', '11:00'), ['a'], editing: _row(w, 'a-on')));
      expect(run.result, isTrue);
      expect(feedbackText(tester), "'레오파드 사육장' 예약을 지우지 못했어요");
    });

    scheduleTest('일괄에서 한 대만 저장하면 그 이름을 알린다', (tester) async {
      final run = _Run(ScheduleWorld());
      await run.start(tester,
          _save(spanDraft('10:00', '11:00'), ['c'], announceSingle: true));
      expect(feedbackText(tester), '거실 예약으로 저장했어요');
    });

    scheduleTest('기기 타이머로 꺼질 옛 온열 매트는 오늘 끝 시각을 알린다', (tester) async {
      final w = ScheduleWorld()
        ..server.addSingle('a', 'old', ScheduleAction.fan2On, '10:00',
            ms: const Duration(hours: 6).inMilliseconds);
      w.running('a', 'old',
          device: ScheduleDevice.cool,
          ago: const Duration(hours: 2),
          timer: const Duration(hours: 6));
      final run = _Run(w);
      await run.start(
          tester,
          _save(spanDraft('10:00', '20:00', device: 'cool'), ['a'],
              editing: _row(w, 'old')));
      expect(run.result, isTrue);
      expect(feedbackText(tester), '오늘은 16:00에 꺼지고 다음부터 새 시간으로 켜져요');
    });
  });

  group('일괄 타이머가 도는 사육장', () {
    const resumes = "'크랑이 사육장'의 일괄 제어가 12:50까지 작동 중입니다. "
        '일괄 제어가 끝나면 예약대로 이어집니다';
    const skipped = "'크랑이 사육장'의 일괄 제어가 12:50까지 작동 중입니다. "
        '오늘 12:10 예약은 실행되지 않고 다음 예약부터 실행됩니다';

    /// [ids]의 환기팬을 11:50에 1시간 켰다.
    ScheduleWorld bulkOn([List<String> ids = const ['a']]) {
      final w = ScheduleWorld();
      for (final id in ids) {
        w.bulk.timer(id, ScheduleDevice.fan, const Duration(hours: 1),
            const Duration(minutes: 50),
            run: 'r1');
      }
      return w;
    }

    for (final (what, end, text) in [
      ('끝난 뒤에도 예약 시간이 남으면 이어진다', '20:00', resumes),
      ('그 전에 지나가면 이번에는 실행되지 않는다', '12:30', skipped),
    ]) {
      scheduleTest('$what고 저장 전에 알린다', (tester) async {
        final w = bulkOn();
        final run = _Run(w);
        await run.start(tester, _save(spanDraft('12:10', end), ['a']));
        expect(find.text(_saveTitle), findsOneWidget);
        expect(modalDetail(tester), text);
        expect(w.log, isEmpty);
        await tester.tap(modalConfirm);
        await waitWrites(tester, 1);
        expect(run.result, isTrue);
        expect(w.log, ['POST a fan_on', 'POST a fan_off']);
      });
    }

    scheduleTest('취소하면 아무것도 쓰지 않는다', (tester) async {
      final w = bulkOn();
      final run = _Run(w);
      await run.start(tester, _save(spanDraft('12:10', '20:00'), ['a']));
      await tester.tap(modalCancel);
      await waitWrites(tester, 1);
      expect(run.result, isFalse);
      expect(w.log, isEmpty);
    });

    scheduleTest('기존 예약과도 겹치면 한 창에 잇는다', (tester) async {
      final w = bulkOn()..server.addSpan('a', '12:20', '14:00');
      final run = _Run(w);
      await run.start(tester, _save(spanDraft('12:10', '12:30'), ['a']));
      final lines = modalDetail(tester).split('\n');
      expect(lines, [skipped, startsWith("'크랑이 사육장'에 이미 등록된 예약과")]);
      await tester.tap(modalConfirm);
      await waitWrites(tester, 1);
      expect(modalConfirm, findsNothing, reason: '창은 한 번만 뜬다');
      expect(run.result, isTrue);
      expect(w.log, ['POST a fan_on', 'POST a fan_off', 'DELETE a-on']);
    });

    scheduleTest('겹친 예약은 요일이 빠진 뒤의 모습으로 본다', (tester) async {
      // 화요일 밤에 켠 것이 수요일 12:20에 꺼진다. 새 예약이 그 화요일을 뺀다.
      final w = bulkOn()..server.addSpan('a', '22:00', '12:20');
      await _Run(w).start(
          tester, _save(spanDraft('12:10', '20:00', days: [3]), ['a']));
      expect(modalDetail(tester).split('\n').first, resumes);
    });

    group('창을 연 채 예약 시각이 지나면', () {
      Future<void> pass(WidgetTester tester) async {
        await tester.pump(const Duration(minutes: 11));
        await tester.tap(modalConfirm);
        await waitWrites(tester, 1);
      }

      scheduleTest('이어진다고 한 예약을 실행되지 않는다고 고쳐 한 번 더 묻는다', (tester) async {
        final w = bulkOn();
        final run = _Run(w);
        await run.start(tester, _save(spanDraft('12:10', '20:00'), ['a']));
        expect(modalDetail(tester), resumes);
        await pass(tester);
        expect(find.text(_saveTitle), findsOneWidget);
        expect(modalDetail(tester), skipped);
        expect(w.log, isEmpty);
        await tester.tap(modalConfirm);
        await waitWrites(tester, 1);
        expect(modalConfirm, findsNothing);
        expect(run.result, isTrue);
        expect(w.log, ['POST a fan_on', 'POST a fan_off']);
      });

      scheduleTest('두 번째 창에서 취소해도 쓰지 않고, 겹침 본문도 함께 있다', (tester) async {
        final w = bulkOn()..server.addSpan('a', '15:00', '16:00');
        final run = _Run(w);
        await run.start(tester, _save(spanDraft('12:10', '20:00'), ['a']));
        final overlap = modalDetail(tester).split('\n').last;
        expect(overlap, contains('이미 등록된 예약과'));
        await pass(tester);
        expect(modalDetail(tester).split('\n'), [skipped, overlap]);
        await tester.tap(modalCancel);
        await waitWrites(tester, 1);
        expect(run.result, isFalse);
        expect(w.log, isEmpty);
      });

      scheduleTest('켤 때도 다시 묻는다', (tester) async {
        final w = bulkOn()
          ..server.addSpan('a', '12:10', '20:00', enabled: false);
        await _Run(w).start(tester, _toggle(_row(w, 'a-on'), true));
        await pass(tester);
        expect(find.text(_onTitle), findsOneWidget);
        expect(modalDetail(tester), skipped);
        expect(w.log, isEmpty);
      });

      scheduleTest('연결 끊김 창에서 지나도 쓰기 전에 다시 묻는다', (tester) async {
        final w = bulkOn()..server.addSpan('b', '10:00', '14:00');
        w
          ..running('b', 'b-on')
          ..bulk.link['b'] = ModuleLink.offline;
        await _Run(w).start(
            tester, _save(spanDraft('12:10', '20:00'), ['a', 'b']));
        await tester.tap(modalConfirm);
        await waitWrites(tester, 1);
        expect(find.text(_offlineTitle), findsOneWidget);
        await pass(tester);
        expect(modalDetail(tester).split('\n').first, skipped);
        expect(w.log, isEmpty);
      });

      scheduleTest('이미 실행되지 않는다고 했으면 다시 묻지 않는다', (tester) async {
        final w = bulkOn();
        final run = _Run(w);
        await run.start(tester, _save(spanDraft('12:10', '12:30'), ['a']));
        await pass(tester);
        expect(modalConfirm, findsNothing);
        expect(run.result, isTrue);
      });

      scheduleTest('일괄 제어까지 끝났으면 다시 묻지 않는다', (tester) async {
        final w = bulkOn();
        final run = _Run(w);
        await run.start(tester, _save(spanDraft('12:10', '20:00'), ['a']));
        await tester.pump(const Duration(minutes: 40));
        await pass(tester);
        expect(modalConfirm, findsNothing);
        expect(run.result, isTrue);
      });
    });

    scheduleTest('여러 사육장이면 도는 곳만 말한다', (tester) async {
      final w = bulkOn(['a', 'c']);
      await _Run(w).start(
          tester, _save(spanDraft('12:10', '20:00'), ['a', 'b', 'c']));
      expect(modalDetail(tester), startsWith("'크랑이 사육장', '거실'의 일괄 제어가"));
    });

    scheduleTest('예약을 고칠 때도 묻는다 — 옛 시각은 보지 않는다', (tester) async {
      final w = bulkOn()..server.addSpan('a', '12:30', '12:40');
      final run = _Run(w);
      await run.start(
          tester,
          _save(spanDraft('12:10', '20:00'), ['a'],
              editing: _row(w, 'a-on', ['a'])));
      expect(modalDetail(tester), resumes);
      await tester.tap(modalConfirm);
      await waitWrites(tester, 1);
      expect(run.result, isTrue);
      expect(w.log, ['PATCH a-on', 'PATCH a-off']);
    });

    scheduleTest('꺼 둔 예약을 켤 때도 묻는다', (tester) async {
      final w = bulkOn()
        ..server.addSpan('a', '12:10', '12:30', enabled: false);
      final run = _Run(w);
      await run.start(tester, _toggle(_row(w, 'a-on'), true));
      expect(find.text(_onTitle), findsOneWidget);
      expect(modalDetail(tester), skipped);
      expect(w.log, isEmpty);
      await tester.tap(find.text('예약 켜기'));
      await waitWrites(tester, 1);
      expect(run.result, isTrue);
      expect(w.log, ['PATCH a-on', 'PATCH a-off']);
    });

    Future<void> saves(WidgetTester tester, ScheduleWorld w, _Call call) async {
      final run = _Run(w);
      await run.start(tester, call);
      expect(modalConfirm, findsNothing);
      expect(run.result, isTrue);
      expect(w.log, isNotEmpty);
    }

    scheduleTest('꺼진 예약을 고치면 묻지 않는다', (tester) async {
      final w = bulkOn()
        ..server.addSpan('a', '09:00', '10:00', enabled: false);
      await saves(
          tester,
          w,
          _save(spanDraft('12:10', '20:00'), ['a'],
              editing: _row(w, 'a-on', ['a'])));
    });

    scheduleTest('분무와 다른 기능은 묻지 않는다', (tester) async {
      await saves(tester, bulkOn(), _save(mistDraft('12:10', 3000), ['a']));
      await tester.pumpWidget(const SizedBox());
      await saves(tester, bulkOn(),
          _save(spanDraft('12:10', '20:00', device: 'led'), ['a']));
    });

    scheduleTest("'계속' 일괄과 따로 건 타이머는 묻지 않는다", (tester) async {
      final w = ScheduleWorld();
      w.bulk
        ..turnedOn('a', ScheduleDevice.fan, sourceId: 'r1')
        ..timer('b', ScheduleDevice.fan, const Duration(hours: 1),
            const Duration(minutes: 50));
      await saves(tester, w, _save(spanDraft('12:10', '20:00'), ['a', 'b']));
    });

    scheduleTest('일괄 제어가 끝난 뒤 시작하면 묻지 않는다', (tester) async {
      await saves(
          tester, bulkOn(), _save(spanDraft('12:51', '20:00'), ['a']));
    });

    scheduleTest('이력을 못 읽으면 묻지 않고 저장한다', (tester) async {
      await saves(tester, bulkOn()..bulk.historyFails = true,
          _save(spanDraft('12:10', '20:00'), ['a']));
    });

    scheduleTest('이력이 오지 않아도 5초까지만 기다린다', (tester) async {
      final w = bulkOn(['a', 'b'])..bulk.historyGate = Completer<void>();
      final run = _Run(w);
      await run.start(tester, _save(spanDraft('12:10', '20:00'), ['a', 'b']));
      expect(w.log, isEmpty);
      await waitWrites(tester, 5);
      expect(modalConfirm, findsNothing);
      expect(run.result, isTrue);
    });
  });

  group('켜고 끄기', () {
    scheduleTest('겹치지 않으면 묻지 않고 켠다', (tester) async {
      final w = ScheduleWorld()
        ..server.addSpan('a', '10:00', '14:00', enabled: false);
      final run = _Run(w);
      await run.start(tester, _toggle(_row(w, 'a-on'), true));
      expect(run.result, isTrue);
      expect(w.log, ['PATCH a-on', 'PATCH a-off']);
    });

    scheduleTest('켤 때 겹치면 묻고, 취소면 0건, 켜면 겹친 요일을 뺀다', (tester) async {
      final w = ScheduleWorld();
      w.server
        ..addSpan('a', '12:00', '13:00', days: [1], enabled: false)
        ..addSpan('a', '10:00', '14:00', tag: 'live');
      final run = _Run(w);
      await run.start(tester, _toggle(_row(w, 'a-on'), true));
      expect(find.text(_onTitle), findsOneWidget);
      expect(modalDetail(tester),
          "'크랑이 사육장'에 이미 등록된 예약과 겹칩니다. 기존 예약은 겹치는 요일을 제외하고 유지되며, 이 예약을 켭니다");
      await tester.tap(modalCancel);
      await waitWrites(tester, 1);
      expect(run.result, isFalse);
      expect(w.log, isEmpty);

      await tester.tap(find.text('open'));
      await waitWrites(tester, 1);
      await tester.tap(find.text('예약 켜기'));
      await waitWrites(tester, 1);
      expect(run.result, isTrue);
      expect(w.server.patches.last.$2['days_of_week'], [2, 3, 4, 5, 6, 7]);
    });

    scheduleTest('켤 때 못 읽은 기기가 있으면 켜지 않는다', (tester) async {
      final w = ScheduleWorld()
        ..server.addSpan('a', '10:00', '14:00', enabled: false);
      final row = _row(w, 'a-on');
      w.server.unreadable.add('a');
      await _Run(w).start(tester, _toggle(row, true));
      expect(w.log, isEmpty);
      expect(feedbackText(tester), "'크랑이 사육장' 예약을 불러오지 못했어요");
    });

    scheduleTest('도는 예약은 묻지 않고 기기를 먼저 끈다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('a', '10:00', '14:00');
      w.running('a', 'a-on');
      final run = _Run(w);
      await run.start(tester, _toggle(_row(w, 'a-on'), false));
      await waitWrites(tester);
      expect(run.result, isTrue);
      expect(w.log, ['fan_off a', 'PATCH a-on', 'PATCH a-off']);
    });

    scheduleTest('끊긴 채 도는 예약은 끌 때 묻고, 거절하면 그대로다', (tester) async {
      final w = ScheduleWorld();
      w.server
        ..addSpan('a', '10:00', '14:00')
        ..addSpan('b', '10:00', '14:00');
      w
        ..running('b', 'b-on')
        ..bulk.link['b'] = ModuleLink.offline;
      final run = _Run(w);
      await run.start(tester, _toggle(_row(w, 'a-on'), false));
      expect(find.text(_offlineTitle), findsOneWidget);
      await tester.tap(modalCancel);
      await waitWrites(tester, 1);
      expect(w.log, isEmpty, reason: '연결된 사육장만 끄고 넘어가지 않는다');
      expect(run.result, isFalse);
    });

    for (final (on, text) in [(true, '켜지'), (false, '끄지')]) {
      scheduleTest('실패하면 "예약을 $text 못했다"고 한다', (tester) async {
        final w = ScheduleWorld();
        w.server
          ..addSpan('a', '15:00', '16:00', enabled: !on)
          ..failWhen = (_) => true;
        final run = _Run(w);
        await run.start(tester, _toggle(_row(w, 'a-on'), on));
        expect(run.result, isFalse);
        expect(feedbackText(tester), "'크랑이 사육장' 예약을 $text 못했어요");
      });
    }

    scheduleTest('서로 겹치는 꺼진 예약 둘을 연달아 켜면 뒤의 것은 겹침을 묻는다', (tester) async {
      final w = ScheduleWorld();
      w.server
        ..addSpan('a', '10:00', '14:00', enabled: false, tag: 'x')
        ..addSpan('a', '12:00', '13:00', enabled: false, tag: 'y')
        ..delay = const Duration(seconds: 1);
      final x = _row(w, 'x-on', ['a']), y = _row(w, 'y-on', ['a']);
      await _Run(w).start(tester, (context) {
        toggleScheduleFlow(context, row: x, enabled: true, names: kNames);
        return toggleScheduleFlow(context,
            row: y, enabled: true, names: kNames);
      });
      await waitWrites(tester, 3);
      expect(w.log, ['PATCH x-on', 'PATCH x-off']);
      expect(find.text(_onTitle), findsOneWidget);
      await tester.tap(modalCancel);
      await waitWrites(tester, 1);
      expect(w.log, hasLength(2));
    });

    scheduleTest('확인 창에서 기다리는 동안만 묻는 중이다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('a', '10:00', '14:00');
      await _Run(w).start(tester, _save(spanDraft('12:00', '13:00'), ['a']));
      expect(w.container.read(scheduleAskingProvider), isTrue);
      await tester.tap(modalConfirm);
      await waitWrites(tester, 1);
      expect(w.container.read(scheduleAskingProvider), isFalse);
      expect(w.container.read(scheduleWritingProvider), isEmpty);
    });

    scheduleTest('쓰는 동안 같은 예약을 다시 보내지 않는다', (tester) async {
      final w = ScheduleWorld()
        ..server.addSpan('a', '15:00', '16:00')
        ..server.delay = const Duration(seconds: 3);
      final row = _row(w, 'a-on');
      final run = _Run(w);
      await run.start(tester, _toggle(row, false));
      expect(isScheduleWriting(w.container.read(scheduleWritingProvider), row),
          isTrue);
      await tester.tap(find.text('open'));
      await waitWrites(tester, 10);
      expect(w.log, ['PATCH a-on', 'PATCH a-off']);
      expect(w.container.read(scheduleWritingProvider), isEmpty);
    });
  });

  group('삭제', () {
    scheduleTest('지금 화면과 같은 창을 묻고, 취소면 0건', (tester) async {
      final w = ScheduleWorld()..server.addSpan('a', '15:00', '16:00');
      final run = _Run(w);
      await run.start(tester, _remove([_row(w, 'a-on')]));
      expect(find.text('예약을 삭제하시겠습니까?'), findsOneWidget);
      expect(find.byKey(const Key('viva_modal_detail')), findsNothing);
      await tester.tap(modalCancel);
      await waitWrites(tester, 1);
      expect(run.result, isFalse);
      expect(w.log, isEmpty);
    });

    scheduleTest('여러 줄도 한 번만 묻고 모두 지운다', (tester) async {
      final w = ScheduleWorld();
      w.server
        ..addSpan('a', '15:00', '16:00')
        ..addSpan('b', '15:00', '16:00')
        ..addMist('a', '08:00');
      final run = _Run(w);
      await run.start(tester, _remove([_row(w, 'a-on'), _row(w, 'a-mist')]));
      await tester.tap(find.text('삭제'));
      await waitWrites(tester, 2);
      expect(run.result, isTrue);
      expect(w.log,
          unorderedEquals(['DELETE a-on', 'DELETE b-on', 'DELETE a-mist']));
      expect(modalConfirm, findsNothing);
    });

    scheduleTest('끄기 낱개를 지우면 켜기만 남는다고 경고한다', (tester) async {
      final w = ScheduleWorld();
      w.server
        ..addSingle('a', 'on', ScheduleAction.fan2On, '10:00')
        ..addSingle('a', 'off', ScheduleAction.fan2Off, '14:00');
      await _Run(w).start(tester, _remove([_row(w, 'off')]));
      expect(find.text('예약을 삭제하시겠습니까?'), findsNothing);
      expect(find.byKey(const Key('viva_modal_message')), findsOneWidget);
    });

    scheduleTest('끊긴 채 도는 예약은 한 번 더 묻는다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('a', '10:00', '14:00');
      w
        ..running('a', 'a-on')
        ..bulk.link['a'] = ModuleLink.offline;
      final run = _Run(w);
      await run.start(tester, _remove([_row(w, 'a-on')]));
      await tester.tap(find.text('삭제'));
      await waitWrites(tester, 1);
      expect(find.text(_offlineTitle), findsOneWidget);
      await tester.tap(find.text('예약만 중지'));
      await waitWrites(tester, 1);
      expect(run.result, isTrue);
      expect(w.log, ['DELETE a-on']);
    });
  });

  group('화면이 닫혀도', () {
    Future<_Run> closed(WidgetTester tester, ScheduleWorld w,
        _Call Function() call, Duration after) async {
      final run = _Run(w);
      await run.start(tester, (context) {
        final done = Completer<bool>();
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (inner) {
          return TextButton(
              onPressed: () => call()(inner).then(done.complete),
              child: const Text('go'));
        }));
        return done.future;
      });
      await waitWrites(tester, 1);
      await tester.tap(find.text('go'));
      await tester.pump(after);
      Navigator.of(tester.element(find.text('go'))).pop();
      await waitFeedback(tester);
      await tester.pump();
      return run;
    }

    scheduleTest('보내던 것은 끝까지 가고 결과를 알린다', (tester) async {
      final w = ScheduleWorld();
      w.server
        ..addSpan('a', '15:00', '16:00')
        ..delay = const Duration(seconds: 2)
        ..failWhen = (c) => c == 'PATCH a-off';
      final row = _row(w, 'a-on');
      final run = await closed(tester, w, () => _toggle(row, false),
          const Duration(milliseconds: 200));
      expect(w.log.take(2), ['PATCH a-on', 'PATCH a-off']);
      expect(run.result, isFalse);
      expect(feedbackText(tester), "'크랑이 사육장' 예약을 끄지 못했어요");
      expect(tester.takeException(), isNull);
      expect(w.container.read(scheduleWritingProvider), isEmpty);
    });

    scheduleTest('물어야 하는데 화면이 없으면 하지 않고 그 사실을 알린다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('a', '10:00', '14:00');
      w
        ..running('a', 'a-on')
        ..bulk.link['a'] = ModuleLink.offline
        ..bulk.historyGate = Completer<void>();
      final row = _row(w, 'a-on');
      final run = await closed(tester, w, () => _toggle(row, false),
          const Duration(milliseconds: 200));
      expect(find.text(_offlineTitle), findsNothing);
      expect(w.log, isEmpty);
      expect(run.result, isFalse);
      expect(feedbackText(tester), "'크랑이 사육장' 예약을 끄지 못했어요");
    });
  });
}
