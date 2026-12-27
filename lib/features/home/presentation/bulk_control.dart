/// 여러 사육장에 같은 명령을 보내고 결과를 모은다(통합제어).
///
/// 서버에 일괄 명령 API는 없다. 기기마다 한 건씩 동시에 보내고, 전송·확인
/// 규칙은 [dispatchCageCommand]·[sendMistQuiet](= 단일 제어와 같은 것)를 쓴다.
/// 하나가 실패해도 나머지는 끝까지 보내고 기다린다.
///
/// 실패한 기기에는 최대 [kBulkResends]번 다시 보낸다(기획자 답 2026-12-23, R15).
/// 다시 보내기는 **사용자가 마지막으로 원한 것을 뒤집지 않는다** — 그 사이 다른
/// 폰·예약·개별 시트가 그 기능을 건드렸거나, 건드렸는지 확인하지 못하면 보내지
/// 않는다. 늦은 켜기가 방금 끈 기기를 다시 켜면 안 된다.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/supabase/supabase_provider.dart';
import '../../../shared/domain/fan_actuator.dart';
import '../../../shared/services/fan_timer_notification_service.dart';
import '../../my_cage/domain/actuator_state.dart';
import '../../my_cage/domain/device.dart';
import '../../my_cage/domain/device_command.dart';
import '../../my_cage/presentation/supabase_module_providers.dart';
import '../domain/actuator_activity.dart';
import '../domain/mist_duration.dart';
import '../domain/schedule_device.dart';
import 'cage_control_actions.dart';
import 'control_pending.dart';
import 'device_run_providers.dart';
import 'widgets/control_feedback.dart';

/// 일괄 켜기 명령의 `commands.source`.
///
/// 서버가 아직 `bulk`를 받지 않아(CHECK 제약) `manual` + `source_id`로 보낸다.
/// 출시 전 시험은 `--dart-define=BULK_SOURCE=bulk`.
const kBulkCommandSource =
    String.fromEnvironment('BULK_SOURCE', defaultValue: 'manual');

/// 실패한 기기에 다시 보내는 횟수(처음 전송 제외)와 간격.
const kBulkResends = 2;
const kBulkResendInterval = Duration(seconds: 2);

/// 기기가 답하지 않았을 때 다시 보내는 횟수. 이미 실행됐을 수 있어 더 적다.
const kBulkSilentResends = 1;

/// 남은 시간이 이보다 짧으면 다시 켜지 않는다.
const kBulkMinRemaining = Duration(seconds: 10);

/// 다시 보내기 전 이력 조회를 기다리는 한도. 넘으면 읽지 못한 것으로 친다 —
/// 오래된 답으로 판단하지 않는다.
const _kLatestReadTimeout = Duration(seconds: 5);

/// 일괄 제어 결과 — 넘긴 기기는 넷 중 정확히 하나에 든다.
@immutable
class BulkResult {
  const BulkResult({
    required this.ok,
    required this.failed,
    required this.skipped,
    required this.offline,
    this.stopped = const [],
  });

  /// 기기가 받아들였다.
  final List<String> ok;

  /// 보냈지만 확인되지 않았거나, 이유가 있어 보내지 않았다.
  final Map<String, ControlOutcome> failed;

  /// 이미 그 상태라 건드리지 않았다(켜진 온열 매트, 이미 분무 중, 고른 시간보다
  /// 오래 켜져 있을 환기팬).
  final List<String> skipped;

  /// 연결이 끊겨(또는 확인 중이라) 보내지 않았다.
  final List<String> offline;

  /// 시간을 새로 걸려고 껐는데 다시 켜지 못해 **지금 꺼져 있는** 기기. [failed]나
  /// [offline]에도 들어 있다.
  final List<String> stopped;

  /// 보내기 전에 화면이 그대로 두기로 한 [ids]를 [skipped]에 더한다.
  BulkResult leavingAsIs(Iterable<String> ids) => BulkResult(
      ok: ok,
      failed: failed,
      skipped: [...ids, ...skipped],
      offline: offline,
      stopped: stopped);
}

/// 지금 **다시 보내는 중**인 기기 id(2초 대기 포함). 처음 전송 중이거나 끝난
/// 기기는 들지 않는다. [BulkControl]만 쓴다.
final bulkRetryingProvider = StateProvider<Set<String>>((ref) => const {});

