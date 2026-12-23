import 'schedule.dart';
import 'schedule_device.dart';

const int _dayMinutes = 24 * 60;
const int _weekMinutes = 7 * _dayMinutes;

/// 예약 하나가 기기를 쓰는 시간 — 요일마다 되풀이되는 `[시작, 시작+길이)`.
///
/// 월요일 00:00을 0으로 하는 **한 주 10080분의 원** 위에서 계산한다. 일요일 밤에
/// 시작해 자정을 넘는 구간이 월요일 새벽으로 저절로 이어진다.
///
/// 요일은 언제나 **시작 요일**이다. 자정을 넘는 짝의 off 행은 하루 밀린 요일을
/// 갖고 있으므로([Schedule.offLegDays]) on 행의 요일만 읽는다.
class ScheduleWindow {
  const ScheduleWindow({
    required this.device,
    required this.kind,
    required this.daysOfWeek,
    required this.startMinute,
    required this.lengthMinutes,
  }) : assert(lengthMinutes == null || lengthMinutes > 0);

  final ScheduleDevice device;
  final ScheduleKind kind;

  /// 1=월 … 7=일. [ScheduleKind.daily]면 보지 않는다.
  final List<int> daysOfWeek;

  /// 하루 안의 시작 분(0~1439).
  final int startMinute;

  /// 이어지는 시간. 분무·짝 없는 켜기/끄기처럼 끝을 모르는 시점 예약은 null.
  final int? lengthMinutes;

  /// [row]는 [Schedule] 또는 [SchedulePair]([Schedule.group]의 결과). 기능을 알 수
  /// 없는 동작이면 null.
  static ScheduleWindow? of(Object row) {
    final Schedule on;
    final int? length;
    switch (row) {
      case SchedulePair():
        on = row.on;
        length = _spanMinutes(row);
      case Schedule():
        on = row;
        length = _timerMinutes(row);
      default:
        return null;
    }
    final device = ScheduleDevice.of(on.action);
    if (device == null) return null;
    return ScheduleWindow(
      device: device,
      kind: on.kind,
      daysOfWeek: on.daysOfWeek,
      startMinute: on.hour * 60 + on.minute,
      lengthMinutes: length,
    );
  }

  /// 종료가 시작과 같거나 이르면 다음날 종료다([Schedule.spanCrossesMidnight]).
  static int _spanMinutes(SchedulePair p) {
    final diff =
        (p.off.hour * 60 + p.off.minute) - (p.on.hour * 60 + p.on.minute);
    final crosses = Schedule.spanCrossesMidnight(
      startHour: p.on.hour,
      startMinute: p.on.minute,
      endHour: p.off.hour,
      endMinute: p.off.minute,
    );
    return crosses ? diff + _dayMinutes : diff;
  }

  /// 기기가 스스로 끄는 켜기 단건(온열 매트 `fan2_on` + `duration_ms`)의 길이.
  /// 분무의 `duration_ms`는 몇 초짜리 분사량이라 시점으로 둔다. 1분이 안 되는
  /// 나머지는 올린다 — 내리면 아직 켜져 있는 시간을 비었다고 본다.
  static int? _timerMinutes(Schedule s) {
    if (ScheduleDevice.of(s.action)?.onAction != s.action ||
        s.action == ScheduleAction.mist) {
      return null;
    }
    final ms = s.payload?['duration_ms'];
    if (ms is! num || ms <= 0) return null;
    return (ms / Duration.millisecondsPerMinute).ceil();
  }

  /// 같은 기능이고 시간이 겹치는가. 끝과 시작이 맞닿기만 한 것은 겹침이 아니다.
  /// 시점 예약은 그 1분을 쓰는 것으로 본다 — 시점끼리는 같은 분일 때, 구간과는
  /// 구간 안(끝 제외)일 때 겹친다.
  bool overlaps(ScheduleWindow other) => overlappingDays(other).isNotEmpty;

  /// 이 구간이 시작하는 요일 중 [other]와 겹치는 것(1=월, 오름차순). 자정을 넘긴
  /// 회차도 **시작한 요일**로 센다. 겹치지 않거나 기능이 다르면 빈 목록.
  List<int> overlappingDays(ScheduleWindow other) {
    if (device != other.device) return const [];
    final length = lengthMinutes ?? 1;
    final otherLength = other.lengthMinutes ?? 1;
    // Dart의 %는 음수에도 0 이상을 준다 — 원 위의 시계 방향 거리다.
    bool hits(int a) => other.days.map(other._startOn).any((b) =>
        (b - a) % _weekMinutes < length ||
        (a - b) % _weekMinutes < otherLength);
    return [
      for (final d in days)
        if (hits(_startOn(d))) d
    ];
  }

  /// [local] 시각에 이 구간이 돌고 있는가(시작 포함, 끝 제외). 시점 예약은
  /// 이어지는 시간을 모르므로 언제나 false.
  bool contains(DateTime local) {
    final length = lengthMinutes;
    if (length == null) return false;
    return days.any((d) => _sinceStart(d, local) < length);
  }

  /// [local] 이전에 가장 최근 시작한 회차의 요일. 도는 요일이 없으면 null.
  int? lastStartDay(DateTime local) {
    int? best;
    for (final d in days) {
      if (best == null || _sinceStart(d, local) < _sinceStart(best, local)) {
        best = d;
      }
    }
    return best;
  }

  /// 시작하는 요일(1=월 … 7=일, 오름차순). '매일'은 7개 모두.
  List<int> get days => kind == ScheduleKind.daily
      ? const [1, 2, 3, 4, 5, 6, 7]
      : ({...daysOfWeek}.toList()..sort());

  int _startOn(int day) => (day - 1) * _dayMinutes + startMinute;

  /// [day]에 시작한 가장 최근 회차가 시작한 지 몇 분 됐는가.
  int _sinceStart(int day, DateTime local) =>
      ((local.weekday - 1) * _dayMinutes +
          local.hour * 60 +
          local.minute -
          _startOn(day)) %
      _weekMinutes;
}

/// 켜진 예약 중 다음 실행이 `[from, to)`인 [device]의 예약. 끄기 예약도 실행되는
/// 예약이라 포함한다. 다음 실행을 모르는(`nextRunAt` null) 예약은 뺀다.
List<Schedule> schedulesFiringWithin(
  Iterable<Schedule> list,
  ScheduleDevice device,
  DateTime from,
  DateTime to,
) =>
    [
      for (final s in list)
        if (s.enabled && ScheduleDevice.of(s.action) == device)
          if (s.nextRunAt case final at?
              when !at.isBefore(from) && at.isBefore(to))
            s,
    ];
