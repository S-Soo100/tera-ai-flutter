// 예약 REST의 기록형 대역 — 호출 순서([log])와 본문을 남기고 서버처럼 적용한다.
import 'package:vivanaut/features/home/data/schedule_repository.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_editor_sheet.dart';

(int, int) _hm(String v) {
  final p = v.split(':');
  return (int.parse(p[0]), int.parse(p[1]));
}

/// [days]가 null이면 매일.
ScheduleDraft spanDraft(String start, String end,
    {String device = 'fan',
    List<int>? days,
    Map<String, dynamic>? payload,
    ScheduleGuard? guard}) {
  final d = ScheduleDevice.values.byName(device);
  final (h, m) = _hm(start);
  final (eh, em) = _hm(end);
  return ScheduleDraft(
      action: d.onAction,
      offAction: d.offAction,
      kind: days == null ? ScheduleKind.daily : ScheduleKind.weekly,
      hour: h,
      minute: m,
      endHour: eh,
      endMinute: em,
      daysOfWeek: days ?? const [],
      payload: payload,
      guard: guard);
}

ScheduleDraft mistDraft(String at, int ms, {List<int>? days}) {
  final (h, m) = _hm(at);
  return ScheduleDraft(
      action: ScheduleAction.mist,
      kind: days == null ? ScheduleKind.daily : ScheduleKind.weekly,
      hour: h,
      minute: m,
      daysOfWeek: days ?? const [],
      payload: {'duration_ms': ms});
}

class ScheduleServer implements ScheduleRepository {
  final rows = <String, List<Schedule>>{};

  /// `POST a fan_on` / `PATCH a-on` / `DELETE a-on`. 목록 읽기는 [reads].
  /// 명령 대역도 여기에 `fan_off a`를 적어 순서를 함께 본다.
  final log = <String>[];
  final reads = <String>[];
  final bodies = <Map<String, dynamic>>[];
  final patches = <(String, Map<String, dynamic>)>[];

  /// [patches]를 깊은 비교가 되는 꼴로.
  List<List<Object>> get patchLog => [
        for (final (id, b) in patches) [id, b]
      ];

  /// 시도는 [log]에 남고 적용되지 않은 채 던진다.
  bool Function(String call)? failWhen;

  /// 목록을 읽지 못하는 기기.
  final unreadable = <String>{};
  var _n = 0;

  /// PATCH 왕복 시간.
  Duration delay = Duration.zero;

  void _call(String call) {
    log.add(call);
    if (failWhen?.call(call) ?? false) {
      throw const ScheduleException(500, 'boom');
    }
  }

  SchedulePair addSpan(String deviceId, String start, String end,
      {String device = 'fan',
      List<int>? days,
      bool enabled = true,
      bool? offEnabled,
      Map<String, dynamic>? payload,
      ScheduleGuard? guard,
      String? tag}) {
    final id = tag ?? deviceId;
    final d = spanDraft(start, end,
        device: device, days: days, payload: payload, guard: guard);
    Schedule leg(String suffix, ScheduleAction action, int h, int m,
            List<int> days, bool enabled) =>
        Schedule(
            id: '$id-$suffix',
            deviceId: deviceId,
            action: action,
            payload: suffix == 'on' ? payload : null,
            kind: d.kind,
            hour: h,
            minute: m,
            daysOfWeek: days,
            enabled: enabled,
            guard: suffix == 'on' ? guard : null,
            pairId: 'p-$id',
            nextRunAt: null,
            lastRunAt: null);
    final pair = SchedulePair(
        on: leg('on', d.action, d.hour, d.minute, d.daysOfWeek, enabled),
        off: leg(
            'off',
            d.offAction!,
            d.endHour!,
            d.endMinute!,
            Schedule.offLegDays(
                kind: d.kind,
                daysOfWeek: d.daysOfWeek,
                crossesMidnight: Schedule.spanCrossesMidnight(
                    startHour: d.hour,
                    startMinute: d.minute,
                    endHour: d.endHour!,
                    endMinute: d.endMinute!)),
            offEnabled ?? enabled));
    (rows[deviceId] ??= []).addAll([pair.on, pair.off]);
    return pair;
  }

