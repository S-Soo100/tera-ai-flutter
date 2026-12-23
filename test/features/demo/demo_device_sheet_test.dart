// 둘러보기(데모) 제어 시트 — 계획서
// docs/superpowers/plans/2026-12-17-demo-control-sheet.md Task 2 Step 1.
//
// 시트는 실제 데모 앱(/demo, 시계 고정) 위에서 테스트가 [openDemoDeviceSheet]로
// 직접 연다(타일로 여는 경로는 demo_home_test.dart). 시트는 루트 내비게이터에 뜨고, 데모 홈 그리드와
// 같은 루트 ProviderScope의 [demoStateProvider]를 본다.
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/core/router/router_top_path.dart';
import 'package:vivanaut/features/demo/presentation/demo_notice.dart';
import 'package:vivanaut/features/demo/presentation/demo_state.dart';
import 'package:vivanaut/features/demo/presentation/widgets/demo_control_grid.dart';
import 'package:vivanaut/features/demo/presentation/widgets/demo_device_sheet.dart';
import 'package:vivanaut/features/home/domain/fan_timer_duration.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/widgets/auto_env_toggle.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_feedback.dart';
import 'package:vivanaut/features/home/presentation/widgets/device_sheet_parts.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_editor_sheet.dart';

import 'support/tap_all.dart';

final _now = DateTime(2026, 12, 17, 15, 10);

const _fanSwitch = DeviceSheetKeys.powerSwitch;
const _mistStart = Key('device_sheet_mist_start');
const _saveSchedule = Key('device_sheet_save_schedule');
const _autoVent = Key('auto_vent_toggle');
const _autoMist = Key('auto_mist_toggle');
Key _fanChip(FanTimerDuration d) => Key('fan_timer_${d.minutes}');
const _steadyChip = Key('fan_steady_on');
Key _mistChip(int seconds) => Key('mist_duration_$seconds');

/// 자동 토글의 누를 줄(키는 줄+설명 묶음에 붙어 가운데가 빈틈일 수 있다).
Finder _autoRow(Key key) => find.descendant(
    of: find.byKey(key), matching: find.byKey(AutoEnvToggle.rowKey));

/// 데모 홈(/demo)을 [_now]에 고정해 띄운다.
Future<GoRouter> _pumpDemo(WidgetTester tester) async {
  final router = buildDemoTestRouter(initialLocation: '/demo');
  await pumpDemoApp(tester, router, overrides: [
    demoClockProvider.overrideWithValue(() => _now),
    integratedControlProvider.overrideWithValue(false),
  ]);
  return router;
}

BuildContext _homeContext(WidgetTester tester) =>
    tester.element(find.byType(DemoControlGrid));

DemoState _state(WidgetTester tester) =>
    ProviderScope.containerOf(_homeContext(tester)).read(demoStateProvider);

Future<void> _open(WidgetTester tester, ScheduleDevice device) async {
  // ignore: unawaited_futures
  openDemoDeviceSheet(_homeContext(tester), device);
  await tester.pumpAndSettle();
  expect(find.byKey(DeviceSheetKeys.surface), findsOneWidget);
}

/// 시트 바깥(투명 배리어)을 눌러 닫는다.
Future<void> _close(WidgetTester tester) async {
  await tester.tapAt(const Offset(10, 10));
  await tester.pumpAndSettle();
  expect(find.byKey(DeviceSheetKeys.surface), findsNothing);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pump();
}

/// [finder]를 누르되 실제로 맞았는지 확인한다 — 가려지거나 화면 밖이라
/// 빗맞으면 실패한다(오프라인 보증이 누르지 못한 버튼을 놓치지 않게).
/// 앞 조작의 안내(화면 아래 토스트)가 버튼을 가리지 않게 먼저 내린다.
Future<void> _tapExpectHit(WidgetTester tester, Finder finder) async {
  ControlFeedback.hideCurrent();
  await tester.pumpAndSettle();
  final target = tester.renderObject(finder);
  final hit = tester.hitTestOnBinding(tester.getCenter(finder));
  expect(hit.path.any((e) => identical(e.target, target)), isTrue,
      reason: '빗맞음: $finder');
  await tester.tap(finder);
}

ScheduleChoiceChip _chip(WidgetTester tester, Key key) =>
    tester.widget<ScheduleChoiceChip>(find.byKey(key));

