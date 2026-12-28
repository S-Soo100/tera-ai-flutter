// 일괄 제어 시트 테스트의 가짜 세계 — 기기마다 연결·텔레메트리·명령 이력을 갖고,
// 보낸 명령이 이력과 텔레메트리로 되돌아온다. 전송 규칙(BulkControl·확인 대기)과
// 대상 계산은 진짜를 지난다. 서버로는 아무것도 나가지 않는다.
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/core/supabase/supabase_provider.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/domain/actuator_activity.dart';
import 'package:vivanaut/features/home/domain/enclosure_set.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/auto_env_providers.dart';
import 'package:vivanaut/features/home/presentation/bulk_control.dart';
import 'package:vivanaut/features/home/presentation/control_pending.dart';
import 'package:vivanaut/features/home/presentation/device_run_providers.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/home/presentation/schedule_providers.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_sheet.dart';
import 'package:vivanaut/features/my_cage/data/device_settings_repository.dart';
import 'package:vivanaut/features/my_cage/domain/actuator_state.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/device_command.dart';
import 'package:vivanaut/features/my_cage/domain/device_settings.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_reading.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/shared/domain/fan_actuator.dart';
import 'package:vivanaut/shared/services/fan_timer_notification_service.dart';

import '../control_sheet_fixtures.dart';
import '../schedule_fixtures.dart';

const kOk = (status: 'acked', result: 'ok');
const kBusy = (status: 'acked', result: 'busy');

typedef SentCommand = ({
  String id,
  String action,
  Map<String, dynamic>? payload,
  String? source,
  String? sourceId,
  DateTime at,
});

class BulkWorld {
  BulkWorld(this.ids) {
    for (final id in ids) {
      state[id] = reading(
          fan: ActuatorState.off,
          fan2: ActuatorState.off,
          led: ActuatorState.off);
    }
  }

  final List<String> ids;
  final names = <String, String>{};
  final state = <String, TelemetryReading?>{};
  final link = <String, ModuleLink>{};
  final caps = <String, Map<String, dynamic>>{};
  final history = <Map<String, dynamic>>[];
  final schedules = <String, List<Schedule>>{};
  final settings = <String, FakeDeviceSettingsRepo>{};
  bool autoEnv = false;

  /// 홈 세트·이력 조회를 붙잡아 '읽는 중'을 만든다.
  Completer<void>? setsGate;
  Completer<void>? historyGate;
  bool historyFails = false;

  /// 예약을 읽지 못하는 기기와, 읽는 데 걸리는 시간.
  final schedulesDown = <String>{};
  final schedulesDelay = <String, Duration>{};

  /// 보낼 때마다 차례로 쓰는 결과. 다 쓰면 [kOk].
  final script = <String, List<({String? status, String? result})>>{};
  final sent = <SentCommand>[];

  /// 보낼 때마다 `fan_off a`를 받는다 — REST 기록과 순서를 함께 볼 때.
  void Function(String call)? onSend;

  final _telemetry = StreamController<(String, TelemetryReading?)>.broadcast();
  final _linkTick = StateProvider<int>((_) => 0);
  final _results = <String, ({String? status, String? result})>{};
  late ProviderContainer container;

  List<String> get actions => [for (final c in sent) '${c.id}:${c.action}'];
  List<SentCommand> of(String id) => [
        for (final c in sent)
          if (c.id == id) c
      ];

  String nameOf(String id) => names[id] ?? '${id.toUpperCase()} 사육장';

  /// [id]의 [d]가 켜져 있다 — [ago] 전에 [duration]으로 켠 것.
  void turnedOn(String id, ScheduleDevice d,
      {Duration ago = const Duration(minutes: 5),
      Duration? duration,
      String source = 'manual',
      String? sourceId}) {
    state[id] = _with(state[id], d, ActuatorState.on);
    addHistory(id, '${_wire(d)}_on',
        ago: ago, duration: duration, source: source, sourceId: sourceId);
  }

  /// 끝나기까지 [left] 남은 [total] 타이머. [run]이 있으면 일괄 실행이다.
  void timer(String id, ScheduleDevice d, Duration total, Duration left,
          {String? run}) =>
      turnedOn(id, d, ago: total - left, duration: total, sourceId: run);

  void addHistory(String id, String action,
          {Duration ago = Duration.zero,
          Duration? duration,
          String source = 'manual',
          String? sourceId,
          String? status = 'acked',
          String? result = 'ok'}) =>
      history.add({
        'id': 'h${history.length}',
        'device_id': id,
        'action': action,
        'payload':
            duration == null ? null : {'duration_ms': duration.inMilliseconds},
        'status': status,
        'result': result,
        'issued_at': clock.now().subtract(ago).toUtc().toIso8601String(),
        'source': source,
        'source_id': sourceId,
      });

  void report(String id, ScheduleDevice d, ActuatorState s) {
    state[id] = _with(state[id], d, s);
    _telemetry.add((id, state[id]));
  }

  void setLink(String id, ModuleLink l) {
    link[id] = l;
    container.read(_linkTick.notifier).state++;
  }