/// 기기 하나·기능 하나에 마지막으로 나간 명령(결과와 상관없이).
typedef LatestCommand = ({
  String id,
  DateTime issuedAt,
  String? status,
  String? result
});

/// [actions] 중 서버에 마지막으로 기록된 명령. 하나도 없으면 null, 읽지 못하면
/// 던진다. 다시 보내기 직전에만 쓴다 — 캐시로는 그 사이의 다른 폰·예약을 모른다.
final latestCommandFetcherProvider = Provider<
    Future<LatestCommand?> Function(
        String deviceId, List<String> actions)>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return (deviceId, actions) async {
    final rows = await client
        .from('commands')
        .select('id, issued_at, status, result')
        .eq('device_id', deviceId)
        .inFilter('action', actions)
        .order('issued_at', ascending: false)
        .limit(1);
    if (rows.isEmpty) return null;
    final row = rows.first;
    return (
      id: row['id'] as String,
      issuedAt: DateTime.parse(row['issued_at'] as String),
      status: row['status'] as String?,
      result: row['result'] as String?,
    );
  };
});

final bulkControlProvider =
    Provider<BulkControl>((ref) => BulkControl(ref.container));

typedef _Sent = ({ControlOutcome outcome, DeviceCommand? command});

class BulkControl {
  BulkControl(this._container);

  /// 시트가 닫혀도 확인이 이어지도록 컨테이너로 읽는다.
  final ProviderContainer _container;

  /// 기기·기능마다 가장 최근의 일괄 지시. 새 지시가 오면(보내지 못했더라도)
  /// 앞 지시는 더 보내지 않는다 — 끄기를 눌렀는데 앞의 켜기가 이어지면 안 된다.
  final _intents = <(String, ScheduleDevice), Object>{};

  /// 기기별 다시 보내는 중인 실행 수. 환기팬과 LED처럼 두 실행이 겹칠 수 있다.
  final _retrying = <String, int>{};

  /// 켜고 끄기를 일괄로 할 수 있는 기능. 릴레이 히터(`heater_on`)는 켜기
  /// 진입점을 만들지 않고, 분무는 끄기가 없어 [mist]로만 보낸다.
  static const _actions = {
    ScheduleDevice.fan: (on: CommandAction.fanOn, off: CommandAction.fanOff),
    ScheduleDevice.cool: (on: CommandAction.fan2On, off: CommandAction.fan2Off),
    ScheduleDevice.led: (on: CommandAction.ledOn, off: CommandAction.ledOff),
  };

  static ({CommandAction on, CommandAction off}) _actionsOf(ScheduleDevice d) =>
      _actions[d] ?? (throw ArgumentError.value(d, 'd', '일괄로 켜고 끌 수 없다'));

  /// "그 기능의 최신 명령"을 볼 때 세는 명령들. 앱이 보내지 않는 토글·수동
  /// 분무도 다른 곳에서 올 수 있다.
  static List<String> _wiresOf(ScheduleDevice d) {
    if (d == ScheduleDevice.mist) {
      return const ['mist', 'relay_on', 'relay_off', 'relay_toggle'];
    }
    final (:on, :off) = _actionsOf(d);
    final onWire = on.toWire();
    return [
      onWire,
      off.toWire(),
      onWire.replaceFirst(RegExp(r'_on$'), '_toggle'),
    ];
  }

