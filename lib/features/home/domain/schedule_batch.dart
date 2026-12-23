import 'schedule.dart';
import 'schedule_window.dart';

/// 예약 목록 한 줄 — 내용이 같은 예약이 여러 사육장에 있으면 기기별 행을 모두
/// 담는다. [groupSchedules]가 만든다.
///
/// **서버에 묶음은 없다**(R20). 사육장마다 따로인 예약을 화면에서만 모은다.
class ScheduleGroupRow {
  ScheduleGroupRow({required this.byDevice}) : assert(byDevice.isNotEmpty);

  /// 기기 id → [Schedule] 또는 [SchedulePair]. 순서는 받은 기기 순서.
  final Map<String, Object> byDevice;

  /// 시각·요일·켜짐을 그릴 때 읽는 행. 한 줄 안에서는 모두 같다.
  Object get representative => byDevice.values.first;

  /// 2대 이상일 때만 일괄이다.
  bool get isBatch => byDevice.length > 1;

  /// 짝은 **한쪽이라도 켜져 있으면 켜짐**이다([SchedulePair.enabled]).
  bool get enabled => switch (representative) {
        SchedulePair(:final enabled) || Schedule(:final enabled) => enabled,
        _ => false,
      };

  /// 짝의 켜기·끄기가 어긋났다 — 켜지고 안 꺼지거나 그 반대다. 기기끼리 켜짐이
  /// 다르면 애초에 다른 줄이다.
  bool get isMixed => switch (representative) {
        SchedulePair(:final isSkewed) => isSkewed,
        _ => false,
      };
}

/// 기기별 예약을 화면의 줄로 묶는다. 시작 시각순, 같은 시각은 받은 순서.
///
/// **내용([scheduleContentKey])과 켜짐 여부가 모두 같은 것만** 한 줄이다(R20).
/// 따로 만들었어도 같으면 한 줄이고, 한 대만 고치거나 끄면 그 사육장이 갈라진다.
List<ScheduleGroupRow> groupSchedules(Map<String, List<Schedule>> byDevice) {
  final rows = <ScheduleGroupRow>[];
  final byKey = <Object, ScheduleGroupRow>{};
  for (final MapEntry(key: deviceId, value: list) in byDevice.entries) {
    for (final row in Schedule.group(list)) {
      final content = scheduleContentKey(row);
      final key = content == null ? null : (content, _enabledKey(row));
      final open = key == null ? null : byKey[key];
      // 한 기기에 똑같은 행이 또 있으면 덮어쓰지 않고 새 줄로 둔다 — 덮으면
      // 실제로 도는 예약 하나가 목록에서 사라진다.
      if (open != null && !open.byDevice.containsKey(deviceId)) {
        open.byDevice[deviceId] = row;
        continue;
      }
      final created = ScheduleGroupRow(byDevice: {deviceId: row});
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
Schedule scheduleHead(Object row) =>
    row is SchedulePair ? row.on : row as Schedule;

int _startMinute(ScheduleGroupRow row) {
  final s = scheduleHead(row.representative);
  return s.hour * 60 + s.minute;
}

Object _enabledKey(Object row) => switch (row) {
      SchedulePair(:final on, :final off) => (on.enabled, off.enabled),
      _ => scheduleHead(row).enabled,
    };

/// 예약의 내용 — 동작·시작·길이·요일·분사 시간·LED 밝기·스마트 조건. 켜짐
/// 여부는 뺀다. 모르는 동작은 내용을 알 수 없으므로 null(무엇과도 같지 않다).
///
/// '매일'과 요일 7개를 모두 고른 것은 같다.
Object? scheduleContentKey(Object row) {
  final s = scheduleHead(row);
  final window = ScheduleWindow.of(row);
  if (window == null) return null;
  // 분무는 구간이 아니라 분사 시간("12:00 5초")으로 구분된다.
  final Object? mistMs = switch (s.action) {
    ScheduleAction.mist => s.payload?['duration_ms'],
    _ => null,
  };
  final guard = s.guard;
  return (
    s.action,
    window.startMinute,
    window.lengthMinutes,
    mistMs,
    s.payload?['brightness'],
    guard?.type,
    guard?.value,
    guard?.enabled,
    window.days.join(','),
  );
}
