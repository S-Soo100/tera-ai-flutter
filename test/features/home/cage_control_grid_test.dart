import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/features/home/presentation/cage_control_actions.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/home/presentation/widgets/cage_control_grid.dart';
import 'package:vivanaut/features/home/presentation/widgets/cage_device_tile.dart';
import 'package:vivanaut/features/home/presentation/widgets/device_control_sheet.dart';
import 'package:vivanaut/features/home/presentation/widgets/running_timer_chip.dart';
import 'package:vivanaut/features/home/domain/running_timer.dart';
import 'package:vivanaut/features/my_cage/domain/actuator_state.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_reading.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/shared/domain/fan_actuator.dart';
import 'package:vivanaut/shared/services/fan_timer_notification_service.dart';

const _deviceId = 'd1';

class _RecordingNotifs extends FanTimerNotificationService {
  final cancelled = <(String, FanActuator)>[];
  @override
  Future<void> cancelTimer(String deviceId,
      {FanActuator actuator = FanActuator.ventilation}) async {
    cancelled.add((deviceId, actuator));
  }
}

TelemetryReading _reading({
  ActuatorState fan = ActuatorState.off,
  ActuatorState fan2 = ActuatorState.unavailable,
  ActuatorState led = ActuatorState.unavailable,
  ActuatorState heaterState = ActuatorState.off,
  int? ledBrightness,
}) =>
    TelemetryReading(
      deviceId: _deviceId,
      tA: 28,
      hA: 60,
      aOk: true,
      tB: null,
      hB: null,
      bOk: false,
      relay: ActuatorState.off,
      fan: fan,
      fan2: fan2,
      heaterState: heaterState,
      heaterLocked: false,
      ts: DateTime(2026, 9, 2, 12),
      led: led,
      ledBrightness: ledBrightness,
    );

Future<void> _pump(
  WidgetTester tester, {
  TelemetryReading? reading,
  bool online = true,
  bool dimmable = false,
  List<RunningTimer> timers = const [],
  bool coolFanEnabled = true,
  FanTimerNotificationService? timerNotifs,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // 지금 화면의 시트를 본다. 새 시트는 control/ 아래 테스트가 본다.
        integratedControlProvider.overrideWithValue(false),
        if (timerNotifs != null)
          fanTimerNotificationServiceProvider.overrideWithValue(timerNotifs),
        coolFanEnabledProvider.overrideWithValue(coolFanEnabled),
        heaterAvailableProvider.overrideWithValue(coolFanEnabled),
        runningTimersProvider.overrideWith((ref) async => timers),
        currentDeviceIdProvider.overrideWith((ref) async => _deviceId),
        telemetryStreamProvider
            .overrideWith((ref, id) => Stream.value(reading ?? _reading())),
        moduleOnlineProvider(_deviceId).overrideWithValue(online),
        moduleLinkProvider(_deviceId).overrideWithValue(
            online ? ModuleLink.online : ModuleLink.offline),
        deviceListProvider.overrideWith((ref) async => [
              Device(
                id: _deviceId,
                ownerId: null,
                enclosureId: null,
                name: 'test',
                isOnline: online,
                lastSeenAt: null,
                capabilities: {'led_dimmable': dimmable},
              )
            ]),
      ],
      child: const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: CageControlGrid())),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await ProviderScope.containerOf(tester.element(find.byType(CageControlGrid)))
      .read(deviceListProvider.future);
}