  /// [ids]를 켠다. [runId]는 이 실행을 묶는 uuid다(`commands.source_id`).
  ///
  /// [duration]이 null이면 '계속'. [durationById]에 키가 있는 기기는 그 값을
  /// 쓴다(null = '계속'). LED의 시간은 자동 끄기 상한을 보고한 기기에만 싣는다 —
  /// 나머지는 시간을 읽지 않고 `ok`만 준다. LED 밝기도 [brightnessById]에 있는
  /// 기기는 그 값을, 없으면 [brightness]를 쓴다.
  ///
  /// [restart]의 환기팬은 껐다가 켠다. 타이머가 도는 팬은 시간 있는 켜기를
  /// `busy`로 거절한다. **끄기가 확인되지 않으면 켜기를 보내지 않는다.**
  ///
  /// 켜진 온열 매트에는 보내지 않는다 — 시간 있는 켜기는 무시되고, 없는 켜기는
  /// 돌던 타이머를 없앤다. **켜짐 여부를 모르는 매트도 보내지 않는다.**
  Future<BulkResult> turnOn(
    ScheduleDevice d,
    List<String> ids, {
    required String runId,
    Duration? duration,
    Map<String, Duration?>? durationById,
    int? brightness,
    Map<String, int> brightnessById = const {},
    Set<String> restart = const {},
  }) {
    final (:on, :off) = _actionsOf(d);
    for (final value in [duration, ...?durationById?.values]) {
      if (value != null && value <= Duration.zero) {
        // 0이 실리면 펌웨어가 '계속'으로 읽을 수 있다.
        throw ArgumentError.value(value, 'duration', '0보다 커야 한다');
      }
    }
    if (restart.isNotEmpty && d != ScheduleDevice.fan) {
      throw ArgumentError.value(restart, 'restart', '환기팬만 껐다 켤 수 있다');
    }
    _Step? skip(String id) => d == ScheduleDevice.cool
        ? switch (_stateOf(id, d)) {
            ActuatorState.off => null,
            ActuatorState.on => const _Skipped(),
            _ => const _Failed(ControlOutcome.stateUnknown),
          }
        : null;

    /// 처음 켤 때 정한 끝 시각과 시간. 다시 보낼 때는 이 끝에 맞춰 줄인다.
    final timers = <String, _Timer>{};

    /// 끄기까지 확인된 [restart] 기기.
    final turnedOff = <String>{};

    Future<_Step> start(_Delivery x) async {
      final id = x.id;
      if (restart.contains(id)) {
        final stopped = await _turnOffOne(x, off);
        if (stopped is! _Ok) return stopped;
        turnedOff.add(id);
        if (!_online(id)) return const _Offline();
        if (x.superseded) return const _Failed(ControlOutcome.locked);
      }
      final asked = durationById != null && durationById.containsKey(id)
          ? durationById[id]
          : duration;
      final timed =
          d != ScheduleDevice.led || _deviceOf(id)?.ledTimerMaxMs != null
              ? asked
              : null;
      // 켜진 채 시간·밝기만 바꾸면 '켜짐' 보고가 이 명령의 결과가 아니다.
      final wasOff = _stateOf(id, d) == ActuatorState.off;
      Duration? left() => timers[id]?.endsAt.difference(clock.now());
      return _deliver(
        x,
        done: () => wasOff && _stateOf(id, d) == ActuatorState.on,
        blocked: () {
          final remaining = left();
          return skip(id) != null ||
              (remaining != null && remaining < kBulkMinRemaining);
        },
        send: () {
          // 처음에는 고른 시간 그대로 — 끝에서 되짚으면 1ms 모자라 119분이 된다.
          final remaining = left() ?? timed;
          if (timed != null) {
            timers.putIfAbsent(
                id, () => (endsAt: clock.now().add(timed), duration: timed));
          }
          return dispatchCageCommand(
            _container,
            id,
            on,
            device: d,
            // 꺼져 있던 것만 상태 변화로 확인한다. 이미 켜졌거나 모르면 ACK로.
            expectOn: _stateOf(id, d) == ActuatorState.off ? true : null,
            payload: d == ScheduleDevice.led
                ? ledCommandPayload(
                    on: true,
                    dimmable: _deviceOf(id)?.ledDimmable ?? false,
                    brightness: brightnessById[id] ?? brightness,
                    duration: remaining)
                : remaining == null
                    ? null
                    : {'duration_ms': remaining.inMilliseconds},
            sourceId: runId,
          );
        },
      );
    }

    return _switch(d, ids,
        skip: skip,
        run: start,
        isStopped: (id) =>
            turnedOff.contains(id) && _stateOf(id, d) == ActuatorState.off,
        after: (r, attempted) =>
            _syncTimerNotice(d, r, attempted, runId: runId, timers: timers));
  }

  /// [ids]를 끈다. 켜짐 여부를 몰라도 보낸다 — 끄기는 여러 번 가도 안전하다.
  Future<BulkResult> turnOff(ScheduleDevice d, List<String> ids) {
    final action = _actionsOf(d).off;
    return _switch(d, ids,
        skip: (_) => null,
        run: (x) => _turnOffOne(x, action),
        after: (r, attempted) => _syncTimerNotice(d, r, attempted));
  }

