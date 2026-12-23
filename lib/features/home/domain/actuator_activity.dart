import 'package:flutter/foundation.dart';

import '../../my_cage/domain/actuator_state.dart';
import 'running_timer.dart';

/// 남은 시간이 이보다 짧으면 '곧 꺼질 예정'이다.
const kEndingSoon = Duration(seconds: 10);

/// 끝 시각이 지난 뒤 꺼짐 보고를 기다리는 시간. 이만큼 지나도 켜져 있으면 끄기가
/// 가지 못한 것으로 보고 '계속'과 같이 다룬다.
const kOffReportGrace = Duration(seconds: 30);

/// 최신 유효 명령을 누가 냈는가.
enum ActivityOrigin {
  /// 개별 제어(또는 출처 미상).
  manual,

  /// 일괄 제어 — `source_id`가 그 실행의 id다.
  bulk,

  /// 예약(재부팅 뒤 복원 포함) — `source_id`가 예약 id다.
  schedule,

  /// 서버 자동 환기.
  auto,
}

/// 액추에이터 하나의 최신 유효 명령 — 지금 누가 켰는지와 끝나는 시각.
///
/// 서버에 "지금 누가 켰나" 컬럼은 없다. `commands` 이력에서 계산하며, 유효한
/// 명령을 거르는 규칙은 타이머 판정과 같은 [RunningTimer.latestEffective]다.
@immutable
class ActuatorActivity {
  const ActuatorActivity({
    required this.turnedOn,
    required this.origin,
    required this.originId,
    required this.issuedAt,
    required this.duration,
  });

  /// 켜기 명령인가. false면 끄기.
  final bool turnedOn;
  final ActivityOrigin origin;

  /// `commands.source_id` — 예약이면 예약 id, 일괄이면 실행 id.
  final String? originId;
  final DateTime issuedAt;

  /// 켜기에 실린 작동 시간. null이면 '계속'(또는 끄기).
  final Duration? duration;

  /// 끝나는 시각(`issued_at + duration_ms`). null이면 끝이 정해지지 않았다.
  DateTime? get endsAt {
    final d = duration;
    return d == null ? null : issuedAt.add(d);
  }

  /// [rows](최신순 `commands` 행)의 최신 유효 명령을 읽는다.
  ///
  /// 유효한 명령이 없거나, 최신이 `*_toggle`이라 방향을 모르거나, 발행 시각을
  /// 읽지 못하면 null — 추측해서 켜짐/꺼짐을 정하지 않는다.
  static ActuatorActivity? latestFrom(
    List<Map<String, dynamic>> rows,
    DateTime now, {
    required String onAction,
    required String offAction,
  }) {
    // 토글도 훑어야 "그 뒤에 토글이 있었다 = 모름"을 안다.
    final toggleAction = onAction.replaceFirst(RegExp(r'_on$'), '_toggle');
    final r = RunningTimer.latestEffective(rows, now,
        actions: [onAction, offAction, toggleAction]);
    if (r == null) return null;
    final action = r['action'];
    if (action != onAction && action != offAction) return null;
    final issuedAt = DateTime.tryParse('${r['issued_at']}')?.toLocal();
    if (issuedAt == null) return null;

    final turnedOn = action == onAction;
    final sourceId = r['source_id'];
    final originId = sourceId is String ? sourceId : null;
    final payload = r['payload'];
    final ms = payload is Map ? payload['duration_ms'] : null;
    return ActuatorActivity(
      turnedOn: turnedOn,
      origin: _originOf(r['source'], originId),
      originId: originId,
      issuedAt: issuedAt,
      duration:
          turnedOn && ms is num ? Duration(milliseconds: ms.toInt()) : null,
    );
  }

  static ActivityOrigin _originOf(Object? source, String? originId) =>
      switch (source) {
        'auto' => ActivityOrigin.auto,
        'schedule' || 'restore' when originId != null =>
          ActivityOrigin.schedule,
        'bulk' => ActivityOrigin.bulk,
        // 서버가 `bulk`를 받기 전에는 일괄도 manual + 실행 id로 나간다.
        'manual' when originId != null => ActivityOrigin.bulk,
        _ => ActivityOrigin.manual,
      };

