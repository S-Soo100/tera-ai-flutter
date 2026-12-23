// 기기별 실행 상태 — 가짜 텔레메트리·명령 이력으로 판정과 다시 읽기를 본다.
import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/core/supabase/supabase_provider.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/domain/actuator_activity.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/cage_control_actions.dart';
import 'package:vivanaut/features/home/presentation/device_run_providers.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/my_cage/domain/actuator_state.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/device_command.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_reading.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';

import 'control_sheet_fixtures.dart';

Map<String, dynamic> _row(String action,
        {String source = 'manual',
        String? sourceId,
        int? ms,
        required Duration ago}) =>
    {
      'id': '$action-${ago.inSeconds}',
      'device_id': kTestDeviceId,
      'action': action,
      'status': 'acked',
      'result': 'ok',
      'payload': ms == null ? null : {'duration_ms': ms},
      'issued_at': clock.now().subtract(ago).toUtc().toIso8601String(),
      'source': source,
      'source_id': sourceId,
    };

const _h1 = 3600000;
const _fan = (deviceId: kTestDeviceId, device: ScheduleDevice.fan);

/// 가짜 이력 서버 + 텔레메트리. `FakeAsync` 안에서 만들고 쓴다.
class _Harness {
  _Harness(this.async, {this.rows = const [], this.online = true}) {
    container = ProviderContainer(overrides: [
      currentUserProvider.overrideWithValue(null),
      moduleOnlineProvider.overrideWith((ref, id) => online),
      telemetryStreamProvider.overrideWith((ref, id) => telemetry.stream),
      supabaseClientProvider.overrideWithValue(SupabaseClient(
          'https://test.supabase.co', 'test-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((request) async {
        requests.add(request.url.queryParameters);
        if (gate case final g?) await g.future;
        if (fail) {
          return http.Response('{"message":"down"}', 500, request: request);
        }
        final action = request.url.queryParameters['action'] ?? '';
        return http.Response(
            jsonEncode([
              for (final r in rows)
                if (action.contains('"${r['action']}"') ||
                    RegExp('[(,]${r['action']}[,)]').hasMatch(action))
                  r
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'});
      }))),
    ]);
  }

  final FakeAsync async;
  final telemetry = StreamController<TelemetryReading?>.broadcast();
  final requests = <Map<String, String>>[];
  final states = <DeviceRunState>[];
  List<Map<String, dynamic>> rows;
  bool online;
  bool fail = false;
  Completer<void>? gate;
  late final ProviderContainer container;

  /// 이력을 읽은 횟수(한 번에 fan·fan2·led 3건).
  int get reads => requests.length ~/ 3;

  DeviceRunState get state => container.read(deviceRunStateProvider(_fan));

  void listen([RunKey key = _fan]) {
    container.listen(deviceRunStateProvider(key), (_, next) => states.add(next),
        fireImmediately: true);
    settle();
  }

  void emit(TelemetryReading t) {
    telemetry.add(t);
    settle();
  }

  void settle() => async.elapse(const Duration(milliseconds: 10));
}

/// 켜짐/꺼짐이 먼저 보고된 상태로 구독까지 마친 하네스를 준다.
void _withHarness(
  void Function(_Harness h) body, {
  List<Map<String, dynamic>> Function()? rows,
  ActuatorState fan = ActuatorState.on,
  bool fail = false,
}) =>
    fakeAsync((async) {
      final h = _Harness(async, rows: rows?.call() ?? const [])..fail = fail;
      h.listen();
      h.emit(reading(fan: fan));
      body(h);
      h.container.dispose();
      async.flushMicrotasks();
      expect(async.nonPeriodicTimerCount, 0, reason: 'dispose 뒤 타이머가 남았다');
    }, initialTime: DateTime.utc(2026, 12, 22, 3));

void main() {
  test('출시 스위치는 기본 꺼짐', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(integratedControlProvider), isFalse);
  },
      skip: const bool.hasEnvironment('INTEGRATED_CONTROL')
          ? '스위치를 정해서 돌리는 중'
          : false);

  group('deviceRunStateProvider', () {
    test('켜짐 + 2시간 타이머 30분 경과 → 1시간 30분 남음, 시간 잠김', () {
      _withHarness(
          rows: () => [
                _row('fan_on', ms: 2 * _h1, ago: const Duration(minutes: 30))
              ], (h) {
        // 하네스가 흘려보낸 20ms를 빼고 비교한다.
        final now = DateTime.utc(2026, 12, 22, 3);
        expect(h.state.remaining(now), const Duration(minutes: 90));
        expect(h.state.activityKnown, isTrue);
        expect(h.state.timeLocked(now), isTrue);
      });
    });

    test('켜짐 + 시간 없음 → 잠기지 않는다', () {
      _withHarness(
          rows: () => [_row('fan_on', ago: const Duration(minutes: 30))], (h) {
        expect(h.state.isOn, isTrue);
        expect(h.state.remaining(clock.now()), isNull);
        expect(h.state.timeLocked(clock.now()), isFalse);
      });
    });

    test('켜짐 + 이력 조회 실패 → 모름이고 잠긴다', () {
      _withHarness(fail: true, (h) {
        expect(
            h.container.read(deviceActivitiesProvider(kTestDeviceId)).hasError,
            isTrue);
        expect(h.state.activityKnown, isFalse);
        expect(h.state.timeLocked(clock.now()), isTrue);
      });
    });

    test('꺼짐 + 예약이 낸 켜기 이력 → 예약 작동 중이 아니다', () {
      _withHarness(
          fan: ActuatorState.off,
          rows: () => [
                _row('fan_on',
                    source: 'schedule',
                    sourceId: 's1',
                    ago: const Duration(minutes: 5))
              ], (h) {
        expect(h.state.isScheduleRunning(clock.now()), isFalse);
        expect(h.state.timeLocked(clock.now()), isFalse);
      });
    });

    test('켜짐 + 자동 환기 1시간 → 잠기지 않는다', () {
      _withHarness(
          rows: () => [
                _row('fan_on',
                    source: 'auto', ms: _h1, ago: const Duration(minutes: 5))
              ], (h) {
        expect(h.state.activity!.origin, ActivityOrigin.auto);
        expect(h.state.timeLocked(clock.now()), isFalse);
      });
    });

    test('켜짐 + 최신 이력이 끄기 → 어긋남 = 모름, 잠긴다', () {
      _withHarness(
          rows: () => [_row('fan_off', ago: const Duration(minutes: 5))], (h) {
        expect(h.state.activityKnown, isFalse);
        expect(h.state.timeLocked(clock.now()), isTrue);
      });
    });

    test('켜짐 + 이력 없음 → 모름', () {
      _withHarness((h) {
        expect(h.state.activityKnown, isFalse);
        expect(h.state.timeLocked(clock.now()), isTrue);
      });
    });

    test('기기별 텔레메트리 칸과 연결 상태를 읽는다', () {
      fakeAsync((async) {
        final h = _Harness(async, online: false);
        h.listen();
        h.emit(reading(
            fan: ActuatorState.off,
            fan2: ActuatorState.on,
            led: ActuatorState.unavailable,
            relay: ActuatorState.on));
        DeviceRunState of(ScheduleDevice d) {
          final key = (deviceId: kTestDeviceId, device: d);
          return h.container.read(deviceRunStateProvider(key));
        }

        expect(of(ScheduleDevice.fan).state, ActuatorState.off);
        expect(of(ScheduleDevice.cool).state, ActuatorState.on);
        expect(of(ScheduleDevice.led).state, ActuatorState.unavailable);
        expect(of(ScheduleDevice.mist).state, ActuatorState.on);
        expect(of(ScheduleDevice.heater).state, ActuatorState.off);
        expect(of(ScheduleDevice.fan).linked, isFalse);
        h.container.dispose();
      });
    });

    test('값이 같으면 텔레메트리·30초 재조회가 와도 다시 알리지 않는다', () {
      _withHarness(
          rows: () => [
                _row('fan_on', ms: 2 * _h1, ago: const Duration(minutes: 30))
              ], (h) {
        final before = h.states.length;
        h.emit(reading(fan: ActuatorState.on, relay: ActuatorState.on));
        h.async.elapse(const Duration(seconds: 65));
        expect(h.reads, greaterThan(1));
        expect(h.states.length, before);
      });
    });
  });

  group('이력 조회', () {
    test('fan·fan2·led를 따로, 최신순 10건씩 읽는다', () {
      _withHarness((h) {
        final first = h.requests.take(3).toList();
        for (final (i, wire) in ['fan', 'fan2', 'led'].indexed) {
          expect(first[i]['device_id'], 'eq.$kTestDeviceId');
          expect(first[i]['limit'], '10');
          expect(first[i]['order'], startsWith('issued_at.desc'));
          expect(first[i]['select'], contains('source_id'));
          for (final a in ['on', 'off', 'toggle']) {
            expect(first[i]['action'], contains('${wire}_$a'));
          }
        }
      });
    });

    test('구독 중 꺼짐→켜짐이면 한 번 더 읽고 예약 잠금이 걸린다', () {
      _withHarness(
          fan: ActuatorState.off,
          rows: () => [_row('fan_off', ago: const Duration(hours: 1))], (h) {
        final before = h.reads;
        h.emit(reading(fan: ActuatorState.off)); // 같은 값 — 읽지 않는다
        expect(h.reads, before);
        h.rows = [
          _row('fan_on', source: 'schedule', sourceId: 's1', ago: Duration.zero)
        ];
        h.emit(reading(fan: ActuatorState.on));
        expect(h.reads, before + 1);
        expect(h.state.isScheduleRunning(clock.now()), isTrue);
        h.emit(reading(fan: ActuatorState.off));
        expect(h.reads, before + 2);
      });
    });

    test('켜짐이 바뀌어 다시 읽는 동안에는 옛 이력을 안다고 하지 않는다', () {
      // 재부팅으로 꺼진 뒤 예약이 켠 경우 — 옛 이력은 '계속' 켜기다.
      _withHarness(
          fan: ActuatorState.off,
          rows: () => [_row('fan_on', ago: const Duration(hours: 1))], (h) {
        h.gate = Completer<void>();
        h.emit(reading(fan: ActuatorState.on));
        expect(h.state.activityKnown, isFalse);
        expect(h.state.timeLocked(clock.now()), isTrue);
        h.gate!.complete();
        h.settle();
        expect(h.state.activityKnown, isTrue);
        expect(h.state.timeLocked(clock.now()), isFalse);
      });
    });

    test('끝나는 시각이 있으면 30초마다, 끝난 1초 뒤 한 번 더 읽고 멈춘다', () {
      _withHarness(rows: () => [_row('fan_on', ms: 45000, ago: Duration.zero)],
          (h) {
        final before = h.reads;
        h.async.elapse(const Duration(seconds: 29));
        expect(h.reads, before);
        h.async.elapse(const Duration(seconds: 2));
        expect(h.reads, before + 1);
        h.async.elapse(const Duration(seconds: 14)); // 45초 — 끝난 직후
        expect(h.reads, before + 1);
        h.async.elapse(const Duration(seconds: 2));
        expect(h.reads, before + 2);
        h.async.elapse(const Duration(minutes: 5));
        expect(h.reads, before + 2);
      });
    });

    test('끝나는 시각이 없으면 스스로 다시 읽지 않는다', () {
      _withHarness(
          rows: () => [_row('fan_on', ago: const Duration(minutes: 1))], (h) {
        final before = h.reads;
        h.async.elapse(const Duration(minutes: 5));
        expect(h.reads, before);
      });
    });

    test('실패해도 30초 뒤 다시 읽어 모름에서 벗어난다', () {
      _withHarness(
          fail: true,
          rows: () => [
                _row('fan_on', ms: 2 * _h1, ago: const Duration(minutes: 1))
              ], (h) {
        expect(h.state.activityKnown, isFalse);
        h.fail = false;
        h.async.elapse(const Duration(seconds: 31));
        expect(h.state.activityKnown, isTrue);
      });
    });

    test('읽는 도중 폐기돼도 예외와 타이머가 남지 않는다', () {
      fakeAsync((async) {
        final h = _Harness(async,
            rows: [_row('fan_on', ms: 2 * _h1, ago: Duration.zero)])
          ..gate = Completer<void>();
        h.listen();
        h.container.dispose();
        h.gate!.complete();
        async.elapse(const Duration(seconds: 1));
        expect(async.nonPeriodicTimerCount, 0);
      });
    });
  });

  testWidgets('명령 확인이 끝나면 그 기기의 이력을 다시 읽는다', (tester) async {
    var reads = 0;
    final sent = <(CommandAction, Map<String, dynamic>?)>[];
    await tester.pumpWidget(controlApp(
      Consumer(builder: (context, ref, _) {
        ref.watch(deviceActivitiesProvider(kTestDeviceId));
        return TextButton(
          onPressed: () => sendCageCommand(
              context, ref, kTestDeviceId, CommandAction.fanOn,
              device: ScheduleDevice.fan),
          child: const Text('go'),
        );
      }),
      [
        ...controlOverrides(sent: sent),
        deviceActivitiesProvider.overrideWith((ref, id) async {
          reads++;
          return const {};
        }),
      ],
    ));
    await tester.pump();
    expect(reads, 1);
    await tester.tap(find.text('go'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(sent, hasLength(1));
    expect(reads, 2);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  group('기기 id로 읽는 온열 매트 조건', () {
    Device device(String id, Map<String, dynamic>? caps) => Device(
        id: id,
        ownerId: null,
        enclosureId: null,
        name: id,
        isOnline: true,
        lastSeenAt: null,
        capabilities: caps);

    Future<ProviderContainer> make({bool flag = true}) async {
      final c = ProviderContainer(overrides: [
        coolFanEnabledProvider.overrideWithValue(flag),
        currentDeviceIdProvider.overrideWith((ref) async => 'nano'),
        deviceListProvider.overrideWith((ref) async => [
              device('nano', null),
              device('hub', {'hub': true, 'fan2_timer_max_ms': 43200000}),
            ]),
      ]);
      addTearDown(c.dispose);
      await c.read(currentDeviceIdProvider.future);
      await c.read(deviceListProvider.future);
      return c;
    }

    test('보고 있는 사육장이 아니어도 그 기기로 답한다', () async {
      final c = await make();
      expect(c.read(heaterAvailableForProvider('hub')), isTrue);
      expect(c.read(heaterAvailableForProvider('nano')), isFalse);
      expect(c.read(heaterAvailableForProvider('없음')), isFalse);
      expect(c.read(fan2TimerMaxMsForProvider('hub')), 43200000);
      expect(c.read(fan2TimerMaxMsForProvider('nano')), isNull);
      // 껍데기는 지금 보고 있는 기기.
      expect(c.read(heaterAvailableProvider), isFalse);
      expect(c.read(fan2TimerMaxMsProvider), isNull);
    });

    test('기능 플래그를 끄면 허브도 못 쓴다', () async {
      expect((await make(flag: false)).read(heaterAvailableForProvider('hub')),
          isFalse);
    });
  });
}
