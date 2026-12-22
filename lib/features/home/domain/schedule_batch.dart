import 'schedule.dart';
import 'schedule_window.dart';

/// 예약 목록 한 줄 — 여러 사육장에 함께 건 예약이면 기기별 행을 모두 담는다.
/// [groupSchedules]가 만든다.
class ScheduleGroupRow {
  ScheduleGroupRow({required this.batchId, required this.byDevice})
      : assert(byDevice.isNotEmpty);

  final String? batchId;

  /// 기기 id → [Schedule] 또는 [SchedulePair]. 순서는 받은 기기 순서.
  final Map<String, Object> byDevice;

  /// 시각·요일을 그릴 때 읽는 행. 한 줄 안에서는 모두 같다.
  Object get representative => byDevice.values.first;

  /// 2대 이상일 때만 일괄이다. 묶음에서 한 대만 남으면 그 사육장의 예약이다.
  bool get isBatch => byDevice.length > 1;

  /// **한 대라도 켜져 있으면 켜짐** — 꺼짐으로 그리면 도는 예약을 감춘다
  /// ([SchedulePair.enabled]와 같은 이유). 어긋남은 [isMixed]가 밝힌다.
  bool get enabled => byDevice.values.any(_enabled);

  /// 켜짐 여부가 기기마다 다르거나, 짝의 켜기·끄기가 어긋난 기기가 있다.
  bool get isMixed =>
      byDevice.values.map(_enabled).toSet().length > 1 ||
      byDevice.values.any((r) => r is SchedulePair && r.isSkewed);

  static bool _enabled(Object row) => switch (row) {
        SchedulePair() => row.enabled,
        Schedule() => row.enabled,
        _ => false,
      };
}

/// 기기별 예약을 화면의 줄로 묶는다. 시작 시각순, 같은 시각은 받은 순서.
///
/// 같은 `batch_id`라도 **동작·시작·길이·요일·LED 밝기·스마트 조건이 모두 같은
/// 것만** 한 줄이다. 일부만 수정돼 값이 달라진 사육장을 대표 값 하나로
/// 뭉뚱그리지 않는다. 밝기는 예약 편집기가 보드 종류와 무관하게 싣고 있어 함께
/// 만든 묶음은 갈라지지 않는다.
List<ScheduleGroupRow> groupSchedules(Map<String, List<Schedule>> byDevice) {
  final rows = <ScheduleGroupRow>[];
  final byKey = <Object, ScheduleGroupRow>{};
  for (final MapEntry(key: deviceId, value: list) in byDevice.entries) {
    for (final row in Schedule.group(list)) {
      final key = _batchKey(row);
      final open = key == null ? null : byKey[key];
      // 한 기기에 똑같은 행이 또 있으면 덮어쓰지 않고 새 줄로 둔다 — 덮으면
      // 실제로 도는 예약 하나가 목록에서 사라진다.
      if (open != null && !open.byDevice.containsKey(deviceId)) {
        open.byDevice[deviceId] = row;
        continue;
      }
      final created = ScheduleGroupRow(
          batchId: _head(row).batchId, byDevice: {deviceId: row});
      rows.add(created);
      if (key != null) byKey.putIfAbsent(key, () => created);
    }
  }
  // List.sort는 같은 값의 순서를 지키지 않아 원래 자리를 함께 비교한다.
  final order = {for (final (i, r) in rows.indexed) r: i};
  return rows
    ..sort((a, b) {
      final byStart = _startMinute(a).compareTo(_startMinute(b));
      return byStart != 0 ? byStart : order[a]!.compareTo(order[b]!);
    });
}

/// 줄을 대표하는 행 — 짝이면 켜기 행.
Schedule _head(Object row) => row is SchedulePair ? row.on : row as Schedule;

int _startMinute(ScheduleGroupRow row) {
  final s = _head(row.representative);
  return s.hour * 60 + s.minute;
}

/// 함께 묶을 수 있는 행끼리 같은 값. 묶을 수 없는 행(묶음 없음·모르는 동작)은 null.
Object? _batchKey(Object row) {
  final s = _head(row);
  final window = ScheduleWindow.of(row);
  if (s.batchId == null || window == null) return null;
  final days = window.kind == ScheduleKind.daily
      ? const [1, 2, 3, 4, 5, 6, 7]
      : ({...window.daysOfWeek}.toList()..sort());
  // 분무는 구간이 아니라 분사 시간("12:00 5초")으로 구분된다.
  final Object? mistMs = switch (s.action) {
    ScheduleAction.mist => s.payload?['duration_ms'],
    _ => null,
  };
  final guard = s.guard;
  return (
    s.batchId,
    s.action,
    window.startMinute,
    window.lengthMinutes,
    mistMs,
    s.payload?['brightness'],
    guard?.type,
    guard?.value,
    guard?.enabled,
    days.join(','),
  );
}