  Schedule addMist(String deviceId, String at,
          {int ms = 3000, List<int>? days, bool enabled = true}) =>
      addSingle(deviceId, '$deviceId-mist', ScheduleAction.mist, at,
          ms: ms, days: days, enabled: enabled);

  Schedule addSingle(
      String deviceId, String id, ScheduleAction action, String at,
      {int? ms, List<int>? days, bool enabled = true, ScheduleGuard? guard}) {
    final (h, m) = _hm(at);
    final s = Schedule(
        id: id,
        deviceId: deviceId,
        action: action,
        payload: ms == null ? null : {'duration_ms': ms},
        kind: days == null ? ScheduleKind.daily : ScheduleKind.weekly,
        hour: h,
        minute: m,
        daysOfWeek: days ?? const [],
        enabled: enabled,
        guard: guard,
        nextRunAt: null,
        lastRunAt: null);
    (rows[deviceId] ??= []).add(s);
    return s;
  }

  @override
  Future<List<Schedule>> list(String deviceId) async {
    reads.add(deviceId);
    await Future<void>.value();
    if (unreadable.contains(deviceId)) {
      throw const ScheduleException(500, 'down');
    }
    return [...?rows[deviceId]];
  }

  @override
  Future<Schedule> create(String deviceId,
      {required ScheduleAction action,
      required ScheduleKind kind,
      required int hour,
      required int minute,
      required List<int> daysOfWeek,
      Map<String, dynamic>? payload,
      ScheduleGuard? guard,
      String? pairId}) async {
    await Future<void>.value();
    _call('POST $deviceId ${action.wire}');
    final body = Schedule.createBody(
        action: action,
        kind: kind,
        hour: hour,
        minute: minute,
        daysOfWeek: daysOfWeek,
        payload: payload,
        guard: guard,
        pairId: pairId);
    bodies.add(body);
    final s =
        Schedule.fromJson({...body, 'id': 'n${++_n}', 'device_id': deviceId});
    (rows[deviceId] ??= []).add(s);
    return s;
  }

  @override
  Future<Schedule> patch(String id, Map<String, dynamic> changes) async {
    await Future<void>.delayed(delay);
    _call('PATCH $id');
    patches.add((id, changes));
    for (final list in rows.values) {
      final i = list.indexWhere((s) => s.id == id);
      if (i < 0) continue;
      final s = list[i];
      T pick<T>(String key, T now, T Function(Object? v) read) =>
          changes.containsKey(key) ? read(changes[key]) : now;
      final (h, m) =
          pick('time_of_day', (s.hour, s.minute), (v) => _hm(v! as String));
      return list[i] = Schedule(
          id: s.id,
          deviceId: s.deviceId,
          action: s.action,
          payload: pick('payload', s.payload,
              (v) => (v as Map?)?.cast<String, dynamic>()),
          kind:
              pick('kind', s.kind, (v) => ScheduleKind.fromWire(v as String?)),
          hour: h,
          minute: m,
          daysOfWeek: pick('days_of_week', s.daysOfWeek,
              (v) => (v as List?)?.cast<int>() ?? const []),
          enabled: pick('enabled', s.enabled, (v) => v! as bool),
          guard: pick('guard', s.guard, ScheduleGuard.fromJson),
          pairId: s.pairId,
          nextRunAt: s.nextRunAt,
          lastRunAt: s.lastRunAt);
    }
    throw const ScheduleException(404, 'not found');
  }

  @override
  Future<void> delete(String id) async {
    await Future<void>.value();
    _call('DELETE $id');
    for (final list in rows.values) {
      final target = list.where((s) => s.id == id).firstOrNull;
      if (target == null) continue;
      list.removeWhere(
          (s) => s.id == id || (s.pairId != null && s.pairId == target.pairId));
      return;
    }
    throw const ScheduleException(404, 'not found');
  }
}