  static String _wire(ScheduleDevice d) => switch (d) {
        ScheduleDevice.fan => 'fan',
        ScheduleDevice.cool => 'fan2',
        ScheduleDevice.led => 'led',
        _ => throw ArgumentError.value(d),
      };

  static TelemetryReading _with(
          TelemetryReading? t, ScheduleDevice d, ActuatorState s) =>
      reading(
          fan: d == ScheduleDevice.fan ? s : t?.fan ?? ActuatorState.off,
          fan2: d == ScheduleDevice.cool ? s : t?.fan2 ?? ActuatorState.off,
          led: d == ScheduleDevice.led ? s : t?.led ?? ActuatorState.off,
          relay: t?.relay ?? ActuatorState.off,
          ledBrightness: t?.ledBrightness);

  Device _device(String id) => Device(
      id: id,
      ownerId: null,
      enclosureId: null,
      name: nameOf(id),
      isOnline: true,
      lastSeenAt: null,
      capabilities: caps[id] ??
          const {
            'hub': true,
            'fan2_timer_max_ms': 43200000,
            'led_dimmable': true,
            'led_timer_max_ms': 10800000,
          });

  List<Override> get overrides => [
        currentUserProvider.overrideWithValue(null),
        coolFanEnabledProvider.overrideWithValue(true),
        autoEnvReleasedProvider.overrideWithValue(autoEnv),
        supabaseClientProvider.overrideWithValue(SupabaseClient(
            'http://localhost:54321', 'anon',
            authOptions: const AuthClientOptions(autoRefreshToken: false))),
        fanTimerNotificationServiceProvider.overrideWithValue(_NoNotifs()),
        deviceListProvider
            .overrideWith((ref) async => [for (final id in ids) _device(id)]),
        homeDeviceSetsProvider.overrideWith((ref) async {
          if (setsGate case final gate?) await gate.future;
          return [
            for (final id in ids)
              EnclosureSet(
                  enclosure: Enclosure(
                      id: 'e-$id',
                      name: nameOf(id),
                      createdAt: DateTime.utc(2026)),
                  device: _device(id),
                  camera: null,
                  pet: null),
          ];
        }),
        moduleLinkProvider.overrideWith((ref, id) {
          ref.watch(_linkTick);
          // 진짜처럼 구독이 새로 열리면 첫 값이 올 때까지 '확인 중'이다.
          final heard = ref
              .watch(telemetryStreamProvider(id).select((t) => t.hasValue));
          return link[id] ?? (heard ? ModuleLink.online : ModuleLink.unknown);
        }),
        telemetryStreamProvider.overrideWith((ref, id) async* {
          yield state[id];
          yield* _telemetry.stream.where((e) => e.$1 == id).map((e) => e.$2);
        }),
        deviceActivitiesProvider.overrideWith((ref, id) async {
          ref.watch(telemetryStreamProvider(id).select((t) {
            final v = t.valueOrNull;
            return (v?.fan, v?.fan2, v?.led);
          }));
          if (historyGate case final gate?) await gate.future;
          if (historyFails) throw StateError('down');
          final rows = _rows(id);
          return {
            for (final d in const [
              ScheduleDevice.fan,
              ScheduleDevice.cool,
              ScheduleDevice.led
            ])
              if (ActuatorActivity.latestFrom([
                for (final r in rows)
                  if ('${r['action']}'.startsWith('${_wire(d)}_')) r
              ], clock.now(),
                  onAction: '${_wire(d)}_on', offAction: '${_wire(d)}_off')
                  case final a?)
                d: a,
          };
        }),
        latestCommandFetcherProvider.overrideWithValue((id, actions) async {
          final r =
              _rows(id).where((r) => actions.contains(r['action'])).firstOrNull;
          return r == null
              ? null
              : (
                  id: r['id'] as String,
                  issuedAt: DateTime.parse(r['issued_at'] as String),
                  status: r['status'] as String?,
                  result: r['result'] as String?,
                );
        }),
        commandStatusFetcherProvider.overrideWithValue((id) async => _results[id]),
        moduleCommandSenderProvider.overrideWith(() => _Sender(this)),
        scheduleRepositoryProvider.overrideWithValue(_Schedules(this)),
        deviceSettingsRepositoryProvider.overrideWithValue(_Settings(this)),
      ];

  /// 최신순.
  List<Map<String, dynamic>> _rows(String id) => [
        for (final r in history.reversed)
          if (r['device_id'] == id) r
      ]..sort((x, y) =>
          (y['issued_at'] as String).compareTo(x['issued_at'] as String));
}

class _Sender extends ModuleCommandSender {
  _Sender(this.w);
  final BulkWorld w;

