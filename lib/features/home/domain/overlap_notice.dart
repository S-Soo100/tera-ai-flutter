/// 일괄 제어와 예약이 겹치면 무슨 일이 생기는가.
///
/// **서버와 같은 방식으로 판단한다**(terra-server `bulk_resume`·`schedule_runner`).
/// 예약을 줄이나 짝으로 보지 않고 켜기·끄기를 모두 시각이 있는 사건으로 편다 —
/// 짝 표시가 없는 옛 구간도 이렇게 해야 맞다. 다르게 판단하면 "예약대로
/// 이어진다"고 한 온열 매트가 밤새 꺼져 있다.
library;

import 'package:flutter/foundation.dart';

import 'schedule.dart';
import 'schedule_device.dart';

/// 켜는 순간에서 이만큼 전까지 시작한 예약을 '방금 시작'으로 본다(사용자 결정).
const kScheduleStartMargin = Duration(minutes: 10);

/// 겹침의 종류. 순서가 곧 창에서 말하는 순서다.
enum OverlapKind {
  /// 예약을 읽지 못했다.
  unread,

  /// 시각은 지났지만 아직 실행 전인 켜기 예약이 일괄 제어를 이어받는다.
  takesOver,

  /// '계속'으로 켜도 예약의 끄기에 꺼진다.
  endsBySchedule,

  /// 이미 예약 시간 안이다. 일괄 제어가 끝나면 꺼지고 이어지지 않는다.
  inside,

  /// 켜기 예약이 이번에는 실행되지 않는다.
  skipped,

  /// 끄기 예약이 이번에는 실행되지 않는다.
  offSkipped,

  /// 일괄 제어가 끝나면 예약대로 이어진다.
  resumes,
}

@immutable
class OverlapNotice {
  const OverlapNotice(
      {required this.deviceId, required this.kind, this.at, this.endsAt});

  final String deviceId;
  final OverlapKind kind;

  /// 겹친 예약의 시각.
  final DateTime? at;

  /// 꺼지는 시각. 예약을 저장할 때는 일괄 제어가 끝나는 시각이다.
  final DateTime? endsAt;

  @override
  bool operator ==(Object other) =>
      other is OverlapNotice &&
      other.deviceId == deviceId &&
      other.kind == kind &&
      other.at == at &&
      other.endsAt == endsAt;

  @override
  int get hashCode => Object.hash(deviceId, kind, at, endsAt);

  @override
  String toString() => 'OverlapNotice($deviceId, ${kind.name}, $at, $endsAt)';
}

/// [deviceId]의 [device]를 [now]에 [duration] 동안 일괄로 켤 때 알릴 것. [duration]이
/// null이면 '계속'이고, [schedules]가 null이면 예약을 읽지 못한 기기다.
///
/// [spanStart]는 도는 일괄 타이머를 끄지 않고 이어 보낼 때(LED) 그 타이머를 켠
/// 시각이다 — 서버가 한 구간으로 보아 그 사이 건너뛴 예약도 이어 간다.
List<OverlapNotice> bulkOverlaps(
  String deviceId,
  List<Schedule>? schedules,
  ScheduleDevice device, {
  required DateTime now,
  required Duration? duration,
  DateTime? spanStart,
}) {
  OverlapNotice notice(OverlapKind kind, {DateTime? at, DateTime? endsAt}) =>
      OverlapNotice(deviceId: deviceId, kind: kind, at: at, endsAt: endsAt);
  if (schedules == null) return [notice(OverlapKind.unread)];

  final events = _eventsOf(schedules, device, now);
  final steady = [
    for (final e in events)
      if (!e.timed) e
  ];
  bool due(_Event e) => e.isDue(now);

  if (duration == null) {
    // 밀린 끄기도 곧 실행된다. 뒤에 밀린 켜기가 있으면 다시 켜진다.
    final last = steady.where(due).lastOrNull;
    final off = last != null && !last.on
        ? last
        : steady.where((e) => !e.on && e.at.isAfter(now)).firstOrNull;
    return [
      if (off != null) notice(OverlapKind.endsBySchedule, endsAt: off.at)
    ];
  }

  final pending = steady.lastIndexWhere((e) => e.on && due(e));
  if (pending >= 0) {
    final off = steady
        .skip(pending + 1)
        .where((e) => !e.on && (e.at.isAfter(now) || due(e)))
        .firstOrNull;
    return [
      notice(OverlapKind.takesOver, at: steady[pending].at, endsAt: off?.at)
    ];
  }

  final until = now.add(duration);
  bool within(_Event e) => e.at.isAfter(now) && e.at.isBefore(until);
  final last = _lastBefore(steady, until);
  final on = last != null && last.on ? last : null;
  final resumed = on != null &&
          _endsFree(steady, until) &&
          (on.at.isAfter(now) || _skippedSince(on, spanStart))
      ? on.at
      : null;
  final inside = on != null &&
          resumed == null &&
          !on.at.isAfter(now) &&
          // 끄기가 없는 매일 예약은 언제나 '예약 시간 안'이라 방금 시작한 것만 본다.
          (steady.any((e) => !e.on) ||
              !on.at.isBefore(now.subtract(kScheduleStartMargin)))
      ? on.at
      : null;
  final firstOn = steady.where((e) => e.on && within(e)).firstOrNull;

  // 같은 시각의 예약이 둘이어도 한 번만 말한다.
  return {
    if (inside != null) notice(OverlapKind.inside, at: inside),
    for (final e in events)
      if (e.on && (e.timed ? within(e) || due(e) : within(e) && e.at != resumed))
        notice(OverlapKind.skipped, at: e.at),
    for (final e in steady)
      if (!e.on &&
          within(e) &&
          (firstOn == null || !firstOn.at.isBefore(e.at)))
        notice(OverlapKind.offSkipped, at: e.at),
    if (resumed != null) notice(OverlapKind.resumes, at: resumed),
  }.toList();
}

