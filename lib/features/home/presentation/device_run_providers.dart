import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/supabase/supabase_provider.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../my_cage/domain/actuator_state.dart';
import '../../my_cage/domain/telemetry_reading.dart';
import '../../my_cage/presentation/supabase_module_providers.dart';
import '../domain/actuator_activity.dart';
import '../domain/running_timer.dart';
import '../domain/schedule_device.dart';

/// 이력을 읽는 기능과 명령 접두어. 분무는 순간 동작이라 도는 상태가 없고,
/// 릴레이 히터는 이 화면들의 제어 대상이 아니다.
const _kActivityWires = {
  ScheduleDevice.fan: 'fan',
  ScheduleDevice.cool: 'fan2',
  ScheduleDevice.led: 'led',
};

/// 끝나는 시각이 있거나 조회에 실패했을 때의 재조회 주기.
const _kActivityRevalidateEvery = Duration(seconds: 30);

/// 기기 1대의 기능별 최신 유효 명령(`commands` 이력).
///
/// **제어 시트가 열려 있거나 예약을 쓰는 동안만 구독한다** — 홈 카드·도크는
/// 텔레메트리만으로 그린다.
///
/// - 기능마다 따로 10건씩 읽는다. 자동 환기 명령이 하루 수십 건이라 한 쿼리로
///   합치면 LED 이력이 밀려난다.
/// - 텔레메트리의 켜짐/꺼짐이 바뀌면 다시 읽는다(예약·다른 폰·콘솔이 켠 것).
/// - 끝나는 시각이 있으면 30초마다, 끝난 1초 뒤 한 번 더 읽는다. 시간만 바뀐
///   명령은 켜짐/꺼짐이 그대로라 텔레메트리로는 모른다.
/// - 실패는 빈 값으로 삼키지 않고 AsyncError로 둔다 — "타이머 없음"과 "모름"은
///   다르다. 30초 뒤 다시 읽는다.
final deviceActivitiesProvider = FutureProvider.autoDispose
    .family<Map<ScheduleDevice, ActuatorActivity>, String>(
        (ref, deviceId) async {
  ref.watch(currentUserProvider.select((u) => u?.id));
  final client = ref.watch(supabaseClientProvider);
  ref.watch(telemetryStreamProvider(deviceId).select((t) {
    final v = t.valueOrNull;
    return (v?.fan, v?.fan2, v?.led);
  }));

  var alive = true;
  Timer? timer;
  ref.onDispose(() {
    alive = false;
    timer?.cancel();
  });
  void revalidateIn(Duration d) {
    if (alive) timer = Timer(d, ref.invalidateSelf);
  }

  Future<ActuatorActivity?> read(String wire) async {
    final on = '${wire}_on';
    final off = '${wire}_off';
    final rows = await client
        .from('commands')
        .select(kFanTimerColumns)
        .eq('device_id', deviceId)
        .inFilter('action', [on, off, '${wire}_toggle'])
        .order('issued_at', ascending: false)
        .limit(10);
    return ActuatorActivity.latestFrom(rows, clock.now(),
        onAction: on, offAction: off);
  }

  try {
    final devices = _kActivityWires.keys.toList();
    final found = await Future.wait(_kActivityWires.values.map(read));
    final activities = {
      for (final (i, device) in devices.indexed)
        if (found[i] case final activity?) device: activity,
    };

    final now = clock.now();
    Duration? nearest;
    for (final a in activities.values) {
      final left = a.endsAt?.difference(now);
      if (left == null || left <= Duration.zero) continue;
      if (nearest == null || left < nearest) nearest = left;
    }
    if (nearest != null) {
      revalidateIn(nearest < _kActivityRevalidateEvery
          ? nearest + const Duration(seconds: 1)
          : _kActivityRevalidateEvery);
    }
    return activities;
  } catch (_) {
    revalidateIn(_kActivityRevalidateEvery);
    rethrow;
  }
});

typedef RunKey = ({String deviceId, ScheduleDevice device});

ActuatorState? _stateOf(TelemetryReading? t, ScheduleDevice device) =>
    switch (device) {
      ScheduleDevice.fan => t?.fan,
      ScheduleDevice.cool => t?.fan2,
      ScheduleDevice.led => t?.led,
      ScheduleDevice.mist => t?.relay,
      ScheduleDevice.heater => t?.heaterState,
    };

/// 기기 하나·기능 하나의 실행 상태. 3초마다 오는 텔레메트리에서 이 기능의
/// 상태만 골라 보므로 값이 그대로면 다시 그리지 않는다.
final deviceRunStateProvider =
    Provider.autoDispose.family<DeviceRunState, RunKey>((ref, key) {
  final linked = ref.watch(moduleOnlineProvider(key.deviceId));
  final state = ref.watch(telemetryStreamProvider(key.deviceId)
      .select((t) => _stateOf(t.valueOrNull, key.device)));
  // isReloading = 켜짐/꺼짐이 바뀌어 다시 읽는 중. 이때의 이전 값은 바뀌기 전
  // 이력이라 안다고 하지 않는다. 30초 재조회(isRefreshing)는 이전 값을 믿는다
  // — 안 그러면 30초마다 잠금이 깜빡인다.
  final (activity, loaded) = ref.watch(deviceActivitiesProvider(key.deviceId)
      .select((a) => (
            a.valueOrNull?[key.device],
            a.hasValue && !a.hasError && !a.isReloading,
          )));
  // 켜져 있는데 최신 이력이 끄기이거나 없으면 이력이 현실과 어긋난 것이다.
  final mismatched =
      state == ActuatorState.on && !(activity?.turnedOn ?? false);
  return DeviceRunState(
    linked: linked,
    state: state,
    activity: activity,
    activityKnown: loaded && !mismatched,
  );
});
