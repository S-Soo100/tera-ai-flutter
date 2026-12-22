/// 여러 사육장에 같은 명령을 보내고 결과를 모은다(통합제어).
///
/// 서버에 일괄 명령 API는 없다. 기기마다 한 건씩 동시에 보내고, 전송·확인
/// 규칙은 [dispatchCageCommand]·[sendMistQuiet](= 단일 제어와 같은 것)를 쓴다.
/// 하나가 실패해도 나머지는 끝까지 보내고 기다린다.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/domain/fan_actuator.dart';
import '../../../shared/services/fan_timer_notification_service.dart';
import '../../my_cage/domain/actuator_state.dart';
import '../../my_cage/domain/device_command.dart';
import '../../my_cage/presentation/supabase_module_providers.dart';
import '../domain/mist_duration.dart';
import '../domain/schedule_device.dart';
import 'cage_control_actions.dart';
import 'control_pending.dart';
import 'widgets/control_feedback.dart';

/// 일괄 켜기 명령의 `commands.source`.
///
/// 서버가 아직 `bulk`를 받지 않아(CHECK 제약) `manual` + `source_id`로 보낸다.
/// 출시 전 시험은 `--dart-define=BULK_SOURCE=bulk`.
const kBulkCommandSource =
    String.fromEnvironment('BULK_SOURCE', defaultValue: 'manual');

/// 일괄 제어 결과 — 넘긴 기기는 넷 중 정확히 하나에 든다.
@immutable
class BulkResult {
  const BulkResult({
    required this.ok,
    required this.failed,
    required this.skipped,
    required this.offline,
  });

  /// 기기가 받아들였다.
  final List<String> ok;

  /// 보냈지만 확인되지 않았거나, 이유가 있어 보내지 않았다.
  final Map<String, ControlOutcome> failed;

  /// 이미 그 상태라 건드리지 않았다(켜진 온열 매트, 이미 분무 중).
  final List<String> skipped;

  /// 연결이 끊겨(또는 확인 중이라) 보내지 않았다.
  final List<String> offline;
}

final bulkControlProvider =
    Provider<BulkControl>((ref) => BulkControl(ref.container));

class BulkControl {
  BulkControl(this._container);

  /// 시트가 닫혀도 확인이 이어지도록 컨테이너로 읽는다.
  final ProviderContainer _container;

  /// 켜고 끄기를 일괄로 할 수 있는 기능. 릴레이 히터(`heater_on`)는 켜기
  /// 진입점을 만들지 않고, 분무는 끄기가 없어 [mist]로만 보낸다.
  static const _actions = {
    ScheduleDevice.fan: (on: CommandAction.fanOn, off: CommandAction.fanOff),
    ScheduleDevice.cool: (on: CommandAction.fan2On, off: CommandAction.fan2Off),
    ScheduleDevice.led: (on: CommandAction.ledOn, off: CommandAction.ledOff),
  };

  static ({CommandAction on, CommandAction off}) _actionsOf(ScheduleDevice d) =>
      _actions[d] ?? (throw ArgumentError.value(d, 'd', '일괄로 켜고 끌 수 없다'));

  /// [ids]를 켠다. [runId]는 이 실행을 묶는 uuid다(`commands.source_id`).
  ///
  /// [duration]이 null이면 '계속'. LED는 시간을 지원하지 않아 무시한다.
  /// 켜진 온열 매트에는 보내지 않는다 — 시간 있는 켜기는 무시되고, 없는 켜기는
  /// 돌던 타이머를 없앤다. **켜짐 여부를 모르는 매트도 보내지 않는다.**
  Future<BulkResult> turnOn(
    ScheduleDevice d,
    List<String> ids, {
    required String runId,
    Duration? duration,
    int? brightness,
  }) {
    final action = _actionsOf(d).on;
    if (duration != null && duration <= Duration.zero) {
      // 0이 실리면 펌웨어가 '계속'으로 읽을 수 있다.
      throw ArgumentError.value(duration, 'duration', '0보다 커야 한다');
    }
    return _switch(
      d,
      ids,
      skip: (id) => d == ScheduleDevice.cool
          ? switch (_stateOf(id, d)) {
              ActuatorState.off => null,
              ActuatorState.on => const _Skipped(),
              _ => const _Failed(ControlOutcome.stateUnknown),
            }
          : null,
      send: (id) => dispatchCageCommand(
        _container,
        id,
        action,
        device: d,
        // 꺼져 있던 것만 상태 변화로 확인한다. 이미 켜졌거나 모르면 ACK로.
        expectOn: _stateOf(id, d) == ActuatorState.off ? true : null,
        payload: d == ScheduleDevice.led
            ? ledCommandPayload(
                on: true, dimmable: _ledDimmable(id), brightness: brightness)
            : duration == null
                ? null
                : {'duration_ms': duration.inMilliseconds},
        sourceId: runId,
      ),
      after: (r) => _syncTimerNotice(d, r, runId: runId, duration: duration),
    );
  }