  @override
  Future<DeviceCommand> send(String deviceId, CommandAction action,
      {Map<String, dynamic>? payload,
      int? ttlSec,
      String? source,
      String? sourceId}) async {
    final wire = action.toWire();
    w.sent.add((
      id: deviceId,
      action: wire,
      payload: payload,
      source: source,
      sourceId: sourceId,
      at: clock.now()
    ));
    w.onSend?.call('$wire $deviceId');
    final queue = w.script[deviceId];
    final s = queue != null && queue.isNotEmpty ? queue.removeAt(0) : kOk;
    final ms = payload?['duration_ms'] as int?;
    w.addHistory(deviceId, wire,
        duration: ms == null ? null : Duration(milliseconds: ms),
        source: source ?? 'manual',
        sourceId: sourceId,
        status: s.status,
        result: s.result);
    final id = w.history.last['id'] as String;
    w._results[id] = s;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (s == kOk) {
      for (final d in const [
        ScheduleDevice.fan,
        ScheduleDevice.cool,
        ScheduleDevice.led
      ]) {
        final prefix = BulkWorld._wire(d);
        if (wire == '${prefix}_on') w.report(deviceId, d, ActuatorState.on);
        if (wire == '${prefix}_off') w.report(deviceId, d, ActuatorState.off);
      }
    }
    return DeviceCommand(
        id: id,
        deviceId: deviceId,
        issuedBy: 'u',
        action: action,
        payload: payload,
        status: CommandStatus.pending,
        result: null,
        issuedAt: clock.now(),
        ackedAt: null);
  }
}

class _NoNotifs extends NoopTimerNotifs {
  @override
  Future<void> resyncTimer(String deviceId,
      {DateTime? endsAt,
      int? minutes,
      FanActuator actuator = FanActuator.ventilation}) async {}
  @override
  Future<void> scheduleRun(String runId,
      {required String deviceId,
      required DateTime endsAt,
      required int minutes,
      required FanActuator actuator,
      bool askPermission = false}) async {}
  @override
  Future<void> cancelRun(String runId) async {}
}

class _Schedules extends FakeScheduleRepo {
  _Schedules(this.w);
  final BulkWorld w;
  @override
  Future<List<Schedule>> list(String deviceId) async {
    if (w.schedulesDelay[deviceId] case final delay?) {
      await Future<void>.delayed(delay);
    }
    if (w.schedulesDown.contains(deviceId)) throw StateError('down');
    return w.schedules[deviceId] ?? const [];
  }
}

/// 기기마다 다른 설정.
class _Settings implements DeviceSettingsRepository {
  _Settings(this.w);
  final BulkWorld w;

  FakeDeviceSettingsRepo _of(String id) => w.settings.putIfAbsent(
      id, () => FakeDeviceSettingsRepo(settings: DeviceSettings(deviceId: id)));

  @override
  Future<DeviceSettings> get(String deviceId) => _of(deviceId).get(deviceId);

  @override
  Future<DeviceSettings> patch(String deviceId,
          {double? targetTempC,
          double? targetHumidityPct,
          double? targetTempMin,
          double? targetTempMax,
          double? targetHumidMin,
          double? targetHumidMax,
          bool? autoVentEnabled,
          bool? autoMistEnabled}) =>
      _of(deviceId).patch(deviceId,
          autoVentEnabled: autoVentEnabled, autoMistEnabled: autoMistEnabled);
}

/// [after] 뒤에 실행될 켜진 매일 예약. 음수면 시각이 지났는데 아직 실행 전이고,
/// [ran]이면 이미 실행돼(또는 건너뛰어) 다음 회차를 기다린다.
Schedule scheduleIn(String id, ScheduleAction action, Duration after,
    {bool ran = false}) {
  final at = clock.now().add(after);
  return Schedule(
    id: id,
    deviceId: 'x',
    action: action,
    payload: null,
    kind: ScheduleKind.daily,
    hour: at.hour,
    minute: at.minute,
    daysOfWeek: const [],
    enabled: true,
    guard: null,
    pairId: null,
    nextRunAt: ran ? at.add(const Duration(days: 1)) : at,
    lastRunAt: ran ? at : null,
  );
}

/// 시트를 실제로 여는 길(루트 모달)로 띄운다.
Future<void> openBulk(WidgetTester tester, BulkWorld w, ScheduleDevice device,
    {double width = 393,
    double height = 852,
    double textScale = 1,
    bool dark = false,
    bool settle = true}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
      overrides: [
        ...w.overrides,
        integratedControlProvider.overrideWithValue(true),
      ],
      child: MaterialApp(
          theme: dark ? AppTheme.dark : AppTheme.light,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!),
          home: Scaffold(
              body: Consumer(
                  builder: (context, ref, _) => TextButton(
                      onPressed: () => openControlSheet(context, ref,
                          scope: const ControlScope.bulk(), device: device),
                      child: const Text('open')))))));
  w.container = ProviderScope.containerOf(tester.element(find.text('open')));
  await tester.tap(find.text('open'));
  await tester.pump();
  if (settle) await settleSheet(tester);
}

Future<void> settleSheet(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// 확인 대기·안내 타이머를 흘려보내고 화면을 걷는다.
Future<void> drainBulk(WidgetTester tester) async {
  for (var i = 0; i < 25; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 40));
}
