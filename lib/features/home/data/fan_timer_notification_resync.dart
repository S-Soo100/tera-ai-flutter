/// 앱 열 때 팬 타이머 알림 재동기화 (2026-08-25).
///
/// 로컬 알림은 예약한 폰만 안다 — 다른 폰이 `fan_off`로 타이머를 취소해도
/// 이 폰의 "종료" 알림은 그대로 울린다(2026-08-25 실사례: 시뮬레이터 타이머를
/// 실기기에서 끔). FCM 승격 전의 완화책으로, **앱을 열 때** `commands` 이력에서
/// 타이머를 재계산해 알림을 맞춘다. 알림이 울리기 전에 앱을 열었을 때만
/// 효과가 있는 반쪽짜리임을 알고 쓴다 — 근본 해법은 FCM(보류).
///
/// 판정은 칩과 같은 소스([RunningTimer.fanTimerFrom], 같은 쿼리)를 쓴다 —
/// 화면과 알림이 타이머 유무를 다르게 말하면 안 된다.
///
/// 일괄 실행이 켠 타이머는 기기마다가 아니라 **실행 하나에 한 번** 울린다.
/// 출처가 일괄인 것만 그렇다 — 예약이 켠 타이머도 `source_id`(예약 id)가 있지만
/// 지금처럼 기기 알림이다.
library;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/fan_timer_notification_service.dart';
import '../../../shared/domain/fan_actuator.dart';
import '../../my_cage/domain/actuator_state.dart';
import '../../my_cage/domain/telemetry_reading.dart';
import '../domain/actuator_activity.dart';
import '../domain/running_timer.dart';

class FanTimerNotificationResync {
  FanTimerNotificationResync(this._client, this._service);

  final SupabaseClient _client;
  final FanTimerNotificationService _service;

  /// [deviceIds] 각각의 최신 팬 명령으로 타이머를 재계산해 알림을 걸거나
  /// 내린다. 기기 하나의 실패가 나머지를 막지 않는다.
  ///
  /// 일괄 실행에 들었거나 들어 있던 기기가 있으면 그 실행의 알림도 맞춘다.
  Future<void> run(Iterable<String> deviceIds) async {
    final latest = <_Slot, ActuatorActivity?>{};
    final runs = <({String runId, FanActuator actuator})>{};
    for (final deviceId in deviceIds) {
      for (final actuator in FanActuator.values) {
        try {
          final rows = await _rows(deviceId, actuator);
          final now = DateTime.now();
          final activity = _latest(rows, now, actuator);
          latest[(deviceId, actuator)] = activity;
          for (final r in rows) {
            final runId = _runIdOf(r, now, actuator);
            if (runId != null) runs.add((runId: runId, actuator: actuator));
          }
          final stopped = await _isStopped(deviceId, actuator, activity, now);
          if (stopped) latest[(deviceId, actuator)] = null;
          final t = stopped
              ? null
              : RunningTimer.fanTimerFrom(rows, now, actuator: actuator);
          // 일괄이 켠 타이머는 아래에서 실행 알림으로 건다. 여기서는 개별
          // 타이머였을 때의 옛 알림만 내린다.
          final inRun = activity?.origin == ActivityOrigin.bulk &&
              activity?.originId != null;
          await _service.resyncTimer(
            deviceId,
            endsAt: inRun ? null : t?.endsAt,
            minutes: inRun ? null : t?.durationMinutes,
            actuator: actuator,
          );
        } catch (e) {
          debugPrint('[fan-timer-notif] resync query failed for $deviceId: $e');
        }
      }
    }
    for (final r in runs) {
      try {
        await _resyncRun(r.runId, r.actuator, latest);
      } catch (e) {
        // 구성원을 모르면 걸린 알림을 그대로 둔다 — 아직 도는 기기의 완료
        // 알림을 지우는 것보다 한 번 더 울리는 쪽이 낫다.
        debugPrint('[fan-timer-notif] run resync skipped for ${r.runId}: $e');
      }
    }
  }