  /// [ids]를 끈다. 켜짐 여부를 몰라도 보낸다 — 끄기는 여러 번 가도 안전하다.
  Future<BulkResult> turnOff(ScheduleDevice d, List<String> ids) {
    final action = _actionsOf(d).off;
    return _switch(
      d,
      ids,
      skip: (_) => null,
      send: (id) => dispatchCageCommand(_container, id, action,
          device: d,
          expectOn: _stateOf(id, d) == ActuatorState.on ? false : null),
      after: (r) => _syncTimerNotice(d, r),
    );
  }

  /// [ids]에 한 번씩 분무한다. 실행 취소 창은 하나, 결과 안내도 한 번이다.
  /// 취소하면 null.
  ///
  /// [nameOf]가 없으면 실패한 사육장을 이름 대신 대수로 말한다.
  Future<BulkResult?> mist(
    ControlFeedback feedback,
    List<String> ids,
    MistDuration d, {
    String Function(String id)? nameOf,
  }) async {
    final now = clock.now();
    final plan = {
      for (final id in ids)
        id: _blocked(id) ??
            (_container.read(mistPendingProvider(id)) ||
                    _container.read(mistRunProvider(id)) != null ||
                    _container.read(mistLockProvider(id)).isLocked(now)
                ? const _Skipped()
                : null),
    };
    final targets = [
      for (final e in plan.entries)
        if (e.value == null) e.key
    ];
    if (targets.isNotEmpty) {
      if (await awaitMistUndo(_container, feedback, targets)) return null;
      await Future.wait([
        for (final id in targets)
          _guard(() => sendMistQuiet(_container, id, d))
              .then((o) => plan[id] = _Step.of(o))
      ]);
    }
    final r = _collect(plan);
    if (r.ok.isNotEmpty && r.ok.length == plan.length) {
      feedback.toast('home_mist_done_toast'.tr());
    } else if (plan.isNotEmpty) {
      feedback.show(_message(r, 'bulk_mist_count', nameOf));
    }
    return r;
  }

  /// 보낼 수 있는지는 **첫 전송 전에 한꺼번에** 정하고, 보낸 것은 모두 기다린다.
  Future<BulkResult> _switch(
    ScheduleDevice d,
    List<String> ids, {
    required _Step? Function(String id) skip,
    required Future<({ControlOutcome outcome, DeviceCommand? command})>
            Function(String id)
        send,
    required Future<void> Function(BulkResult r) after,
  }) async {
    final plan = {
      for (final id in ids)
        id: _blocked(id) ??
            // 분무 실행 취소 창도 대기다 — 여기서 시작하면 분무가 못 나간다.
            (_container.read(mistPendingProvider(id))
                ? const _Failed(ControlOutcome.locked)
                : skip(id)),
    };
    await Future.wait([
      for (final MapEntry(key: id, value: step) in [...plan.entries])
        if (step == null)
          _guard(() async {
            final r = await send(id);
            if (r.command != null) refreshRunState(_container, id);
            return r.outcome;
          }).then((o) => plan[id] = _Step.of(o))
    ]);
    final r = _collect(plan);
    // 알림 맞추기는 네트워크를 다시 탄다 — 결과 안내가 그 뒤로 밀리지 않게
    // 기다리지 않는다.
    unawaited(after(r).catchError((Object e) {
      debugPrint('[bulk-control] notice sync skipped: $e');
    }));
    return r;
  }

  /// 어느 기능이든 보내면 안 되는 사정. 없으면 null.
  _Step? _blocked(String id) {
    if (!_container.read(moduleOnlineProvider(id))) return const _Offline();
    if (_container.read(controlPendingProvider(id)) != null) {
      return const _Failed(ControlOutcome.locked);
    }
    return null;
  }

