// 둘러보기(데모)의 새 제어 시트 — 통합제어 계획
// docs/superpowers/plans/2026-12-22-integrated-control.md Task 9.
//
// 출시 스위치([integratedControlProvider])를 켠 데모 앱(/demo, 시계 고정)에서
// 본다. 스위치를 끈 지금 시트는 demo_device_sheet_test.dart가 본다.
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
import 'package:vivanaut/features/demo/presentation/widgets/demo_control_sheet.dart';
import 'package:vivanaut/features/demo/presentation/widgets/demo_device_sheet.dart';
import 'package:vivanaut/features/home/domain/fan_timer_duration.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/widgets/auto_env_toggle.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_parts.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_stepper.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_feedback.dart';
import 'package:vivanaut/features/home/presentation/widgets/device_sheet_parts.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_editor_sheet.dart';

import 'support/tap_all.dart';

final _start = DateTime(2026, 12, 17, 15, 10);

/// 테스트가 옮기는 시계.
late DateTime _now;

const _power = DeviceSheetKeys.powerSwitch;
const _prev = ControlStepper.prevKey;
const _next = ControlStepper.nextKey;

Future<GoRouter> _pumpDemo(WidgetTester tester, {bool on = true}) async {
  _now = _start;
  final router = buildDemoTestRouter(initialLocation: '/demo');
  await pumpDemoApp(tester, router, overrides: [
    demoClockProvider.overrideWithValue(() => _now),
    integratedControlProvider.overrideWithValue(on),
  ]);
  return router;
}

BuildContext _home(WidgetTester tester) =>
    tester.element(find.byType(DemoControlGrid));

DemoState _state(WidgetTester tester) =>
    ProviderScope.containerOf(_home(tester)).read(demoStateProvider);

Future<void> _open(WidgetTester tester, ScheduleDevice device) async {
  // ignore: unawaited_futures
  openDemoDeviceSheet(_home(tester), device);
  await tester.pumpAndSettle();
  expect(find.byKey(DeviceSheetKeys.surface), findsOneWidget);
}

Future<void> _close(WidgetTester tester) async {
  await tester.tapAt(const Offset(10, 10));
  await tester.pumpAndSettle();
  expect(find.byKey(DeviceSheetKeys.surface), findsNothing);
}

Future<void> _tap(WidgetTester tester, Key key) async {
  ControlFeedback.hideCurrent();
  await tester.pump();
  await tester.tap(find.byKey(key));
  await tester.pump();
}

ControlStepper _stepper(WidgetTester tester) =>
    tester.widget<ControlStepper>(find.byType(ControlStepper));

String _time(FanTimerDuration d) => d.labelKey.tr();
String get _steady => 'home_fan_steady_on'.tr();
Finder get _notice => find.text('demo_notice_not_sent'.tr());