  /// 실행 하나의 알림 — 아직 타이머가 도는 구성원이 있으면 가장 늦은 끝 시각에
  /// 걸고, 없으면 내린다. [latest]에 없는 구성원은 새로 읽는다.
  Future<void> _resyncRun(String runId, FanActuator actuator,
      Map<_Slot, ActuatorActivity?> latest) async {
    final sent = await _client
        .from('commands')
        .select('device_id')
        .eq('source_id', runId)
        .eq('action', actuator.onAction)
        .order('issued_at', ascending: false)
        .limit(500);
    final now = DateTime.now();
    ({String deviceId, Duration duration})? longest;
    DateTime? endsAt;
    for (final deviceId in {for (final r in sent) '${r['device_id']}'}) {
      final slot = (deviceId, actuator);
      if (!latest.containsKey(slot)) {
        final read = _latest(await _rows(deviceId, actuator), now, actuator);
        latest[slot] =
            await _isStopped(deviceId, actuator, read, now) ? null : read;
      }
      final a = latest[slot];
      final end = a?.endsAt;
      final duration = a?.duration;
      if (a == null ||
          a.origin != ActivityOrigin.bulk ||
          a.originId != runId ||
          duration == null ||
          end == null ||
          !end.isAfter(now)) {
        continue;
      }
      if (endsAt == null || end.isAfter(endsAt)) endsAt = end;
      // 도중에 더한 기기는 남은 시간만 받는다 — 문구는 처음 건 시간으로 말한다.
      if (longest == null || duration > longest.duration) {
        longest = (deviceId: deviceId, duration: duration);
      }
    }
    if (endsAt == null || longest == null) {
      await _service.cancelRun(runId);
      return;
    }
    await _service.scheduleRun(
      runId,
      deviceId: longest.deviceId,
      endsAt: endsAt,
      minutes: longest.duration.inMinutes,
      actuator: actuator,
    );
  }

  /// runningTimersProvider(칩)와 같은 쿼리 — 판정 소스를 하나로 유지.
  Future<List<Map<String, dynamic>>> _rows(
      String deviceId, FanActuator actuator) async {
    final rows = await _client
        .from('commands')
        .select(kFanTimerColumns)
        .eq('device_id', deviceId)
        .inFilter('action', actuator.actions)
        .order('issued_at', ascending: false)
        .limit(10);
    return (rows as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  /// 이력으로는 타이머가 도는데 실제로는 꺼진 온열 매트인가 — 재부팅하면 펌웨어
  /// 타이머가 사라지고 명령 이력만 남는다([RunningTimer.staleByTelemetry]와 같은
  /// 규칙). 켠 지 [kCommandAckGrace]가 지난 뒤의 보고만 믿는다. 끊긴 기기의 옛
  /// 보고이거나 읽지 못하면 이력을 따른다.
  Future<bool> _isStopped(String deviceId, FanActuator actuator,
      ActuatorActivity? activity, DateTime now) async {
    final end = activity?.endsAt;
    if (actuator != FanActuator.cooling ||
        activity == null ||
        end == null ||
        !end.isAfter(now)) {
      return false;
    }
    final settled = activity.issuedAt.add(kCommandAckGrace);
    if (!now.isAfter(settled)) return false;
    try {
      final rows = await _client
          .from('telemetry')
          .select('device_id, fan2, ts')
          .eq('device_id', deviceId)
          .order('ts', ascending: false)
          .limit(1);
      if (rows.isEmpty) return false;
      final t = TelemetryReading.fromJson(rows.first);
      return t.fan2 == ActuatorState.off && (t.ts?.isAfter(settled) ?? false);
    } catch (e) {
      debugPrint('[fan-timer-notif] state unread for $deviceId: $e');
      return false;
    }
  }

  static ActuatorActivity? _latest(List<Map<String, dynamic>> rows,
          DateTime now, FanActuator actuator) =>
      ActuatorActivity.latestFrom(rows, now,
          onAction: actuator.onAction, offAction: actuator.offAction);

  /// 이 행이 아직 끝나지 않은 일괄 타이머면 그 실행 id. 뒤이은 명령으로 이
  /// 기기가 빠졌더라도 답한다 — 실행 알림을 다시 봐야 하는 이유가 된다. 미ACK
  /// 유예가 지나 무효가 된 행도 그 사이 알림이 걸렸을 수 있어 상태는 보지 않는다.
  static String? _runIdOf(
      Map<String, dynamic> row, DateTime now, FanActuator actuator) {
    final a = _latest([
      {...row, 'status': 'acked', 'result': 'ok'}
    ], now, actuator);
    final end = a?.endsAt;
    if (a == null || a.origin != ActivityOrigin.bulk) return null;
    return end != null && end.isAfter(now) ? a.originId : null;
  }
}

typedef _Slot = (String deviceId, FanActuator actuator);
