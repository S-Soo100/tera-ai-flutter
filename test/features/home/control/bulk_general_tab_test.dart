// 일괄 제어 시트의 일반 탭과 {실행 기기 선택} — 상태별로 무엇이 보이고 누구에게
// 무엇을 보내는지. 대상 계산은 bulk_targets_test, 전송·재시도는 bulk_control_test.
// ignore_for_file: implementation_imports
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/domain/mist_lock.dart';
import 'package:vivanaut/features/home/presentation/cage_control_actions.dart';
import 'package:vivanaut/features/home/presentation/control_pending.dart';
import 'package:vivanaut/features/home/presentation/device_run_providers.dart';
import 'package:vivanaut/features/home/presentation/widgets/auto_env_toggle.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_parts.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_schedule_tab.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_sheet.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_stepper.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/device_picker_page.dart';
import 'package:vivanaut/features/home/presentation/widgets/device_sheet_parts.dart';
import 'package:vivanaut/features/my_cage/domain/actuator_state.dart';
import 'package:vivanaut/features/my_cage/domain/device_settings.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';

import '../control_sheet_fixtures.dart' show FakeDeviceSettingsRepo, reading;
import 'bulk_sheet_fixtures.dart';
import 'schedule_sheet_fixtures.dart' show modalDetail, scheduleTest;

const _fan = ScheduleDevice.fan;
const _led = ScheduleDevice.led;
const _mat = ScheduleDevice.cool;
const _mist = ScheduleDevice.mist;
const _h = Duration(hours: 1);
const _m = Duration(minutes: 1);

final _next = find.byKey(ControlStepper.nextKey);
final _prev = find.byKey(ControlStepper.prevKey);
final _switch = find.byKey(DeviceSheetKeys.powerSwitch);
final _back = find.byKey(ControlSheetHeader.backKey);
final _modal = find.text('일괄 제어를 실행할까요?');

Future<void> _tap(WidgetTester tester, Finder f, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await tester.tap(f);
    await tester.pump();
  }
}

