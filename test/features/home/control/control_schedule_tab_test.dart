// 제어 시트의 예약 탭 — 무엇이 보이고, 편집이 어디로 저장되고, 어떻게 돌아오는가.
// 묻는 창과 안내의 갈래는 schedule_flow_test, 쓰는 규칙은 schedule_actions_test.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/domain/schedule_last_run.dart';
import 'package:vivanaut/features/home/presentation/all_schedules_provider.dart';
import 'package:vivanaut/features/home/presentation/schedule_target_screen.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_parts.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_schedule_tab.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_sheet.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/schedule_group_card.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_loading_overlay.dart';
import 'package:vivanaut/features/home/presentation/widgets/device_sheet_parts.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_editor_sheet.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_switch.dart';
import 'package:vivanaut/features/my_cage/domain/actuator_state.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/shared/widgets/skeleton_loading.dart';

import '../control_sheet_fixtures.dart' show reading;
import 'schedule_sheet_fixtures.dart';

const _mat = ScheduleDevice.cool;
const _mist = ScheduleDevice.mist;
const _empty = '예약이 없습니다. 예약을 추가해 주세요.';
const _bulkEmpty = '일괄 예약이 없습니다. 예약을 추가해 주세요.';

final _add = find.byKey(ControlScheduleTab.addKey);
final _save = find.byKey(ControlScheduleTab.saveKey);
final _delete = find.byKey(ControlScheduleTab.deleteKey);
final _retry = find.byKey(ControlScheduleTab.retryKey);
final _targets = find.byKey(ScheduleEditorBody.targetsKey);
final _editor = find.byType(ScheduleEditorBody);
final _hourUp = find.byKey(const Key('routine_start_hour_up'));
final _endHourUp = find.byKey(const Key('routine_end_hour_up'));
final _back = find.byKey(ControlSheetHeader.backKey);
final _scheduledTab = find.byKey(DeviceSheetKeys.scheduledTab);

List<String> _titles(WidgetTester tester) => [
      for (final e in find.byKey(ScheduleGroupCard.titleKey).evaluate())
        ((e.widget as FittedBox).child! as Text).data!
    ];

String _hour(WidgetTester tester, [String which = 'start']) =>
    tester.widget<Text>(find.byKey(Key('routine_${which}_hour'))).data!;

/// 예약 기기 선택에서 [ids]의 체크를 뒤집고 확인.
Future<void> _pick(WidgetTester tester, List<String> ids) async {
  await tapOn(tester, _targets);
  await waitWrites(tester, 1);
  for (final id in ids) {
    await tapOn(tester, pickerRow(id));
  }
  await tapOn(tester, find.byKey(ScheduleTargetScreen.confirmKey));
  await waitWrites(tester, 1);
}

Finder _inTargets(String text) =>
    find.descendant(of: _targets, matching: find.text(text));

