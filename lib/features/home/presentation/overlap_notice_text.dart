import 'package:easy_localization/easy_localization.dart';

import '../domain/overlap_notice.dart';

/// 한 줄에 이름을 쓰는 사육장 수. 나머지는 "외 n곳"이다.
const _kMaxNames = 2;

/// 겹침 창의 본문. 종류·시작·끝이 화면에서 같은 사육장은 한 줄로 묶는다.
///
/// [names]는 기기 id → 사육장 이름(홈 순서). [saving]이면 예약을 저장하는 창이다.
/// 이름에 '사육장'이 든 집이 있어 이름 뒤에는 늘 "의"만 쓴다.
String overlapNoticeText(
  List<OverlapNotice> notices, {
  required Map<String, String> names,
  required DateTime now,
  bool saving = false,
}) {
  final order = {for (final (i, id) in names.keys.indexed) id: i};
  int rank(OverlapNotice n) => order[n.deviceId] ?? order.length;
  final sorted = [...notices]..sort((a, b) {
      final byKind = a.kind.index.compareTo(b.kind.index);
      if (byKind != 0) return byKind;
      final byTime = _minuteOf(a).compareTo(_minuteOf(b));
      return byTime != 0 ? byTime : rank(a).compareTo(rank(b));
    });
  final idsByLine = <(OverlapKind, String, String), Set<String>>{};
  for (final n in sorted) {
    final key =
        (n.kind, _timeText(n.at, now, today: saving), _timeText(n.endsAt, now));
    (idsByLine[key] ??= {}).add(n.deviceId);
  }
  return [
    for (final MapEntry(key: (kind, at, end), value: ids) in idsByLine.entries)
      _line(kind, _who(ids, names), at, end, saving: saving)
  ].join('\n');
}

String _line(OverlapKind kind, String who, String at, String end,
        {required bool saving}) =>
    switch (kind) {
      OverlapKind.skipped when saving =>
        'overlap_save_skipped'.tr(args: [who, end, at]),
      OverlapKind.resumes when saving =>
        'overlap_save_resumes'.tr(args: [who, end]),
      OverlapKind.unread => 'overlap_unread'.tr(args: [who]),
      OverlapKind.takesOver when end.isEmpty =>
        'overlap_takes_over_no_end'.tr(args: [who, at]),
      OverlapKind.takesOver => 'overlap_takes_over'.tr(args: [who, at, end]),
      OverlapKind.endsBySchedule =>
        'overlap_ends_by_schedule'.tr(args: [who, end]),
      OverlapKind.inside => 'overlap_inside'.tr(args: [who, at]),
      OverlapKind.skipped => 'overlap_skipped'.tr(args: [who, at]),
      OverlapKind.offSkipped => 'overlap_off_skipped'.tr(args: [who, at]),
      OverlapKind.resumes => 'overlap_resumes'.tr(args: [who, at]),
    };

String _who(Set<String> ids, Map<String, String> names) {
  final shown = ids
      .take(_kMaxNames)
      .map((id) => 'bulk_quoted_name'
          .tr(args: [names[id] ?? 'home_value_none'.tr()]))
      .join(', ');
  final rest = ids.length - _kMaxNames;
  return rest > 0 ? 'overlap_names_more'.tr(args: [shown, '$rest']) : shown;
}

/// 줄을 세우는 시각. 화면에 보이지 않는 초는 버린다.
int _minuteOf(OverlapNotice n) =>
    ((n.at ?? n.endsAt)?.millisecondsSinceEpoch ?? 0) ~/
    Duration.millisecondsPerMinute;

/// `20:00`·`내일 08:00`·`1월 2일 08:00`. [today]면 오늘도 `오늘 20:00`이다. 지난
/// 시각은 언제 시작한 예약인지 알 만하므로 시각만 쓴다.
String _timeText(DateTime? time, DateTime now, {bool today = false}) {
  if (time == null) return '';
  final hhmm = DateFormat('HH:mm').format(time);
  final day = DateTime(time.year, time.month, time.day);
  if (day == DateTime(now.year, now.month, now.day + 1)) {
    return 'overlap_time_tomorrow'.tr(args: [hhmm]);
  }
  if (day.isAfter(now)) {
    return 'overlap_time_date'.tr(args: ['${day.month}', '${day.day}', hhmm]);
  }
  return today && day == DateTime(now.year, now.month, now.day)
      ? 'overlap_time_today'.tr(args: [hhmm])
      : hhmm;
}