  /// 전송 뒤에 난 예외는 실행 여부를 모르는 것이다 — 성공으로도 미전송으로도
  /// 치지 않는다(전송 실패는 이미 [ControlOutcome.notSent]로 온다).
  Future<ControlOutcome> _guard(Future<ControlOutcome> Function() send) async {
    try {
      return await send();
    } catch (e, st) {
      debugPrint('[bulk-control] $e\n$st');
      return ControlOutcome.unconfirmed;
    }
  }

  ActuatorState? _stateOf(String id, ScheduleDevice d) => actuatorStateOf(
      _container.read(telemetryStreamProvider(id)).valueOrNull, d);

  bool _ledDimmable(String id) =>
      (_container.read(deviceListProvider).valueOrNull ?? const [])
          .any((device) => device.id == id && device.ledDimmable);

  /// 완료 알림 — 일괄 실행 하나에 한 번만 울리게 한다. 받아들인 기기의 개별
  /// 타이머 알림은 바로 내리고(그 타이머는 이 명령으로 끝났다), 정확한 시각과
  /// 남은 구성원은 이력으로 다시 맞춘다.
  Future<void> _syncTimerNotice(ScheduleDevice d, BulkResult r,
      {String? runId, Duration? duration}) async {
    final actuator = switch (d) {
      ScheduleDevice.fan => FanActuator.ventilation,
      ScheduleDevice.cool => FanActuator.cooling,
      _ => null,
    };
    if (actuator == null) return;
    final sent = [...r.ok, ...r.failed.keys];
    if (sent.isEmpty) return;
    final service = _container.read(fanTimerNotificationServiceProvider);
    final now = clock.now();
    for (final id in r.ok) {
      await service.cancelTimer(id, actuator: actuator);
    }
    if (runId != null && duration != null && r.ok.isNotEmpty) {
      await service.scheduleRun(runId,
          deviceId: r.ok.first,
          endsAt: now.add(duration),
          minutes: duration.inMinutes,
          actuator: actuator,
          askPermission: true);
    }
    await resyncFanNotifications(_container, sent);
  }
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
BulkResult _collect(Map<String, _Step?> plan) => BulkResult(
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
    );

/// 일괄 켜기·끄기의 결과 안내. 예: `4대 켜짐 · 확인 필요: 거실(응답 늦음)`.
///
/// 성공이 없으면 "0대 켜짐"이라고 하지 않고 확인할 사육장만 말한다.
String bulkResultMessage(BulkResult r,
        {required bool on, required String Function(String id) nameOf}) =>
    _message(r, on ? 'bulk_on_count' : 'bulk_off_count', nameOf);

String _message(
    BulkResult r, String countKey, String Function(String id)? nameOf) {
  String count(int n) => 'bulk_count'.tr(args: ['$n']);
  final reasons = {
    for (final MapEntry(key: id, value: o) in r.failed.entries)
      id: _reasonKey(o),
    for (final id in r.offline) id: 'bulk_reason_offline',
  };
  final List<String> check;
  if (nameOf != null) {
    check = [
      for (final MapEntry(key: id, value: reason) in reasons.entries)
        'bulk_name_with_reason'.tr(args: [nameOf(id), reason.tr()])
    ];
  } else {
    final byReason = <String, int>{};
    for (final reason in reasons.values) {
      byReason.update(reason, (n) => n + 1, ifAbsent: () => 1);
    }
    check = [
      for (final MapEntry(key: reason, value: n) in byReason.entries)
        'bulk_name_with_reason'.tr(args: [count(n), reason.tr()])
    ];
  }
  return [
    if (r.ok.isNotEmpty) countKey.tr(args: ['${r.ok.length}']),
    if (check.isNotEmpty) 'bulk_needs_check'.tr(args: [check.join(', ')]),
    if (r.skipped.isNotEmpty)
      'bulk_left_as_is'.tr(args: [
        nameOf == null
            ? count(r.skipped.length)
            : r.skipped.map(nameOf).join(', ')
      ]),
  ].join(' · ');
}

String _reasonKey(ControlOutcome o) => switch (o) {
      // ok는 failed에 들지 않는다. 들어왔다면 성공이라고 말하지 않는다.
      ControlOutcome.ok ||
      ControlOutcome.unconfirmed ||
      ControlOutcome.noResponse =>
        'bulk_reason_late',
      ControlOutcome.busy || ControlOutcome.rejected => 'bulk_reason_refused',
      ControlOutcome.notSent => 'bulk_reason_not_sent',
      ControlOutcome.locked => 'bulk_reason_locked',
      ControlOutcome.stateUnknown => 'bulk_reason_state_unknown',
    };