  Future<_Step> _turnOffOne(_Delivery x, CommandAction action) => _deliver(
        x,
        done: () => _stateOf(x.id, x.device) == ActuatorState.off,
        send: () => dispatchCageCommand(_container, x.id, action,
            device: x.device,
            expectOn:
                _stateOf(x.id, x.device) == ActuatorState.on ? false : null),
      );

  /// [ids]에 한 번씩 분무한다. 실행 취소 창은 하나, 결과 안내도 한 번이다.
  /// 취소하면 null.
  ///
  /// 기기가 `busy`로 답했을 때만 다시 보낸다 — 무응답·전송 실패는 이미 뿌렸을
  /// 수 있어 두 번 분무된다.
  ///
  /// [nameOf]가 없으면 실패한 사육장을 이름 대신 대수로 말한다.
  Future<BulkResult?> mist(
    ControlFeedback feedback,
    List<String> ids,
    MistDuration d, {
    String Function(String id)? nameOf,
  }) async {
    final plan = {
      for (final id in ids)
        id: _blocked(id) ?? (_misting(id) ? const _Skipped() : null),
    };
    final targets = [
      for (final e in plan.entries)
        if (e.value == null) e.key
    ];
    if (targets.isNotEmpty) {
      if (await awaitMistUndo(_container, feedback, targets)) return null;
      await _runAll(
          ScheduleDevice.mist,
          targets,
          plan,
          (x) => _deliver(
                x,
                resendable: (o) => o == ControlOutcome.busy,
                blocked: () => _misting(x.id),
                send: () => sendMistQuiet(_container, x.id, d),
              ));
    }
    final r = _collect(plan);
    if (r.ok.isNotEmpty && r.ok.length == plan.length) {
      feedback.toast('home_mist_done_toast'.tr());
    } else if (plan.isNotEmpty) {
      feedback.show(_message(r, nameOf,
          done: 'bulk_mist_count',
          partial: 'bulk_on_partial',
          none: 'bulk_on_none'));
    }
    return r;
  }

  /// 분무 중이거나 곧 분무할 기기인가.
  bool _misting(String id) =>
      _container.read(mistPendingProvider(id)) ||
      _container.read(mistRunProvider(id)) != null ||
      _container.read(mistLockProvider(id)).isLocked(clock.now());

  /// 보낼 수 있는지는 **첫 전송 전에 한꺼번에** 정하고, 보낸 것은 모두 기다린다.
  Future<BulkResult> _switch(
    ScheduleDevice d,
    List<String> ids, {
    required _Step? Function(String id) skip,
    required Future<_Step> Function(_Delivery x) run,
    required Future<void> Function(BulkResult r, List<String> attempted) after,
    bool Function(String id)? isStopped,
  }) async {
    final plan = {
      for (final id in ids)
        id: _blocked(id) ??
            // 분무 실행 취소 창도 대기다 — 여기서 시작하면 분무가 못 나간다.
            (_container.read(mistPendingProvider(id))
                ? const _Failed(ControlOutcome.locked)
                : skip(id)),
    };
    final targets = [
      for (final e in plan.entries)
        if (e.value == null) e.key
    ];
    // 보내지 못하는 기기의 앞 지시도 멈춘다.
    for (final id in plan.keys) {
      if (plan[id] != null) _intents[(id, d)] = Object();
    }
    await _runAll(d, targets, plan, (x) async {
      final step = await run(x);
      if (x.lastId != null) refreshRunState(_container, x.id);
      return step;
    });
    final r = _collect(plan, isStopped: isStopped);
    // 알림 맞추기는 네트워크를 다시 탄다 — 결과 안내가 그 뒤로 밀리지 않게
    // 기다리지 않는다.
    unawaited(after(r, targets).catchError((Object e) {
      debugPrint('[bulk-control] notice sync skipped: $e');
    }));
    return r;
  }

  /// [targets]에 동시에 보내고 결과를 [plan]에 적는다. 하나가 던져도 나머지는
  /// 끝까지 간다.
  Future<void> _runAll(
    ScheduleDevice d,
    List<String> targets,
    Map<String, _Step?> plan,
    Future<_Step> Function(_Delivery x) run,
  ) =>
      Future.wait([
        for (final id in targets)
          _runOne(d, id, run).then((step) => plan[id] = step)
      ]);