/// 일괄 타이머가 [bulkEndsAt]까지 도는 기기에 예약을 저장할 때 알릴 것. 없으면
/// null. [after]는 저장한 뒤의 켜진 예약 전체, [added]는 그중 새 예약이다
/// ([Schedule] 또는 [SchedulePair]).
OverlapNotice? saveOverlap(
  String deviceId,
  List<Object> after,
  Object added,
  DateTime bulkEndsAt, {
  required DateTime now,
}) {
  final head = added is SchedulePair ? added.on : added as Schedule;
  final device = ScheduleDevice.of(head.action);
  if (device == null || device.offAction == null) return null;
  final mine = _eventsOf([head], device, now)
      .where((e) => e.on && e.at.isAfter(now) && e.at.isBefore(bulkEndsAt))
      .firstOrNull;
  if (mine == null) return null;
  final steady = [
    for (final e in _eventsOf(after.expand(_legs), device, now))
      if (!e.timed) e
  ];
  final last = _lastBefore(steady, bulkEndsAt);
  final resumes = !mine.timed &&
      last != null &&
      last.on &&
      last.at == mine.at &&
      _endsFree(steady, bulkEndsAt);
  return OverlapNotice(
      deviceId: deviceId,
      kind: resumes ? OverlapKind.resumes : OverlapKind.skipped,
      at: mine.at,
      endsAt: bulkEndsAt);
}

/// 저장 창에서 이어진다고 한 예약 [n]의 시각이 답을 기다리는 사이 지났으면
/// '실행되지 않음'으로 바꾼다. 아직 저장 전이라 건너뛴 기록이 없어 서버가 이어
/// 가지 않는다. 일괄 제어까지 끝났으면 그대로다.
OverlapNotice missedWhileAsking(OverlapNotice n, DateTime now) {
  final at = n.at, end = n.endsAt;
  return n.kind == OverlapKind.resumes &&
          at != null &&
          !at.isAfter(now) &&
          (end?.isAfter(now) ?? false)
      ? OverlapNotice(
          deviceId: n.deviceId, kind: OverlapKind.skipped, at: at, endsAt: end)
      : n;
}

Iterable<Schedule> _legs(Object row) =>
    row is SchedulePair ? [row.on, row.off] : [row as Schedule];

/// 켜진 예약이 실행되는 순간 하나.
class _Event {
  _Event(this.row, this.at, {required this.on});

  final Schedule row;
  final DateTime at;
  final bool on;

  /// 켜기에 시간이 실렸다 — 서버가 켜짐·꺼짐 상태로 치지 않는다.
  bool get timed => switch (row.payload?['duration_ms']) {
        final num ms => ms != 0,
        _ => false,
      };

  /// 시각은 지났는데 아직 실행 전인가. 실행되면 [Schedule.nextRunAt]이 다음
  /// 회차로 넘어간다.
  bool isDue(DateTime now) =>
      !at.isAfter(now) &&
      !at.isBefore(now.subtract(kScheduleStartMargin)) &&
      (row.nextRunAt?.isAtSameMomentAs(at) ?? false);
}

/// 앞뒤 일주일의 사건, 시각순. 같은 시각이면 켜기가 나중이다 — 서버가 끄기를 먼저
/// 보낸다.
List<_Event> _eventsOf(
    Iterable<Schedule> rows, ScheduleDevice device, DateTime now) {
  final events = [
    for (final s in rows)
      if (s.enabled &&
          (s.action == device.onAction || s.action == device.offAction))
        for (var day = -7; day <= 7; day++)
          if (DateTime(now.year, now.month, now.day + day, s.hour, s.minute)
              case final at
              when s.kind == ScheduleKind.daily ||
                  s.daysOfWeek.contains(at.weekday))
            _Event(s, at, on: s.action == device.onAction)
  ];
  return events
    ..sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      return byTime != 0 ? byTime : (a.on ? 1 : 0) - (b.on ? 1 : 0);
    });
}

_Event? _lastBefore(List<_Event> steady, DateTime time) =>
    steady.where((e) => e.at.isBefore(time)).lastOrNull;

/// 타이머가 끝나는 바로 그 시각에 다른 예약이 없는가. 있으면 서버는 이어 가지
/// 않고 그 예약을 실행한다.
bool _endsFree(List<_Event> steady, DateTime until) =>
    !steady.any((e) => e.at.isAtSameMomentAs(until));

/// 이미 지난 켜기 [e]를 [spanStart]부터 도는 타이머가 건너뛰었는가. 그 시각 뒤에
/// 만든 예약은 건너뛴 적이 없어 서버가 이어 가지 않는다.
bool _skippedSince(_Event e, DateTime? spanStart) =>
    spanStart != null &&
    !e.at.isBefore(spanStart) &&
    !(e.row.lastRunAt?.isBefore(e.at) ?? true);
