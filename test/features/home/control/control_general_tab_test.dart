// 새 개별 제어 시트의 일반 탭 — 상태별로 무엇을 보내고 무엇을 잠그는지.
// 문구를 그대로 보려고 ko.json을 읽는다.
// ignore_for_file: implementation_imports
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/home/data/fan_choice_store.dart';
import 'package:vivanaut/features/home/domain/actuator_activity.dart';
import 'package:vivanaut/features/home/domain/fan_timer_duration.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/cage_control_actions.dart';
import 'package:vivanaut/features/home/presentation/control_pending.dart';
import 'package:vivanaut/features/home/presentation/device_run_providers.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/home/presentation/widgets/auto_env_toggle.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_general_tab.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_parts.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_sheet.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_stepper.dart';
import 'package:vivanaut/features/home/presentation/widgets/device_control_sheet.dart';
import 'package:vivanaut/features/home/presentation/widgets/device_sheet_parts.dart';
import 'package:vivanaut/features/my_cage/domain/actuator_state.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/device_command.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_reading.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';

import '../control_sheet_fixtures.dart';

const _on = ActuatorState.on;
const _off = ActuatorState.off;
const _h = Duration(hours: 1);
const _delay = Duration(milliseconds: 1500);
const _ledKey = '$kTestDeviceId:led';

class _MemoryStore implements FanChoiceStore {
  _MemoryStore([Map<String, FanTimerDuration?>? saved]) : saved = {...?saved};
  final Map<String, FanTimerDuration?> saved;

  @override
  bool hasSaved(String deviceId) => saved.containsKey(deviceId);
  @override
  FanTimerDuration? load(String deviceId) =>
      hasSaved(deviceId) ? saved[deviceId] : FanTimerDuration.m30;
  @override
  Future<void> save(String deviceId, FanTimerDuration? duration) async =>
      saved[deviceId] = duration;
}

ActuatorActivity _started({
  Duration? duration,
  Duration ago = const Duration(minutes: 5),
  ActivityOrigin origin = ActivityOrigin.manual,
}) =>
    ActuatorActivity(
        turnedOn: true,
        origin: origin,
        originId: switch (origin) {
          ActivityOrigin.schedule => 's1',
          ActivityOrigin.bulk => 'run1',
          _ => null,
        },
        issuedAt: clock.now().subtract(ago),
        duration: duration);

/// [left]만큼 남은 [total] 타이머.
ActuatorActivity _timer(Duration total, Duration left,
        {ActivityOrigin origin = ActivityOrigin.manual}) =>
    _started(duration: total, ago: total - left, origin: origin);

class _World {
  final sent = <(CommandAction, Map<String, dynamic>?)>[];
  final sourceIds = <String?>[];
  final telemetry = StreamController<TelemetryReading?>.broadcast();
  _MemoryStore store = _MemoryStore();
  TelemetryReading initial = reading();
  Map<ScheduleDevice, ActuatorActivity> activities = {};
  bool historyFails = false;
  ModuleLink link = ModuleLink.online;
  Map<String, dynamic> capabilities = {'hub': true};
  bool coolFanEnabled = true;
  bool autoEnv = false;
  FakeDeviceSettingsRepo settings = FakeDeviceSettingsRepo();
  CommandStatusFetcher statusFetcher = ackedOk;

  List<Override> get overrides => [
        ...controlOverrides(
          sent: sent,
          sourceIds: sourceIds,
          coolFanEnabled: coolFanEnabled,
          autoEnvReleased: autoEnv,
          settingsRepo: settings,
          online: link == ModuleLink.online,
          statusFetcher: statusFetcher,
          telemetryStream: (() async* {
            yield initial;
            yield* telemetry.stream;
          })(),
        ),
        moduleLinkProvider.overrideWith((ref, id) => link),
        fanChoiceStoreProvider.overrideWithValue(store),
        deviceActivitiesProvider.overrideWith((ref, id) async {
          ref.watch(telemetryStreamProvider(id).select((t) {
            final v = t.valueOrNull;
            return (v?.fan, v?.fan2, v?.led);
          }));
          if (historyFails) throw StateError('down');
          return activities;
        }),
        deviceListProvider.overrideWith((ref) async => [
              Device(
                id: kTestDeviceId,
                ownerId: null,
                enclosureId: null,
                name: 'test',
                isOnline: true,
                lastSeenAt: null,
                capabilities: capabilities,
              )
            ]),
      ];
}

Future<void> _pump(WidgetTester tester, _World w, ScheduleDevice device,
    {double width = 393, double textScale = 1}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 852);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
      overrides: w.overrides,
      child: MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
              data: MediaQueryData(
                  size: Size(width, 852),
                  textScaler: TextScaler.linear(textScale)),
              child: Scaffold(
                  body: Align(
                      alignment: Alignment.bottomCenter,
                      child: ControlSheet(
                          scope: const SingleScope(kTestDeviceId),
                          device: device)))))));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// 확인 대기·안내 타이머를 흘려보내고 화면을 걷는다.
Future<void> _drain(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 12));
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 40));
}

final _next = find.byKey(ControlStepper.nextKey);
final _prev = find.byKey(ControlStepper.prevKey);
final _switch = find.byKey(DeviceSheetKeys.powerSwitch);

Future<void> _tap(WidgetTester tester, Finder f, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await tester.tap(f);
    await tester.pump();
  }
}