  Future<_Step> _runOne(ScheduleDevice d, String id,
      Future<_Step> Function(_Delivery x) run) async {
    final intent = _intents[(id, d)] = Object();
    _Delivery? x;
    try {
      x = _Delivery(_container, id, d,
          replaced: () => !identical(_intents[(id, d)], intent));
      return await run(x);
    } catch (e, st) {
      // 전송 뒤에 난 예외는 실행 여부를 모르는 것이다 — 성공으로도 미전송으로도
      // 치지 않고, 다시 보내지도 않는다(전송 실패는 [ControlOutcome.notSent]로
      // 온다).
      debugPrint('[bulk-control] $e\n$st');
      return const _Failed(ControlOutcome.unconfirmed);
    } finally {
      if (x != null) {
        x.close();
        if (x.retrying) _markRetrying(id, -1);
      }
    }
  }

  /// 보내고, 실패하면 정해진 만큼 다시 보낸다. 그만두면 **마지막으로 보낸 것의
  /// 결과**를 남긴다.
  ///
  /// 다시 보내기 직전에 차례로 본다: [done]이면(이미 원하는 상태) 성공, 연결이
  /// 끊겼으면 [_Offline], 그 밖에 보내면 안 되는 사정이 있으면 그만둔다.
  /// [blocked]는 이 명령만의 사정이다(남은 시간 등).
  Future<_Step> _deliver(
    _Delivery x, {
    required Future<_Sent> Function() send,
    bool Function()? done,
    bool Function()? blocked,
    bool Function(ControlOutcome o) resendable = _resendable,
  }) async {
    var (:outcome, :command) = await x.dispatch(send);

    _Step? settled() {
      if (done?.call() ?? false) return const _Ok();
      if (!_online(x.id)) return const _Offline();
      if (x.superseded ||
          _container.read(controlPendingProvider(x.id)) != null ||
          _container.read(mistPendingProvider(x.id)) ||
          (blocked?.call() ?? false)) {
        return _Failed(outcome);
      }
      return null;
    }

    var silent = 0;
    for (var resent = 0; resent < kBulkResends; resent++) {
      if (outcome == ControlOutcome.ok || !resendable(outcome)) break;
      if (_isSilent(outcome) && ++silent > kBulkSilentResends) break;
      if (!x.retrying) {
        x.retrying = true;
        _markRetrying(x.id, 1);
      }
      await Future<void>.delayed(kBulkResendInterval);
      if (settled() case final step?) return step;

      final LatestCommand? latest;
      try {
        latest = await _container
            .read(latestCommandFetcherProvider)(x.id, _wiresOf(x.device))
            .timeout(_kLatestReadTimeout);
      } catch (e) {
        debugPrint('[bulk-control] resend skipped, history unread: $e');
        return _Failed(outcome);
      }
      if (!x.isUntouchedSince(latest)) return _Failed(outcome);
      // 답이 늦게 왔다.
      if (latest != null &&
          latest.id == command?.id &&
          classifyCommand(latest.status, latest.result) == ControlOutcome.ok) {
        return const _Ok();
      }
      // 읽는 사이에 바뀌었을 수 있다.
      if (settled() case final step?) return step;

      final next = await x.dispatch(send);
      if (next.outcome == ControlOutcome.locked) break;
      outcome = next.outcome;
      command = next.command ?? command;
    }
    return _Step.of(outcome);
  }

  static bool _isSilent(ControlOutcome o) =>
      o == ControlOutcome.unconfirmed || o == ControlOutcome.noResponse;

  static bool _resendable(ControlOutcome o) => switch (o) {
        ControlOutcome.busy ||
        ControlOutcome.rejected ||
        ControlOutcome.noResponse ||
        ControlOutcome.unconfirmed ||
        ControlOutcome.notSent =>
          true,
        ControlOutcome.ok ||
        ControlOutcome.locked ||
        ControlOutcome.stateUnknown =>
          false,
      };

  void _markRetrying(String id, int delta) {
    final n = (_retrying[id] ?? 0) + delta;
    if (n > 0) {
      _retrying[id] = n;
    } else {
      _retrying.remove(id);
    }
    try {
      _container.read(bulkRetryingProvider.notifier).state = {
        ..._retrying.keys
      };
    } on StateError catch (e) {
      // 컨테이너가 닫혔다(앱 종료) — 그릴 화면이 없다.
      debugPrint('[bulk-control] retrying mark skipped: $e');
    }
  }

