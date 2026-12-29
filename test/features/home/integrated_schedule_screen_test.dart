// 전체 화면 '기기 예약 설정'(통합제어 Task 7) — 칩·목록·다중 삭제·추가·편집.
// 예약 REST는 ScheduleServer가, 명령은 BulkWorld가 받는다. 그 사이의 규칙
// (ScheduleActions·확인 창·안내)은 진짜를 지난다.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/domain/schedule_last_run.dart';
import 'package:vivanaut/features/home/presentation/all_schedules_provider.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/home/presentation/integrated_schedule_screen.dart';
import 'package:vivanaut/features/home/presentation/schedule_target_screen.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/schedule_group_card.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/schedule_list_parts.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_loading_overlay.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_device_badge.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_editor_sheet.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_switch.dart';
import 'package:vivanaut/features/my_cage/domain/actuator_state.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart'
    show ModuleLink;
import 'package:vivanaut/features/my_cage/presentation/widgets/clip_toast.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/management_widgets.dart';
import 'package:vivanaut/shared/widgets/figma_icon.dart';
import 'package:vivanaut/shared/widgets/skeleton_loading.dart';

import 'control/schedule_sheet_fixtures.dart';
import 'control_sheet_fixtures.dart' show reading;

const _empty = '예약이 없습니다. 예약을 추가해 주세요.';
const _bulkEmpty = '일괄 예약이 없습니다. 예약을 추가해 주세요.';
const _unavailable = '현재는 사용할 수 없는 기능입니다';

final _screen = find.byType(IntegratedScheduleScreen);
final _add = find.byKey(IntegratedScheduleScreen.addKey);
final _trash = find.byKey(IntegratedScheduleScreen.deleteModeKey);
final _deleteSelected = find.byKey(IntegratedScheduleScreen.deleteSelectedKey);
final _save = find.byKey(ScheduleEditScreen.saveKey);
final _delete = find.byKey(ScheduleEditScreen.deleteKey);
final _retry = find.byKey(ScheduleRetryRow.retryKey);
final _card = find.byType(ScheduleGroupCard);
final _check = find.byKey(ScheduleGroupCard.checkKey);
final _editor = find.byType(ScheduleEditorBody);
final _picker = find.byType(ScheduleDevicePickerScreen);
final _targets = find.byKey(ScheduleEditorBody.targetsKey);
final _bulkChip = _chip(null);
final _hourUp = find.byKey(const Key('routine_start_hour_up'));

Finder _chip(String? id) => find.byKey(IntegratedScheduleScreen.chipKey(id));
Finder _device(ScheduleDevice d) => find.byKey(Key('routine_device_${d.name}'));
Finder _inTargets(String text) =>
    find.descendant(of: _targets, matching: find.text(text));

List<String> _titles(WidgetTester tester) => [
      for (final e in find.byKey(ScheduleGroupCard.titleKey).evaluate())
        ((e.widget as FittedBox).child! as Text).data!
    ];

/// 고른 칩의 글.
String? _selectedChip(WidgetTester tester) {
  final chips = find.byWidgetPredicate((w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith('schedule_chip_'));
  for (final e in chips.evaluate()) {
    final text = find.descendant(
        of: find.byWidget(e.widget), matching: find.byType(Text));
    final t = tester.widget<Text>(text);
    if (t.style!.fontWeight == FontWeight.w700) return t.data;
  }
  return null;
}

Future<void> _open(WidgetTester tester, ScheduleWorld w,
    {bool bulk = false,
    String? deviceId,
    String? selected,
    Size size = const Size(393, 852),
    double scale = 1,
    bool dark = false}) async {
  await pumpHost(
      tester,
      w,
      (context, ref) => Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) =>
              IntegratedScheduleScreen(bulk: bulk, deviceId: deviceId))),
      size: size,
      scale: scale,
      dark: dark);
  if (selected != null) {
    w.container.read(selectedHomeDeviceIdProvider.notifier).state = selected;
  }
  await tester.tap(find.text('open'));
  await waitWrites(tester, 1);
}

/// 세 사육장에 같은 환기팬 예약.
ScheduleWorld _three({String start = '15:00', String end = '16:00'}) {
  final w = ScheduleWorld();
  for (final id in ['a', 'b', 'c']) {
    w.server.addSpan(id, start, end);
  }
  return w;
}

/// 기능을 고른 뒤의 새 예약 편집.
Future<void> _addNew(WidgetTester tester,
    [ScheduleDevice d = ScheduleDevice.fan]) async {
  await tapOn(tester, _add);
  await waitWrites(tester, 1);
  await tapOn(tester, _device(d));
  await waitWrites(tester, 1);
}