  @override
  bool operator ==(Object other) =>
      other is ActuatorActivity &&
      other.turnedOn == turnedOn &&
      other.origin == origin &&
      other.originId == originId &&
      other.issuedAt == issuedAt &&
      other.duration == duration;

  @override
  int get hashCode =>
      Object.hash(turnedOn, origin, originId, issuedAt, duration);
}

/// 기기 하나·기능 하나의 실행 상태 = 텔레메트리(켜짐/꺼짐) + 명령 이력(누가·언제까지).
@immutable
class DeviceRunState {
  const DeviceRunState({
    required this.linked,
    required this.state,
    required this.activity,
    required this.activityKnown,
  });

  /// 지금 제어할 수 있는 연결인가. 확인 중도 false다.
  final bool linked;

  /// 텔레메트리의 마지막 상태. 아직 못 받았으면 null.
  final ActuatorState? state;

  /// 마지막으로 읽은 이력. [activityKnown]이 false면 지금과 어긋났을 수 있다.
  final ActuatorActivity? activity;

  /// 이력을 읽었고 텔레메트리와 어긋나지 않는가. false면 "타이머 중인지 모름"
  /// — '시간 없음'으로 간주하지 않는다.
  final bool activityKnown;

  bool get isOn => state == ActuatorState.on;

  /// 켜져 있고 [activity]가 그 켜기이며 아직 끝나지 않았는가.
  bool _running(DateTime now) {
    final a = activity;
    if (!isOn || a == null || !a.turnedOn) return false;
    final end = a.endsAt;
    return end == null || end.isAfter(now);
  }

  /// 예약이 켜서 지금 돌고 있는가.
  bool isScheduleRunning(DateTime now) =>
      _running(now) && activity?.origin == ActivityOrigin.schedule;

  /// 남은 시간. 꺼져 있거나 끝이 없으면('계속') null.
  ///
  /// 끝났는데 아직 켜짐으로 보고되는 몇 초는 null이 아니라 [Duration.zero]다 —
  /// null이면 '계속'으로 읽혀, 남은 시간만큼 켜려던 매트가 끝없이 켜진다.
  /// 자동 환기가 켠 것도 값을 준다(타이머로 부를지는 [activity]의 출처로 정한다).
  Duration? remaining(DateTime now) {
    final a = activity;
    if (!isOn || a == null || !a.turnedOn) return null;
    final end = a.endsAt;
    if (end == null) return null;
    final left = end.difference(now);
    return left.isNegative ? Duration.zero : left;
  }

  /// 타이머가 거의 다 됐거나 방금 끝나 곧 꺼질 것인가.
  ///
  /// 이때 시간 없는 켜기를 보내면 서버가 예정된 끄기를 버려 '계속'이 되고, 몇 초를
  /// 실은 켜기는 곧바로 꺼진다 — 둘 다 보내지 않는다.
  bool endingSoon(DateTime now) {
    final end = activity?.endsAt;
    if (!isOn || end == null) return false;
    final left = end.difference(now);
    return left < kEndingSoon && left > -kOffReportGrace;
  }

  /// 이 기기가 속해 돌고 있는 일괄 실행 id. 연결이 끊겨도 마지막 상태로 답한다
  /// (끌 수 없는 구성원의 이름을 밝혀야 한다).
  String? bulkRunId(DateTime now) =>
      _running(now) && activity?.origin == ActivityOrigin.bulk
          ? activity?.originId
          : null;

  /// 작동 시간을 바꿀 수 없는가. 모르면 잠근다. 서버 자동 환기는 사용자
  /// 타이머가 아니라 잠그지 않는다.
  bool timeLocked(DateTime now) {
    if (!isOn) return false;
    if (!activityKnown || isScheduleRunning(now)) return true;
    final a = activity;
    return _running(now) &&
        a?.origin != ActivityOrigin.auto &&
        a?.endsAt != null;
  }

  @override
  bool operator ==(Object other) =>
      other is DeviceRunState &&
      other.linked == linked &&
      other.state == state &&
      other.activity == activity &&
      other.activityKnown == activityKnown;

  @override
  int get hashCode => Object.hash(linked, state, activity, activityKnown);
}