  bool _online(String id) => _container.read(moduleOnlineProvider(id));

  /// 어느 기능이든 보내면 안 되는 사정. 없으면 null.
  _Step? _blocked(String id) {
    if (!_online(id)) return const _Offline();
    if (_container.read(controlPendingProvider(id)) != null) {
      return const _Failed(ControlOutcome.locked);
    }
    return null;
  }

  ActuatorState? _stateOf(String id, ScheduleDevice d) => actuatorStateOf(
      _container.read(telemetryStreamProvider(id)).valueOrNull, d);

  Device? _deviceOf(String id) =>
      (_container.read(deviceListProvider).valueOrNull ?? const <Device>[])
          .where((device) => device.id == id)
          .firstOrNull;

  /// 완료 알림 — 일괄 실행 하나에 한 번만 울리게 한다. 받아들인 기기의 개별
  /// 타이머 알림은 바로 내리고(그 타이머는 이 명령으로 끝났다), 정확한 시각과
  /// 남은 구성원은 이력으로 다시 맞춘다.
  ///
  /// [attempted]는 보내려고 한 기기 전부다 — 껐다 켜기에서 끄기만 된 기기처럼
  /// 실패했어도 타이머가 바뀌었을 수 있다.
  Future<void> _syncTimerNotice(
      ScheduleDevice d, BulkResult r, List<String> attempted,
      {String? runId, Map<String, _Timer> timers = const {}}) async {
    final actuator = switch (d) {
      ScheduleDevice.fan => FanActuator.ventilation,
      ScheduleDevice.cool => FanActuator.cooling,
      _ => null,
    };
    if (actuator == null || attempted.isEmpty) return;
    final service = _container.read(fanTimerNotificationServiceProvider);
    ({String id, _Timer timer})? last;
    for (final id in r.ok) {
      await service.cancelTimer(id, actuator: actuator);
      final timer = timers[id];
      if (timer != null &&
          (last == null || timer.endsAt.isAfter(last.timer.endsAt))) {
        last = (id: id, timer: timer);
      }
    }
    if (runId != null && last != null) {
      await service.scheduleRun(runId,
          deviceId: last.id,
          endsAt: last.timer.endsAt,
          minutes: last.timer.duration.inMinutes,
          actuator: actuator,
          askPermission: true);
    }
    await resyncFanNotifications(_container, attempted);
  }
}

typedef _Timer = ({DateTime endsAt, Duration duration});

/// 기기 하나에 보내는 동안의 기록 — 그 사이 다른 누가 그 기능을 건드렸는지
/// 판단할 근거를 모은다.
class _Delivery {
  _Delivery(this._container, this.id, this.device,
      {required bool Function() replaced})
      : _replaced = replaced {
    // 이력을 구독 중일 때만 본다(시트가 열려 있는 동안). 없으면 모르는 것이다.
    final activities = deviceActivitiesProvider(id);
    if (_container.exists(activities)) {
      _before = _container.read(activities).valueOrNull;
    }
    _sub = _container.listen(controlPendingProvider(id), (_, next) {
      if (!_dispatching && next?.device == device) _touched = true;
    });
  }

  final ProviderContainer _container;
  final String id;
  final ScheduleDevice device;
  final bool Function() _replaced;

  /// 보내기 전에 알고 있던 이력. 모르면 null.
  Map<ScheduleDevice, ActuatorActivity>? _before;
  late final ProviderSubscription<ControlPending?> _sub;
  bool _dispatching = false;
  bool _touched = false;

  /// 이 기기에 마지막으로 나간 내 명령.
  String? lastId;

  /// [bulkRetryingProvider]에 올렸는가.
  bool retrying = false;

  /// 이 폰에서 같은 기능에 새 지시(일괄이든 개별이든)가 있었는가.
  bool get superseded => _touched || _replaced();

  Future<_Sent> dispatch(Future<_Sent> Function() send) async {
    _dispatching = true;
    try {
      final r = await send();
      lastId = r.command?.id ?? lastId;
      return r;
    } finally {
      _dispatching = false;
    }
  }