void main() {
  setUp(resetStaleHeaterCancelThrottle);

  testWidgets('타일 4개(환기팬·분무·냉각팬·LED) — 히터 꺼짐이면 히터팬 숨김', (tester) async {
    // 히터팬 타일은 사용자 지시로 평소 숨김(2026-09-04) — 켜짐/잠금일 때만
    // 나타난다(아래 테스트).
    await _pump(tester);
    expect(find.byKey(CageControlGrid.ventFanKey), findsOneWidget);
    expect(find.byKey(CageControlGrid.mistKey), findsOneWidget);
    expect(find.byKey(CageControlGrid.coolFanKey), findsOneWidget);
    expect(find.byKey(CageControlGrid.ledKey), findsOneWidget);
    expect(find.byKey(CageControlGrid.heatFanKey), findsNothing);
    expect(find.text('device_vent_fan'), findsOneWidget);
    expect(find.text('device_mist'), findsOneWidget);
    expect(find.text('device_cool_fan'), findsOneWidget);
    expect(find.text('device_heat_fan'), findsNothing);
    expect(find.text('device_led'), findsOneWidget);
  });

  testWidgets('냉각팬 미보고는 --로 남으며 탭해도 시트를 열지 않는다', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(CageControlGrid.coolFanKey));
    await tester.pumpAndSettle();
    expect(find.text('home_value_none'), findsOneWidget);
    expect(find.byKey(DeviceControlSheet.segmentKey), findsNothing);
  });

  testWidgets('히터 꺼짐 보고 시 히터 제어 시트(시간 칩)를 연다', (tester) async {
    await _pump(tester, reading: _reading(fan2: ActuatorState.off));
    await tester.tap(find.byKey(CageControlGrid.coolFanKey));
    await tester.pumpAndSettle();
    expect(find.byKey(DeviceControlSheet.segmentKey), findsOneWidget);
    expect(find.text('home_cooling_end_label'), findsNothing);
    // 옛 허브(fan2_timer_max_ms 미보고) — 1시간·2시간·계속.
    expect(find.byKey(const Key('fan_timer_60')), findsOneWidget);
    expect(find.byKey(const Key('fan_steady_on')), findsOneWidget);
  });

  RunningTimer heaterTimer({Duration startedAgo = const Duration(hours: 1)}) =>
      RunningTimer(
          id: 'h',
          deviceId: _deviceId,
          actuatorLabelKey: FanActuator.cooling.labelKey,
          durationMinutes: 360,
          endsAt: DateTime.now().add(const Duration(hours: 6) - startedAgo));

  testWidgets('히터 타이머 이력이 있어도 텔레메트리 꺼짐이면 카운트다운을 숨기고 완료 알림을 내린다(재부팅)',
      (tester) async {
    final notifs = _RecordingNotifs();
    await _pump(tester,
        reading: _reading(fan2: ActuatorState.off),
        timers: [heaterTimer()],
        timerNotifs: notifs);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('home_tile_on_with_fmt'), findsNothing);
    expect(notifs.cancelled, [(_deviceId, FanActuator.cooling)]);
  });

  testWidgets('막 켠 히터(15초 안)는 꺼짐 보고가 늦은 것일 수 있어 알림을 내리지 않는다', (tester) async {
    final notifs = _RecordingNotifs();
    await _pump(tester,
        reading: _reading(fan2: ActuatorState.off),
        timers: [heaterTimer(startedAgo: const Duration(seconds: 3))],
        timerNotifs: notifs);
    await tester.pump(const Duration(seconds: 1));
    expect(notifs.cancelled, isEmpty);
  });

  testWidgets('켜진 히터 타이머 → 타일 카운트다운, 알림은 그대로', (tester) async {
    final notifs = _RecordingNotifs();
    await _pump(tester,
        reading: _reading(fan2: ActuatorState.on),
        timers: [heaterTimer()],
        timerNotifs: notifs);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('home_tile_on_with_fmt'), findsOneWidget);
    expect(notifs.cancelled, isEmpty);
  });

  testWidgets('LED 탭 → 제어 시트, 밝기 보드면 슬라이더(보고 75 → 시드 80), 닫기만 하면 명령 없음',
      (tester) async {
    await _pump(tester,
        dimmable: true,
        reading: _reading(led: ActuatorState.on, ledBrightness: 75));
    await tester.tap(find.byKey(CageControlGrid.ledKey));
    await tester.pumpAndSettle();
    final slider = tester
        .widget<Slider>(find.byKey(DeviceControlSheet.brightnessSliderKey));
    expect(slider.value, 80);
    expect(slider.min, 20);
    expect(slider.max, 100);
    expect(slider.divisions, 8);
    final context = tester.element(find.byKey(DeviceControlSheet.powerRowKey));
    expect(
        ProviderScope.containerOf(context)
            .read(telemetryStreamProvider(_deviceId))
            .valueOrNull
            ?.ledBrightness,
        75);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets('밝기 미지원 기기는 슬라이더 없이 전원 행만', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(CageControlGrid.ledKey));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNothing);
    expect(find.byKey(DeviceControlSheet.powerRowKey), findsOneWidget);
  });

  testWidgets('히터 켜짐 → 히터팬 타일 노출 + handleHeaterTap 경유(2단 안전확인)',
      (tester) async {
    // 리뷰 2026-09-04: 예약·웹 콘솔로 켜진 히터를 앱에서 끌 유일한 진입점 —
    // 켜짐/잠금 상태에서 타일이 안 나타나면 과열=폐사 경로가 막힌다.
    await _pump(tester, reading: _reading(heaterState: ActuatorState.on));
    await tester.ensureVisible(find.byKey(CageControlGrid.heatFanKey));
    await tester.tap(find.byKey(CageControlGrid.heatFanKey));
    await tester.pumpAndSettle();
    expect(find.text('module_heater_confirm_title'), findsOneWidget);
  });

  testWidgets('환기팬 탭 → 제어 시트(즉시/예약 segment·전원·작동 시간). 열기만으로는 명령 없음',
      (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(CageControlGrid.ventFanKey));
    await tester.pumpAndSettle();
    expect(find.byKey(DeviceControlSheet.segmentKey), findsOneWidget);
    expect(find.byKey(DeviceControlSheet.powerRowKey), findsOneWidget);
    expect(find.text('home_fan_duration_label'), findsOneWidget);
    expect(find.byKey(const Key('fan_steady_on')), findsOneWidget);
    expect(find.byKey(const Key('fan_timer_30')), findsOneWidget);
  });

  testWidgets('분무 탭 → 제어 시트("1회 분사 시작"), 즉시 분사하지 않는다', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(CageControlGrid.mistKey));
    await tester.pumpAndSettle();
    expect(find.byKey(DeviceControlSheet.mistStartKey), findsOneWidget);
  });

  testWidgets('오프라인이면 배선 타일 탭 무반응(시트 없음)', (tester) async {
    await _pump(tester, online: false);
    await tester.tap(find.byKey(CageControlGrid.ventFanKey));
    await tester.pumpAndSettle();
    expect(find.byKey(DeviceControlSheet.segmentKey), findsNothing);
  });

  testWidgets('오프라인이면 마지막 상태 대신 흐린 "상태 모름"', (tester) async {
    await _pump(tester,
        online: false,
        reading: _reading(
            fan: ActuatorState.on,
            fan2: ActuatorState.on,
            led: ActuatorState.on,
            ledBrightness: 100));
    expect(find.text('device_state_unknown'), findsNWidgets(4));
    expect(find.text('device_state_on'), findsNothing);
    for (final t
        in tester.widgetList<CageDeviceTile>(find.byType(CageDeviceTile))) {
      expect(t.active, isFalse);
      expect(t.dimmed, isTrue);
    }
  });

  testWidgets('오프라인이면 온열 매트를 못 쓰는 기기도 "비활성화"가 아니라 "상태 모름"', (tester) async {
    await _pump(tester, online: false, coolFanEnabled: false);
    expect(find.text('device_state_unknown'), findsNWidgets(4));
    expect(find.text('device_state_disabled'), findsNothing);
  });

  testWidgets('LED unavailable(구 펌웨어) → "상태 모름" — 꺼짐으로 칠하지 않는다',
      (tester) async {
    await _pump(tester);
    expect(find.text('device_state_unknown'), findsOneWidget);
  });

  testWidgets('LED 켜짐 + 밝기 보고 → 퍼센트 표기', (tester) async {
    await _pump(tester,
        reading: _reading(led: ActuatorState.on, ledBrightness: 60));
    expect(find.text('redesign_led_on_brightness'), findsOneWidget);
  });

  testWidgets('환기팬 타이머 진행 중 → 타일 부제 "켜짐 · Nm Ns 뒤 꺼짐"', (tester) async {
    await _pump(tester, reading: _reading(fan: ActuatorState.on), timers: [
      RunningTimer(
          id: 't',
          deviceId: _deviceId,
          actuatorLabelKey: 'module_actuator_fan',
          durationMinutes: 30,
          endsAt: DateTime.now().add(const Duration(minutes: 20, seconds: 5)))
    ]);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('home_tile_on_with_fmt'), findsOneWidget);
    expect(find.text('home_timer_running'), findsNothing);
  });

  testWidgets('좁은 폭(384)에서도 타이머 부제가 "…"로 잘리지 않고 타일 안에 들어간다', (tester) async {
    // 2026-11-05 QA(Galaxy S21+, 약 384dp): "켜짐 · 9m 46s 뒤 꺼짐"이 잘렸다.
    tester.view.physicalSize = const Size(384, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester, reading: _reading(fan: ActuatorState.on), timers: [
      RunningTimer(
          id: 't',
          deviceId: _deviceId,
          actuatorLabelKey: 'module_actuator_fan',
          durationMinutes: 10,
          endsAt: DateTime.now().add(const Duration(minutes: 9, seconds: 46)))
    ]);
    await tester.pump(const Duration(seconds: 1));
    final status = find.text('home_tile_on_with_fmt');
    expect(tester.renderObject<RenderParagraph>(status).didExceedMaxLines,
        isFalse);
    final tile =
        find.ancestor(of: status, matching: find.byType(InkWell)).first;
    expect(tester.getRect(status).right,
        lessThanOrEqualTo(tester.getRect(tile).right));
  });

  test('formatCountdownShort — 1h 20m / 30m 56s / 7s', () {
    expect(
        formatCountdownShort(const Duration(hours: 1, minutes: 20, seconds: 3)),
        '1h 20m');
    expect(formatCountdownShort(const Duration(minutes: 30, seconds: 56)),
        '30m 56s');
    expect(formatCountdownShort(const Duration(seconds: 7)), '7s');
  });

  test(
      'LED payload — 밝기 보드만 brightness, 릴레이 보드·끄기는 null, duration_ms 없음(회신 §1.4)',
      () {
    expect(ledCommandPayload(on: true, dimmable: true, brightness: 60),
        {'brightness': 60});
    expect(
        ledCommandPayload(on: true, dimmable: false, brightness: 60), isNull);
    expect(
        ledCommandPayload(on: false, dimmable: true, brightness: 60), isNull);
  });
}
