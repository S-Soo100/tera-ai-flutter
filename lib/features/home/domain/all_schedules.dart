import 'package:flutter/foundation.dart';

import 'schedule.dart';

/// 모든 사육장의 예약. 기기 id는 [byDevice]와 [failed] 중 한쪽에만 있다.
@immutable
class AllSchedules {
  const AllSchedules({required this.byDevice, required this.failed});

  /// 홈 순서. 예약이 없는 기기는 빈 목록이다.
  final Map<String, List<Schedule>> byDevice;

  /// 목록을 읽지 못한 기기 — "예약 없음"이 아니라 모름이다.
  final Set<String> failed;
}