  /// 방금 서버에서 읽은 최신 명령 [latest]가 내 것인가.
  ///
  /// 하나도 못 보냈으면(전송 실패) 보내기 전에 알던 이력에서 달라지지 않았는지
  /// 본다. 그 이력은 비교 기준일 뿐이라 낡았으면 "달라졌다"가 되어 보내지
  /// 않는 쪽으로만 틀린다. 응답만 잃고 서버에는 들어간 내 명령도 그렇다.
  bool isUntouchedSince(LatestCommand? latest) {
    if (lastId case final mine?) return latest?.id == mine;
    final before = _before;
    if (before == null) return false;
    final known = before[device];
    return latest == null
        ? known == null
        : known != null && known.issuedAt.isAtSameMomentAs(latest.issuedAt);
  }

  void close() => _sub.close();
}

/// 기기 하나의 처리 결과. 계획표에서 null은 "보낼 차례"다.
sealed class _Step {
  const _Step();
  static _Step of(ControlOutcome o) =>
      o == ControlOutcome.ok ? const _Ok() : _Failed(o);
}

class _Ok extends _Step {
  const _Ok();
}

class _Failed extends _Step {
  const _Failed(this.outcome);
  final ControlOutcome outcome;
}

class _Skipped extends _Step {
  const _Skipped();
}

class _Offline extends _Step {
  const _Offline();
}

/// 순서는 넘겨받은 기기 순서를 따른다.
BulkResult _collect(Map<String, _Step?> plan,
        {bool Function(String id)? isStopped}) =>
    BulkResult(
      ok: [
        for (final e in plan.entries)
          if (e.value is _Ok) e.key
      ],
      failed: {
        for (final e in plan.entries)
          if (e.value case _Failed(:final outcome)) e.key: outcome
      },
      skipped: [
        for (final e in plan.entries)
          if (e.value is _Skipped) e.key
      ],
      offline: [
        for (final e in plan.entries)
          if (e.value is _Offline) e.key
      ],
      stopped: [
        for (final e in plan.entries)
          if ((e.value is _Failed || e.value is _Offline) &&
              (isStopped?.call(e.key) ?? false))
            e.key
      ],
    );

/// 일괄 켜기·끄기의 결과 안내. 예: `'거실' 기기 오류가 발생하여 4대만 실행합니다`
/// (기획자 문구 2026-12-23, R15).
///
/// 이유(응답 늦음·거절 등)는 말하지 않고 연결 끊김만 가른다. 성공이 없으면
/// "0대"라고 하지 않는다.
String bulkResultMessage(BulkResult r,
        {required bool on, required String Function(String id) nameOf}) =>
    on
        ? _message(r, nameOf,
            done: 'bulk_on_count',
            partial: 'bulk_on_partial',
            none: 'bulk_on_none')
        : _message(r, nameOf,
            done: 'bulk_off_count',
            partial: 'bulk_off_partial',
            none: 'bulk_off_none');

String _message(BulkResult r, String Function(String id)? nameOf,
    {required String done, required String partial, required String none}) {
  String count(int n) => 'bulk_count'.tr(args: ['$n']);
  String who(Iterable<String> ids) => nameOf == null
      ? count(ids.length)
      : ids.map((id) => 'bulk_quoted_name'.tr(args: [nameOf(id)])).join(', ');

  final failed = r.failed.keys;
  final cause = switch ((failed.isNotEmpty, r.offline.isNotEmpty)) {
    (true, true) => 'bulk_cause_both'.tr(args: [who(failed), who(r.offline)]),
    (true, false) => 'bulk_cause_error'.tr(args: [who(failed)]),
    (false, true) => 'bulk_cause_offline'.tr(args: [who(r.offline)]),
    (false, false) => null,
  };
  final ok = r.ok.length;
  return [
    if (cause != null)
      ok == 0 ? none.tr(args: [cause]) : partial.tr(args: [cause, '$ok'])
    else if (ok > 0)
      done.tr(args: ['$ok']),
    // 돌던 팬이 멈췄다 — 말하지 않으면 원래대로 도는 줄 안다.
    if (r.stopped.isNotEmpty)
      'bulk_now_off'.tr(args: [
        nameOf == null
            ? count(r.stopped.length)
            : r.stopped.map(nameOf).join(', ')
      ]),
    if (r.skipped.isNotEmpty)
      'bulk_left_as_is'.tr(args: [
        nameOf == null
            ? count(r.skipped.length)
            : r.skipped.map(nameOf).join(', ')
      ]),
  ].join(' · ');
}