String _time(WidgetTester tester) =>
    tester.widget<ControlStepper>(find.byType(ControlStepper)).value;

bool _timeLocked(WidgetTester tester) =>
    tester.widget<ControlStepper>(find.byType(ControlStepper)).onNext == null;

bool _isOn(WidgetTester tester) =>
    tester.widget<ControlPowerRow>(find.byType(ControlPowerRow)).on;

/// 밝기를 [v]로 옮기고 손을 뗀다.
Future<void> _dragBrightness(WidgetTester tester, double v) async {
  tester.widget<Slider>(find.byType(Slider)).onChanged!(v);
  await tester.pump();
  tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(v);
  await tester.pump();
}

double _brightness(WidgetTester tester) =>
    tester.widget<Slider>(find.byType(Slider)).value;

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

  group('환기팬', () {
    testWidgets('꺼짐 — 화살표는 값만 바꾸고, 켜면 그 시간으로 한 번 보낸다', (tester) async {
      final w = _World();
      await _pump(tester, w, ScheduleDevice.fan);
      expect(find.text('꺼짐'), findsOneWidget);
      expect(_time(tester), '계속');
      await _tap(tester, _next, 3);
      expect(_time(tester), '1시간');
      await tester.pump(_delay * 2);
      expect(w.sent, isEmpty);
      await _tap(tester, _switch);
      expect(w.sent, hasLength(1));
      expect(w.sent.single.$1, CommandAction.fanOn);
      expect(w.sent.single.$2, {'duration_ms': 3600000});
      // 확인 대기 — 스위치·시간이 잠기고 목표 상태 + shimmer.
      expect(find.byKey(DeviceSheetKeys.loading), findsOneWidget);
      expect(_isOn(tester), isTrue);
      expect(_timeLocked(tester), isTrue);
      await _tap(tester, _switch);
      expect(w.sent, hasLength(1));
      await _drain(tester);
      expect(w.store.saved[kTestDeviceId], FanTimerDuration.h1);
    });

    testWidgets('켜기가 거절되면 저장하지 않는다', (tester) async {
      final w = _World()
        ..statusFetcher = (_) async => (status: 'acked', result: 'busy');
      await _pump(tester, w, ScheduleDevice.fan);
      await _tap(tester, _next);
      await _tap(tester, _switch);
      await tester.pump(const Duration(seconds: 2));
      expect(_isOn(tester), isFalse);
      expect(w.store.saved, isEmpty);
      await _drain(tester);
    });

    testWidgets('타이머 중 — 남은 시간을 보이고 화살표는 잠긴다', (tester) async {
      final w = _World()
        ..initial = reading(fan: _on)
        ..activities = {
          ScheduleDevice.fan: _timer(_h * 2,
              const Duration(minutes: 8, seconds: 56, milliseconds: 500))
        };
      await _pump(tester, w, ScheduleDevice.fan);
      expect(find.text('켜짐 · 8m 56s 뒤 종료'), findsOneWidget);
      expect(_time(tester), '2시간');
      expect(_timeLocked(tester), isTrue);
      await _tap(tester, _next, 2);
      await tester.pump(_delay * 2);
      expect(w.sent, isEmpty);
      // 끄기는 된다.
      await _tap(tester, _switch);
      expect(w.sent.single, (CommandAction.fanOff, null));
      await _drain(tester);
    });

    testWidgets("'계속' 중 화살표 2번 — 마지막 조작 1.5초 뒤 한 번", (tester) async {
      final w = _World()
        ..initial = reading(fan: _on)
        ..activities = {ScheduleDevice.fan: _started()};
      await _pump(tester, w, ScheduleDevice.fan);
      expect(find.text('켜짐'), findsOneWidget);
      expect(_time(tester), '계속');
      await _tap(tester, _next);
      await tester.pump(const Duration(seconds: 1));
      await _tap(tester, _next);
      expect(_time(tester), '30분');
      await tester.pump(const Duration(milliseconds: 1400));
      expect(w.sent, isEmpty);
      await tester.pump(const Duration(milliseconds: 100));
      expect(w.sent, hasLength(1));
      expect(w.sent.single.$1, CommandAction.fanOn);
      expect(w.sent.single.$2, {'duration_ms': 1800000});
      w.activities = {ScheduleDevice.fan: _timer(_h ~/ 2, _h ~/ 2)};
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_time(tester), '30분');
      expect(_timeLocked(tester), isTrue);
      expect(find.textContaining('뒤 종료'), findsOneWidget);
      await _drain(tester);
      expect(w.store.saved[kTestDeviceId], FanTimerDuration.m30);
    });

    testWidgets("'계속' 중 시간 변경이 실패하면 값을 되돌린다", (tester) async {
      final w = _World()
        ..initial = reading(fan: _on)
        ..activities = {ScheduleDevice.fan: _started()}
        ..statusFetcher = (_) async => (status: 'acked', result: 'busy');
      await _pump(tester, w, ScheduleDevice.fan);
      await _tap(tester, _next);
      await tester.pump(_delay);
      expect(w.sent, hasLength(1));
      await tester.pump(const Duration(seconds: 2));
      expect(_time(tester), '계속');
      expect(_timeLocked(tester), isFalse);
      expect(w.store.saved, isEmpty);
      await _drain(tester);
    });

    testWidgets("한 바퀴 돌아 '계속'으로 오면 보내지 않는다", (tester) async {
      final w = _World()
        ..initial = reading(fan: _on)
        ..activities = {ScheduleDevice.fan: _started()};
      await _pump(tester, w, ScheduleDevice.fan);
      await _tap(tester, _next);
      await _tap(tester, _prev);
      await tester.pump(_delay * 2);
      expect(w.sent, isEmpty);
      await _drain(tester);
    });

    testWidgets('1.5초를 기다리는 동안 시트가 닫히면 보내지 않는다', (tester) async {
      final w = _World()
        ..initial = reading(fan: _on)
        ..activities = {ScheduleDevice.fan: _started()};
      await _pump(tester, w, ScheduleDevice.fan);
      await _tap(tester, _next);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
      expect(w.sent, isEmpty);
    });

    testWidgets('기다리는 동안 끄면 시간 명령은 나가지 않는다', (tester) async {
      final w = _World()
        ..initial = reading(fan: _on)
        ..activities = {ScheduleDevice.fan: _started()};
      await _pump(tester, w, ScheduleDevice.fan);
      await _tap(tester, _next);
      await _tap(tester, _switch);
      await tester.pump(_delay * 2);
      expect(w.sent, [(CommandAction.fanOff, null)]);
      await _drain(tester);
    });

    testWidgets('예약 작동 중 — 카드가 보이고 끄기만 된다', (tester) async {
      final w = _World()
        ..autoEnv = true
        ..initial = reading(fan: _on)
        ..activities = {
          ScheduleDevice.fan: _started(origin: ActivityOrigin.schedule)
        };
      await _pump(tester, w, ScheduleDevice.fan);
      expect(find.text('예약 일정이 작동 중입니다'), findsOneWidget);
      expect(find.text('예약 일정을 중지하면\n즉시 작동 기능을 다시 사용할 수 있습니다'), findsOneWidget);
      expect(_isOn(tester), isTrue);
      expect(_time(tester), '계속');
      expect(tester.widget<AutoEnvToggle>(find.byType(AutoEnvToggle)).enabled,
          isFalse);
      await _tap(tester, _next, 2);
      await tester.pump(_delay * 2);
      expect(w.sent, isEmpty);
      await _tap(tester, _switch);
      expect(w.sent, [(CommandAction.fanOff, null)]);
      w.activities = {};
      w.telemetry.add(reading());
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('예약 일정이 작동 중입니다'), findsNothing);
      await _drain(tester);
    });

    testWidgets('이력을 못 읽었는데 켜짐 — 시간은 잠기고 끄기는 된다', (tester) async {
      final w = _World()
        ..autoEnv = true
        ..initial = reading(fan: _on)
        ..historyFails = true;
      await _pump(tester, w, ScheduleDevice.fan);
      expect(find.text('켜짐'), findsOneWidget);
      expect(_time(tester), '--');
      expect(_timeLocked(tester), isTrue);
      expect(tester.widget<AutoEnvToggle>(find.byType(AutoEnvToggle)).enabled,
          isTrue);
      await _tap(tester, _switch);
      expect(w.sent, [(CommandAction.fanOff, null)]);
      await _drain(tester);
    });

    testWidgets("자동 환기가 켠 팬 — '자동', 화살표는 가장 짧은/긴 시간부터", (tester) async {
      final w = _World()
        ..initial = reading(fan: _on)
        ..activities = {
          ScheduleDevice.fan: _started(origin: ActivityOrigin.auto)
        };
      await _pump(tester, w, ScheduleDevice.fan);
      expect(_time(tester), '자동');
      expect(find.text('켜짐'), findsOneWidget);
      await _tap(tester, _prev);
      expect(_time(tester), '2시간');
      await _tap(tester, _next, 2);
      expect(_time(tester), '10분');
      await tester.pump(_delay);
      expect(w.sent.single.$2, {'duration_ms': 600000});
      await _drain(tester);
    });

    group('자동 환기의 타이머가 도는 팬', () {
      _World auto() => _World()
        ..initial = reading(fan: _on)
        ..activities = {
          ScheduleDevice.fan: _timer(_h, const Duration(minutes: 40),
              origin: ActivityOrigin.auto)
        };

      testWidgets('시간을 고르면 끄기가 확인된 뒤 켠다', (tester) async {
        final w = auto();
        await _pump(tester, w, ScheduleDevice.fan);
        await _tap(tester, _next);
        expect(_time(tester), '10분');
        await tester.pump(_delay);
        expect([for (final c in w.sent) c.$1], [CommandAction.fanOff]);
        w.activities = {};
        w.telemetry.add(reading(fan: _off));
        await tester.pump(const Duration(milliseconds: 50));
        expect([for (final c in w.sent) c.$1],
            [CommandAction.fanOff, CommandAction.fanOn]);
        expect(w.sent.last.$2, {'duration_ms': 600000});
        w.activities = {
          ScheduleDevice.fan: _started(
              duration: const Duration(minutes: 10), ago: Duration.zero)
        };
        w.telemetry.add(reading(fan: _on));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        expect(_isOn(tester), isTrue);
        expect(_time(tester), '10분');
        expect(w.store.saved[kTestDeviceId], FanTimerDuration.m10);
        await _drain(tester);
        expect(w.sent, hasLength(2));
      });

      testWidgets('끄기가 거절되면 켜기를 보내지 않는다', (tester) async {
        final w = auto()
          ..statusFetcher = (_) async => (status: 'acked', result: 'busy');
        await _pump(tester, w, ScheduleDevice.fan);
        await _tap(tester, _next);
        await tester.pump(_delay);
        await tester.pump(const Duration(seconds: 2));
        expect([for (final c in w.sent) c.$1], [CommandAction.fanOff]);
        expect(_time(tester), '자동');
        expect(w.store.saved, isEmpty);
        await _drain(tester);
      });

      testWidgets('끈 뒤 켜지 못하면 꺼져 있다고 알린다', (tester) async {
        final w = auto();
        w.statusFetcher = (_) async =>
            (status: 'acked', result: w.sent.length == 1 ? 'ok' : 'busy');
        await _pump(tester, w, ScheduleDevice.fan);
        await _tap(tester, _next);
        await tester.pump(_delay);
        w.activities = {};
        w.telemetry.add(reading(fan: _off));
        await tester.pump(const Duration(milliseconds: 50));
        expect(w.sent, hasLength(2));
        await tester.pump(const Duration(seconds: 2));
        expect(find.textContaining('다시 켜지 못해 꺼져 있어요'), findsOneWidget);
        expect(_isOn(tester), isFalse);
        expect(w.store.saved, isEmpty);
        await _drain(tester);
      });

      testWidgets("'계속'은 끄지 않고 켜기 한 번", (tester) async {
        final w = auto();
        await _pump(tester, w, ScheduleDevice.fan);
        await _tap(tester, _prev);
        await _tap(tester, _next);
        expect(_time(tester), '계속');
        await tester.pump(_delay);
        expect(w.sent.single, (CommandAction.fanOn, null));
        await _drain(tester);
      });
    });

    testWidgets("저장값이 없으면 '계속', 있으면 그 값", (tester) async {
      await _pump(tester, _World(), ScheduleDevice.fan);
      expect(_time(tester), '계속');
      await tester.pumpWidget(const SizedBox());
      await _pump(
          tester,
          _World()..store = _MemoryStore({kTestDeviceId: FanTimerDuration.m30}),
          ScheduleDevice.fan);
      expect(_time(tester), '30분');
      await _drain(tester);
    });

    testWidgets('연결 확인 중 — 모두 잠기고 "확인 중"', (tester) async {
      final w = _World()
        ..autoEnv = true
        ..link = ModuleLink.unknown;
      await _pump(tester, w, ScheduleDevice.fan);
      expect(find.text('확인 중'), findsOneWidget);
      expect(_timeLocked(tester), isTrue);
      expect(tester.widget<AutoEnvToggle>(find.byType(AutoEnvToggle)).enabled,
          isFalse);
      await _tap(tester, _switch);
      await tester.pump(_delay);
      expect(w.sent, isEmpty);
      await _drain(tester);
    });

    testWidgets('연결 끊김 — 스위치가 잠기고 이유가 보인다', (tester) async {
      final w = _World()..link = ModuleLink.offline;
      await _pump(tester, w, ScheduleDevice.fan);
      expect(find.text('연결 끊김'), findsOneWidget);
      await _tap(tester, _switch);
      expect(w.sent, isEmpty);
      await _drain(tester);
    });

    testWidgets('자동 환기 스위치는 서버 설정에 저장한다', (tester) async {
      final w = _World()..autoEnv = true;
      await _pump(tester, w, ScheduleDevice.fan);
      expect(find.textContaining('2시간 이상'), findsOneWidget);
      await tester.tap(find.text('자동 환기'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(w.settings.patches, [
        {'auto_vent_enabled': true}
      ]);
      expect(w.sent, isEmpty);
      await _drain(tester);
    });
  });

  group('LED', () {
    _World led({
      int? max,
      bool dimmable = true,
      ActuatorState state = _off,
      int? brightness,
      ActuatorActivity? activity,
      Map<String, FanTimerDuration?>? saved,
    }) =>
        _World()
          ..capabilities = {
            'led_dimmable': dimmable,
            if (max != null) 'led_timer_max_ms': max,
          }
          ..initial = reading(led: state, ledBrightness: brightness)
          ..activities = {if (activity != null) ScheduleDevice.led: activity}
          ..store = _MemoryStore(saved);

    testWidgets('상한 미보고 — 시간 줄이 없고 duration_ms를 싣지 않는다', (tester) async {
      final w = led(saved: {_ledKey: FanTimerDuration.h1});
      await _pump(tester, w, ScheduleDevice.led);
      expect(find.text('실행 시간'), findsNothing);
      expect(find.text('밝기'), findsOneWidget);
      await _tap(tester, _switch);
      expect(w.sent, hasLength(1));
      expect(w.sent.single.$1, CommandAction.ledOn);
      expect(w.sent.single.$2, {'brightness': 60});
      await _drain(tester);
    });

    testWidgets('상한 3시간 — 30분·1·2·3시간·계속으로 돈다', (tester) async {
      final w = led(max: 10800000);
      await _pump(tester, w, ScheduleDevice.led);
      final seen = [_time(tester)];
      for (var i = 0; i < 5; i++) {
        await _tap(tester, _next);
        seen.add(_time(tester));
      }
      expect(seen, ['계속', '30분', '1시간', '2시간', '3시간', '계속']);
      await _drain(tester);
    });

    testWidgets('상한 2시간 — 3시간이 없다', (tester) async {
      await _pump(tester, led(max: 7200000), ScheduleDevice.led);
      await _tap(tester, _prev);
      expect(_time(tester), '2시간');
      await _drain(tester);
    });

    testWidgets('1시간·밝기 80 켜기 → 둘을 함께 한 번에 싣는다', (tester) async {
      final w = led(max: 10800000);
      await _pump(tester, w, ScheduleDevice.led);
      await _tap(tester, _next, 2);
      await _dragBrightness(tester, 80);
      expect(w.sent, isEmpty);
      await _tap(tester, _switch);
      expect(w.sent, hasLength(1));
      expect(w.sent.single.$1, CommandAction.ledOn);
      expect(w.sent.single.$2, {'brightness': 80, 'duration_ms': 3600000});
      await _drain(tester);
      expect(w.store.saved[_ledKey], FanTimerDuration.h1);
    });

    testWidgets('밝기를 못 바꾸는 LED도 시간은 싣는다', (tester) async {
      final w = led(max: 10800000, dimmable: false);
      await _pump(tester, w, ScheduleDevice.led);
      expect(find.text('밝기'), findsNothing);
      await _tap(tester, _next, 2);
      await _tap(tester, _switch);
      expect(w.sent.single.$2, {'duration_ms': 3600000});
      await _drain(tester);
    });

    testWidgets('타이머 30분 남음 — 밝기를 바꾸면 남은 시간을 함께 싣는다', (tester) async {
      final w = led(
          max: 10800000,
          state: _on,
          brightness: 80,
          activity: _timer(_h, _h ~/ 2));
      await _pump(tester, w, ScheduleDevice.led);
      expect(_brightness(tester), 80);
      expect(_timeLocked(tester), isTrue);
      await _dragBrightness(tester, 40);
      expect(w.sent, hasLength(1));
      expect(w.sent.single.$1, CommandAction.ledOn);
      expect(w.sent.single.$2!['brightness'], 40);
      expect(
          w.sent.single.$2!['duration_ms'], inInclusiveRange(1795000, 1800000));
      // 남은 시간으로 다시 걸려도 고른 시간은 그대로 보인다.
      w.activities = {
        ScheduleDevice.led: _timer(const Duration(minutes: 29, seconds: 59),
            const Duration(minutes: 29, seconds: 59))
      };
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_time(tester), '1시간');
      await _drain(tester);
    });

    testWidgets('일괄 타이머 중 밝기 변경 — 앞선 실행 id와 남은 시간을 싣는다', (tester) async {
      final w = led(
          max: 10800000,
          state: _on,
          brightness: 80,
          activity: _timer(_h, _h ~/ 2, origin: ActivityOrigin.bulk));
      await _pump(tester, w, ScheduleDevice.led);
      await _dragBrightness(tester, 40);
      expect(w.sent.single.$1, CommandAction.ledOn);
      expect(w.sent.single.$2!['brightness'], 40);
      expect(
          w.sent.single.$2!['duration_ms'], inInclusiveRange(1795000, 1800000));
      expect(w.sourceIds, ['run1']);
      await _drain(tester);
    });

    testWidgets("개별 타이머와 일괄 '계속' 중 밝기 변경 — 실행 id를 싣지 않는다", (tester) async {
      for (final activity in [
        _timer(_h, _h ~/ 2),
        _started(origin: ActivityOrigin.bulk),
      ]) {
        final w =
            led(max: 10800000, state: _on, brightness: 80, activity: activity);
        await _pump(tester, w, ScheduleDevice.led);
        await _dragBrightness(tester, 40);
        expect(w.sourceIds, [null]);
        await _drain(tester);
      }
    });

    testWidgets('타이머가 10초도 안 남았으면 밝기를 보내지 않고 되돌린다', (tester) async {
      final w = led(
          max: 10800000,
          state: _on,
          brightness: 80,
          activity: _timer(_h, const Duration(seconds: 8)));
      await _pump(tester, w, ScheduleDevice.led);
      await _dragBrightness(tester, 40);
      expect(w.sent, isEmpty);
      expect(_brightness(tester), 80);
      await _drain(tester);
    });

    testWidgets('방금 끝난 타이머 — 꺼짐 보고 전에는 밝기를 보내지 않는다', (tester) async {
      final w = led(
          max: 10800000,
          state: _on,
          brightness: 80,
          activity: _timer(_h, const Duration(seconds: -5)));
      await _pump(tester, w, ScheduleDevice.led);
      await _dragBrightness(tester, 40);
      expect(w.sent, isEmpty);
      expect(_brightness(tester), 80);
      expect(find.textContaining('곧 꺼질 예정'), findsOneWidget);
      await _drain(tester);
    });

    testWidgets("'계속' 중 밝기 변경 — duration_ms 없음, 실패하면 되돌린다", (tester) async {
      final w =
          led(max: 10800000, state: _on, brightness: 80, activity: _started())
            ..statusFetcher = (_) async => (status: 'acked', result: 'busy');
      await _pump(tester, w, ScheduleDevice.led);
      await _dragBrightness(tester, 40);
      expect(w.sent.single, isA<(CommandAction, Map<String, dynamic>?)>());
      expect(w.sent.single.$2, {'brightness': 40});
      await tester.pump(const Duration(seconds: 2));
      expect(_brightness(tester), 80);
      await _drain(tester);
    });

    testWidgets("'계속' 중 시간 변경 — 1.5초 뒤 밝기와 함께 한 번", (tester) async {
      final w =
          led(max: 10800000, state: _on, brightness: 80, activity: _started());
      await _pump(tester, w, ScheduleDevice.led);
      await _tap(tester, _next);
      await tester.pump(const Duration(seconds: 1));
      // 기다리는 동안 밝기를 바꾸면 한 명령으로 모은다(마지막 조작 기준).
      await _dragBrightness(tester, 40);
      await tester.pump(const Duration(milliseconds: 1400));
      expect(w.sent, isEmpty);
      await tester.pump(const Duration(milliseconds: 100));
      expect(w.sent, hasLength(1));
      expect(w.sent.single.$2, {'brightness': 40, 'duration_ms': 1800000});
      await _drain(tester);
    });

    testWidgets("끝 시각이 지났는데 켜짐 — '켜짐'만 보이고 '계속'처럼 다룬다", (tester) async {
      final w = led(
          max: 10800000,
          state: _on,
          brightness: 80,
          activity: _started(duration: _h, ago: _h * 2));
      await _pump(tester, w, ScheduleDevice.led);
      expect(find.text('켜짐'), findsOneWidget);
      expect(find.textContaining('뒤 종료'), findsNothing);
      expect(_time(tester), '계속');
      expect(_timeLocked(tester), isFalse);
      await _dragBrightness(tester, 40);
      expect(w.sent.single.$2, {'brightness': 40});
      await _drain(tester);
    });

    testWidgets('예약 작동 중·이력 모름 — 밝기가 잠긴다', (tester) async {
      await _pump(
          tester,
          led(
              state: _on,
              brightness: 80,
              activity: _started(origin: ActivityOrigin.schedule)),
          ScheduleDevice.led);
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, led(state: _on, brightness: 80)..historyFails = true,
          ScheduleDevice.led);
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
      await _drain(tester);
    });

    testWidgets('구 펌웨어(상태 모름) — 켜기/끄기 버튼 둘', (tester) async {
      final w = led(state: ActuatorState.unavailable, dimmable: false);
      await _pump(tester, w, ScheduleDevice.led);
      expect(find.text('상태 모름'), findsOneWidget);
      expect(_switch, findsNothing);
      await tester.tap(find.byKey(const Key('led_off')));
      await tester.pump();
      expect(w.sent, [(CommandAction.ledOff, null)]);
      // 확인을 기다리는 동안에도 '꺼짐'이라고 하지 않는다.
      expect(find.text('상태 모름'), findsOneWidget);
      expect(find.byKey(DeviceSheetKeys.loading), findsOneWidget);
      await _drain(tester);
    });

    testWidgets('밝기를 끄는 도중 예약이 켜면 보내지 않고 되돌린다', (tester) async {
      final w = led(state: _on, brightness: 80, activity: _started());
      await _pump(tester, w, ScheduleDevice.led);
      final slider = find.byType(Slider);
      final g = await tester.startGesture(tester.getCenter(slider));
      await g.moveBy(const Offset(-80, 0));
      await tester.pump();
      expect(_brightness(tester), lessThan(80));
      w.activities = {
        ScheduleDevice.led: _started(origin: ActivityOrigin.schedule)
      };
      ProviderScope.containerOf(tester.element(slider))
          .invalidate(deviceActivitiesProvider);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      await g.up();
      await tester.pump();
      expect(w.sent, isEmpty);
      expect(_brightness(tester), 80);
      await _drain(tester);
    });
  });

  group('온열 매트', () {
    _World mat({
      ActuatorState state = _off,
      ActuatorActivity? activity,
      Map<String, FanTimerDuration?>? saved,
    }) =>
        _World()
          ..capabilities = {'hub': true, 'fan2_timer_max_ms': 43200000}
          ..initial = reading(fan2: state)
          ..activities = {if (activity != null) ScheduleDevice.cool: activity}
          ..store = _MemoryStore(saved);

    testWidgets("저장값이 없으면 '계속', 6시간이 저장됐으면 '6시간'", (tester) async {
      await _pump(tester, mat(), ScheduleDevice.cool);
      expect(_time(tester), '계속');
      await tester.pumpWidget(const SizedBox());
      await _pump(
          tester,
          mat(saved: {'$kTestDeviceId:fan2': FanTimerDuration.h6}),
          ScheduleDevice.cool);
      expect(_time(tester), '6시간');
      await _drain(tester);
    });

    testWidgets("'계속'으로 켜기 — 묻지 않고 시간 없는 fan2_on 한 번", (tester) async {
      final w = mat();
      await _pump(tester, w, ScheduleDevice.cool);
      await _tap(tester, _switch);
      expect(w.sent, [(CommandAction.fan2On, null)]);
      await _drain(tester);
    });

    testWidgets("켜져 있으면 '계속'이어도 시간이 잠기고 이유가 보인다", (tester) async {
      final w = mat(state: _on, activity: _started());
      await _pump(tester, w, ScheduleDevice.cool);
      expect(_timeLocked(tester), isTrue);
      expect(find.textContaining('켜진 동안에는 시간을 바꿀 수 없어요'), findsOneWidget);
      expect(find.textContaining('과열은 개체에 위험하니'), findsOneWidget);
      await _tap(tester, _switch);
      expect(w.sent, [(CommandAction.fan2Off, null)]);
      await _drain(tester);
    });

    testWidgets('못 쓰는 기기인데 켜짐 — 끄기 한 번만 되고 예약 탭이 없다', (tester) async {
      final w = mat(state: _on, activity: _started())
        ..capabilities = {'hub': false};
      await _pump(tester, w, ScheduleDevice.cool);
      expect(find.byType(ControlStepper), findsNothing);
      expect(find.byKey(DeviceSheetKeys.scheduledTab), findsNothing);
      await _tap(tester, _switch);
      expect(w.sent, [(CommandAction.fan2Off, null)]);
      w.activities = {};
      w.telemetry.add(reading(fan2: _off));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(_isOn(tester), isFalse);
      await _tap(tester, _switch);
      expect(w.sent, hasLength(1), reason: '켜기는 되지 않는다');
      await _drain(tester);
    });

    testWidgets('폭 320·글자 2.0배에서 남은 시간이 넘치지 않는다', (tester) async {
      final w = mat(
          state: _on,
          activity: _timer(
              _h * 12, const Duration(hours: 11, minutes: 50, seconds: 30)));
      await _pump(tester, w, ScheduleDevice.cool, width: 320, textScale: 2);
      expect(find.text('켜짐 · 11h 50m 뒤 종료'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final text = tester.renderObject(find.text('켜짐 · 11h 50m 뒤 종료'));
      final row = tester.getRect(find.byKey(DeviceSheetKeys.powerRow));
      final box = tester.getRect(find.text('켜짐 · 11h 50m 뒤 종료'));
      expect(text.attached, isTrue);
      expect(row.top <= box.top && box.bottom <= row.bottom, isTrue,
          reason: '글자가 줄 밖으로 나가면 잘린다');
      await _drain(tester);
    });
  });

  group('분무', () {
    testWidgets('3·5·9초로 돌고, [1회 분사 시작]만 보낸다(실행 취소 2초 뒤)', (tester) async {
      final w = _World();
      await _pump(tester, w, ScheduleDevice.mist);
      expect(find.text('분무 시간'), findsOneWidget);
      expect(find.byType(ControlPowerRow), findsNothing);
      expect(_time(tester), '3초');
      await _tap(tester, _next);
      expect(_time(tester), '5초');
      await _tap(tester, _next);
      expect(_time(tester), '9초');
      await _tap(tester, _next);
      expect(_time(tester), '3초');
      await _tap(tester, _next);
      await tester.pump(_delay * 2);
      expect(w.sent, isEmpty);
      await tester.tap(find.text('1회 분사 시작'));
      await tester.pump();
      expect(w.sent, isEmpty);
      expect(_timeLocked(tester), isTrue);
      await tester.pump(kMistUndoWindow);
      expect(w.sent, hasLength(1));
      expect(w.sent.single.$1, CommandAction.mist);
      expect(w.sent.single.$2, {'duration_ms': 5000});
      await _drain(tester);
    });

    testWidgets('연결 끊김 — 버튼이 잠기고 이유를 적는다', (tester) async {
      final w = _World()..link = ModuleLink.offline;
      await _pump(tester, w, ScheduleDevice.mist);
      expect(find.text('연결 끊김'), findsOneWidget);
      expect(
          tester.widget<DeviceSheetCta>(find.byType(DeviceSheetCta)).onPressed,
          isNull);
      await _drain(tester);
    });
  });

  // figma-structure.md의 좌표(시트 왼쪽 위 기준)와 비교한다.
  group('Figma 수치', () {
    Rect at(WidgetTester tester, Finder f) {
      final sheet = tester.getRect(find.byKey(DeviceSheetKeys.surface));
      return tester.getRect(f).shift(-sheet.topLeft);
    }

    Finder card() => find.byType(ControlListCard);
    Finder power() => find.byKey(DeviceSheetKeys.powerRow);

    testWidgets('2481:16467 환기팬 타이머 중 — 높이 339', (tester) async {
      final w = _World()
        ..autoEnv = true
        ..initial = reading(fan: _on)
        ..activities = {
          ScheduleDevice.fan:
              _timer(_h * 2, const Duration(minutes: 8, seconds: 56))
        };
      await _pump(tester, w, ScheduleDevice.fan);
      expect(at(tester, find.byKey(DeviceSheetKeys.segment)),
          const Rect.fromLTWH(24, 20, 345, 32));
      expect(at(tester, card()), const Rect.fromLTWH(24, 68, 345, 52));
      expect(at(tester, _prev), const Rect.fromLTWH(221, 78, 32, 32));
      expect(at(tester, _next), const Rect.fromLTWH(329, 78, 32, 32));
      expect(at(tester, power()), const Rect.fromLTWH(24, 136, 345, 48));
      expect(at(tester, _switch), const Rect.fromLTWH(281, 144, 80, 32));
      expect(at(tester, find.byKey(AutoEnvToggle.rowKey)),
          const Rect.fromLTWH(24, 221, 345, 48));
      expect(at(tester, find.byKey(DeviceSheetKeys.surface)).height,
          closeTo(339, 1));
      await _drain(tester);
    });

    testWidgets('2481:16219 LED 타이머 중 — 두 줄 104, 높이 264', (tester) async {
      final w = _World()
        ..capabilities = {'led_dimmable': true, 'led_timer_max_ms': 10800000}
        ..initial = reading(led: _on, ledBrightness: 50)
        ..activities = {
          ScheduleDevice.led: _timer(_h * 2, const Duration(minutes: 110))
        };
      await _pump(tester, w, ScheduleDevice.led);
      expect(at(tester, card()), const Rect.fromLTWH(24, 68, 345, 104));
      final slider = at(tester, find.byType(Slider));
      expect((slider.left, slider.right), (111, 361));
      expect(slider.center.dy, 146);
      expect(at(tester, power()), const Rect.fromLTWH(24, 188, 345, 48));
      expect(at(tester, find.byKey(DeviceSheetKeys.surface)).height, 264);
      await _drain(tester);
    });

    testWidgets('2481:16420 예약 작동 중 카드 345×89, 다음 줄 173', (tester) async {
      final w = _World()
        ..initial = reading(fan: _on)
        ..activities = {
          ScheduleDevice.fan: _started(origin: ActivityOrigin.schedule)
        };
      await _pump(tester, w, ScheduleDevice.fan);
      final alert = at(tester, find.byType(ScheduleRunningCard));
      expect(alert.topLeft, const Offset(24, 68));
      expect(alert.width, 345);
      expect(alert.height, closeTo(89, .6));
      expect(at(tester, card()).top, closeTo(173, .6));
      await _drain(tester);
    });

    testWidgets('2481:17657 카드에서 연 시트 — 제목 위 20, 세그먼트 57', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
          overrides: _World().overrides,
          child: MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(
                  body: Align(
                      alignment: Alignment.bottomCenter,
                      child: ControlSheet(
                          scope: SingleScope(kTestDeviceId, title: '크랑이네 사육장'),
                          device: ScheduleDevice.led))))));
      await tester.pump(const Duration(milliseconds: 50));
      final title = at(tester, find.text('크랑이네 사육장'));
      expect(title.top, 20);
      expect(title.center.dx, closeTo(196.5, .5));
      expect(
          at(tester, find.byKey(DeviceSheetKeys.segment)).top, closeTo(57, 1));
      await _drain(tester);
    });

    for (final (name, device) in [
      ('환기팬', ScheduleDevice.fan),
      ('LED', ScheduleDevice.led),
      ('분무', ScheduleDevice.mist),
    ]) {
      testWidgets('폭 320·글자 2.0배에서 넘치지 않는다 — $name', (tester) async {
        final w = _World()
          ..autoEnv = true
          ..capabilities = {'led_dimmable': true, 'led_timer_max_ms': 10800000}
          ..initial = reading(fan: _on, led: _on, ledBrightness: 50)
          ..activities = {
            ScheduleDevice.fan: _started(origin: ActivityOrigin.schedule),
            ScheduleDevice.led: _timer(_h * 2, const Duration(minutes: 110)),
          };
        await _pump(tester, w, device, width: 320, textScale: 2);
        expect(tester.takeException(), isNull);
        await _drain(tester);
      });
    }
  });

  group('여는 함수', () {
    Future<void> open(WidgetTester tester, _World w,
        {required bool released, String? title}) async {
      await tester.pumpWidget(ProviderScope(
          overrides: [
            ...w.overrides,
            integratedControlProvider.overrideWithValue(released),
          ],
          child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                  body: Consumer(
                      builder: (context, ref, _) => TextButton(
                          onPressed: () => openControlSheet(context, ref,
                              scope: ControlScope.single(kTestDeviceId,
                                  title: title),
                              device: ScheduleDevice.fan),
                          child: const Text('open')))))));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('스위치 꺼짐 — 지금 시트', (tester) async {
      await open(tester, _World(), released: false);
      expect(find.byType(DeviceControlSheet), findsOneWidget);
      expect(find.byType(ControlSheet), findsNothing);
      await _drain(tester);
    });

    testWidgets('스위치 켜짐 — 새 시트, 제목이 있으면 위 가운데', (tester) async {
      await open(tester, _World(), released: true, title: '크랑이네 사육장');
      expect(find.byType(DeviceControlSheet), findsNothing);
      expect(find.byType(ControlGeneralTab), findsOneWidget);
      expect(find.text('크랑이네 사육장'), findsOneWidget);
      await _drain(tester);
    });
  });

  group('기기가 보고한 LED 상한', () {
    Device device(Object? max) => Device(
        id: 'd',
        ownerId: null,
        enclosureId: null,
        name: null,
        isOnline: true,
        lastSeenAt: null,
        capabilities: {'led_timer_max_ms': max});

    test('양의 정수만 인정한다', () {
      expect(device(10800000).ledTimerMaxMs, 10800000);
      for (final bad in [null, 0, -1, '10800000', 1.5]) {
        expect(device(bad).ledTimerMaxMs, isNull);
      }
    });

    test('기기 id로 읽는다', () async {
      final c = ProviderContainer(overrides: [
        deviceListProvider.overrideWith((ref) async => [device(7200000)])
      ]);
      addTearDown(c.dispose);
      await c.read(deviceListProvider.future);
      expect(c.read(ledTimerMaxMsForProvider('d')), 7200000);
      expect(c.read(ledTimerMaxMsForProvider('x')), isNull);
    });
  });
}
