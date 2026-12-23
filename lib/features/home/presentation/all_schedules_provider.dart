import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_providers.dart';
import '../domain/schedule.dart';
import 'home_set_providers.dart';
import 'schedule_providers.dart';

/// 모든 사육장의 예약. 기기 id는 [byDevice]와 [failed] 중 한쪽에만 있다.
@immutable
class AllSchedules {
  const AllSchedules({required this.byDevice, required this.failed});

  /// 홈 순서. 예약이 없는 기기는 빈 목록이다.
  final Map<String, List<Schedule>> byDevice;

  /// 목록을 읽지 못한 기기 — "예약 없음"이 아니라 모름이다.
  final Set<String> failed;
}

/// 사육장마다 따로 읽어 모은다. 한 대가 실패해도 나머지는 보인다. 기기 목록
/// 자체를 못 읽으면 AsyncError다.
final allSchedulesProvider =
    FutureProvider.autoDispose<AllSchedules>((ref) async {
  ref.watch(currentUserProvider.select((u) => u?.id));
  final repo = ref.watch(scheduleRepositoryProvider);
  // 홈 세트는 카메라·개체가 바뀔 때도 다시 조립된다. 기기 구성이 그대로면
  // 예약을 기기 수만큼 다시 읽지 않도록 id만 이어 붙여 본다.
  final ids = await ref.watch(homeDeviceSetsProvider.selectAsync(
      (sets) => sets.map((s) => s.device?.id).nonNulls.join(',')));
  if (ids.isEmpty) return const AllSchedules(byDevice: {}, failed: {});

  final lists = await Future.wait([
    for (final id in ids.split(','))
      () async {
        try {
          return (id, await repo.list(id));
        } catch (e) {
          debugPrint('[schedules] $id 목록 조회 실패: $e');
          return (id, null);
        }
      }()
  ]);
  return AllSchedules(
    byDevice: {
      for (final (id, list) in lists)
        if (list != null) id: list
    },
    failed: {
      for (final (id, list) in lists)
        if (list == null) id
    },
  );
});
