import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/feature_flags.dart';
import '../../auth/presentation/auth_providers.dart';
import '../domain/all_schedules.dart';
import '../domain/schedule.dart';
import 'home_set_providers.dart';
import 'schedule_providers.dart';

export '../domain/all_schedules.dart';

/// 사육장마다 따로 읽어 모은다. 한 대가 실패해도 나머지는 보인다. 기기 목록
/// 자체를 못 읽으면 AsyncError다.
///
/// 통합제어가 켜진 앱은 읽을 때마다 예약 시각 폰 알림을 이 목록에 맞춘다 —
/// 예약을 쓰는 모든 경로가 이 목록을 다시 읽으므로 맞추는 곳은 여기 하나다.
final allSchedulesProvider =
    FutureProvider.autoDispose<AllSchedules>((ref) async {
  ref.watch(currentUserProvider.select((u) => u?.id));
  final repo = ref.watch(scheduleRepositoryProvider);
  final notifications = ref.watch(integratedControlProvider)
      ? ref.watch(scheduleNotificationSyncProvider)
      : null;
  // 늦게 끝난 옛 조회가 새 목록으로 맞춘 알림을 되돌리지 않게 한다.
  var current = true;
  ref.onDispose(() => current = false);
  AllSchedules sync(AllSchedules all) {
    if (current) unawaited(notifications?.syncAll(all));
    return all;
  }

  // 홈 세트는 카메라·개체가 바뀔 때도 다시 조립된다. 기기 구성이 그대로면
  // 예약을 기기 수만큼 다시 읽지 않도록 id만 이어 붙여 본다.
  final ids = await ref.watch(homeDeviceSetsProvider
      .selectAsync((sets) => sets.map((s) => s.device?.id).nonNulls.join(',')));
  if (ids.isEmpty) {
    return sync(const AllSchedules(byDevice: {}, failed: {}));
  }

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
  return sync(AllSchedules(
    byDevice: {
      for (final (id, list) in lists)
        if (list != null) id: list
    },
    failed: {
      for (final (id, list) in lists)
        if (list == null) id
    },
  ));
});

/// 아무도 구독하지 않아도 끝까지 읽는다. [refresh]면 서버에서 다시 읽는다. 못
/// 읽으면 null — 쓰기 뒤에 부르는 곳이 읽기 실패를 쓰기 실패로 알리지 않게
/// 던지지 않는다.
Future<AllSchedules?> loadAllSchedules(ProviderContainer container,
    {bool refresh = false}) async {
  ProviderSubscription<AsyncValue<AllSchedules>>? hold;
  try {
    hold = container.listen(allSchedulesProvider, (_, __) {});
    if (refresh) container.invalidate(allSchedulesProvider);
    return await container.read(allSchedulesProvider.future);
  } catch (e) {
    debugPrint('[schedules] 전체 목록 조회 실패: $e');
    return null;
  } finally {
    hold?.close();
  }
}

/// [ids]의 예약만 지금 서버에서 읽는다. 실패하거나 [timeout]을 넘긴 기기는 null이다.
///
/// [allSchedulesProvider]의 목록은 이미 실행된 예약을 실행 전으로 보이게 하고,
/// 다시 읽으면 묻지도 않은 기기 한 대가 느려도 전체가 늦는다.
Future<Map<String, List<Schedule>?>> readSchedulesOf(
    WidgetRef ref, Iterable<String> ids,
    {required Duration timeout}) async {
  final repo = ref.read(scheduleRepositoryProvider);
  final lists = await Future.wait([
    for (final id in ids)
      () async {
        try {
          return (id, await repo.list(id).timeout(timeout));
        } catch (e) {
          debugPrint('[schedules] $id 목록 조회 실패: $e');
          return (id, null);
        }
      }()
  ]);
  return {for (final (id, list) in lists) id: list};
}