Future<void> _settle(WidgetTester tester) async {
  ControlFeedback.hideCurrent();
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  testWidgets('switch off keeps the current sheet', (tester) async {
    await _pumpDemo(tester, on: false);
    await _open(tester, ScheduleDevice.fan);
    expect(find.byType(DemoDeviceSheet), findsOneWidget);
    expect(find.byType(DemoControlSheet), findsNothing);
  });

  testWidgets('fan: starts at steady, arrows only pick while off',
      (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    expect(find.byType(DemoControlSheet), findsOneWidget);
    expect(find.byType(ScheduleChoiceChip), findsNothing);
    expect(_stepper(tester).value, _steady);
    await _tap(tester, _next);
    expect(_stepper(tester).value, _time(FanTimerDuration.m10));
    await _tap(tester, _prev);
    await _tap(tester, _prev);
    expect(_stepper(tester).value, _time(FanTimerDuration.h2));
    await tester.pump(const Duration(seconds: 3));
    expect(_state(tester).on, isEmpty);
    expect(_notice, findsNothing);
  });

  testWidgets('fan: running timer locks the time and counts down',
      (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    await _tap(tester, _next);
    await _tap(tester, _power);
    expect(_notice, findsOneWidget);
    expect(_state(tester).fanOffAt, _start.add(const Duration(minutes: 10)));
    expect(
        find.text('control_on_ends_in'.tr(args: ['10m 0s'])), findsOneWidget);

    expect(_stepper(tester).onNext, isNull);
    await _tap(tester, _next);
    await tester.pump(const Duration(seconds: 2));
    expect(_stepper(tester).value, _time(FanTimerDuration.m10));
    expect(_state(tester).fanOffAt, _start.add(const Duration(minutes: 10)),
        reason: '타이머 중에는 화살표를 눌러도 시간이 그대로다');

    _now = _start.add(const Duration(minutes: 9, seconds: 30));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('control_on_ends_in'.tr(args: ['30s'])), findsOneWidget);

    // 끄기는 언제나 된다.
    await _tap(tester, _power);
    expect(_state(tester).on, isEmpty);
    expect(find.text('device_state_off'.tr()), findsWidgets);
    expect(_stepper(tester).onNext, isNotNull);
    await _settle(tester);
  });

  testWidgets('fan: changing time while steady applies once, after a pause',
      (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    await _tap(tester, _power);
    expect(_state(tester).fanOffAt, isNull);
    await _tap(tester, _next);
    await _tap(tester, _next);
    expect(_stepper(tester).value, _time(FanTimerDuration.m30));
    expect(_state(tester).fanOffAt, isNull, reason: '아직 고르는 중');
    await tester.pump(const Duration(milliseconds: 1600));
    expect(_state(tester).fanOffAt, _start.add(const Duration(minutes: 30)));
    expect(_notice, findsOneWidget);
    expect(_stepper(tester).onNext, isNull);
    await _settle(tester);
  });

  testWidgets('fan: closing before the pause ends keeps the running time',
      (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    await _tap(tester, _power);
    await _tap(tester, _next);
    await _close(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(_state(tester).fanOffAt, isNull);
    expect(_state(tester).on, contains(DemoActuator.fan));
    await _settle(tester);
  });

  testWidgets('fan: timer turns off while the sheet is open', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.fan);
    await _tap(tester, _next);
    await _tap(tester, _power);
    _now = _start.add(const Duration(minutes: 10));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(_state(tester).on, isEmpty);
    expect(_stepper(tester).value, _time(FanTimerDuration.m10));
    await _settle(tester);
  });

  testWidgets('heat mat: steady by default and locked while on',
      (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.cool);
    expect(_stepper(tester).value, _steady);
    expect(find.text('home_heater_spec_hint'.tr()), findsOneWidget);
    expect(find.text('home_heater_locked_hint'.tr()), findsNothing);
    await _tap(tester, _power);
    expect(_state(tester).on, contains(DemoActuator.heatMat));
    expect(_state(tester).heatMatOffAt, isNull);
    expect(_stepper(tester).onNext, isNull);
    expect(find.text('home_heater_locked_hint'.tr()), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('led: time up to 3 hours, no brightness', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.led);
    expect(find.byType(ControlBrightnessRow), findsNothing);
    await _tap(tester, _prev);
    expect(_stepper(tester).value, _time(FanTimerDuration.h3));
    await _tap(tester, _power);
    expect(_state(tester).ledOffAt, _start.add(const Duration(hours: 3)));
    await _close(tester);
    // 실제 홈처럼 타일은 켜짐만 보인다.
    expect(
        find.descendant(
            of: find.byKey(DemoControlGrid.ledKey),
            matching: find.text('device_state_on'.tr())),
        findsOneWidget);
    _now = _start.add(const Duration(hours: 3));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(_state(tester).on, isEmpty);
    await _settle(tester);
  });

  testWidgets('mist: stepper and start lock while spraying', (tester) async {
    await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.mist);
    expect(find.byKey(_power), findsNothing);
    expect(_stepper(tester).value, 'home_mist_seconds'.tr(args: ['3']));
    await _tap(tester, _next);
    await _tap(tester, DemoControlSheet.mistStartKey);
    expect(_state(tester).misting, isTrue);
    expect(_state(tester).mistChoice.seconds, 5);
    expect(_stepper(tester).onNext, isNull);
    await _settle(tester);
    expect(_state(tester).misting, isFalse);
    expect(_stepper(tester).onNext, isNotNull);
  });

  testWidgets('auto vent and mist toggle on screen only', (tester) async {
    await _pumpDemo(tester);
    for (final d in [ScheduleDevice.fan, ScheduleDevice.mist]) {
      await _open(tester, d);
      await _tap(tester, AutoEnvToggle.rowKey);
      expect(_notice, findsOneWidget);
      await _settle(tester);
      await _close(tester);
    }
    expect(_state(tester).autoVent, isTrue);
    expect(_state(tester).autoMist, isTrue);
  });

  testWidgets('schedule tab: empty list, editor, back, signup on save',
      (tester) async {
    final router = await _pumpDemo(tester);
    await _open(tester, ScheduleDevice.cool);
    await _tap(tester, DeviceSheetKeys.scheduledTab);
    expect(find.text('routine_schedule_empty'.tr()), findsOneWidget);
    await _tap(tester, DemoControlSheet.addScheduleKey);
    expect(find.byType(ScheduleEditorBody), findsOneWidget);
    // 뒤로가기는 시트가 아니라 편집기를 닫는다.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ScheduleEditorBody), findsNothing);
    expect(find.byKey(DeviceSheetKeys.surface), findsOneWidget);

    await _tap(tester, DemoControlSheet.addScheduleKey);
    await tester.ensureVisible(find.byKey(DemoControlSheet.saveScheduleKey));
    await _tap(tester, DemoControlSheet.saveScheduleKey);
    await tester.pumpAndSettle();
    expect(find.text('demo_signup_title'.tr()), findsOneWidget);
    await tester.tap(find.byKey(demoSignupCtaKey));
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/signup');
    expect(find.byKey(DeviceSheetKeys.surface), findsNothing);
  });

  testWidgets('every control stays offline', (tester) async {
    final network = installNetworkAttemptLog();
    await _pumpDemo(tester);
    for (final device in const [
      ScheduleDevice.fan,
      ScheduleDevice.mist,
      ScheduleDevice.cool,
      ScheduleDevice.led,
    ]) {
      await _open(tester, device);
      Future<void> tapIf(Key key) async {
        if (find.byKey(key).evaluate().isEmpty) return;
        await tester.ensureVisible(find.byKey(key));
        await _tap(tester, key);
        await tester.pump(const Duration(seconds: 2));
      }

      for (final key in const [
        _next,
        _power,
        _next,
        _power,
        DemoControlSheet.mistStartKey,
        AutoEnvToggle.rowKey,
        DeviceSheetKeys.scheduledTab,
        DemoControlSheet.addScheduleKey,
        DemoControlSheet.saveScheduleKey,
      ]) {
        await tapIf(key);
      }
      await tester.pumpAndSettle();
      expect(find.text('demo_signup_title'.tr()), findsOneWidget);
      await tester.tap(find.text('common_cancel'.tr()));
      await tester.pumpAndSettle();
      await _settle(tester);
      // 편집기가 열려 있으면 바깥을 눌러도 목록으로만 간다(실제 시트와 같다).
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(ScheduleEditorBody), findsNothing);
      await _close(tester);
    }
    expect(network.attempts, isEmpty);
  });
}