FilledButton _cta(WidgetTester tester, Key key) => tester.widget<FilledButton>(
    find.descendant(of: find.byKey(key), matching: find.byType(FilledButton)));

Finder get _notice => find.text('demo_notice_not_sent'.tr());

/// 안내 타이머를 흘려보낸다.
Future<void> _settleNotices(WidgetTester tester) async {
  ControlFeedback.hideCurrent();
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

void main() {
  test('demo heat mat default is the shortest hub choice', () {
    expect(const DemoState().heatMatChoice,
        FanTimerDuration.heaterChoices(kDemoFan2TimerMaxMs).first);
    expect(const DemoState().fanChoice, FanTimerDuration.m30);
  });

  testWidgets(
      'fan sheet: 30 min selected by default and chip selects only '
      'while off', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    expect(_chip(tester, _fanChip(FanTimerDuration.m30)).selected, isTrue);
    expect(_chip(tester, _fanChip(FanTimerDuration.h1)).selected, isFalse);

    await _tap(tester, find.byKey(_fanChip(FanTimerDuration.h1)));
    expect(_chip(tester, _fanChip(FanTimerDuration.h1)).selected, isTrue);
    expect(_chip(tester, _fanChip(FanTimerDuration.m30)).selected, isFalse);
    expect(_notice, findsNothing);
    expect(_state(tester).on, isNot(contains(DemoActuator.fan)));
    expect(
        find.text('home_sheet_power_fmt'.tr(args: ['device_state_off'.tr()])),
        findsOneWidget);
  });

  testWidgets('fan sheet: switch turns on with notice and offAt',
      (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    await _tap(tester, find.byKey(_fanChip(FanTimerDuration.h1)));
    await _tap(tester, find.byKey(_fanSwitch));
    final s = _state(tester);
    expect(s.on, contains(DemoActuator.fan));
    expect(s.fanChoice, FanTimerDuration.h1);
    expect(s.fanOffAt, _now.add(const Duration(hours: 1)));
    expect(_notice, findsOneWidget);
    expect(find.text('home_sheet_power_fmt'.tr(args: ['device_state_on'.tr()])),
        findsOneWidget);

    // 끄면 꺼지고 타이머도 사라진다.
    ControlFeedback.hideCurrent();
    await tester.pump();
    await _tap(tester, find.byKey(_fanSwitch));
    expect(_state(tester).on, isNot(contains(DemoActuator.fan)));
    expect(_state(tester).fanOffAt, isNull);
    expect(_notice, findsOneWidget);
    await _settleNotices(tester);
  });

  testWidgets('fan sheet: other chip while on restarts timer', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    await _tap(tester, find.byKey(_fanSwitch));
    expect(_state(tester).fanOffAt, _now.add(const Duration(minutes: 30)));
    ControlFeedback.hideCurrent();
    await tester.pump();

    await _tap(tester, find.byKey(_steadyChip));
    expect(_state(tester).fanChoice, isNull, reason: '계속');
    expect(_state(tester).fanOffAt, isNull);
    expect(_state(tester).on, contains(DemoActuator.fan));
    expect(_notice, findsOneWidget);
    await _settleNotices(tester);
  });

  testWidgets('fan sheet: same chip while on does nothing', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    await _tap(tester, find.byKey(_fanSwitch));
    final before = _state(tester);
    ControlFeedback.hideCurrent();
    await tester.pump();

    await _tap(tester, find.byKey(_fanChip(FanTimerDuration.m30)));
    expect(identical(_state(tester), before), isTrue);
    expect(_notice, findsNothing);
    await _settleNotices(tester);
  });

  testWidgets('fan timer expires', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    await _tap(tester, find.byKey(_fanChip(FanTimerDuration.m10)));
    await _tap(tester, find.byKey(_fanSwitch));
    expect(_state(tester).on, contains(DemoActuator.fan));

    await tester.pump(const Duration(minutes: 10));
    await tester.pump();
    expect(_state(tester).on, isNot(contains(DemoActuator.fan)));
    expect(_state(tester).fanOffAt, isNull);
    expect(_state(tester).fanChoice, FanTimerDuration.m10, reason: '켠 값은 기억한다');
    expect(
        find.text('home_sheet_power_fmt'.tr(args: ['device_state_off'.tr()])),
        findsOneWidget);
    await _settleNotices(tester);
  });

  testWidgets('unsaved chip resets on reopen', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    await _tap(tester, find.byKey(_fanChip(FanTimerDuration.h2)));
    expect(_chip(tester, _fanChip(FanTimerDuration.h2)).selected, isTrue);
    await _close(tester);

    await _open(tester, ScheduleDevice.fan);
    expect(_chip(tester, _fanChip(FanTimerDuration.m30)).selected, isTrue);
    expect(_chip(tester, _fanChip(FanTimerDuration.h2)).selected, isFalse);
  });

  testWidgets('heat mat: chips locked while on', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.cool);
    expect(_chip(tester, _fanChip(FanTimerDuration.h6)).selected, isTrue);
    expect(find.byKey(_steadyChip), findsOneWidget);
    expect(find.text('home_heater_spec_hint'.tr()), findsOneWidget);
    expect(find.text('home_heater_locked_hint'.tr()), findsNothing);
    // 켤 때 확인 모달 없음(2026-12-03 사용자 결정).
    await _tap(tester, find.byKey(_fanSwitch));
    await tester.pumpAndSettle();
    expect(_state(tester).on, contains(DemoActuator.heatMat));
    expect(_state(tester).heatMatOffAt, _now.add(const Duration(hours: 6)));
    expect(_notice, findsOneWidget);
    expect(find.text('home_heater_locked_hint'.tr()), findsOneWidget);
    expect(find.text('home_heater_spec_hint'.tr()), findsOneWidget);
    expect(_chip(tester, _fanChip(FanTimerDuration.h8)).enabled, isFalse);
    ControlFeedback.hideCurrent();
    await tester.pump();

    await tester.ensureVisible(find.byKey(_fanChip(FanTimerDuration.h8)));
    await tester.tap(find.byKey(_fanChip(FanTimerDuration.h8)),
        warnIfMissed: false);
    await tester.pump();
    expect(_chip(tester, _fanChip(FanTimerDuration.h6)).selected, isTrue);
    expect(_chip(tester, _fanChip(FanTimerDuration.h8)).selected, isFalse);
    expect(_state(tester).heatMatChoice, FanTimerDuration.h6);
    expect(_notice, findsNothing);
    await _settleNotices(tester);
  });

  testWidgets('mist: start disables until duration passes', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.mist);
    expect(_chip(tester, _mistChip(3)).selected, isTrue);
    await _tap(tester, find.byKey(_mistChip(5)));
    expect(_notice, findsNothing);
    await _tap(tester, find.byKey(_mistStart));
    expect(_state(tester).misting, isTrue);
    expect(_state(tester).mistChoice.seconds, 5);
    expect(_notice, findsOneWidget);
    expect(_cta(tester, _mistStart).onPressed, isNull);
    expect(_chip(tester, _mistChip(3)).enabled, isFalse);

    await _close(tester);
    await _open(tester, ScheduleDevice.mist);
    expect(_cta(tester, _mistStart).onPressed, isNull,
        reason: '닫았다 열어도 분무 중이면 잠금');
    expect(_chip(tester, _mistChip(5)).selected, isTrue);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(_state(tester).misting, isFalse);
    expect(_cta(tester, _mistStart).onPressed, isNotNull);
    expect(_chip(tester, _mistChip(3)).enabled, isTrue);
    await _settleNotices(tester);
  });

  testWidgets('auto vent toggles locally', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    expect(_state(tester).autoVent, isFalse);
    await _tap(tester, _autoRow(_autoVent));
    expect(_state(tester).autoVent, isTrue);
    expect(_notice, findsOneWidget);
    await _settleNotices(tester);
  });

  testWidgets('auto mist toggles locally', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.mist);
    await _tap(tester, _autoRow(_autoMist));
    expect(_state(tester).autoMist, isTrue);
    expect(_notice, findsOneWidget);
    await _settleNotices(tester);
  });

  testWidgets('scheduled tab save opens signup modal', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    await _tap(tester, find.byKey(DeviceSheetKeys.scheduledTab));
    await tester.pumpAndSettle();
    expect(find.byType(ScheduleEditorBody), findsOneWidget);
    expect(_cta(tester, _saveSchedule).onPressed, isNotNull);

    await _tap(tester, find.byKey(_saveSchedule));
    await tester.pumpAndSettle();
    expect(find.text('demo_signup_title'.tr()), findsOneWidget);

    await tester.tap(find.text('common_cancel'.tr()));
    await tester.pumpAndSettle();
    expect(find.text('demo_signup_title'.tr()), findsNothing);
    expect(find.byKey(DeviceSheetKeys.surface), findsOneWidget,
        reason: '[취소]면 시트로 돌아온다');
  });

  // Review Focus 1 — 시트 위 가입 모달에서 [회원가입]을 누르면 시트가 남지 않고
  // 가입 화면이다(시트는 루트 내비게이터의 페이지 없는 route).
  testWidgets('signup from sheet leaves no sheet', (tester) async {
    final network = installNetworkAttemptLog();
    final router = await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    await _tap(tester, find.byKey(DeviceSheetKeys.scheduledTab));
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(_saveSchedule));
    await tester.pumpAndSettle();
    expect(find.text('demo_signup_title'.tr()), findsOneWidget);

    await tester.tap(find.byKey(demoSignupCtaKey));
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/signup');
    expect(find.byKey(DeviceSheetKeys.surface), findsNothing);
    expect(find.text('demo_signup_title'.tr()), findsNothing);
    expect(find.text('signup-stub'), findsOneWidget);
    expect(network.attempts, isEmpty);
  });

  testWidgets('led sheet has no brightness slider', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.led);
    expect(find.byKey(DeviceSheetKeys.segment), findsOneWidget);
    expect(find.byKey(DeviceSheetKeys.powerRow), findsOneWidget);
    expect(
        find.byKey(const Key('device_sheet_brightness_slider')), findsNothing);
    await _tap(tester, find.byKey(_fanSwitch));
    expect(_state(tester).on, contains(DemoActuator.led));
    expect(_notice, findsOneWidget);
    await _settleNotices(tester);
  });

  testWidgets('every sheet control stays offline', (tester) async {
    final network = installNetworkAttemptLog();
    await _pumpDemo(tester);
    var taps = 0;

    Future<void> tapFinderIfPresent(Finder f) async {
      if (f.evaluate().isEmpty) return;
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await _tapExpectHit(tester, f);
      taps++;
      await tester.pumpAndSettle();
    }

    Future<void> tapIfPresent(Key key) => tapFinderIfPresent(find.byKey(key));

    final chipKeys = <Key>[
      for (final d in FanTimerDuration.values) _fanChip(d),
      _steadyChip,
      for (final s in const [3, 5, 9]) _mistChip(s),
    ];

    for (final device in const [
      ScheduleDevice.fan,
      ScheduleDevice.mist,
      ScheduleDevice.cool,
      ScheduleDevice.led,
    ]) {
      await _open(tester, device);
      // 즉시 탭: 칩 → 전원 → 칩(켜진 채) → 분사 → 자동 → 전원(끄기).
      for (final k in chipKeys) {
        await tapIfPresent(k);
      }
      await tapIfPresent(_fanSwitch);
      for (final k in chipKeys) {
        await tapIfPresent(k);
      }
      await tapIfPresent(_mistStart);
      await tapFinderIfPresent(_autoRow(_autoVent));
      await tapFinderIfPresent(_autoRow(_autoMist));
      await tapIfPresent(_fanSwitch);

      // 예약 탭: 편집기 안 누를 곳을 모두 누르고 저장 → 가입 모달 [취소].
      await tapIfPresent(DeviceSheetKeys.scheduledTab);
      Finder editorTargets() => find.descendant(
          of: find.byType(ScheduleEditorBody),
          matching: find.byWidgetPredicate((w) =>
              w is InkWell || w is GestureDetector || w is ButtonStyleButton));
      for (var i = 0;; i++) {
        final found = editorTargets().evaluate().toList();
        if (i >= found.length) break;
        final target = find.byElementPredicate((e) => identical(e, found[i]));
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await _tapExpectHit(tester, target);
        taps++;
        await tester.pumpAndSettle();
      }
      if (_cta(tester, _saveSchedule).onPressed != null) {
        await tapIfPresent(_saveSchedule);
        expect(find.text('demo_signup_title'.tr()), findsOneWidget);
        await tester.tap(find.text('common_cancel'.tr()));
        await tester.pumpAndSettle();
      }
      await tapIfPresent(DeviceSheetKeys.immediateTab);
      await _close(tester);
      await _settleNotices(tester);
    }

    expect(taps, greaterThan(30));
    expect(network.attempts, isEmpty, reason: '데모 시트는 서버를 부르지 않는다');
  });
}
