import 'package:flutter/foundation.dart';

/// {실행 기기 선택} 화면의 묶음.
enum TargetGroup {
  off,
  on,

  /// 예약이 켜서 돌고 있다. 그 사육장만 일괄 제어에서 빠진다(R12).
  scheduled,

  /// 연결이 끊겼다.
  offline,

  /// 연결이나 켜짐 여부를 아직 모른다. "꺼짐"이라고 하지 않는다.
  checking,
}

/// 일괄 제어 시트가 보는 사육장 한 대(기능 하나).
@immutable
class BulkTarget {
  const BulkTarget({
    required this.deviceId,
    required this.name,
    required this.group,
    this.endsAt,
    this.runId,
    this.startedAt,
    this.auto = false,
  });

  final String deviceId;
  final String name;
  final TargetGroup group;

  /// 켜진 기기의 끝나는 시각. null은 '계속'이거나 **모름**이다 — 둘을 가르려면
  /// `deviceRunStateProvider`의 `timeLocked`를 본다. 시각이 지났는데 아직 켜져
  /// 있으면 지난 시각 그대로다.
  final DateTime? endsAt;

  /// 지금 돌고 있는 일괄 실행 id. 연결이 끊겨도 마지막 상태로 답한다.
  final String? runId;

  /// 지금 켜짐을 만든 명령의 발행 시각.
  final DateTime? startedAt;

  /// 자동 환기가 켰다. 끝 시각과 상관없이 곧 꺼질 수 있다.
  final bool auto;

  bool get selectable => group == TargetGroup.off || group == TargetGroup.on;
}

/// 지금 돌고 있는 일괄 실행 하나.
@immutable
class BulkRun {
  const BulkRun({
    required this.runId,
    required this.memberIds,
    required this.offlineIds,
    required this.endsAt,
    required this.uniform,
  });

  final String runId;

  /// 지금 제어할 수 있는 구성원. [offlineIds]와 겹치지 않는다.
  final List<String> memberIds;

  /// 마지막 상태가 구성원이지만 지금 끌 수 없는 기기(연결 끊김·확인 중).
  final List<String> offlineIds;

  /// [memberIds] 중 가장 늦은 끝 시각. 한 대라도 '계속'이거나 모르면 null.
  final DateTime? endsAt;

  /// [memberIds]가 함께 끝나는가. false면 남은 시간을 말하지 않는다.
  final bool uniform;
}

/// 구성원의 끝 시각이 이만큼까지 달라도 함께 끝나는 것으로 본다.
const Duration kBulkRunEndTolerance = Duration(seconds: 60);

/// 구성원이 2대 이상(끊긴 기기 포함)인 가장 최근 일괄 실행. 없으면 null.
///
/// 제어할 수 있는 구성원이 한 대도 없으면 그 실행은 세지 않는다 — 고른 기기가
/// 0대인 채로 시트가 묶여 멀쩡한 다른 사육장까지 제어할 수 없게 된다.
BulkRun? currentBulkRun(List<BulkTarget> targets) {
  final byRun = <String, List<BulkTarget>>{};
  for (final t in targets) {
    if (t.runId case final id?) (byRun[id] ??= []).add(t);
  }
  BulkRun? latest;
  DateTime? latestAt;
  for (final MapEntry(key: runId, value: all) in byRun.entries) {
    final members = [
      for (final t in all)
        if (t.selectable) t
    ];
    if (all.length < 2 || members.isEmpty) continue;
    final startedAt = _latest(all.map((t) => t.startedAt).nonNulls);
    if (latest != null &&
        (startedAt == null ||
            (latestAt != null && !startedAt.isAfter(latestAt)))) {
      continue;
    }
    final ends = members.map((t) => t.endsAt).nonNulls.toList();
    final end = ends.length == members.length ? _latest(ends) : null;
    latestAt = startedAt;
    latest = BulkRun(
      runId: runId,
      memberIds: [for (final t in members) t.deviceId],
      offlineIds: [
        for (final t in all)
          if (!t.selectable) t.deviceId
      ],
      endsAt: end,
      uniform: end == null
          ? ends.isEmpty
          : ends.every((e) => end.difference(e) <= kBulkRunEndTolerance),
    );
  }
  return latest;
}

DateTime? _latest(Iterable<DateTime> times) =>
    times.fold(null, (a, b) => a == null || b.isAfter(a) ? b : a);

/// '실행 기기' 줄의 글자(번역 키와 인자). [deviceName]은 기능 이름.
///
/// 고른 뒤 끊기거나 예약이 켠 기기는 세지 않는다. '전체 기기'는 언제나 지금
/// 고를 수 있는 기기 전부다.
({String key, List<String> args}) targetSummary(
    List<BulkTarget> targets, Set<String> selected, String deviceName) {
  final selectable = targets.where((t) => t.selectable).toList();
  final picked =
      selectable.where((t) => selected.contains(t.deviceId)).toList();
  if (picked.length == selectable.length) {
    return (key: 'bulk_target_all', args: const []);
  }
  // 전부를 고른 것이 아니므로, 고른 것이 꺼진 기기 전부면 켜진 기기가 남아 있다.
  final offCount = selectable.where((t) => t.group == TargetGroup.off).length;
  if (picked.isNotEmpty &&
      picked.length == offCount &&
      picked.every((t) => t.group == TargetGroup.off)) {
    return (key: 'bulk_target_off_only', args: [deviceName]);
  }
  if (picked.length == 1) {
    return (key: 'bulk_target_one', args: [picked.single.name]);
  }
  return (key: 'bulk_target_selected', args: ['${picked.length}']);
}

/// "모두 켜기"를 눌렀을 때 켜기를 보낼 기기(R6). [duration] null은 '계속'.
///
/// 꺼진 기기는 모두 넣는다. 켜진 기기는 고른 시간보다 **일찍 끝날 때만** 넣고,
/// 더 길거나 '계속'이거나 끝 시각을 모르면 그대로 둔다. [canExtend]가 false면
/// (온열 매트) 켜진 기기는 넣지 않는다 — 시간을 맞추려면 껐다 켜야 하는데
/// 도중에 실패하면 꺼진 채 남는다.
///
/// 여기 든 기기 중 이미 켜진 환기팬은 껐다 켜야 한다. 그 순서는 보내는 쪽이
/// 맡는다.
Set<String> turnAllOnTargets(
  List<BulkTarget> targets,
  Set<String> selected,
  Duration? duration,
  DateTime now, {
  required bool canExtend,
}) {
  bool endsEarlier(BulkTarget t) {
    if (t.auto) return true;
    final end = t.endsAt;
    if (end == null) return false;
    return duration == null || end.difference(now) < duration;
  }

  return {
    for (final t in targets)
      if (selected.contains(t.deviceId) &&
          (t.group == TargetGroup.off ||
              (t.group == TargetGroup.on && canExtend && endsEarlier(t))))
        t.deviceId
  };
}
