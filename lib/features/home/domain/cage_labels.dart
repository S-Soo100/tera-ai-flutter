import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import 'schedule.dart';

/// 여러 사육장 이름을 늘어놓을 때 한 이름의 최대 글자 수(띄어쓰기는 세지 않음).
const int kShortCageNameLength = 6;

/// 6글자를 넘는 이름을 "레오파드 사육 ···"처럼 줄인다. 띄어쓰기는 세지 않고
/// 그대로 보인다. 글자 수는 문자소 기준(이모지 1개 = 1자).
String shortCageName(String name) {
  final trimmed = name.trim();
  final shown = StringBuffer();
  var count = 0;
  for (final char in trimmed.characters) {
    if (char.trim().isNotEmpty && ++count > kShortCageNameLength) {
      return '${shown.toString().trimRight()} ···';
    }
    shown.write(char);
  }
  return trimmed;
}

/// 예약·일괄 제어 대상의 이름 목록.
String targetNames(Iterable<String> names) =>
    names.map(shortCageName).join(', ');

/// 새 예약 화면의 요일 표기 — `매일`·`평일`·`화 수 목`.
///
/// 지금 화면의 `scheduleRepeatLabel`은 `평일`을 쓰지 않는다. 출시 스위치가 꺼진
/// 앱이 달라지지 않도록 그쪽은 그대로 두고 따로 만든다.
String repeatLabel(ScheduleKind kind, List<int> days) {
  final sorted = {...days}.toList()..sort();
  if (kind == ScheduleKind.daily || sorted.length == 7) {
    return 'routine_daily'.tr();
  }
  if (sorted.join() == '12345') return 'routine_weekdays'.tr();
  return sorted.map((d) => 'routine_day_$d'.tr()).join(' ');
}