void main() {
  setUpAll(loadKo);

  group('칩과 목록', () {
    scheduleTest('일괄로 열면 [일괄 예약]이고 한 대짜리 예약은 없다', (tester) async {
      final w = _three();
      w.server
        ..addSpan('a', '09:00', '10:00', tag: 'x', device: 'led')
        ..addSpan('b', '09:00', '10:00', tag: 'y', device: 'led')
        ..addSpan('c', '20:00', '21:00', tag: 'alone');
      await _open(tester, w, bulk: true);
      expect(_selectedChip(tester), '일괄 예약');
      expect(_titles(tester), ['09:00~10:00', '15:00~16:00']);
      expect(find.text('2개'), findsOneWidget);
      expect(find.text('전체'), findsOneWidget);
    });

    scheduleTest('사육장 칩 — 네 기능이 시작 시각순으로 섞이고 기기 수는 없다', (tester) async {
      final w = _three();
      w.server
        ..addSpan('a', '18:00', '19:00', tag: 'm', device: 'cool')
        ..addSpan('a', '07:00', '08:00', tag: 'l', device: 'led')
        ..addMist('a', '12:30');
      await _open(tester, w, bulk: true);
      await tapOn(tester, _chip('a'));
      expect(_selectedChip(tester), '크랑이 사육장');
      expect(_titles(tester),
          ['07:00~08:00', '12:30 3초', '15:00~16:00', '18:00~19:00']);
      expect(find.byKey(ScheduleGroupCard.detailsKey), findsNothing);
      expect(find.textContaining('개'), findsNothing);
    });

    scheduleTest('칩은 [일괄 예약] 뒤로 홈 순서다', (tester) async {
      await _open(tester, ScheduleWorld(), bulk: true);
      final x = [
        for (final id in [null, 'a', 'b', 'c']) tester.getRect(_chip(id)).left
      ];
      expect(x, [...x]..sort());
    });

    scheduleTest('쿼리 없이 열면 현재 사육장이고 칩을 눌러도 홈은 그대로다', (tester) async {
      final w = _three();
      await _open(tester, w, selected: 'b');
      expect(_selectedChip(tester), '레오파드 사육장');
      await tapOn(tester, _chip('c'));
      expect(_selectedChip(tester), '거실');
      expect(w.container.read(selectedHomeDeviceIdProvider), 'b');
      await tapOn(tester, _bulkChip);
      expect(w.container.read(selectedHomeDeviceIdProvider), 'b');
    });

    scheduleTest('device로 열면 그 사육장, 내 기기가 아니면 현재 사육장', (tester) async {
      final w = _three();
      await _open(tester, w, deviceId: 'c', selected: 'b');
      expect(_selectedChip(tester), '거실');
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
      await _open(tester, w, deviceId: 'not-mine', selected: 'b');
      expect(_selectedChip(tester), '레오파드 사육장');
    });

    scheduleTest('떠 있는 동안 홈의 선택이 바뀌면 그 사육장으로 간다', (tester) async {
      final w = _three();
      await _open(tester, w, bulk: true, selected: 'a');
      await tapOn(tester, _trash);
      w.container.read(selectedHomeDeviceIdProvider.notifier).state = 'c';
      await waitWrites(tester, 1);
      expect(_selectedChip(tester), '거실');
      expect(_check, findsNothing, reason: '삭제 모드는 풀린다');
    });

    scheduleTest('보던 사육장이 사라지면 현재 사육장으로 간다', (tester) async {
      final w = ScheduleWorld(['a', 'b', 'c']);
      w.server
        ..addSpan('a', '09:00', '10:00', tag: 'mine')
        ..addSpan('a', '15:00', '16:00')
        ..addSpan('c', '15:00', '16:00');
      await _open(tester, w, deviceId: 'c', selected: 'a');
      await tapOn(tester, _trash);
      w.bulk.ids.remove('c');
      w.container.invalidate(homeDeviceSetsProvider);
      await waitWrites(tester, 1);
      expect(_selectedChip(tester), '크랑이 사육장');
      expect(_titles(tester), ['09:00~10:00', '15:00~16:00']);
      expect(_check, findsNothing);
    });

    scheduleTest('기기 순서가 바뀌어도 보던 사육장은 그대로다', (tester) async {
      final w = ScheduleWorld(['a', 'b', 'c']);
      await _open(tester, w);
      expect(_selectedChip(tester), '크랑이 사육장');
      w.bulk.ids.add(w.bulk.ids.removeAt(0));
      w.container.invalidate(homeDeviceSetsProvider);
      await waitWrites(tester, 1);
      expect(_selectedChip(tester), '크랑이 사육장');
    });

    scheduleTest('사육 모듈이 한 대면 칩이 없고 일괄로 열어도 그 사육장이다', (tester) async {
      final w = ScheduleWorld(['a'])..server.addSpan('a', '09:00', '10:00');
      await _open(tester, w, bulk: true);
      expect(_bulkChip, findsNothing);
      expect(_chip('a'), findsNothing);
      expect(_titles(tester), ['09:00~10:00']);
      expect(tester.getRect(_card).top, 122);
      await tapOn(tester, _card);
      await waitWrites(tester, 1);
      expect(_targets, findsNothing);
    });

    scheduleTest('줄 끝에 있는 칩으로 열어도 화면 안에 보인다', (tester) async {
      final ids = [for (var i = 0; i < 9; i++) 'd$i'];
      final w = ScheduleWorld(ids);
      await _open(tester, w, deviceId: 'd8');
      final chip = tester.getRect(_chip('d8'));
      expect(chip.left, greaterThanOrEqualTo(0));
      expect(chip.right, lessThanOrEqualTo(393));
    });

    scheduleTest('릴레이 히터 예약은 어디에도 그리지 않는다', (tester) async {
      final w = ScheduleWorld();
      for (final id in ['a', 'b']) {
        w.server.addSpan(id, '09:00', '10:00', device: 'heater');
      }
      await _open(tester, w, bulk: true);
      expect(_card, findsNothing);
      await tapOn(tester, _chip('a'));
      expect(_card, findsNothing);
      expect(find.text(_empty), findsOneWidget);
    });

    scheduleTest('마지막 실행을 보인다', (tester) async {
      final w = _three();
      w.runs['b'] = {
        'b-on':
            ScheduleLastRun(issuedAt: kWedNoon, status: 'no_ack', result: null)
      };
      await _open(tester, w, bulk: true);
      expect(find.text('마지막 실행 실패: 레오파드 사육 ···'), findsOneWidget);
      await tapOn(tester, _chip('b'));
      expect(find.textContaining('실행 실패('), findsOneWidget);
      expect(find.textContaining('레오파드 사육 ···'), findsNothing);
    });
  });

  group('읽기', () {
    scheduleTest('읽는 동안은 비었다고 하지 않는다', (tester) async {
      final w = ScheduleWorld()..bulk.setsGate = Completer<void>();
      await _open(tester, w);
      expect(find.byType(SkeletonListLoading), findsOneWidget);
      expect(find.text(_empty), findsNothing);
      w.bulk.setsGate!.complete();
      await waitWrites(tester, 1);
      expect(find.text(_empty), findsOneWidget);
      expect(tester.widget<IconButton>(_trash).onPressed, isNull);
    });

    scheduleTest('그 사육장을 못 읽으면 다시 시도한다', (tester) async {
      final w = _three()..server.unreadable.add('a');
      await _open(tester, w, deviceId: 'a');
      expect(find.text(_empty), findsNothing);
      expect(find.text("'크랑이 사육장' 예약을 불러오지 못했어요"), findsOneWidget);
      expect(_add, findsNothing);
      w.server.unreadable.clear();
      await tapOn(tester, _retry);
      await waitWrites(tester, 1);
      expect(_titles(tester), ['15:00~16:00']);
    });

    scheduleTest('다른 사육장을 못 읽은 것은 말하지 않는다', (tester) async {
      final w = ScheduleWorld()..server.unreadable.add('b');
      await _open(tester, w, deviceId: 'a');
      expect(find.text(_empty), findsOneWidget);
      expect(_retry, findsNothing);
    });

    scheduleTest('일괄 — 전부 못 읽으면 다시 시도만 보인다', (tester) async {
      final w = ScheduleWorld()..server.unreadable.addAll(['a', 'b', 'c']);
      await _open(tester, w, bulk: true);
      expect(find.text(_bulkEmpty), findsNothing);
      expect(_retry, findsOneWidget);
      expect(_add, findsNothing);
    });

    scheduleTest('일괄 — 일부만 못 읽으면 목록과 그 이름을 함께 보인다', (tester) async {
      final w = _three()..server.unreadable.add('c');
      await _open(tester, w, bulk: true);
      expect(_titles(tester), ['15:00~16:00']);
      expect(find.text("'거실' 예약을 불러오지 못했어요"), findsOneWidget);
      expect(_retry, findsOneWidget);
      expect(_add, findsOneWidget);
    });
  });

  scheduleTest('사육장 목록을 못 읽어도 비었다고 하지 않고 다시 읽는다', (tester) async {
    final w = _three()..bulk.setsGate = Completer<void>();
    await _open(tester, w);
    w.bulk.setsGate!.completeError(StateError('down'));
    await waitWrites(tester, 1);
    expect(find.text('예약을 불러오지 못했어요'), findsOneWidget);
    expect(find.text(_empty), findsNothing);
    w.bulk.setsGate = null;
    await tapOn(tester, _retry);
    await waitWrites(tester, 1);
    expect(_selectedChip(tester), '크랑이 사육장');
    expect(_titles(tester), ['15:00~16:00']);
  });

  // 매트를 못 쓰는 사육장의 개별 시트에는 예약 탭이 없어 일괄 시트로 본다.
  scheduleTest('제어 시트의 예약 탭도 못 쓰는 온열 매트의 켜기·수정을 막는다', (tester) async {
    final w = ScheduleWorld();
    w.bulk.caps['b'] = const {'fan2_timer_max_ms': null};
    for (final id in ['a', 'b']) {
      w.server.addSpan(id, '20:00', '21:00', device: 'cool', enabled: false);
    }
    await openSchedules(tester, w, device: ScheduleDevice.cool);
    await tapOn(tester, find.byType(ScheduleSwitch));
    expect(find.text(_unavailable), findsOneWidget);
    expect(w.log, isEmpty);
    dismissClipToast();
    await tapOn(tester, find.byKey(ScheduleGroupCard.titleKey));
    expect(find.text(_unavailable), findsOneWidget);
    expect(_editor, findsNothing);
    dismissClipToast();
  });

  scheduleTest('일괄 줄은 한 대라도 매트를 못 쓰면 켜지 않는다', (tester) async {
    final w = ScheduleWorld();
    w.bulk.caps['b'] = const {'fan2_timer_max_ms': null};
    for (final id in ['a', 'b']) {
      w.server.addSpan(id, '20:00', '21:00', device: 'cool', enabled: false);
    }
    await _open(tester, w, bulk: true);
    await tapOn(tester, find.byType(ScheduleSwitch));
    expect(find.text(_unavailable), findsOneWidget);
    expect(w.log, isEmpty);
    dismissClipToast();
  });

  group('켜고 끄기', () {
    scheduleTest('일괄 줄은 모두, 사육장 줄은 그 사육장만 끈다', (tester) async {
      final w = _three();
      await _open(tester, w, bulk: true);
      await tapOn(tester, _chip('c'));
      await tapOn(tester, find.byType(ScheduleSwitch));
      await waitWrites(tester, 1);
      expect(w.log, ['PATCH c-on', 'PATCH c-off']);
      await tapOn(tester, _bulkChip);
      expect(find.text('2개'), findsOneWidget);
      w.log.clear();
      await tapOn(tester, find.byType(ScheduleSwitch));
      await waitWrites(tester, 1);
      expect(
          w.log,
          unorderedEquals(
              ['PATCH a-on', 'PATCH a-off', 'PATCH b-on', 'PATCH b-off']));
    });

    scheduleTest('보내는 동안 그 줄만 잠긴다', (tester) async {
      final w = _three()..server.delay = const Duration(seconds: 1);
      w.server.addSpan('c', '09:00', '10:00', tag: 'z');
      await _open(tester, w, deviceId: 'c');
      await tester.tap(find.byType(ScheduleSwitch).last);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ControlLoadingOverlay), findsOneWidget);
      await waitWrites(tester, 3);
      expect(find.byType(ControlLoadingOverlay), findsNothing);
    });

    scheduleTest('온열 매트를 못 쓰면 켜기·수정은 막고 끄기는 된다', (tester) async {
      final w = ScheduleWorld();
      w.bulk.caps['a'] = const {'fan2_timer_max_ms': null};
      w.server
        ..addSpan('a', '09:00', '10:00', device: 'cool', tag: 'on')
        ..addSpan('a', '20:00', '21:00',
            device: 'cool', tag: 'off', enabled: false);
      await _open(tester, w, deviceId: 'a');
      expect(w.container.read(heaterAvailableForProvider('a')), isFalse);
      await tapOn(tester, find.byType(ScheduleSwitch).last);
      expect(find.text(_unavailable), findsOneWidget);
      expect(w.log, isEmpty);
      dismissClipToast();
      await tapOn(tester, _card.first);
      expect(find.text(_unavailable), findsOneWidget);
      expect(_editor, findsNothing);
      dismissClipToast();
      await tapOn(tester, find.byType(ScheduleSwitch).first);
      await waitWrites(tester, 1);
      expect(w.log, ['PATCH on-on', 'PATCH on-off']);
    });
  });

  group('삭제 모드', () {
    scheduleTest('사육장 칩에서 지우면 그 사육장 것만 지운다', (tester) async {
      final w = _three();
      w.server.addSpan('c', '09:00', '10:00', tag: 'z');
      await _open(tester, w, deviceId: 'c');
      await tapOn(tester, _trash);
      expect(_check, findsNWidgets(2));
      expect(_deleteSelected, findsNothing);
      expect(_add, findsNothing);
      await tapOn(tester, _card.last);
      expect(find.text('1개 항목 삭제'), findsOneWidget);
      expect(_editor, findsNothing);
      await tapOn(tester, _deleteSelected);
      expect(find.text('예약을 삭제하시겠습니까?'), findsOneWidget);
      await tester.tap(modalConfirm);
      await waitWrites(tester, 1);
      expect(w.log, ['DELETE c-on']);
      expect(_titles(tester), ['09:00~10:00']);
      expect(_check, findsNothing);
    });

    scheduleTest('일괄 칩에서 지우면 그 줄의 사육장 모두 지운다', (tester) async {
      final w = _three();
      await _open(tester, w, bulk: true);
      await tapOn(tester, _trash);
      await tapOn(tester, find.byKey(ScheduleGroupCard.titleKey));
      await tapOn(tester, _deleteSelected);
      await tester.tap(modalConfirm);
      await waitWrites(tester, 1);
      expect(w.log,
          unorderedEquals(['DELETE a-on', 'DELETE b-on', 'DELETE c-on']));
      expect(find.text(_bulkEmpty), findsOneWidget);
    });

    scheduleTest('작동 중인 예약을 지우면 끄기 명령이 먼저다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('a', '10:00', '16:00');
      await _open(tester, w, deviceId: 'a');
      w.running('a', 'a-on');
      w.bulk.report('a', ScheduleDevice.fan, ActuatorState.on);
      await waitWrites(tester, 1);
      await tapOn(tester, _trash);
      await tapOn(tester, _card);
      await tapOn(tester, _deleteSelected);
      await tester.tap(modalConfirm);
      await waitWrites(tester, 3);
      expect(w.log, ['fan_off a', 'DELETE a-on']);
    });

    scheduleTest('취소하거나 실패하면 고른 것과 모드가 남는다', (tester) async {
      final w = _three()..server.failWhen = (c) => c.startsWith('DELETE');
      await _open(tester, w, deviceId: 'a');
      await tapOn(tester, _trash);
      await tapOn(tester, _card);
      await tapOn(tester, _deleteSelected);
      await tester.tap(modalCancel);
      await waitWrites(tester, 1);
      expect(w.log, isEmpty);
      expect(find.text('1개 항목 삭제'), findsOneWidget);
      await tapOn(tester, _deleteSelected);
      await tester.tap(modalConfirm);
      await waitFeedback(tester);
      expect(feedbackText(tester), contains('크랑이 사육장'));
      expect(find.text('1개 항목 삭제'), findsOneWidget);
    });

    scheduleTest('칩을 바꾸거나 뒤로가면 모드가 풀린다', (tester) async {
      await _open(tester, _three(), deviceId: 'a');
      await tapOn(tester, _trash);
      await tapOn(tester, _card);
      await tapOn(tester, _chip('b'));
      expect(_check, findsNothing);
      await tapOn(tester, _chip('a'));
      expect(_check, findsNothing);
      await tapOn(tester, _trash);
      expect(_deleteSelected, findsNothing, reason: '고른 것도 비운다');
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
      expect(_check, findsNothing);
      expect(_screen, findsOneWidget);
      await tapOn(tester, _trash);
      await tapOn(tester, find.byTooltip('뒤로'));
      expect(_check, findsNothing);
      expect(_screen, findsOneWidget);
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
      expect(_screen, findsNothing);
    });

    scheduleTest('자세히는 펼치기만 하고 스위치는 켜고 끈다', (tester) async {
      final w = _three();
      await _open(tester, w, bulk: true);
      await tapOn(tester, _trash);
      await tapOn(tester, find.byKey(ScheduleGroupCard.detailsKey));
      expect(find.text('숨기기'), findsOneWidget);
      expect(_deleteSelected, findsNothing);
      await tapOn(tester, find.byType(ScheduleSwitch));
      await waitWrites(tester, 1);
      expect(w.log, hasLength(6));
      expect(_check, findsOneWidget);
    });

    scheduleTest('못 쓰는 온열 매트 예약도 지울 수 있다', (tester) async {
      final w = ScheduleWorld()
        ..server.addSpan('a', '09:00', '10:00', device: 'cool');
      w.bulk.caps['a'] = const {'fan2_timer_max_ms': null};
      await _open(tester, w, deviceId: 'a');
      await tapOn(tester, _trash);
      await tapOn(tester, _card);
      await tapOn(tester, _deleteSelected);
      await tester.tap(modalConfirm);
      await waitWrites(tester, 1);
      expect(w.log, ['DELETE a-on']);
    });

    scheduleTest('고른 뒤 한 대가 갈라져도 골랐던 예약만 지운다', (tester) async {
      final w = _three();
      await _open(tester, w, bulk: true);
      await tapOn(tester, _trash);
      await tapOn(tester, _card);
      // 다른 폰에서 거실만 껐다.
      for (final leg in ['c-on', 'c-off']) {
        unawaited(w.server.patch(leg, {'enabled': false}));
      }
      await waitWrites(tester, 1);
      w.log.clear();
      w.container.invalidate(allSchedulesProvider);
      await waitWrites(tester, 1);
      await tapOn(tester, _deleteSelected);
      await tester.tap(modalConfirm);
      await waitWrites(tester, 1);
      expect(w.log, unorderedEquals(['DELETE a-on', 'DELETE b-on']));
    });
  });

  group('모르는 동작의 옛 예약', () {
    ScheduleWorld odd() {
      final w = ScheduleWorld();
      for (final id in ['a', 'b']) {
        w.server.addSingle(id, '$id-odd', ScheduleAction.unknown, '08:00');
      }
      return w;
    }

    scheduleTest('사육장 칩에서만 보이고 끄고 지울 수 있다', (tester) async {
      final w = odd();
      await _open(tester, w, bulk: true);
      expect(_card, findsNothing);
      await tapOn(tester, _chip('a'));
      expect(_card, findsOneWidget);
      await tapOn(tester, find.byType(ScheduleSwitch));
      await waitWrites(tester, 1);
      expect(w.log, ['PATCH a-odd']);
      w.log.clear();
      await tapOn(tester, _trash);
      await tapOn(tester, _card);
      await tapOn(tester, _deleteSelected);
      await tester.tap(modalConfirm);
      await waitWrites(tester, 1);
      expect(w.log, ['DELETE a-odd']);
    });

    scheduleTest('편집은 시각만 바꾸고 예약 기기 줄이 없다', (tester) async {
      final w = odd();
      await _open(tester, w, deviceId: 'a');
      await tapOn(tester, _card);
      await waitWrites(tester, 1);
      expect(_editor, findsOneWidget);
      expect(_targets, findsNothing);
      await tapOn(tester, _hourUp);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log, ['PATCH a-odd']);
      expect(w.server.patches.single.$2['time_of_day'], startsWith('09:00'));
      expect(_editor, findsNothing);
    });
  });

  group('추가', () {
    scheduleTest('일괄 — 전체가 기본이고 저장하면 목록까지 돌아온다', (tester) async {
      final w = ScheduleWorld()..bulk.link['b'] = ModuleLink.offline;
      await _open(tester, w, bulk: true);
      await _addNew(tester);
      expect(find.text('환기팬 예약'), findsOneWidget);
      expect(_inTargets('전체'), findsOneWidget);
      expect(_delete, findsNothing);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log.where((c) => c.endsWith('fan_on')),
          unorderedEquals(['POST a fan_on', 'POST b fan_on', 'POST c fan_on']));
      expect(_editor, findsNothing);
      expect(_picker, findsNothing);
      expect(_titles(tester), ['12:00~14:00']);
    });

    scheduleTest('사육장 칩 — 그 사육장이 기본이다', (tester) async {
      final w = ScheduleWorld();
      await _open(tester, w, deviceId: 'c');
      await _addNew(tester, ScheduleDevice.cool);
      expect(_inTargets('거실'), findsOneWidget);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log, ['POST c fan2_on', 'POST c fan2_off']);
      expect('${w.server.bodies}', isNot(contains('duration_ms')));
      expect(feedbackText(tester), isNull);
      expect(_titles(tester), ['12:00~14:00']);
    });

    scheduleTest('일괄에서 거실만 골라 저장하면 거실 예약이라고 알린다', (tester) async {
      final w = ScheduleWorld();
      await _open(tester, w, bulk: true);
      await _addNew(tester);
      await tapOn(tester, _targets);
      await waitWrites(tester, 1);
      await tapOn(tester, pickerRow('a'));
      await tapOn(tester, pickerRow('b'));
      await tapOn(tester, find.byKey(ScheduleTargetScreen.confirmKey));
      await waitWrites(tester, 1);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log, ['POST c fan_on', 'POST c fan_off']);
      expect(feedbackText(tester), '거실 예약으로 저장했어요');
      expect(_screen, findsOneWidget);
      expect(_card, findsNothing);
    });

    scheduleTest('편집에서 뒤로가면 기능 선택, 한 번 더 가면 목록이다', (tester) async {
      final w = ScheduleWorld();
      await _open(tester, w, bulk: true);
      await _addNew(tester);
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
      expect(_editor, findsNothing);
      expect(_picker, findsOneWidget);
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
      expect(_picker, findsNothing);
      expect(_screen, findsOneWidget);
      expect(w.log, isEmpty);
    });

    scheduleTest('사육장에 없는 것이 확실한 기능은 고를 수 없다', (tester) async {
      final w = ScheduleWorld();
      w.bulk
        ..caps['a'] = const {'fan2_timer_max_ms': null}
        ..state['a'] = reading(
            fan: ActuatorState.off,
            fan2: ActuatorState.off,
            led: ActuatorState.unavailable)
        ..state['b'] = null;
      await _open(tester, w, deviceId: 'a');
      await tapOn(tester, _add);
      await waitWrites(tester, 1);
      expect(_device(ScheduleDevice.fan), findsOneWidget);
      expect(_device(ScheduleDevice.mist), findsOneWidget);
      expect(_device(ScheduleDevice.cool), findsNothing);
      expect(_device(ScheduleDevice.led), findsNothing);
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
      await tapOn(tester, _chip('b'));
      await tapOn(tester, _add);
      await waitWrites(tester, 1);
      for (final d in ScheduleDevice.pickable) {
        expect(_device(d), findsOneWidget, reason: '모르는 기기는 막지 않는다');
      }
    });

    scheduleTest('일괄은 한 대라도 쓸 수 있는 기능이면 고를 수 있다', (tester) async {
      final w = ScheduleWorld();
      final noMat = reading(
          fan: ActuatorState.unavailable,
          fan2: ActuatorState.off,
          led: ActuatorState.off);
      for (final id in ['a', 'b', 'c']) {
        w.bulk.state[id] = noMat;
        if (id != 'c') w.bulk.caps[id] = const {'fan2_timer_max_ms': null};
      }
      await _open(tester, w, bulk: true);
      await tapOn(tester, _add);
      await waitWrites(tester, 1);
      expect(_device(ScheduleDevice.fan), findsNothing);
      expect(_device(ScheduleDevice.cool), findsOneWidget);
      await tapOn(tester, _device(ScheduleDevice.cool));
      await waitWrites(tester, 1);
      expect(_inTargets('거실'), findsOneWidget);
    });
  });

  group('편집', () {
    scheduleTest('사육장 칩에서 고치면 그 사육장만, 일괄 줄은 모두 바뀐다', (tester) async {
      final w = _three();
      await _open(tester, w, deviceId: 'c');
      await tapOn(tester, _card);
      await waitWrites(tester, 1);
      expect(_inTargets('거실'), findsOneWidget);
      await tapOn(tester, _hourUp);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log, everyElement(startsWith('PATCH c-')));
      expect(_titles(tester), hasLength(1));
      await tapOn(tester, _bulkChip);
      await tapOn(tester, find.byKey(ScheduleGroupCard.titleKey));
      await waitWrites(tester, 1);
      expect(_inTargets('2개'), findsOneWidget);
    });

    scheduleTest('편집에서 지우면 목록으로 온다', (tester) async {
      final w = _three();
      await _open(tester, w, deviceId: 'a');
      await tapOn(tester, _card);
      await waitWrites(tester, 1);
      await tapOn(tester, _delete);
      await tester.tap(modalConfirm);
      await waitWrites(tester, 1);
      expect(w.log, ['DELETE a-on']);
      expect(_editor, findsNothing);
      expect(find.text(_empty), findsOneWidget);
    });

    scheduleTest('겹침 창에서 취소하면 값이 그대로다', (tester) async {
      final w = ScheduleWorld()..server.addSpan('c', '13:00', '16:00');
      await _open(tester, w, bulk: true);
      await _addNew(tester);
      await tapOn(tester, _hourUp);
      await tapOn(tester, _save);
      expect(find.text('예약을 저장할까요?'), findsOneWidget);
      expect(find.byType(ControlLoadingOverlay), findsNothing);
      await tester.tap(modalCancel);
      await waitWrites(tester, 1);
      expect(w.log, isEmpty);
      expect(
          tester.widget<Text>(find.byKey(const Key('routine_start_hour'))).data,
          '1');
    });

    scheduleTest('하나도 저장되지 않으면 편집기와 값이 남는다', (tester) async {
      final w = ScheduleWorld()..server.failWhen = (c) => c.startsWith('POST');
      await _open(tester, w, deviceId: 'a');
      await _addNew(tester);
      await tapOn(tester, _hourUp);
      await tapOn(tester, _save);
      await waitFeedback(tester);
      expect(feedbackText(tester), contains('크랑이 사육장'));
      expect(
          tester.widget<Text>(find.byKey(const Key('routine_start_hour'))).data,
          '1');
      expect(tester.widget<ManagementButton>(_save).onPressed, isNotNull);
    });

    scheduleTest('저장하는 중에는 잠기고 뒤로가도 끝까지 보낸다', (tester) async {
      final w = _three()..server.delay = const Duration(seconds: 2);
      await _open(tester, w, bulk: true);
      await tapOn(tester, find.byKey(ScheduleGroupCard.titleKey));
      await waitWrites(tester, 1);
      await tapOn(tester, _hourUp);
      await tester.tap(_save);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ControlLoadingOverlay), findsWidgets);
      expect(tester.widget<ManagementButton>(_save).onPressed, isNull);
      w.server.failWhen = (c) => c == 'PATCH b-on';
      await tester.tap(find.byTooltip('뒤로').last);
      await waitWrites(tester, 1);
      expect(w.log, isNot(contains('PATCH b-on')), reason: '아직 보내는 중이다');
      expect(_editor, findsNothing);
      expect(_screen, findsOneWidget);
      await waitFeedback(tester);
      expect(w.log, containsAll(['PATCH a-on', 'PATCH c-on']));
      expect(feedbackText(tester), contains('레오파드 사육장'));
      expect(_screen, findsOneWidget, reason: '끝난 저장이 목록을 닫지 않는다');
    });

    scheduleTest('닫히는 순간에 저장이 끝나도 목록까지 닫지 않는다', (tester) async {
      final w = ScheduleWorld()
        ..server.addSpan('a', '15:00', '16:00')
        ..server.delay = const Duration(milliseconds: 40);
      await _open(tester, w, deviceId: 'a');
      await tapOn(tester, _card);
      await waitWrites(tester, 1);
      await tapOn(tester, _hourUp);
      await tester.tap(_save);
      await tester.pump(const Duration(milliseconds: 10));
      await tester.tap(find.byTooltip('뒤로').last);
      for (var i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(w.log, ['PATCH a-on', 'PATCH a-off']);
      expect(_editor, findsOneWidget, reason: '아직 닫히는 중이다');
      await waitWrites(tester, 1);
      expect(_editor, findsNothing);
      expect(_screen, findsOneWidget);
    });

    scheduleTest('연 뒤 칩이 바뀌어도 연 사육장에 저장한다', (tester) async {
      final w = ScheduleWorld();
      await _open(tester, w, deviceId: 'a');
      await _addNew(tester);
      w.container.read(selectedHomeDeviceIdProvider.notifier).state = 'c';
      await waitWrites(tester, 1);
      await tapOn(tester, _save);
      await waitWrites(tester, 1);
      expect(w.log, ['POST a fan_on', 'POST a fan_off']);
      expect(_selectedChip(tester), '거실');
    });
  });

  group('Figma 좌표(393×852)', () {
    scheduleTest('목록 2481:8733', (tester) async {
      final w = _three();
      for (final id in ['a', 'b', 'c']) {
        w.server.addSpan(id, '16:35', '17:30', device: 'led', tag: 'l$id');
      }
      await _open(tester, w, bulk: true);
      expect(tester.getRect(_trash), const Rect.fromLTWH(337, 62, 44, 44));
      final title = tester.getRect(find.text('기기 예약 설정'));
      expect(title.center.dx, closeTo(196.5, .5));
      expect(title.top, closeTo(74.5, .6));
      final bulk = tester.getRect(_bulkChip);
      expect(bulk.topLeft, const Offset(12, 122));
      expect(bulk.height, 44);
      expect(bulk.width, closeTo(90, 1));
      expect(tester.getRect(_chip('a')).left, closeTo(bulk.right + 8, .01));
      expect(
          tester.getRect(_card.first), const Rect.fromLTWH(12, 182, 369, 116));
      expect(tester.getRect(_card.last).top, 306);
      expect(tester.getRect(find.byType(ScheduleSwitch).first),
          const Rect.fromLTWH(285, 202, 80, 32));
      expect(tester.getRect(_add), const Rect.fromLTWH(12, 696, 369, 56));
    });

    scheduleTest('삭제 모드 — 스위치 x253, 체크 x341 24', (tester) async {
      await _open(tester, _three(), bulk: true);
      await tapOn(tester, _trash);
      expect(tester.getRect(find.byType(ScheduleSwitch)),
          const Rect.fromLTWH(253, 202, 80, 32));
      expect(tester.getRect(_check), const Rect.fromLTWH(341, 206, 24, 24));
      expect(tester.widget<FigmaIcon>(_check).name,
          'redesign_v2/check_box_outline_blank_400');
      await tapOn(tester, _check);
      expect(
          tester.widget<FigmaIcon>(_check).name, 'redesign_v2/check_box_400');
      expect(tester.getRect(_deleteSelected),
          const Rect.fromLTWH(12, 696, 369, 56));
    });

    scheduleTest('편집 2379:11597', (tester) async {
      await _open(tester, _three(), bulk: true);
      await _addNew(tester);
      final start = tester.getRect(find.text('시작'));
      expect(start.left, 24);
      expect(start.top, closeTo(117.5, .6));
      expect(
          tester.getRect(find.byKey(const Key('routine_start_am'))).left, 12);
      final day = tester.getRect(find.byKey(const Key('routine_day_1')));
      expect(day.left, 12);
      expect(day.top, closeTo(467, 1));
      expect(tester.getRect(_targets).topLeft.dx, 12);
      expect(tester.getRect(_targets).top, closeTo(531, 1));
      expect(tester.getRect(_save), const Rect.fromLTWH(12, 696, 369, 56));
      expect(find.text('저장'), findsOneWidget);
    });

    scheduleTest('수정 — 저장 696, 예약 삭제는 그 아래', (tester) async {
      await _open(tester, _three(), deviceId: 'a');
      await tapOn(tester, _card);
      await waitWrites(tester, 1);
      expect(tester.getRect(_save).top, 696);
      expect(tester.getRect(_delete).top, 752);
    });
  });

  for (final (size, scale, dark) in const [
    (Size(320, 640), 1.0, false),
    (Size(320, 640), 2.0, false),
    (Size(393, 852), 2.0, true),
  ]) {
    scheduleTest(
        '${size.width.toInt()} 폭 글자 $scale배${dark ? ' 다크' : ''}에서 넘치지 않는다',
        (tester) async {
      final w = _three()..server.unreadable.add('c');
      w.server.addMist('a', '12:30');
      await _open(tester, w, bulk: true, size: size, scale: scale, dark: dark);
      await tapOn(tester, find.byKey(ScheduleGroupCard.detailsKey));
      await tapOn(tester, _trash);
      await tapOn(tester, find.byKey(ScheduleGroupCard.titleKey));
      expect(_deleteSelected, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tapOn(tester, _chip('c'));
      expect(_retry, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tapOn(tester, _chip('a'));
      await tapOn(tester, _card.last);
      await waitWrites(tester, 1);
      expect(_editor, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
      await _addNew(tester, ScheduleDevice.led);
      await tester.ensureVisible(_targets);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.binding.handlePopRoute();
      await waitWrites(tester, 1);
    });
  }

  scheduleTest('빈 상자는 글자 2배·320 폭에서도 글이 잘리지 않는다', (tester) async {
    await _open(tester, ScheduleWorld(),
        deviceId: 'a', size: const Size(320, 640), scale: 2);
    final box = tester.getRect(find.byKey(IntegratedScheduleScreen.emptyKey));
    final text = tester.getRect(find.text(_empty));
    expect(
        box.contains(text.topLeft) && box.contains(text.bottomRight), isTrue);
    expect(tester.takeException(), isNull);
  });
}