/// 전송·확인·이력 재조회까지.
Future<void> _finish(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

String _time(WidgetTester tester) =>
    tester.widget<ControlStepper>(find.byType(ControlStepper)).value;
bool _timeLocked(WidgetTester tester) =>
    tester.widget<ControlStepper>(find.byType(ControlStepper)).onNext == null;
ControlPowerRow _power(WidgetTester tester) =>
    tester.widget<ControlPowerRow>(find.byType(ControlPowerRow));
String _target(WidgetTester tester) =>
    tester.widget<ControlNavRow>(find.byType(ControlNavRow)).value;

Future<void> _openPicker(WidgetTester tester) async {
  await _tap(tester, find.byType(ControlNavRow));
  await tester.pump(const Duration(milliseconds: 50));
  expect(find.text('실행 기기 선택'), findsOneWidget);
}

Future<void> _toggle(WidgetTester tester, String id) =>
    _tap(tester, find.byKey(DevicePickerPage.rowKey(id)));

bool _checked(WidgetTester tester, String id) => tester
    .widget<DevicePickerRow>(find.byKey(DevicePickerPage.rowKey(id)))
    .checked;

void main() {
  setUpAll(() async {
    final fonts = FontLoader('Pretendard');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      fonts.addFont(rootBundle.load('assets/fonts/Pretendard-$w.otf'));
    }
    await fonts.load();
    final ko = jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
        as Map<String, dynamic>;
    EasyLocalization.logger.enableBuildModes = [];
    Localization.load(const Locale('ko'), translations: Translations(ko));
  });

  group('여는 함수', () {
    testWidgets('스위치가 꺼져 있으면 아무것도 열지 않는다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            ...w.overrides,
            integratedControlProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
              home: Consumer(
                  builder: (context, ref, _) => TextButton(
                      onPressed: () => openControlSheet(context, ref,
                          scope: const ControlScope.bulk(), device: _fan),
                      child: const Text('open'))))));
      await tester.tap(find.text('open'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(BulkControlSheet), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('제목은 기능마다 다르고 예약 탭과 오갈 수 있다', (tester) async {
      for (final (device, title) in [
        (_fan, '환기팬 일괄 제어'),
        (_led, 'LED 일괄 제어'),
        (_mat, '온열 매트 일괄 제어'),
        (_mist, '분무 일괄 제어'),
      ]) {
        await openBulk(tester, BulkWorld(['a', 'b']), device);
        expect(find.text(title), findsOneWidget);
        await _tap(tester, find.byKey(DeviceSheetKeys.scheduledTab));
        expect(find.byType(ControlScheduleTab), findsOneWidget);
        expect(find.byType(ControlPowerRow), findsNothing);
        await _tap(tester, find.byKey(DeviceSheetKeys.immediateTab));
        expect(find.byType(ControlScheduleTab), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
      await drainBulk(tester);
    });
  });

  group('켜고 끄기', () {
    testWidgets('모두 꺼짐 — 계속으로 시작하고, 고른 시간으로 한 실행을 켠다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c']);
      await openBulk(tester, w, _fan);
      expect(_target(tester), '전체 기기');
      expect(_time(tester), '계속');
      expect(find.text('꺼짐'), findsOneWidget);
      await _tap(tester, _prev);
      expect(_time(tester), '2시간');
      await tester.pump(const Duration(seconds: 3));
      expect(w.sent, isEmpty);

      await _tap(tester, _switch);
      await tester.pump(const Duration(milliseconds: 10));
      // 확인 대기 — 목표 상태 + shimmer, 다시 눌러도 나가지 않는다.
      expect(_power(tester).on, isTrue);
      expect(find.byKey(DeviceSheetKeys.loading), findsOneWidget);
      expect(_timeLocked(tester), isTrue);
      await tester.tap(_switch, warnIfMissed: false);
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'b:fan_on', 'c:fan_on']);
      expect({for (final c in w.sent) c.payload?['duration_ms']}, {7200000});
      expect({for (final c in w.sent) c.sourceId}, hasLength(1));
      expect(w.sent.first.sourceId, isNotNull);
      expect(_modal, findsNothing);
      expect(find.text('3대 켜짐'), findsOneWidget);
      expect(find.text('켜짐 · 1h 59m 뒤 종료'), findsOneWidget);
      expect(_time(tester), '2시간');
      expect(_timeLocked(tester), isTrue);
      expect(_target(tester), '전체 기기');
      await drainBulk(tester);
    });

    testWidgets('도는 일괄 실행에서 따로 켠 기기는 빠진다 — 끄기는 구성원에게만', (tester) async {
      final w = BulkWorld(['a', 'b', 'c']);
      for (final id in ['a', 'b', 'c']) {
        w.timer(id, _fan, _h * 2, _h, run: 'r1');
      }
      w.turnedOn('b', _fan, ago: _m); // 개별 켜기
      await openBulk(tester, w, _fan);
      expect(_target(tester), '선택된 기기(2)');
      expect(_power(tester).on, isTrue);
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:fan_off', 'c:fan_off']);
      expect(find.text('2대 꺼짐'), findsOneWidget);
      // B만 켜진 섞인 상태.
      expect(find.text('꺼짐'), findsOneWidget);
      expect(_target(tester), '전체 기기');
      await drainBulk(tester);
    });

    testWidgets('구성원을 개별로 껐으면 일괄 끄기가 다시 가지 않는다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c']);
      for (final id in ['a', 'b', 'c']) {
        w.turnedOn(id, _fan, sourceId: 'r1');
      }
      w.addHistory('b', 'fan_off', ago: _m);
      w.state['b'] = reading(led: ActuatorState.off);
      await openBulk(tester, w, _fan);
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:fan_off', 'c:fan_off']);
      await drainBulk(tester);
    });

    testWidgets("따로 켜진 '계속' 2대 + 꺼진 2대 — 꺼짐, 누르면 꺼진 곳만 켠다", (tester) async {
      final w = BulkWorld(['a', 'b', 'c', 'd'])
        ..turnedOn('a', _fan)
        ..turnedOn('b', _fan);
      await openBulk(tester, w, _fan);
      expect(find.text('꺼짐'), findsOneWidget);
      expect(_power(tester).on, isFalse);
      expect(_timeLocked(tester), isFalse);
      await _tap(tester, _switch);
      await _finish(tester);
      expect(_modal, findsNothing);
      expect(w.actions, ['c:fan_on', 'd:fan_on']);
      await drainBulk(tester);
    });

    testWidgets('켜진 2대만 고르면 켜짐, 누르면 끈다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c', 'd'])
        ..turnedOn('a', _fan)
        ..turnedOn('b', _fan);
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      await _toggle(tester, 'c');
      await _toggle(tester, 'd');
      await _tap(tester, _back);
      expect(w.sent, isEmpty, reason: '일괄 실행이 없으면 선택만 바뀐다');
      expect(_target(tester), '선택된 기기(2)');
      expect(find.text('켜짐'), findsOneWidget);
      expect(_timeLocked(tester), isFalse);
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:fan_off', 'b:fan_off']);
      await drainBulk(tester);
    });

    testWidgets("'꺼짐' 묶음만 고르면 꺼진 2대만 켠다", (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])..timer('c', _fan, _h, _m * 10);
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      await _tap(tester, find.byKey(DevicePickerPage.groupKey('on')));
      await _tap(tester, _back);
      expect(_target(tester), '환기팬 꺼진 기기만');
      expect(find.text('꺼짐'), findsOneWidget);
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'b:fan_on']);
      await drainBulk(tester);
    });

    testWidgets('끄기가 한 대 실패 — 그 기기만 남아 켜짐, 다시 누르면 그 기기만 끈다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c', 'd', 'e'])
        ..names['e'] = '거실'
        ..script['e'] = [kBusy, kBusy, kBusy];
      for (final id in w.ids) {
        w.turnedOn(id, _fan, sourceId: 'r1');
      }
      await openBulk(tester, w, _fan);
      await _tap(tester, _switch);
      await _finish(tester);
      // 네 대는 끝났고 한 대만 다시 보내는 중.
      expect(find.text('거실 다시 시도 중'), findsOneWidget);
      await _tap(tester, _switch);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(w.of('e'), hasLength(3));
      expect(find.text('거실 다시 시도 중'), findsNothing);
      expect(find.text("'거실' 기기 오류가 발생하여 4대만 껐습니다"), findsOneWidget);
      expect(_target(tester), '거실');
      expect(find.text('켜짐'), findsOneWidget);

      // 결과 안내는 4초 동안 시트 아래쪽을 덮는다.
      await tester.pump(const Duration(seconds: 4));
      w.sent.clear();
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['e:fan_off']);
      expect(find.text('꺼짐'), findsOneWidget);
      expect(_target(tester), '전체 기기');
      await drainBulk(tester);
    });

    testWidgets('모두 켜기 — 일찍 끝나는 팬은 껐다 켜고, 더 길거나 계속이면 그대로', (tester) async {
      final w = BulkWorld(['a', 'b', 'c', 'd', 'e'])
        ..timer('c', _fan, _h, _m * 30)
        ..timer('d', _fan, _h * 4, _h * 3)
        ..turnedOn('e', _fan);
      await openBulk(tester, w, _fan);
      await _tap(tester, _prev);
      expect(_time(tester), '2시간');
      await _tap(tester, _switch);
      await _finish(tester);
      final on = [
        for (final c in w.sent)
          if (c.action == 'fan_on') c
      ];
      expect([for (final c in on) c.id], unorderedEquals(['a', 'b', 'c']));
      expect({for (final c in on) c.payload?['duration_ms']}, {7200000});
      expect({for (final c in on) c.sourceId}, hasLength(1));
      expect([for (final c in w.of('c')) c.action], ['fan_off', 'fan_on']);
      expect(w.of('d'), isEmpty);
      expect(w.of('e'), isEmpty);
      // 새 실행의 구성원만 남는다. 건드리지 않은 곳은 이름을 밝힌다.
      expect(_target(tester), '선택된 기기(3)');
      expect(find.text('3대 켜짐 · 그대로 둠: D 사육장, E 사육장'), findsOneWidget);
      expect(find.text('켜짐 · 1h 59m 뒤 종료'), findsOneWidget);
      await drainBulk(tester);
    });

    testWidgets("고른 시간이 '계속'이면 켜진 팬도 끄지 않고 켜기 한 번", (tester) async {
      final w = BulkWorld(['a', 'c', 'e'])
        ..timer('c', _fan, _h, _m * 30)
        ..turnedOn('e', _fan);
      await openBulk(tester, w, _fan);
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, unorderedEquals(['a:fan_on', 'c:fan_on']));
      expect({for (final c in w.sent) c.payload}, {null});
      await drainBulk(tester);
    });

    testWidgets('앱을 막 켜 연결을 모름 — 확인 중이고 전원 꺼짐이라 하지 않는다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      for (final id in w.ids) {
        w.link[id] = ModuleLink.unknown;
      }
      await openBulk(tester, w, _fan);
      expect(_power(tester).label, '확인 중');
      expect(_power(tester).enabled, isFalse);
      expect(_timeLocked(tester), isTrue);
      await _tap(tester, _switch);
      expect(w.sent, isEmpty);
      await _openPicker(tester);
      expect(find.text('확인 중'), findsOneWidget);
      expect(find.text('기기 전원 꺼짐'), findsNothing);
      expect(find.text('환기팬 꺼짐'), findsNothing);
      await drainBulk(tester);
    });

    testWidgets('이력을 처음 읽는 동안에는 누르지 못하고, 읽으면 실행 구성원이 골라진다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])
        ..turnedOn('a', _fan, sourceId: 'r1')
        ..turnedOn('b', _fan, sourceId: 'r1')
        ..historyGate = Completer();
      await openBulk(tester, w, _fan);
      expect(_power(tester).label, '확인 중');
      await _tap(tester, _switch);
      await _tap(tester, find.byType(ControlNavRow));
      expect(find.text('실행 기기 선택'), findsNothing);
      expect(w.sent, isEmpty);
      w.historyGate!.complete();
      await _finish(tester);
      expect(_target(tester), '선택된 기기(2)');
      expect(find.text('켜짐'), findsOneWidget);
      await drainBulk(tester);
    });

    testWidgets('기기 목록을 읽는 중은 0대가 아니다', (tester) async {
      final w = BulkWorld(['a', 'b'])..setsGate = Completer();
      await openBulk(tester, w, _fan);
      expect(_power(tester).label, '확인 중');
      expect(find.text('이 기능을 쓸 수 있는 사육장이 없어요'), findsNothing);
      w.setsGate!.complete();
      await _finish(tester);
      expect(find.text('꺼짐'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      await openBulk(tester, BulkWorld([]), _fan);
      expect(find.text('이 기능을 쓸 수 있는 사육장이 없어요'), findsOneWidget);
      expect(find.byType(ControlPowerRow), findsNothing);
      await drainBulk(tester);
    });

    testWidgets('연 뒤 B가 끊김 — 전체 기기는 남은 기기, 모두 끊기면 잠긴다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c']);
      await openBulk(tester, w, _fan);
      w.setLink('b', ModuleLink.offline);
      await tester.pump();
      expect(_target(tester), '전체 기기');
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'c:fan_on']);

      w.sent.clear();
      w.setLink('a', ModuleLink.offline);
      w.setLink('c', ModuleLink.offline);
      await tester.pump();
      expect(_power(tester).label, '연결 끊김');
      expect(_power(tester).enabled, isFalse);
      await _tap(tester, _switch);
      expect(w.sent, isEmpty);
      await drainBulk(tester);
    });

    testWidgets('골라 둔 한 대가 끊기면 전체로 넘어가지 않고 잠긴다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c']);
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      await _toggle(tester, 'a');
      await _toggle(tester, 'c');
      await _tap(tester, _back);
      expect(_target(tester), 'B 사육장');
      w.setLink('b', ModuleLink.offline);
      await tester.pump();
      expect(_power(tester).enabled, isFalse);
      await _tap(tester, _switch);
      expect(w.sent, isEmpty);
      await drainBulk(tester);
    });

    testWidgets('구성원 B가 끊긴 채 끄기 — A만 끄고 B 이름을 밝힌다', (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..turnedOn('a', _fan, sourceId: 'r1')
        ..turnedOn('b', _fan, sourceId: 'r1')
        ..link['b'] = ModuleLink.offline;
      await openBulk(tester, w, _fan);
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:fan_off']);
      expect(find.text("'B 사육장' 연결 끊김으로 1대만 껐습니다"), findsOneWidget);
      await drainBulk(tester);
    });

    testWidgets('이미 다른 제어를 확인하는 기기가 있으면 스위치를 잠근다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      await openBulk(tester, w, _fan);
      expect(_power(tester).enabled, isTrue);
      w.container
          .read(controlPendingProvider('a').notifier)
          .begin(_led, null);
      await tester.pump();
      expect(_power(tester).enabled, isFalse);
      w.container.read(controlPendingProvider('a').notifier).cancel();
      await drainBulk(tester);
    });

    testWidgets('시트를 닫아도 다시 보내기와 결과 안내가 이어진다', (tester) async {
      final w = BulkWorld(['a', 'b'])..script['b'] = [kBusy];
      await openBulk(tester, w, _fan);
      await _tap(tester, _switch);
      await tester.pump(const Duration(milliseconds: 200));
      await _tap(tester, _back);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(BulkControlSheet), findsNothing);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(w.actions, ['a:fan_on', 'b:fan_on', 'b:fan_on']);
      expect(find.text('2대 켜짐'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await drainBulk(tester);
    });
  });

  group('스크린리더', () {
    testWidgets('전원 스위치는 글자와 함께, 누를 수 있다고 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      final w = BulkWorld(['a', 'b']);
      await openBulk(tester, w, _fan);
      expect(
          tester.getSemantics(_switch),
          containsSemantics(
              label: '꺼짐',
              isButton: true,
              hasToggledState: true,
              isToggled: false,
              hasEnabledState: true,
              isEnabled: true,
              hasTapAction: true));
      w.setLink('a', ModuleLink.offline);
      w.setLink('b', ModuleLink.offline);
      await settleSheet(tester);
      expect(tester.getSemantics(_switch),
          containsSemantics(hasEnabledState: true, isEnabled: false));
      handle.dispose();
      await drainBulk(tester);
    });
  });

  group('예약 작동 중', () {
    testWidgets('그 기기만 빠지고 나머지는 평소처럼', (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])
        ..turnedOn('b', _fan, source: 'schedule', sourceId: 's1');
      await openBulk(tester, w, _fan);
      expect(find.text('예약 일정이 작동 중입니다'), findsNothing);
      expect(_target(tester), '전체 기기');
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'c:fan_on']);
      await _openPicker(tester);
      expect(find.text('예약 작동 중'), findsOneWidget);
      await _toggle(tester, 'b');
      expect(_checked(tester, 'b'), isFalse);
      await drainBulk(tester);
    });

    testWidgets('고를 수 있는 기기가 없으면 카드가 보이고 끄기만 된다', (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..autoEnv = true
        ..turnedOn('a', _fan, source: 'schedule', sourceId: 's1')
        ..turnedOn('b', _fan, source: 'schedule', sourceId: 's2');
      await openBulk(tester, w, _fan);
      expect(find.text('예약 일정이 작동 중입니다'), findsOneWidget);
      expect(_power(tester).on, isTrue);
      expect(_timeLocked(tester), isTrue);
      expect(tester.widget<ControlNavRow>(find.byType(ControlNavRow)).onTap,
          isNull);
      expect(tester.widget<AutoEnvToggle>(find.byType(AutoEnvToggle)).enabled,
          isFalse);
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:fan_off', 'b:fan_off']);
      expect(find.text('예약 일정이 작동 중입니다'), findsNothing);
      expect(find.text('꺼짐'), findsOneWidget);
      await drainBulk(tester);
    });
  });

  group('남은 시간', () {
    testWidgets('끝 시각이 30초 다르면 함께, 5분 다르면 켜짐만', (tester) async {
      for (final (gap, label) in [
        (const Duration(seconds: 30), '켜짐 · 59m 59s 뒤 종료'),
        (_m * 5, '켜짐'),
      ]) {
        final w = BulkWorld(['a', 'b'])
          ..timer('a', _fan, _h * 2, _h, run: 'r1')
          ..timer('b', _fan, _h * 2, _h - gap, run: 'r1');
        await openBulk(tester, w, _fan);
        expect(find.text(label), findsOneWidget);
        expect(_time(tester), '2시간');
        await tester.pumpWidget(const SizedBox());
      }
      await drainBulk(tester);
    });

    testWidgets('이력을 못 읽었는데 켜짐 — 시간은 잠기고 끄기는 된다', (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..historyFails = true
        ..turnedOn('a', _fan)
        ..turnedOn('b', _fan);
      await openBulk(tester, w, _fan);
      expect(find.text('켜짐'), findsOneWidget);
      expect(_time(tester), '--');
      expect(_timeLocked(tester), isTrue);
      await _openPicker(tester);
      expect(find.text('계속 켜짐'), findsNothing, reason: '모름은 계속이 아니다');
      await _tap(tester, _back);
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:fan_off', 'b:fan_off']);
      await drainBulk(tester);
    });

    testWidgets("'계속' 실행 — 마지막 조작 1.5초 뒤 같은 실행으로 한 번씩", (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..turnedOn('a', _fan, sourceId: 'r1')
        ..turnedOn('b', _fan, sourceId: 'r1');
      await openBulk(tester, w, _fan);
      expect(_time(tester), '계속');
      await _tap(tester, _next);
      await tester.pump(const Duration(seconds: 1));
      await _tap(tester, _next);
      expect(_time(tester), '30분');
      await tester.pump(const Duration(milliseconds: 1400));
      expect(w.sent, isEmpty);
      await tester.pump(const Duration(milliseconds: 100));
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'b:fan_on']);
      expect({for (final c in w.sent) (c.payload?['duration_ms'], c.sourceId)},
          {(1800000, 'r1')});
      expect(find.text('켜짐 · 29m 58s 뒤 종료'), findsOneWidget);
      expect(_timeLocked(tester), isTrue);
      await drainBulk(tester);
    });

    testWidgets("따로 켠 '계속' — 고른 시간을 새 실행 하나로 묶어 보낸다", (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..turnedOn('a', _fan)
        ..turnedOn('b', _fan);
      await openBulk(tester, w, _fan);
      expect(_time(tester), '계속');
      expect(_timeLocked(tester), isFalse);
      await _tap(tester, _next, 2);
      expect(_time(tester), '30분');
      await tester.pump(const Duration(milliseconds: 1500));
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'b:fan_on'], reason: '끄지 않고 바꾼다');
      expect({for (final c in w.sent) c.payload?['duration_ms']}, {1800000});
      expect({for (final c in w.sent) c.sourceId}, hasLength(1));
      expect(w.sent.first.sourceId, isNotNull);
      expect(find.text('켜짐 · 29m 58s 뒤 종료'), findsOneWidget);
      expect(_timeLocked(tester), isTrue);
      await drainBulk(tester);
    });

    testWidgets('따로 켜진 것 중 타이머·자동 환기·방금 끝난 것이 있으면 잠근다', (tester) async {
      for (final setUp in <void Function(BulkWorld)>[
        (w) => w.timer('b', _fan, _h, _m * 30),
        (w) => w.turnedOn('b', _fan, source: 'auto', duration: _h),
        (w) => w.turnedOn('b', _fan, source: 'auto'),
        (w) => w.timer('b', _fan, _h, const Duration(seconds: -5)),
      ]) {
        final w = BulkWorld(['a', 'b'])..turnedOn('a', _fan);
        setUp(w);
        await openBulk(tester, w, _fan);
        expect(_power(tester).on, isTrue);
        expect(_timeLocked(tester), isTrue);
        await tester.pumpWidget(const SizedBox());
      }
      await drainBulk(tester);
    });

    testWidgets("따로 켠 '계속' — 기다리는 사이 다른 폰이 타이머를 걸면 되돌린다", (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..turnedOn('a', _fan)
        ..turnedOn('b', _fan);
      await openBulk(tester, w, _fan);
      await _tap(tester, _next);
      w.addHistory('b', 'fan_on', duration: _h);
      w.container.invalidate(deviceActivitiesProvider('b'));
      await tester.pump(const Duration(milliseconds: 1500));
      await _finish(tester);
      expect(w.sent, isEmpty);
      await drainBulk(tester);
    });

    testWidgets("따로 켠 '계속' — 예약과 겹치면 묻고, 취소하면 되돌린다", (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..turnedOn('a', _fan)
        ..turnedOn('b', _fan);
      w.schedules['b'] = [scheduleIn('s', ScheduleAction.fanOn, _h)];
      await openBulk(tester, w, _fan);
      await _tap(tester, _prev);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_modal, findsOneWidget);
      await _tap(tester, find.text('취소'));
      await _finish(tester);
      expect(w.sent, isEmpty);
      expect(_time(tester), '계속');
      expect(_timeLocked(tester), isFalse);
      await drainBulk(tester);
    });

    testWidgets("따로 켠 '계속' — 한 대만 실패하면 선택에 남아 함께 꺼진다", (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])
        ..turnedOn('a', _fan)
        ..turnedOn('b', _fan)
        ..turnedOn('c', _fan)
        ..script['b'] = [kBusy, kBusy, kBusy];
      await openBulk(tester, w, _fan);
      await _tap(tester, _next, 2);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(w.of('b'), hasLength(3));
      expect(_target(tester), '전체 기기');
      expect(find.text('켜짐'), findsOneWidget, reason: '함께 끝나지 않는다');
      expect(_time(tester), '--', reason: '30분과 계속이 섞였다');
      expect(_timeLocked(tester), isTrue);
      w.sent.clear();
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:fan_off', 'b:fan_off', 'c:fan_off']);
      await drainBulk(tester);
    });

    testWidgets('한 대만 실패한 뒤 바뀐 기기가 끊기면 — 나머지를 끄고 끊긴 곳을 알린다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])
        ..turnedOn('a', _fan)
        ..turnedOn('b', _fan)
        ..turnedOn('c', _fan)
        ..script['b'] = [kBusy, kBusy, kBusy];
      await openBulk(tester, w, _fan);
      await _tap(tester, _next, 2);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      w.setLink('a', ModuleLink.offline);
      await _finish(tester);
      expect(_target(tester), '전체 기기', reason: '끊긴 a는 고를 수 없다');
      w.sent.clear();
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, containsAll(['b:fan_off', 'c:fan_off']));
      expect(find.textContaining('A 사육장'), findsWidgets,
          reason: '끄지 못한 a를 알린다');
      await drainBulk(tester);
    });

    testWidgets('시간을 바꾸지 못한 한 대만 골라 다시 바꿀 수 있다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])
        ..turnedOn('a', _fan)
        ..turnedOn('b', _fan)
        ..turnedOn('c', _fan)
        ..script['b'] = [kBusy, kBusy, kBusy];
      await openBulk(tester, w, _fan);
      await _tap(tester, _next, 2);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      w.sent.clear();
      await _openPicker(tester);
      await _toggle(tester, 'a');
      await _toggle(tester, 'c');
      await _tap(tester, _back);
      expect(w.sent, isEmpty);
      expect(_target(tester), 'B 사육장');
      expect(_time(tester), '계속');
      expect(_timeLocked(tester), isFalse);
      await _tap(tester, _next, 2);
      await tester.pump(const Duration(milliseconds: 1500));
      await _finish(tester);
      expect(w.actions, ['b:fan_on']);
      expect(w.sent.single.payload?['duration_ms'], 1800000);
      expect(_target(tester), 'B 사육장');
      await drainBulk(tester);
    });

    testWidgets('기다리는 사이 남은 시간을 모르게 되면 보내지 않고 되돌린다', (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..turnedOn('a', _fan, sourceId: 'r1')
        ..turnedOn('b', _fan, sourceId: 'r1');
      await openBulk(tester, w, _fan);
      await _tap(tester, _next);
      w.historyFails = true;
      w.container.invalidate(deviceActivitiesProvider('b'));
      await tester.pump(const Duration(milliseconds: 1500));
      await _finish(tester);
      expect(w.sent, isEmpty);
      expect(_timeLocked(tester), isTrue);
      await drainBulk(tester);
    });

    testWidgets('켠 뒤 이력이 늦게 와도 옛 시간이 아니라 고른 시간이 보이고 선택은 잠긴다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      for (final id in w.ids) {
        w.addHistory(id, 'fan_on', ago: _h * 5, duration: _m * 30);
      }
      await openBulk(tester, w, _fan);
      await _tap(tester, _prev);
      await _tap(tester, _switch);
      await tester.pump();
      w.historyGate = Completer();
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'b:fan_on']);
      expect(_time(tester), '2시간');
      await _openPicker(tester);
      // 결과 안내가 맨 아래 줄을 덮고 있어 윗줄로 본다.
      await _toggle(tester, 'a');
      expect(_checked(tester, 'a'), isTrue);
      w.historyGate!.complete();
      await _finish(tester);
      await _toggle(tester, 'a');
      await _tap(tester, _back);
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'b:fan_on', 'a:fan_off']);
      await drainBulk(tester);
    });

    testWidgets("'계속' 실행의 시간 변경이 실패하면 값을 되돌린다", (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..turnedOn('a', _fan, sourceId: 'r1')
        ..turnedOn('b', _fan, sourceId: 'r1')
        ..script['a'] = [kBusy, kBusy, kBusy]
        ..script['b'] = [kBusy, kBusy, kBusy];
      await openBulk(tester, w, _fan);
      await _tap(tester, _next);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(w.sent, hasLength(6));
      expect(_time(tester), '계속');
      expect(_timeLocked(tester), isFalse);
      await drainBulk(tester);
    });

    testWidgets('1.5초를 기다리는 동안 닫거나 예약 탭으로 가면 보내지 않는다', (tester) async {
      for (final leave in [
        _back,
        find.byKey(DeviceSheetKeys.scheduledTab),
      ]) {
        final w = BulkWorld(['a', 'b'])
          ..turnedOn('a', _fan, sourceId: 'r1')
          ..turnedOn('b', _fan, sourceId: 'r1');
        await openBulk(tester, w, _fan);
        await _tap(tester, _next);
        await _tap(tester, leave);
        await settleSheet(tester);
        await tester.pump(const Duration(seconds: 3));
        expect(w.sent, isEmpty);
        await tester.pumpWidget(const SizedBox());
      }
      await drainBulk(tester);
    });
  });

  group('실행 중 기기 바꾸기', () {
    BulkWorld running({Duration left = _h, ScheduleDevice d = _fan}) =>
        BulkWorld(['a', 'b', 'c'])
          ..timer('a', d, _h * 2, left, run: 'r1')
          ..timer('b', d, _h * 2, left, run: 'r1');

    testWidgets('1시간 남았을 때 C를 더하면 C만 같은 실행으로 남은 시간만큼', (tester) async {
      final w = running();
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      expect(_checked(tester, 'a'), isTrue);
      expect(_checked(tester, 'c'), isFalse);
      await _toggle(tester, 'c');
      expect(w.sent, isEmpty, reason: '뒤로 갈 때 한 번에 적용한다');
      await _tap(tester, _back);
      await _finish(tester);
      expect(w.actions, ['c:fan_on']);
      expect(w.sent.single.sourceId, 'r1');
      expect(w.sent.single.payload?['duration_ms'],
          inInclusiveRange(3595000, 3600000));
      expect(_target(tester), '전체 기기');
      expect(find.textContaining('뒤 종료'), findsOneWidget);
      await drainBulk(tester);
    });

    testWidgets('A를 빼면 A만 끄고 나머지는 그대로', (tester) async {
      final w = running();
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      await _toggle(tester, 'c');
      await _toggle(tester, 'c');
      await _toggle(tester, 'a');
      await _tap(tester, _back);
      await _finish(tester);
      expect(w.actions, ['a:fan_off']);
      expect(_target(tester), 'B 사육장');
      expect(find.textContaining('뒤 종료'), findsOneWidget);
      await drainBulk(tester);
    });

    testWidgets('한 대를 빼고 한 대를 더하면 둘 다 알린다', (tester) async {
      final w = running();
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      await _toggle(tester, 'a');
      await _toggle(tester, 'c');
      await _tap(tester, _back);
      await _finish(tester);
      expect(w.actions, unorderedEquals(['a:fan_off', 'c:fan_on']));
      expect(find.text('1대 꺼짐\n1대 켜짐'), findsOneWidget);
      await drainBulk(tester);
    });

    testWidgets('켜는 도중에 연 선택 화면은 끝날 때까지 잠기고, 그 뒤 뺀 기기를 끈다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])..script['c'] = [kBusy];
      await openBulk(tester, w, _fan);
      await _tap(tester, _switch);
      await tester.pump(const Duration(milliseconds: 10));
      await _openPicker(tester);
      await _toggle(tester, 'b');
      expect(_checked(tester, 'b'), isTrue);
      await _finish(tester);
      expect(find.text('다시 시도 중'), findsOneWidget);
      await _toggle(tester, 'b');
      expect(_checked(tester, 'b'), isTrue);
      await tester.pump(const Duration(seconds: 1));
      await _finish(tester);
      expect(find.text('다시 시도 중'), findsNothing);
      await _toggle(tester, 'b');
      expect(_checked(tester, 'b'), isFalse);
      w.sent.clear();
      await _tap(tester, _back);
      await _finish(tester);
      expect(w.actions, ['b:fan_off']);
      await drainBulk(tester);
    });

    testWidgets('바뀐 것이 없으면 아무것도 보내지 않는다', (tester) async {
      final w = running();
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      await _tap(tester, _back);
      await _finish(tester);
      expect(w.sent, isEmpty);
      await drainBulk(tester);
    });

    testWidgets('고르는 사이 다른 폰이 끈 구성원을 다시 켜지 않는다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c', 'd']);
      for (final id in ['a', 'b', 'c']) {
        w.timer(id, _fan, _h * 2, _h, run: 'r1');
      }
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      w.addHistory('b', 'fan_off');
      w.report('b', _fan, ActuatorState.off);
      await _finish(tester);
      await _toggle(tester, 'd');
      await _tap(tester, _back);
      await _finish(tester);
      expect(w.actions, ['d:fan_on']);
      await drainBulk(tester);
    });

    testWidgets('고르는 사이 실행이 끝났으면 보내지 않는다', (tester) async {
      final w = running();
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      for (final id in ['a', 'b']) {
        w.addHistory(id, 'fan_off');
        w.report(id, _fan, ActuatorState.off);
      }
      await _finish(tester);
      await _toggle(tester, 'c');
      await _tap(tester, _back);
      await _finish(tester);
      expect(w.sent, isEmpty);
      await drainBulk(tester);
    });

    testWidgets('10초도 안 남았으면 더하지 않고 알린다', (tester) async {
      final w = running(left: const Duration(seconds: 9));
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      await _toggle(tester, 'c');
      await _tap(tester, _back);
      await tester.pump(const Duration(milliseconds: 100));
      expect(w.sent, isEmpty);
      expect(find.text('곧 꺼질 예정이라 사육장을 더하지 않았어요'), findsOneWidget);
      expect(_target(tester), isNot('전체 기기'));
      await drainBulk(tester);
    });

    testWidgets("'계속' 실행에 더하면 시간 없이, 남은 시간을 모르면 더하지 않는다", (tester) async {
      final w = BulkWorld(['a', 'b', 'c', 'd'])
        ..turnedOn('a', _fan, sourceId: 'r1')
        ..turnedOn('b', _fan, sourceId: 'r1');
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      await _toggle(tester, 'c');
      await _tap(tester, _back);
      await _finish(tester);
      expect(w.actions, ['c:fan_on']);
      expect(w.sent.single.payload, isNull);

      // 재조회가 실패해 '계속'인지 '모름'인지 알 수 없다.
      w.sent.clear();
      w.historyFails = true;
      for (final id in ['a', 'b', 'c']) {
        w.container.invalidate(deviceActivitiesProvider(id));
      }
      await _finish(tester);
      await _openPicker(tester);
      await _toggle(tester, 'd');
      await _tap(tester, _back);
      await _finish(tester);
      expect(w.sent, isEmpty);
      expect(
          find.text('남은 시간을 확인하지 못해 사육장을 더하지 않았어요'), findsOneWidget);
      await drainBulk(tester);
    });

    testWidgets('따로 켜져 타이머가 도는 팬은 껐다 켜서 더한다', (tester) async {
      final w = running()..timer('c', _fan, _h, _m * 10);
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      await _toggle(tester, 'c');
      await _tap(tester, _back);
      await _finish(tester);
      expect(w.actions, ['c:fan_off', 'c:fan_on']);
      await drainBulk(tester);
    });

    testWidgets('바깥을 누르거나 시스템 뒤로 가기도 이전 화면으로 가며 적용한다', (tester) async {
      for (final leave in <Future<void> Function()>[
        () => tester.tapAt(const Offset(200, 20)),
        () async => tester.binding.handlePopRoute(),
        () => tester.fling(
            find.byKey(DevicePickerTop.grabberKey), const Offset(0, 200), 1000),
      ]) {
        final w = running();
        await openBulk(tester, w, _fan);
        await _openPicker(tester);
        await _toggle(tester, 'c');
        await leave();
        await _finish(tester);
        expect(find.byType(BulkControlSheet), findsOneWidget);
        expect(find.text('환기팬 일괄 제어'), findsOneWidget);
        expect(w.actions, ['c:fan_on']);
        await tester.pumpWidget(const SizedBox());
      }
      await drainBulk(tester);
    });

    testWidgets('바가 없는 첫 화면은 끌어서 닫히지 않고, 바깥을 누르면 닫힌다', (tester) async {
      await openBulk(tester, BulkWorld(['a', 'b']), _fan);
      await tester.fling(
          find.text('환기팬 일괄 제어'), const Offset(0, 300), 2000);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(BulkControlSheet), findsOneWidget);
      await tester.tapAt(const Offset(200, 20));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(BulkControlSheet), findsNothing);
      await drainBulk(tester);
    });
  });

  group('실행 기기 선택', () {
    testWidgets('묶음과 사육장별 남은 시간', (tester) async {
      final w = BulkWorld(['a', 'b', 'c', 'd', 'e', 'f'])
        ..timer('b', _fan, _h * 2, _m * 80 + const Duration(seconds: 30))
        ..turnedOn('c', _fan)
        ..turnedOn('d', _fan, source: 'auto', duration: _m * 65)
        ..link['e'] = ModuleLink.offline
        ..link['f'] = ModuleLink.unknown;
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      for (final t in [
        '환기팬 꺼짐',
        '환기팬 켜짐',
        '기기 전원 꺼짐',
        '확인 중',
        '1h 20m 뒤 꺼짐',
        '계속 켜짐',
        '자동 환기로 켜짐',
      ]) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      expect(find.text('예약 작동 중'), findsNothing);
      expect(find.text('전체 취소'), findsNWidgets(2));
      await _toggle(tester, 'e');
      expect(_checked(tester, 'e'), isFalse);
      await drainBulk(tester);
    });

    testWidgets('마지막 한 대는 풀리지 않고, 전체 취소는 첫 기기를 남긴다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])..turnedOn('c', _fan);
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      await _tap(tester, find.byKey(DevicePickerPage.groupKey('off')));
      expect([for (final id in w.ids) _checked(tester, id)],
          [false, false, true]);
      expect(find.text('전체 선택'), findsOneWidget);
      await _toggle(tester, 'c');
      expect(_checked(tester, 'c'), isTrue);
      await _tap(tester, find.byKey(DevicePickerPage.groupKey('off')));
      await _tap(tester, find.byKey(DevicePickerPage.groupKey('on')));
      await _tap(tester, find.byKey(DevicePickerPage.groupKey('off')));
      expect([for (final id in w.ids) _checked(tester, id)],
          [true, false, false]);
      await _tap(tester, _back);
      expect(_target(tester), 'A 사육장');
      await drainBulk(tester);
    });

    testWidgets('긴 이름은 선택 화면에 다 보이고 시트에는 6글자까지', (tester) async {
      final w = BulkWorld(['a', 'b'])..names['a'] = '레오파드 사육장';
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      expect(find.text('레오파드 사육장'), findsOneWidget);
      await _toggle(tester, 'b');
      await _tap(tester, _back);
      expect(_target(tester), '레오파드 사육 ···');
      await drainBulk(tester);
    });

    testWidgets('다시 전부 고르면 전체 기기이고, 닫았다 열면 기억하지 않는다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      await _toggle(tester, 'b');
      await _tap(tester, _back);
      expect(_target(tester), 'A 사육장');
      await _tap(tester, _back);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('open'));
      await tester.pump();
      await settleSheet(tester);
      expect(_target(tester), '전체 기기');
      await drainBulk(tester);
    });
  });

  group('예약과 겹침', () {
    /// 정오에 [w]를 열어 시간을 [steps]번 넘기고 켠다.
    Future<void> turnOn(WidgetTester tester, BulkWorld w, ScheduleDevice d,
        [int steps = 0]) async {
      await openBulk(tester, w, d);
      await _tap(tester, _next, steps);
      await _tap(tester, _switch);
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> confirm(WidgetTester tester) async {
      await _tap(tester, find.text('일괄 제어 실행'));
      await tester.pump(const Duration(milliseconds: 300));
    }

    scheduleTest('1시간 뒤 예약 + 2시간이면 묻고, 실행하면 켠다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      w.schedules['b'] = [scheduleIn('s', ScheduleAction.fanOn, _h)];
      await turnOn(tester, w, _fan, 4);
      expect(_modal, findsOneWidget);
      expect(modalDetail(tester),
          "'B 사육장'의 13:00 예약과 시간이 겹칩니다. 일괄 제어가 끝나면 예약대로 이어집니다");
      expect(w.sent, isEmpty);
      await confirm(tester);
      expect(_modal, findsNothing, reason: '달라진 것이 없으면 다시 묻지 않는다');
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'b:fan_on']);
    });

    scheduleTest('겹치지 않으면 묻지 않는다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      w.schedules['b'] = [scheduleIn('s', ScheduleAction.fanOn, _h)];
      await turnOn(tester, w, _fan, 2);
      expect(_modal, findsNothing);
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'b:fan_on']);
    });

    scheduleTest("'계속'도 예약의 끄기가 있으면 묻는다", (tester) async {
      final w = BulkWorld(['a', 'b']);
      w.schedules['b'] = [
        scheduleIn('on', ScheduleAction.fanOn, _h),
        scheduleIn('off', ScheduleAction.fanOff, _h * 8),
      ];
      await turnOn(tester, w, _fan);
      expect(_modal, findsOneWidget);
      expect(modalDetail(tester), "'B 사육장'의 예약에 따라 20:00에 꺼집니다");
      expect(w.sent, isEmpty);
      await confirm(tester);
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'b:fan_on']);
    });

    scheduleTest("'계속' — 끄기가 없는 예약은 묻지 않는다", (tester) async {
      final w = BulkWorld(['a', 'b']);
      w.schedules['b'] = [scheduleIn('s', ScheduleAction.fanOn, _h)];
      await turnOn(tester, w, _fan);
      expect(_modal, findsNothing);
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'b:fan_on']);
    });

    scheduleTest('취소하면 보내지 않고 꺼진 채다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      w.schedules['b'] = [scheduleIn('s', ScheduleAction.fanOn, _h)];
      await turnOn(tester, w, _fan, 4);
      await _tap(tester, find.text('취소'));
      await _finish(tester);
      expect(w.sent, isEmpty);
      expect(_power(tester).on, isFalse);
      expect(_power(tester).enabled, isTrue);
    });

    scheduleTest('예약을 못 읽은 곳은 이름을 밝혀 묻고, 실행하면 켠다', (tester) async {
      final w = BulkWorld(['a', 'b'])..schedulesDown.add('b');
      await turnOn(tester, w, _fan);
      expect(_modal, findsOneWidget);
      expect(modalDetail(tester),
          "'B 사육장'의 예약을 확인하지 못했습니다. 겹치는 예약이 있을 수 있습니다");
      expect(w.sent, isEmpty);
      await confirm(tester);
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'b:fan_on']);
    });

    scheduleTest('5초 안에 답이 없는 곳만 못 읽은 것이다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      w.schedules['a'] = [scheduleIn('s', ScheduleAction.fanOn, _h)];
      w.schedulesDelay['b'] = const Duration(seconds: 8);
      await turnOn(tester, w, _fan, 4);
      await tester.pump(const Duration(seconds: 4));
      expect(_modal, findsNothing);
      expect(_power(tester).enabled, isFalse);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 300));
      expect(modalDetail(tester).split('\n'), [
        startsWith("'B 사육장'의 예약을 확인하지 못했습니다"),
        startsWith("'A 사육장'의 13:00 예약과"),
      ]);
      expect(w.sent, isEmpty);
    });

    scheduleTest('고르지 않은 기기의 예약은 못 읽어도 묻지 않는다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])..schedulesDown.add('c');
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      await _toggle(tester, 'c');
      await _tap(tester, _back);
      await _tap(tester, _switch);
      await _finish(tester);
      expect(_modal, findsNothing);
      expect(w.actions, ['a:fan_on', 'b:fan_on']);
    });

    scheduleTest('시트를 연 뒤 생긴 예약도 본다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      await openBulk(tester, w, _fan);
      w.schedules['a'] = [scheduleIn('s', ScheduleAction.fanOff, _h)];
      await _tap(tester, _switch);
      await tester.pump(const Duration(milliseconds: 300));
      expect(modalDetail(tester), "'A 사육장'의 예약에 따라 13:00에 꺼집니다");
    });

    scheduleTest('막 지났지만 아직 실행 전인 예약이 이어받는다고 알린다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      w.schedules['b'] = [
        scheduleIn('on', ScheduleAction.fanOn, -_m),
        scheduleIn('off', ScheduleAction.fanOff, _h * 8),
      ];
      await turnOn(tester, w, _fan, 2);
      expect(modalDetail(tester),
          "'B 사육장'의 11:59 예약과 시간이 겹칩니다. 예약이 실행되면 20:00에 꺼집니다");
    });

    scheduleTest('창을 연 채 예약 시각이 지나면 바뀐 내용으로 다시 묻는다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      w.schedules['b'] = [
        scheduleIn('on', ScheduleAction.fanOn, _m * 5),
        scheduleIn('off', ScheduleAction.fanOff, _h * 8),
      ];
      await turnOn(tester, w, _fan, 2);
      expect(modalDetail(tester), endsWith('일괄 제어가 끝나면 예약대로 이어집니다'));
      await tester.pump(_m * 6);
      await confirm(tester);
      expect(w.sent, isEmpty);
      expect(modalDetail(tester),
          "'B 사육장'의 12:05 예약과 시간이 겹칩니다. 예약이 실행되면 20:00에 꺼집니다");
      await confirm(tester);
      await _finish(tester);
      expect(w.actions, ['a:fan_on', 'b:fan_on']);
    });

    group('예약을 읽는 동안', () {
      BulkWorld slow(Duration delay) =>
          BulkWorld(['a', 'b'])..schedulesDelay['a'] = delay;
      Future<void> press(WidgetTester tester, BulkWorld w) async {
        await openBulk(tester, w, _fan);
        await _tap(tester, _switch);
      }

      scheduleTest('0.3초가 지나면 상태는 그대로 두고 기다림을 보인다', (tester) async {
        final w = slow(const Duration(seconds: 2));
        await press(tester, w);
        await tester.pump(const Duration(milliseconds: 250));
        expect(_power(tester).loading, isFalse);
        await tester.pump(const Duration(milliseconds: 100));
        expect(_power(tester).loading, isTrue);
        expect(_power(tester).on, isFalse);
        expect(_power(tester).label, '꺼짐');
        expect(w.sent, isEmpty);
        await tester.pump(const Duration(seconds: 2));
        await _finish(tester);
        expect(_power(tester).loading, isFalse);
        expect(_power(tester).on, isTrue);
      });

      scheduleTest('빨리 오면 보이지 않는다', (tester) async {
        final w = slow(const Duration(milliseconds: 200));
        w.schedules['a'] = [scheduleIn('off', ScheduleAction.fanOff, _h)];
        await press(tester, w);
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          expect(_power(tester).loading, isFalse);
        }
        expect(_modal, findsOneWidget);
      });

      scheduleTest('창이 뜨면 꺼지고 취소한 뒤에도 꺼져 있다', (tester) async {
        final w = slow(const Duration(seconds: 1))..schedulesDown.add('a');
        await press(tester, w);
        await tester.pump(const Duration(milliseconds: 500));
        expect(_power(tester).loading, isTrue);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 300));
        expect(_modal, findsOneWidget);
        expect(_power(tester).loading, isFalse);
        await _tap(tester, find.text('취소'));
        await _finish(tester);
        expect(_power(tester).loading, isFalse);
        expect(_power(tester).enabled, isTrue);
      });

      for (final wait in [100, 500]) {
        testWidgets('$wait밀리초에 시트가 사라져도 타이머가 남지 않는다', (tester) async {
          final w = slow(const Duration(milliseconds: 600));
          await press(tester, w);
          await tester.pump(Duration(milliseconds: wait));
          await tester.pumpWidget(const SizedBox());
          // 예약 응답만 흘려보낸다. 남은 타이머가 있으면 테스트가 실패한다.
          await tester.pump(const Duration(milliseconds: 600));
          expect(tester.takeException(), isNull);
          expect(w.sent, isEmpty);
        });
      }
    });

    group('묻는 사이 연결된 기기', () {
      BulkWorld world({required bool overlaps}) {
        final w = BulkWorld(['a', 'b'])..link['a'] = ModuleLink.offline;
        final off = [scheduleIn('off', ScheduleAction.fanOff, _h)];
        w.schedules['b'] = off;
        if (overlaps) w.schedules['a'] = off;
        return w;
      }

      Future<void> joinAndConfirm(WidgetTester tester, BulkWorld w) async {
        await turnOn(tester, w, _fan);
        expect(modalDetail(tester), startsWith("'B 사육장'의 예약에"));
        w.setLink('a', ModuleLink.online);
        await tester.pump();
        await confirm(tester);
      }

      scheduleTest('겹치면 그 기기만 다시 묻고 함께 켠다', (tester) async {
        final w = world(overlaps: true);
        await joinAndConfirm(tester, w);
        expect(w.sent, isEmpty);
        expect(modalDetail(tester), "'A 사육장'의 예약에 따라 13:00에 꺼집니다");
        await confirm(tester);
        await _finish(tester);
        expect(w.actions, ['a:fan_on', 'b:fan_on']);
      });

      scheduleTest('다시 물었을 때 취소하면 아무것도 보내지 않는다', (tester) async {
        final w = world(overlaps: true);
        await joinAndConfirm(tester, w);
        await _tap(tester, find.text('취소'));
        await _finish(tester);
        expect(w.sent, isEmpty);
      });

      scheduleTest('겹치지 않으면 창 없이 함께 켠다', (tester) async {
        final w = world(overlaps: false);
        await joinAndConfirm(tester, w);
        expect(_modal, findsNothing);
        await _finish(tester);
        expect(w.actions, ['a:fan_on', 'b:fan_on']);
      });

      scheduleTest('도는 묶음에 더할 때도 다시 묻는다', (tester) async {
        final w = BulkWorld(['a', 'b', 'c', 'd'])
          ..timer('a', _fan, _h * 2, _h, run: 'r1')
          ..timer('b', _fan, _h * 2, _h, run: 'r1');
        for (final id in ['c', 'd']) {
          w.schedules[id] = [scheduleIn('s', ScheduleAction.fanOn, _m * 30)];
        }
        await openBulk(tester, w, _fan);
        await _openPicker(tester);
        await _toggle(tester, 'c');
        await _toggle(tester, 'd');
        w.setLink('c', ModuleLink.offline);
        await tester.pump();
        await _tap(tester, _back);
        await tester.pump(const Duration(milliseconds: 300));
        expect(modalDetail(tester), startsWith("'D 사육장'의 12:30"));
        w.setLink('c', ModuleLink.online);
        await tester.pump();
        await confirm(tester);
        expect(w.sent, isEmpty);
        expect(modalDetail(tester), startsWith("'C 사육장'의 12:30"));
        await confirm(tester);
        await _finish(tester);
        expect(w.actions, unorderedEquals(['c:fan_on', 'd:fan_on']));
      });
    });

    scheduleTest('폭 320·글자 2배에서 줄이 많아도 버튼이 남는다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c', 'd'])..schedulesDown.add('d');
      for (final (i, id) in ['a', 'b', 'c'].indexed) {
        w.schedules[id] = [
          scheduleIn('off', ScheduleAction.fanOff, _h * (i + 2))
        ];
      }
      await openBulk(tester, w, _fan, width: 320, height: 640, textScale: 2);
      await tester.ensureVisible(_switch);
      await _tap(tester, _switch);
      await tester.pump(const Duration(milliseconds: 300));
      expect(modalDetail(tester).split('\n'), hasLength(4));
      expect(tester.takeException(), isNull);
      expect(find.text('일괄 제어 실행').hitTestable(), findsOneWidget);
    });

    scheduleTest('예약을 읽는 사이 시트를 닫으면 보내지 않는다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      await openBulk(tester, w, _fan);
      w.schedulesDelay['a'] = const Duration(seconds: 2);
      await _tap(tester, _switch);
      await _tap(tester, _back);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(BulkControlSheet), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await _finish(tester);
      expect(_modal, findsNothing);
      expect(w.sent, isEmpty);
    });

    // 11:40부터 도는 타이머가 11:50 예약을 건너뛰었다. 팬은 껐다 켜서 서버가 새
    // 구간으로 본다.
    for (final (d, says) in [
      (_led, "11:50 예약과 시간이 겹칩니다. 일괄 제어가 끝나면 예약대로 이어집니다"),
      (_fan, "11:50 예약 시간 중입니다. 일괄 제어가 끝나면 꺼지고 다음 예약부터 실행됩니다"),
    ]) {
      scheduleTest('도는 일괄 타이머를 늘릴 때 — ${d.name}', (tester) async {
        final w = BulkWorld(['a', 'b'])..timer('b', d, _h, _m * 40, run: 'r0');
        w.schedules['b'] = [
          scheduleIn('on', d.onAction, -_m * 10, ran: true),
          scheduleIn('off', d.offAction!, _h * 8),
        ];
        await openBulk(tester, w, d);
        while (_time(tester) != '2시간') {
          await _tap(tester, _next);
        }
        await _tap(tester, _switch);
        await tester.pump(const Duration(milliseconds: 300));
        expect(modalDetail(tester), "'B 사육장'의 $says");
      });
    }

    scheduleTest("'계속' 실행을 시간으로 바꿀 때도 묻고, 취소하면 되돌린다", (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..turnedOn('a', _fan, sourceId: 'r1')
        ..turnedOn('b', _fan, sourceId: 'r1');
      w.schedules['b'] = [scheduleIn('s', ScheduleAction.fanOn, _h)];
      await openBulk(tester, w, _fan);
      await _tap(tester, _prev);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_modal, findsOneWidget);
      await _tap(tester, find.text('취소'));
      await _finish(tester);
      expect(w.sent, isEmpty);
      expect(_time(tester), '계속');
    });

    scheduleTest('시간을 되돌리고 밝기만 바꾸면 묻지 않는다', (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..turnedOn('a', _led, sourceId: 'r1')
        ..turnedOn('b', _led, sourceId: 'r1');
      w.schedules['b'] = [scheduleIn('off', ScheduleAction.ledOff, _h)];
      await openBulk(tester, w, _led);
      await _tap(tester, _next);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(40);
      await tester.pump();
      tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(40);
      await _tap(tester, _prev);
      expect(_time(tester), '계속');
      await tester.pump(const Duration(milliseconds: 1500));
      await _finish(tester);
      expect(_modal, findsNothing);
      expect([for (final c in w.sent) c.payload],
          List.filled(2, {'brightness': 40}));
    });

    scheduleTest('도는 매트 묶음에 더할 때 예약이 겹치면 묻고, 취소면 체크가 풀린다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])
        ..timer('a', _mat, _h * 6, _h * 3, run: 'r1')
        ..timer('b', _mat, _h * 6, _h * 3, run: 'r1');
      w.schedules['c'] = [scheduleIn('s', ScheduleAction.fan2On, _h)];
      await openBulk(tester, w, _mat);
      await _openPicker(tester);
      await _toggle(tester, 'c');
      await _tap(tester, _back);
      await tester.pump(const Duration(milliseconds: 300));
      expect(_modal, findsOneWidget);
      expect(modalDetail(tester), startsWith("'C 사육장'의 13:00 예약과"));
      await _tap(tester, find.text('취소'));
      await _finish(tester);
      expect(w.sent, isEmpty);
      await _openPicker(tester);
      expect(_checked(tester, 'c'), isFalse);
    });

    scheduleTest('묶음에 더할 때는 남은 시간만큼만 겹침을 본다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])
        ..timer('a', _mat, _h * 6, _m * 50, run: 'r1')
        ..timer('b', _mat, _h * 6, _m * 50, run: 'r1');
      w.schedules['c'] = [scheduleIn('s', ScheduleAction.fan2On, _h)];
      await openBulk(tester, w, _mat);
      await _openPicker(tester);
      await _toggle(tester, 'c');
      await _tap(tester, _back);
      await _finish(tester);
      expect(_modal, findsNothing);
      expect(w.actions, ['c:fan2_on']);
    });
  });

  group('온열 매트', () {
    testWidgets("'계속'으로 시작하고 묻지 않고 켠다", (tester) async {
      final w = BulkWorld(['a', 'b']);
      await openBulk(tester, w, _mat);
      expect(_time(tester), '계속');
      expect(
          find.textContaining('과열은 개체에 위험하니'), findsOneWidget);
      await _tap(tester, _switch);
      await _finish(tester);
      expect(_modal, findsNothing);
      expect(w.actions, ['a:fan2_on', 'b:fan2_on']);
      expect({for (final c in w.sent) c.payload}, {null});
      // 켜진 동안에는 '계속'이어도 시간이 잠긴다.
      expect(_timeLocked(tester), isTrue);
      expect(find.textContaining('켜진 동안에는 시간을 바꿀 수 없어요'), findsOneWidget);
      await drainBulk(tester);
    });

    testWidgets("따로 켠 '계속' 매트는 시간을 잠근다", (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..turnedOn('a', ScheduleDevice.cool)
        ..turnedOn('b', ScheduleDevice.cool);
      await openBulk(tester, w, ScheduleDevice.cool);
      expect(_power(tester).on, isTrue);
      expect(_timeLocked(tester), isTrue);
      await drainBulk(tester);
    });

    testWidgets('6시간, 30분 남은 C — 꺼진 A·B만 켠다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])..timer('c', _mat, _h * 6, _m * 30);
      await openBulk(tester, w, _mat);
      await _tap(tester, _next);
      expect(_time(tester), '6시간');
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:fan2_on', 'b:fan2_on']);
      expect({for (final c in w.sent) c.payload?['duration_ms']}, {21600000});
      expect(find.text('2대 켜짐 · 그대로 둠: C 사육장'), findsOneWidget);
      await drainBulk(tester);
    });

    testWidgets('도는 묶음에 꺼진 매트를 더함 — 묻지 않고 한 번', (tester) async {
      final w = BulkWorld(['a', 'b', 'c', 'd'])
        ..timer('a', _mat, _h * 6, _h * 3, run: 'r1')
        ..timer('b', _mat, _h * 6, _h * 3, run: 'r1')
        ..turnedOn('d', _mat);
      await openBulk(tester, w, _mat);
      await _openPicker(tester);
      // 따로 켜진 매트는 더할 수 없고, 이유가 보인다.
      await _toggle(tester, 'd');
      expect(_checked(tester, 'd'), isFalse);
      expect(find.text('켜져 있는 온열 매트는 끄고 나서 더할 수 있어요'), findsOneWidget);
      await _toggle(tester, 'c');
      await _tap(tester, _back);
      await _finish(tester);
      expect(_modal, findsNothing);
      expect(w.actions, ['c:fan2_on']);
      expect(w.sent.single.sourceId, 'r1');
      await drainBulk(tester);
    });

    testWidgets('이전 허브는 목록에 없고 이름을 알린다. 선택지는 가장 작은 상한', (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])
        ..caps['b'] = {'hub': true, 'fan2_timer_max_ms': 28800000}
        ..caps['c'] = {'hub': true};
      await openBulk(tester, w, _mat);
      expect(find.text('시간 선택이 다른 이전 허브는 개별 사육장에서 제어해요: C 사육장'),
          findsOneWidget);
      await _tap(tester, _prev);
      expect(_time(tester), '8시간');
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:fan2_on', 'b:fan2_on']);
      await drainBulk(tester);
    });
  });

  group('LED', () {
    testWidgets('꺼짐 A, 30분 남은 B, 2시간 — 끄지 않고 켜기 2건', (tester) async {
      final w = BulkWorld(['a', 'b'])..timer('b', _led, _h, _m * 30);
      await openBulk(tester, w, _led);
      await _tap(tester, _next, 3);
      expect(_time(tester), '2시간');
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:led_on', 'b:led_on']);
      expect({for (final c in w.sent) c.payload?['duration_ms']}, {7200000});
      await drainBulk(tester);
    });

    testWidgets("따로 켠 '계속' — 시간만 바꾸면 밝기는 저마다 그대로다", (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..state['a'] = reading(led: ActuatorState.on, ledBrightness: 100)
        ..state['b'] = reading(led: ActuatorState.on, ledBrightness: 35);
      // 밝기 보고는 위에서 정했으니 이력만 넣는다.
      for (final id in w.ids) {
        w.addHistory(id, 'led_on', ago: _m * 5);
      }
      await openBulk(tester, w, _led);
      expect(_time(tester), '계속');
      expect(_timeLocked(tester), isFalse);
      await _tap(tester, _next, 3);
      expect(_time(tester), '2시간');
      await tester.pump(const Duration(milliseconds: 1500));
      await _finish(tester);
      expect(w.actions, ['a:led_on', 'b:led_on']);
      expect(w.of('a').single.payload,
          {'brightness': 100, 'duration_ms': 7200000});
      expect(
          w.of('b').single.payload, {'brightness': 35, 'duration_ms': 7200000});
      expect({for (final c in w.sent) c.sourceId}, hasLength(1));
      await drainBulk(tester);
    });

    testWidgets('시간과 밝기를 함께 바꾸면 고른 밝기로 한 번에 보낸다', (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..turnedOn('a', _led)
        ..turnedOn('b', _led);
      await openBulk(tester, w, _led);
      await _tap(tester, _next, 3);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(40);
      await tester.pump();
      tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(40);
      await tester.pump(const Duration(milliseconds: 1500));
      await _finish(tester);
      expect([for (final c in w.sent) c.payload],
          List.filled(2, {'brightness': 40, 'duration_ms': 7200000}));
      await drainBulk(tester);
    });

    testWidgets('밝기 변경을 취소한 뒤 시간만 바꾸면 밝기는 저마다 그대로다', (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..state['a'] = reading(led: ActuatorState.on, ledBrightness: 100)
        ..state['b'] = reading(led: ActuatorState.on, ledBrightness: 35);
      for (final id in w.ids) {
        w.addHistory(id, 'led_on', ago: _m * 5);
      }
      w.schedules['b'] = [scheduleIn('s', ScheduleAction.ledOn, _h)];
      await openBulk(tester, w, _led);
      await _tap(tester, _next, 3);
      expect(_time(tester), '2시간');
      tester.widget<Slider>(find.byType(Slider)).onChanged!(40);
      await tester.pump();
      tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(40);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_modal, findsOneWidget);
      await _tap(tester, find.text('취소'));
      await _finish(tester);
      expect(w.sent, isEmpty);
      expect(tester.widget<Slider>(find.byType(Slider)).value, 100);
      await _tap(tester, _next);
      expect(_time(tester), '30분');
      await tester.pump(const Duration(milliseconds: 1500));
      await _finish(tester);
      expect(w.of('a').single.payload?['brightness'], 100);
      expect(w.of('b').single.payload?['brightness'], 35);
      await drainBulk(tester);
    });

    testWidgets('따로 켠 LED — 밝기 변경이 한 대만 실패해도 함께 꺼진다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])
        ..turnedOn('a', _led)
        ..turnedOn('b', _led)
        ..turnedOn('c', _led)
        ..script['b'] = [kBusy, kBusy, kBusy];
      await openBulk(tester, w, _led);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(40);
      await tester.pump();
      tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(40);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(_time(tester), '계속');
      w.sent.clear();
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['a:led_off', 'b:led_off', 'c:led_off']);
      await drainBulk(tester);
    });

    testWidgets('한 대가 상한 미보고면 시간 줄이 없다', (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..caps['b'] = {'led_dimmable': true};
      await openBulk(tester, w, _led);
      expect(find.text('실행 시간'), findsNothing);
      await _tap(tester, _switch);
      await _finish(tester);
      expect([for (final c in w.sent) c.payload?.containsKey('duration_ms')],
          [false, false]);
      await drainBulk(tester);
    });

    testWidgets('밝기 — 같은 실행으로 각자 남은 시간을 싣는다', (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..timer('a', _led, _h * 2, _h, run: 'r1')
        ..timer('b', _led, _h, _m * 30, run: 'r1');
      await openBulk(tester, w, _led);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(40);
      await tester.pump();
      tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(40);
      await _finish(tester);
      expect(w.actions, ['a:led_on', 'b:led_on']);
      expect({for (final c in w.sent) (c.payload?['brightness'], c.sourceId)},
          {(40, 'r1')});
      expect(w.of('a').single.payload?['duration_ms'],
          inInclusiveRange(3595000, 3600000));
      expect(w.of('b').single.payload?['duration_ms'],
          inInclusiveRange(1795000, 1800000));
      expect(tester.widget<Slider>(find.byType(Slider)).value, 40);
      await drainBulk(tester);
    });

    testWidgets("'계속' 중 밝기 — 시간을 싣지 않고, 모두 실패하면 되돌린다", (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..turnedOn('a', _led, sourceId: 'r1')
        ..turnedOn('b', _led, sourceId: 'r1')
        ..script['a'] = [kBusy, kBusy, kBusy]
        ..script['b'] = [kBusy, kBusy, kBusy];
      await openBulk(tester, w, _led);
      expect(tester.widget<Slider>(find.byType(Slider)).value, 60);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(80);
      await tester.pump();
      tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(80);
      for (var i = 0; i < 9; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(w.sent.first.payload, {'brightness': 80});
      expect(tester.widget<Slider>(find.byType(Slider)).value, 60);
      await drainBulk(tester);
    });

    testWidgets('방금 끝난 타이머 — 밝기를 보내지 않고 되돌린다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      for (final id in w.ids) {
        w.timer(id, _led, _h, const Duration(seconds: -5), run: 'r1');
      }
      await openBulk(tester, w, _led);
      expect(_power(tester).on, isTrue);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(40);
      await tester.pump();
      tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(40);
      await _finish(tester);
      expect(w.sent, isEmpty);
      expect(tester.widget<Slider>(find.byType(Slider)).value, 60);
      await drainBulk(tester);
    });

    testWidgets('켜진 기기의 밝기가 보이면 꺼진 기기도 그 밝기로 켠다', (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..state['a'] = reading(led: ActuatorState.off, ledBrightness: 100)
        ..turnedOn('a', _led);
      await openBulk(tester, w, _led);
      expect(tester.widget<Slider>(find.byType(Slider)).value, 100);
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.actions, ['b:led_on']);
      expect(w.sent.single.payload?['brightness'], 100);
      await drainBulk(tester);
    });

    testWidgets('꺼져 있으면 밝기는 고르기만 하고 켤 때 싣는다', (tester) async {
      final w = BulkWorld(['a', 'b'])..caps['b'] = {'led_timer_max_ms': 3600000};
      await openBulk(tester, w, _led);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(80);
      await tester.pump();
      tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(80);
      await tester.pump(const Duration(seconds: 2));
      expect(w.sent, isEmpty);
      await _tap(tester, _prev);
      expect(_time(tester), '1시간', reason: '가장 작은 상한에 맞춘다');
      await _tap(tester, _switch);
      await _finish(tester);
      expect(w.of('a').single.payload,
          {'brightness': 80, 'duration_ms': 3600000});
      expect(w.of('b').single.payload, {'duration_ms': 3600000});
      await drainBulk(tester);
    });
  });

  group('분무', () {
    testWidgets('3·5·9초를 고르고 실행 취소 2초 뒤 모두에 한 번씩', (tester) async {
      final w = BulkWorld(['a', 'b', 'c'])..link['c'] = ModuleLink.offline;
      await openBulk(tester, w, _mist);
      expect(find.byType(ControlPowerRow), findsNothing);
      expect(_time(tester), '3초');
      await _tap(tester, _next);
      expect(_time(tester), '5초');
      await _tap(tester, find.text('1회 분사 시작'));
      await tester.pump(const Duration(milliseconds: 1900));
      expect(w.sent, isEmpty);
      expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull);
      await tester.pump(const Duration(milliseconds: 200));
      await _finish(tester);
      expect(w.actions, ['a:mist', 'b:mist']);
      expect({for (final c in w.sent) c.payload?['duration_ms']}, {5000});
      expect(find.text('분무가 실행되었습니다'), findsOneWidget);
      await drainBulk(tester);
    });

    testWidgets('한 곳이 이미 분무 중이면 나머지만 분무하고, 모두면 잠근다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      await openBulk(tester, w, _mist);
      final lock = MistLock(
          lockedUntil: DateTime.now().add(const Duration(minutes: 5)));
      bool enabled() =>
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed !=
          null;
      w.container.read(mistLockProvider('a').notifier).state = lock;
      w.container.read(controlPendingProvider('a').notifier).begin(_fan, null);
      await tester.pump();
      expect(enabled(), isTrue);
      w.container.read(mistLockProvider('b').notifier).state = lock;
      await tester.pump();
      expect(enabled(), isFalse);
      w.container.read(mistLockProvider('b').notifier).state =
          const MistLock(lockedUntil: null);
      await tester.pump();
      await _tap(tester, find.text('1회 분사 시작'));
      await tester.pump(const Duration(milliseconds: 2100));
      await _finish(tester);
      expect(w.actions, ['b:mist']);
      w.container.read(controlPendingProvider('a').notifier).cancel();
      await drainBulk(tester);
    });

    testWidgets('연결된 곳이 없으면 버튼이 잠기고 이유를 적는다', (tester) async {
      final w = BulkWorld(['a', 'b'])
        ..link['a'] = ModuleLink.offline
        ..link['b'] = ModuleLink.offline;
      await openBulk(tester, w, _mist);
      expect(find.text('연결 끊김'), findsOneWidget);
      expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull);
      await drainBulk(tester);
    });
  });

  group('자동 환기·분무', () {
    void auto(BulkWorld w, Set<String> on) {
      w.autoEnv = true;
      for (final id in w.ids) {
        w.settings[id] = FakeDeviceSettingsRepo(
            settings: DeviceSettings(
                deviceId: id,
                autoVentEnabled: on.contains(id),
                autoMistEnabled: on.contains(id)));
      }
    }

    AutoEnvToggle toggle(WidgetTester tester) =>
        tester.widget<AutoEnvToggle>(find.byType(AutoEnvToggle));

    testWidgets('2/5 켜짐이면 꺼짐, 누르면 꺼진 3대만 저장한다', (tester) async {
      final w = BulkWorld(['a', 'b', 'c', 'd', 'e']);
      auto(w, {'a', 'b'});
      await openBulk(tester, w, _fan);
      expect(toggle(tester).value, isFalse);
      expect(find.textContaining('사육장별 최대 습도 초과 2시간 이상'), findsOneWidget);
      await _tap(tester, find.byKey(AutoEnvToggle.rowKey));
      await _finish(tester);
      expect([for (final id in w.ids) w.settings[id]!.patches.length],
          [0, 0, 1, 1, 1]);
      expect(toggle(tester).value, isTrue);
      await _tap(tester, find.byKey(AutoEnvToggle.rowKey));
      await _finish(tester);
      expect([for (final id in w.ids) w.settings[id]!.patches.length],
          [1, 1, 2, 2, 2]);
      expect(toggle(tester).value, isFalse);
      expect(w.sent, isEmpty);
      await drainBulk(tester);
    });

    testWidgets('저장하지 못한 사육장 이름을 알린다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      auto(w, {});
      w.settings['b'] = FakeDeviceSettingsRepo(
          settings: const DeviceSettings(deviceId: 'b'),
          ignoresAutoFields: true);
      await openBulk(tester, w, _mist);
      expect(
          find.text(
              '기기별 적정 습도 미만으로 내려가면 자동으로 1회 분무'
              '. 최근 24 시간 기준 최대 6회 (분무 시간 6초 고정)'),
          findsOneWidget);
      await _tap(tester, find.byKey(AutoEnvToggle.rowKey));
      await _finish(tester);
      expect(find.text("'B 사육장' 자동 설정을 저장하지 못했어요. 잠시 후 다시 시도해 주세요"),
          findsOneWidget);
      expect(toggle(tester).value, isFalse);
      await drainBulk(tester);
    });

    testWidgets('한 대라도 설정을 못 읽으면 꺼짐이라 하지 않고 다시 읽게 한다', (tester) async {
      final w = BulkWorld(['a', 'b']);
      auto(w, {'a', 'b'});
      w.settings['b']!.getError = true;
      await openBulk(tester, w, _fan);
      expect(toggle(tester).enabled, isFalse);
      expect(find.textContaining('자동 설정을 불러오지 못했어요'), findsOneWidget);
      w.settings['b']!.getError = false;
      await _tap(tester, find.byKey(AutoEnvToggle.rowKey));
      await _finish(tester);
      expect(toggle(tester).enabled, isTrue);
      expect(toggle(tester).value, isTrue);
      await drainBulk(tester);
    });
  });

  group('Figma 수치', () {
    Rect at(WidgetTester tester, Finder f) {
      final top =
          tester.getTopLeft(find.byKey(DeviceSheetKeys.surface));
      return tester.getRect(f).shift(-top);
    }

    testWidgets('2481:5982·7650 환기팬 — 높이 439', (tester) async {
      final w = BulkWorld(['a', 'b'])..autoEnv = true;
      await openBulk(tester, w, _fan);
      expect(tester.getSize(find.byKey(DeviceSheetKeys.surface)).height,
          closeTo(439, 1));
      expect(at(tester, _back), const Rect.fromLTWH(24, 20, 32, 32));
      expect(at(tester, find.byKey(DeviceSheetKeys.segment)),
          const Rect.fromLTWH(24, 68, 345, 32));
      expect(at(tester, find.byType(ControlListCard)),
          const Rect.fromLTWH(24, 116, 345, 104));
      expect(at(tester, find.byType(ControlNavRow)),
          const Rect.fromLTWH(24, 168, 345, 52));
      expect(at(tester, find.byKey(DeviceSheetKeys.powerRow)),
          const Rect.fromLTWH(24, 236, 345, 48));
      expect(at(tester, find.byKey(AutoEnvToggle.rowKey)),
          const Rect.fromLTWH(24, 321, 345, 48));
      await drainBulk(tester);
    });

    testWidgets('2481:6022 LED — 세 줄 156, 높이 364', (tester) async {
      await openBulk(tester, BulkWorld(['a', 'b']), _led);
      expect(tester.getSize(find.byKey(DeviceSheetKeys.surface)).height, 364);
      expect(at(tester, find.byType(ControlListCard)).height, 156);
      expect(at(tester, find.byKey(DeviceSheetKeys.powerRow)).top, 288);
      await drainBulk(tester);
    });

    testWidgets('2481:8881 분무(자동 분무 설명 두 줄) — 높이 383', (tester) async {
      final w = BulkWorld(['a', 'b'])..autoEnv = true;
      await openBulk(tester, w, _mist);
      expect(tester.getSize(find.byKey(DeviceSheetKeys.surface)).height,
          closeTo(383, 1));
      expect(at(tester, find.byType(DeviceSheetCta)),
          const Rect.fromLTWH(24, 184, 345, 44));
      await drainBulk(tester);
    });

    testWidgets('2481:6181 실행 기기 선택 — 높이 484', (tester) async {
      final w = BulkWorld(['a', 'b', 'c', 'd', 'e'])
        ..timer('c', _fan, _h * 2, _m * 80)
        ..timer('d', _fan, _h, _m * 30)
        ..turnedOn('e', _fan);
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      expect(tester.getSize(find.byKey(DeviceSheetKeys.surface)).height,
          closeTo(484, 1));
      expect(at(tester, find.byKey(DevicePickerTop.grabberKey)),
          const Rect.fromLTWH(167.5, 6, 58, 4));
      expect(at(tester, _back), const Rect.fromLTWH(20, 20, 32, 32));
      expect(at(tester, find.byKey(DevicePickerPage.rowKey('a'))),
          const Rect.fromLTWH(24, 108, 345, 48));
      expect(at(tester, find.byKey(DevicePickerPage.rowKey('b'))).top, 156);
      expect(at(tester, find.byKey(DevicePickerPage.rowKey('c'))),
          const Rect.fromLTWH(24, 264, 345, 64));
      expect(at(tester, find.text('환기팬 꺼짐')).left, 68);
      expect(at(tester, find.text('A 사육장')).left, 40);
      expect(at(tester, find.text('전체 취소').first).right, closeTo(357, .5));
      await drainBulk(tester);
    });

    testWidgets('2481:7308 전원 꺼진 기기 — 줄 48, 제목과 8', (tester) async {
      final w = BulkWorld(['a', 'b', 'c', 'd'])
        ..turnedOn('c', _fan)
        ..link['d'] = ModuleLink.offline;
      await openBulk(tester, w, _fan);
      await _openPicker(tester);
      expect(tester.getSize(find.byKey(DeviceSheetKeys.surface)).height,
          closeTo(455, 1));
      expect(at(tester, find.text('기기 전원 꺼짐')).topLeft,
          const Offset(36, 352));
      expect(at(tester, find.byKey(DevicePickerPage.rowKey('d'))),
          const Rect.fromLTWH(24, 379, 345, 48));
      await drainBulk(tester);
    });

    for (final dark in [false, true]) {
      for (final device in [_fan, _led, _mat, _mist]) {
        testWidgets('폭 320·글자 2배에서 넘치지 않는다 — ${device.name} 다크 $dark',
            (tester) async {
          final w = BulkWorld(['a', 'b', 'c', 'd'])
            ..autoEnv = true
            ..names['a'] = '아주아주긴사육장이름'
            ..caps['d'] = {'hub': true}
            ..link['c'] = ModuleLink.offline;
          if (device != _mist) {
            for (final id in ['a', 'b']) {
              w.timer(id, device, _h * 12, _h * 11 + _m * 50, run: 'r1');
            }
          }
          await openBulk(tester, w, device,
              width: 320, height: 640, textScale: 2, dark: dark);
          expect(tester.takeException(), isNull);
          if (device != _mist) {
            await tester.ensureVisible(find.byType(ControlNavRow));
            await _openPicker(tester);
            expect(tester.takeException(), isNull);
            // 목록이 길어도 뒤로가기는 화면에 남는다.
            await tester.drag(
                find.byKey(DevicePickerPage.rowKey('a')), const Offset(0, -300));
            await tester.pump();
            expect(_back.hitTestable(), findsOneWidget);
          }
          await drainBulk(tester);
        });
      }
    }
  });
}