void main() {
  setUpAll(loadKo);

  group('목록', () {
    scheduleTest('개별 — 이 사육장의 이 기능 예약만 시작 시각순, 기기 수는 없다', (tester) async {
      final w = ScheduleWorld();
      w.server
        ..addSpan('a', '16:00', '17:00', tag: 'late')
        ..addSpan('a', '09:00', '10:00', tag: 'early')
        ..addSpan('a', '11:00', '12:00', tag: 'led', device: 'led')
        ..addSpan('b', '09:00', '10:00');
      await openSchedules(tester, w, deviceId: 'a');
      expect(_titles(tester), ['09:00~10:00', '16:00~17:00']);
      expect(find.text('자세히'), findsNothing);
      expect(find.text('전체'), findsNothing);
      expect(find.text('2개'), findsNothing);
    });

    scheduleTest('일괄 — 2대 이상의 똑같은 예약만, 접힌 채 시작한다', (tester) async {
      final w = ScheduleWorld();
      for (final id in ['a', 'b', 'c']) {
        w.server.addSpan(id, '09:00', '10:00');
      }
      w.server
        ..addSpan('a', '16:00', '17:00', tag: 'x')
        ..addSpan('b', '16:00', '17:00', tag: 'y')
        ..addSpan('c', '20:00', '21:00', tag: 'alone');
      await openSchedules(tester, w);
      expect(_titles(tester), ['09:00~10:00', '16:00~17:00']);
      expect(find.text('전체'), findsOneWidget);
      expect(find.text('2개'), findsOneWidget);
      expect(find.byType(ScheduleTargetNames), findsNothing);
      await tapOn(tester, find.byKey(ScheduleGroupCard.detailsKey).first);
      expect(find.text('크랑이 사육장, 레오파드 사육 ···, 거실'), findsOneWidget);
      expect(find.text('숨기기'), findsOneWidget);
    });

    scheduleTest('비어 있으면 없다고 하고 추가할 수 있다', (tester) async {
      await openSchedules(tester, ScheduleWorld(), deviceId: 'a');
      expect(find.text(_empty), findsOneWidget);
      await tapOn(tester, _add);
      expect(_editor, findsOneWidget);
    });

    scheduleTest('읽는 동안은 비었다고 하지 않는다', (tester) async {
      final w = ScheduleWorld()..bulk.setsGate = Completer<void>();
      await openSchedules(tester, w, deviceId: 'a');
      expect(find.byType(SkeletonListLoading), findsOneWidget);
      expect(find.text(_empty), findsNothing);
      w.bulk.setsGate!.complete();
      await waitWrites(tester, 1);
      expect(find.text(_empty), findsOneWidget);
    });

    scheduleTest('개별 — 이 사육장을 못 읽으면 다시 시도한다', (tester) async {
      final w = ScheduleWorld()
        ..server.addSpan('a', '09:00', '10:00')
        ..server.unreadable.add('a');
      await openSchedules(tester, w, deviceId: 'a');
      expect(find.text(_empty), findsNothing);
      expect(find.text("'크랑이 사육장' 예약을 불러오지 못했어요"), findsOneWidget);
      expect(_add, findsNothing);
      w.server.unreadable.clear();
      await tapOn(tester, _retry);
      await waitWrites(tester, 1);
      expect(_titles(tester), ['09:00~10:00']);
    });

    scheduleTest('개별 — 다른 사육장을 못 읽은 것은 말하지 않는다', (tester) async {
      final w = ScheduleWorld()..server.unreadable.add('b');
      await openSchedules(tester, w, deviceId: 'a');
      expect(find.text(_empty), findsOneWidget);
      expect(_retry, findsNothing);
    });

    scheduleTest('일괄 — 전부 못 읽으면 다시 시도만 보인다', (tester) async {
      final w = ScheduleWorld()..server.unreadable.addAll(['a', 'b', 'c']);
      await openSchedules(tester, w);
      expect(find.textContaining('예약이 없'), findsNothing);
      expect(_retry, findsOneWidget);
      expect(_add, findsNothing);
    });

    scheduleTest('일괄 — 일부만 못 읽으면 목록과 그 이름을 함께 보인다', (tester) async {
      final w = ScheduleWorld()..server.unreadable.add('c');
      w.server
        ..addSpan('a', '09:00', '10:00')
        ..addSpan('b', '09:00', '10:00');
      await openSchedules(tester, w);
      expect(_titles(tester), ['09:00~10:00']);
      expect(find.text("'거실' 예약을 불러오지 못했어요"), findsOneWidget);
      expect(find.text('2개'), findsOneWidget, reason: '모르는 기기가 있어 전체가 아니다');
      expect(_retry, findsOneWidget);
    });

    scheduleTest('일괄 — 한 사육장에만 걸린 예약이 있으면 일괄 예약이 없다고 한다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('a', '10:00', '12:00');
      await openSchedules(tester, w);
      expect(find.text(_bulkEmpty), findsOneWidget);
      expect(find.text(_empty), findsNothing);
    });

    scheduleTest('일괄 — 일부를 모르면 비었다고도 하지 않는다', (tester) async {
      final w = ScheduleWorld()..server.unreadable.add('c');
      await openSchedules(tester, w);
      expect(find.text(_bulkEmpty), findsNothing);
      expect(_retry, findsOneWidget);
    });

    scheduleTest('마지막 실행을 기기별로 모아 보인다', (tester) async {
      final w = ScheduleWorld();
      w.server
        ..addSpan('a', '09:00', '10:00')
        ..addSpan('b', '09:00', '10:00');
      w.runs['b'] = {
        'b-on':
            ScheduleLastRun(issuedAt: kWedNoon, status: 'no_ack', result: null)
      };
      await openSchedules(tester, w);
      expect(find.text('마지막 실행 실패: 레오파드 사육 ···'), findsOneWidget);
    });
  });

  group('새 예약', () {
    scheduleTest('개별 — 예약 기기는 그 사육장이고 저장하면 목록으로 온다', (tester) async {
      final w = ScheduleWorld();
      await openSchedules(tester, w, deviceId: 'c');
      await tapOn(tester, _add);
      expect(_inTargets('거실'), findsOneWidget);
      expect(_delete, findsNothing);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log, ['POST c fan_on', 'POST c fan_off']);
      expect(_editor, findsNothing);
      expect(_titles(tester), ['12:00~14:00']);
      expect(feedbackText(tester), isNull);
    });

    scheduleTest('일괄 — 연결이 끊긴 사육장까지 전체다', (tester) async {
      final w = ScheduleWorld()..bulk.link['b'] = ModuleLink.offline;
      await openSchedules(tester, w);
      await tapOn(tester, _add);
      expect(_inTargets('전체'), findsOneWidget);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log.where((c) => c.endsWith('fan_on')),
          unorderedEquals(['POST a fan_on', 'POST b fan_on', 'POST c fan_on']));
      expect(find.text('전체'), findsOneWidget);
    });

    scheduleTest('일괄 — 거실만 골라 저장하면 거실 예약이라고 알린다', (tester) async {
      final w = ScheduleWorld();
      await openSchedules(tester, w);
      await tapOn(tester, _add);
      await _pick(tester, ['a', 'b']);
      expect(_inTargets('거실'), findsOneWidget);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log, ['POST c fan_on', 'POST c fan_off']);
      expect(feedbackText(tester), '거실 예약으로 저장했어요');
      expect(find.byType(ScheduleGroupCard), findsNothing);
      expect(_editor, findsNothing);
    });

    scheduleTest('그 기능이 없는 기기는 빼고, 모르는 기기는 넣는다', (tester) async {
      final w = ScheduleWorld();
      w.bulk
        ..state['b'] = reading(fan: ActuatorState.unavailable)
        ..state['c'] = null;
      await openSchedules(tester, w);
      await tapOn(tester, _add);
      expect(_inTargets('전체'), findsOneWidget);
      await tapOn(tester, _targets);
      await waitWrites(tester, 1);
      expect(pickerRow('a'), findsOneWidget);
      expect(pickerRow('b'), findsNothing);
      expect(pickerRow('c'), findsOneWidget);
    });

    scheduleTest('사육 모듈이 한 대면 예약 기기 줄이 없다', (tester) async {
      final w = ScheduleWorld(['a']);
      await openSchedules(tester, w, deviceId: 'a');
      await tapOn(tester, _add);
      expect(_targets, findsNothing);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log, ['POST a fan_on', 'POST a fan_off']);
    });

    scheduleTest('기기 선택의 겹침은 지금 고른 시간으로 본다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('c', '15:00', '16:00');
      await openSchedules(tester, w);
      await tapOn(tester, _add);
      await tapOn(tester, _targets);
      await waitWrites(tester, 1);
      expect(find.text('예약 겹치는 기기'), findsNothing);
      await tapOn(tester, find.byKey(ScheduleTargetScreen.confirmKey));
      await waitWrites(tester, 1);
      for (var i = 0; i < 2; i++) {
        await tapOn(tester, _endHourUp);
      }
      await tapOn(tester, _targets);
      await waitWrites(tester, 1);
      expect(find.text('예약 겹치는 기기'), findsOneWidget);
      expect(find.text('15:00~16:00 · 매일'), findsOneWidget);
    });

    scheduleTest('온열 매트는 켜기·끄기 한 쌍으로 저장한다', (tester) async {
      final w = ScheduleWorld();
      await openSchedules(tester, w, deviceId: 'a', device: _mat);
      await tapOn(tester, _add);
      expect(_endHourUp, findsOneWidget);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log, ['POST a fan2_on', 'POST a fan2_off']);
      expect('${w.server.bodies}', isNot(contains('duration_ms')));
    });

    scheduleTest('분무도 저장된다', (tester) async {
      final w = ScheduleWorld();
      await openSchedules(tester, w, device: _mist);
      await tapOn(tester, _add);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log, hasLength(3));
      expect(find.text('전체'), findsOneWidget);
    });
  });

  group('수정과 삭제', () {
    ScheduleWorld three() {
      final w = ScheduleWorld();
      for (final id in ['a', 'b', 'c']) {
        w.server.addSpan(id, '15:00', '16:00');
      }
      return w;
    }

    final card = find.byType(ScheduleGroupCard);

    scheduleTest('거실 시트에서 끄면 거실만 바뀌고 일괄 줄은 2대가 된다', (tester) async {
      final w = three();
      await openSchedules(tester, w, deviceId: 'c');
      await tapOn(tester, find.byType(ScheduleSwitch));
      await waitWrites(tester, 1);
      expect(w.log, ['PATCH c-on', 'PATCH c-off']);
      expect(find.textContaining('함께'), findsNothing);
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
      await openSchedules(tester, w);
      expect(find.text('2개'), findsOneWidget);
    });

    scheduleTest('거실 시트에서 시각을 바꿔도 거실 행뿐이다', (tester) async {
      final w = three();
      await openSchedules(tester, w, deviceId: 'c');
      await tapOn(tester, card);
      expect(_hour(tester), '3');
      expect(_inTargets('거실'), findsOneWidget);
      await tapOn(tester, _endHourUp);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log, everyElement(startsWith('PATCH c-')));
      expect(_titles(tester), ['15:00~17:00']);
    });

    scheduleTest('거실 시트에서 지워도 거실 행뿐이고 문구를 더하지 않는다', (tester) async {
      final w = three();
      await openSchedules(tester, w, deviceId: 'c');
      await tapOn(tester, card);
      await tapOn(tester, _delete);
      expect(find.text('예약을 삭제하시겠습니까?'), findsOneWidget);
      expect(find.textContaining('함께'), findsNothing);
      await tester.tap(modalConfirm);
      await waitWrites(tester, 1);
      expect(w.log, ['DELETE c-on']);
      expect(find.text(_empty), findsOneWidget);
    });

    scheduleTest('삭제를 취소하면 편집기에 남는다', (tester) async {
      final w = three();
      await openSchedules(tester, w, deviceId: 'c');
      await tapOn(tester, card);
      await tapOn(tester, _endHourUp);
      await tapOn(tester, _delete);
      await tester.tap(modalCancel);
      await waitWrites(tester, 1);
      expect(w.log, isEmpty);
      expect(_hour(tester, 'end'), '5');
    });

    scheduleTest('거실 예약에 다른 사육장을 더하면 거기에는 새로 만든다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('c', '15:00', '16:00');
      await openSchedules(tester, w, deviceId: 'c');
      await tapOn(tester, card);
      await tapOn(tester, _endHourUp);
      await _pick(tester, ['a']);
      expect(_hour(tester, 'end'), '5', reason: '다녀와도 고친 시각이 남는다');
      expect(_inTargets('2개'), findsOneWidget);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log.where((c) => c.startsWith('POST')),
          ['POST a fan_on', 'POST a fan_off']);
      expect(w.log.where((c) => !c.startsWith('POST')),
          everyElement(startsWith('PATCH c-')));
      expect(_titles(tester), ['15:00~17:00']);
      expect(feedbackText(tester), isNull);
    });

    scheduleTest('일괄 줄에서 두 대를 빼면 그 행만 지운다', (tester) async {
      final w = three();
      await openSchedules(tester, w);
      await tapOn(tester, card);
      expect(_inTargets('전체'), findsOneWidget);
      await _pick(tester, ['b', 'c']);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log, unorderedEquals(['DELETE b-on', 'DELETE c-on']));
      expect(feedbackText(tester), '크랑이 사육장 예약으로 저장했어요');
    });

    scheduleTest('겹침 창에서 취소하면 0건이고 값이 그대로다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('c', '13:00', '16:00');
      await openSchedules(tester, w);
      await tapOn(tester, _add);
      await tapOn(tester, _hourUp);
      await tapOn(tester, _save);
      expect(find.text('예약을 저장할까요?'), findsOneWidget);
      // 답하기 전에는 저장하는 것처럼 보이지 않는다.
      expect(find.byType(ControlLoadingOverlay), findsNothing);
      await tester.tap(modalCancel);
      await waitWrites(tester, 1);
      expect(w.log, isEmpty);
      expect(_hour(tester), '1');
      expect(_inTargets('전체'), findsOneWidget);
      // 다시 누를 수 있다.
      await tapOn(tester, _save);
      await tester.tap(modalConfirm);
      await waitWrites(tester, 1);
      expect(w.log, contains('POST a fan_on'));
      expect(_editor, findsNothing);
    });

    scheduleTest('못 읽은 사육장이 대상이면 저장하지 않고 편집기에 남는다', (tester) async {
      final w = ScheduleWorld()..server.unreadable.add('b');
      await openSchedules(tester, w);
      await tapOn(tester, _add);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log, isEmpty);
      expect(feedbackText(tester), "'레오파드 사육장' 예약을 불러오지 못했어요");
      expect(_editor, findsOneWidget);
      w.server.unreadable.clear();
      w.container.invalidate(allSchedulesProvider);
      // 안내가 저장 버튼 자리에 떠 있는 동안은 눌리지 않는다(위치는 C34).
      await waitWrites(tester, 5);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(_editor, findsNothing);
    });

    scheduleTest('모두 실패하면 값을 남기고, 일부만 되면 목록으로 간다', (tester) async {
      final w = ScheduleWorld()..server.failWhen = (_) => true;
      await openSchedules(tester, w);
      await tapOn(tester, _add);
      await tapOn(tester, _hourUp);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(_hour(tester), '1');
      await waitWrites(tester, 5);
      w.server.failWhen = (c) => c.startsWith('POST b');
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(_editor, findsNothing);
      expect(feedbackText(tester), "'레오파드 사육장' 예약을 저장하지 못했어요");
    });

    scheduleTest('편집 중 목록이 새로 와도 고친 값이 남는다', (tester) async {
      final w = three();
      await openSchedules(tester, w, deviceId: 'c');
      await tapOn(tester, card);
      await tapOn(tester, _endHourUp);
      w.server.rows['c']!.clear();
      w.container.invalidate(allSchedulesProvider);
      await waitWrites(tester, 1);
      expect(_hour(tester, 'end'), '5');
      expect(_save, findsOneWidget);
    });
  });

  group('쓰는 동안', () {
    scheduleTest('카드를 잠그고 진행을 보이며 두 번 보내지 않는다', (tester) async {
      final w = ScheduleWorld()
        ..server.addSpan('a', '15:00', '16:00')
        ..server.delay = const Duration(seconds: 5);
      await openSchedules(tester, w, deviceId: 'a');
      final at = tester.getCenter(find.byType(ScheduleSwitch));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ControlLoadingOverlay), findsOneWidget);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 100));
      await waitWrites(tester, 12);
      expect(w.log, ['PATCH a-on', 'PATCH a-off']);
      expect(find.byType(ControlLoadingOverlay), findsNothing);
      expect(tester.widget<ScheduleSwitch>(find.byType(ScheduleSwitch)).value,
          isFalse);
    });

    scheduleTest('시트를 닫았다 다시 열어도 그 카드는 잠겨 있다', (tester) async {
      final w = ScheduleWorld()
        ..server.addSpan('a', '15:00', '16:00')
        ..server.delay = const Duration(seconds: 5);
      await openSchedules(tester, w, deviceId: 'a');
      await tester.tap(find.byType(ScheduleSwitch));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
      expect(find.byType(ControlSheet), findsNothing);
      await tester.tap(find.text('open'));
      await settleSheet(tester);
      expect(find.byType(ControlLoadingOverlay), findsOneWidget);
      await waitWrites(tester, 12);
      expect(w.log, ['PATCH a-on', 'PATCH a-off']);
      expect(find.byType(ControlLoadingOverlay), findsNothing);
    });

    scheduleTest('편집기를 잠그고, 뒤로가기는 시트를 닫지만 저장은 끝까지 간다', (tester) async {
      final w = ScheduleWorld()
        ..server.addSpan('a', '15:00', '16:00')
        ..server.delay = const Duration(seconds: 5)
        ..server.failWhen = (c) => c == 'PATCH a-on';
      await openSchedules(tester, w, deviceId: 'a');
      await tapOn(tester, find.byType(ScheduleGroupCard));
      await tapOn(tester, _endHourUp);
      final save = tester.getCenter(_save);
      await tester.tap(_save);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ControlLoadingOverlay), findsOneWidget);
      await tester.tapAt(save);
      await tester.tapAt(tester.getCenter(_endHourUp));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_hour(tester, 'end'), '5');
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
      expect(find.byType(ControlSheet), findsNothing);
      for (var i = 0; i < 20 && feedbackText(tester) == null; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(w.log.where((c) => c == 'PATCH a-on'), hasLength(1));
      expect(feedbackText(tester), "'크랑이 사육장' 예약을 저장하지 못했어요");
      expect(tester.takeException(), isNull);
    });

    scheduleTest('일반 탭에 다녀와도 고치던 값이 남는다', (tester) async {
      await openSchedules(tester, ScheduleWorld(), deviceId: 'a');
      await tapOn(tester, _add);
      await tapOn(tester, _hourUp);
      await tapOn(tester, find.byKey(DeviceSheetKeys.immediateTab));
      expect(_editor, findsNothing);
      await tapOn(tester, _scheduledTab);
      expect(_hour(tester), '1');
    });
  });

  group('돌아가기', () {
    scheduleTest('일괄 — 머리의 뒤로는 편집기에서 목록, 목록에서 닫기다', (tester) async {
      await openSchedules(tester, ScheduleWorld());
      await tapOn(tester, _add);
      expect(find.text('환기팬 일괄 제어'), findsOneWidget);
      await tapOn(tester, _back);
      expect(_editor, findsNothing);
      expect(find.byType(BulkControlSheet), findsOneWidget);
      await tapOn(tester, _back);
      await waitWrites(tester, 1);
      expect(find.byType(BulkControlSheet), findsNothing);
    });

    scheduleTest('개별 — 시스템 뒤로와 예약 탭 다시 누르기가 목록으로 간다', (tester) async {
      await openSchedules(tester, ScheduleWorld(), deviceId: 'a');
      await tapOn(tester, _add);
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
      expect(_editor, findsNothing);
      expect(find.byType(ControlSheet), findsOneWidget);
      await tapOn(tester, _add);
      await tapOn(tester, _scheduledTab);
      expect(_editor, findsNothing);
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
      expect(find.byType(ControlSheet), findsNothing);
    });

    scheduleTest('편집기를 연 채 일반 탭이면 뒤로가 시트를 닫는다', (tester) async {
      await openSchedules(tester, ScheduleWorld(), deviceId: 'a');
      await tapOn(tester, _add);
      await tapOn(tester, find.byKey(DeviceSheetKeys.immediateTab));
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
      expect(find.byType(ControlSheet), findsNothing);
    });
  });

  group('넘침', () {
    for (final (dark, size, scale) in const [
      (false, Size(320, 640), 2.0),
      (true, Size(320, 640), 1.0),
      (true, Size(393, 852), 1.0),
    ]) {
      scheduleTest('${dark ? '다크' : '라이트'} ${size.width} 글자 $scale배 — 목록·편집·창',
          (tester) async {
        final w = ScheduleWorld()..server.unreadable.add('c');
        w.server
          ..addSpan('a', '13:00', '16:00', days: [2, 3, 4, 5, 6, 7])
          ..addSpan('b', '13:00', '16:00', days: [2, 3, 4, 5, 6, 7]);
        await openSchedules(tester, w, size: size, scale: scale, dark: dark);
        expect(tester.takeException(), isNull);
        w.server.unreadable.clear();
        await tapOn(tester, _retry);
        await tapOn(tester, find.byKey(ScheduleGroupCard.titleKey));
        expect(_delete, findsOneWidget);
        await tester.ensureVisible(_delete);
        expect(tester.takeException(), isNull);
        await tapOn(tester, _delete);
        expect(modalConfirm, findsOneWidget);
        await tester.tap(modalCancel);
        await waitWrites(tester, 1);
        await tapOn(tester, _back);
        await tapOn(tester, _add);
        await tapOn(tester, _save);
        expect(find.text('예약을 저장할까요?'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(modalCancel);
        await waitWrites(tester, 1);
      });
    }
  });
}
