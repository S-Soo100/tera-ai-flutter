import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/supabase_provider.dart';
import '../../my_cage/domain/actuator_state.dart';
import '../../my_cage/domain/device.dart';
import '../../my_cage/domain/species_comfort.dart';
import '../../my_cage/domain/telemetry_bucket.dart';
import '../../my_cage/presentation/supabase_module_providers.dart';
import '../../wiki/data/care_info_repository.dart';
import '../../../shared/domain/actuator_marker.dart';
import '../../../shared/domain/chart_window.dart';
import '../../../shared/domain/env_chart_data.dart';
import '../../../shared/domain/env_extremes.dart';
import '../../../core/config/feature_flags.dart';
import 'device_run_providers.dart';
import 'home_card_providers.dart';
import 'home_set_providers.dart';
import '../data/command_history_repository.dart';
import '../domain/actuator_activity.dart';
import '../domain/bulk_targets.dart';
import '../domain/schedule_device.dart';

/// 현재 세트 제어기 id. 없으면 null(캠 단품 등).
final currentDeviceIdProvider =
    FutureProvider.autoDispose<String?>((ref) async {
  final set = await ref.watch(currentSetProvider.future);
  return set?.device?.id;
});

/// 현재 세트 사육장 **종**에서 도출한 안심존. 종 미설정·미지원 종이면 null.
///
/// 사육장 탭의 [currentSpeciesComfortProvider]와 같은 규칙(care_info 실값만,
/// **임의 수치 없음**)이지만 기준이 다르다 — 저쪽은 사육장 탭의 선택 기기,
/// 여기는 홈이 보고 있는 세트다. 세트가 여럿이면 두 값이 다른 종일 수 있다.
///
/// 홈 "오늘 밤" 카드의 안정/주의 배지, 통계 주간 FIDS 표의 STATUS가 쓴다.
/// null이면 배지를 **생략**한다 — 모르는 것을 안정이라 말하지 않는다.
final currentSetComfortProvider =
    FutureProvider.autoDispose<SpeciesComfort?>((ref) async {
  // watch는 await 앞에서(이 파일 규칙).
  final careRepo = ref.watch(careInfoRepositoryProvider);
  final set = await ref.watch(currentSetProvider.future);
  final sid = speciesIdFromText(set?.enclosure.species);
  if (sid == null) return null;
  final care = await careRepo.getCareInfo(sid);
  return SpeciesComfort(
    speciesId: sid,
    speciesNameKo: care.speciesNameKo,
    tempMin: care.coolZone.min.toDouble(),
    tempMax: care.hotZone.max.toDouble(),
    humidMin: care.humidityMin.toDouble(),
    humidMax: care.humidityMax.toDouble(),
  );
});

/// 온습도 차트의 표시 창([ChartWindow]).
///
/// **홈과 통계가 같은 창을 쓴다.** 홈 차트를 눌러 통계로 넘어갔을 때 다른
/// 구간이 나오면 "방금 본 그래프"가 아니게 된다.
///
/// 화면이 살아 있는 동안 고정이다 — 1초마다 다시 잡으면 눈금과 회색 밴드가
/// 미세하게 떨려서 읽을 수 없다. 6시간마다 전진하는 프레임이라 화면을 다시
/// 열면 알아서 최신으로 잡힌다.
final chartWindowProvider =
    Provider.autoDispose<ChartWindow>((ref) => ChartWindow.of(DateTime.now()));

/// [window] 구간의 30분 버킷을 조회한다. **일간·주간이 같은 조회를 쓴다** —
/// 쿼리를 두 벌로 복사하면 한쪽만 고쳐진 채로 남는다(마커 조회부와 같은 이유).
///
/// 조회 끝은 창이 스스로 안다([ChartWindow.queryEnd]) — 과거 완결 창은
/// `end`, 진행 중 창은 `now`. 호출자가 고르게 두면 한쪽만 고쳐진 채 남는다.
Future<List<TelemetryBucket>> fetchChartBuckets(
  Ref ref,
  ChartWindow window,
) async {
  // watch는 반드시 await **앞에서** 한다(home_set_providers.dart 규칙) —
  // await 뒤의 watch는 dispose 후 continuation이 죽은 element에 걸린다.
  final repository = ref.watch(supabaseModuleControlRepositoryProvider);
  final deviceId = await ref.watch(currentDeviceIdProvider.future);
  if (deviceId == null) return const [];
  return repository.telemetryHistory(deviceId, window.start,
      to: window.queryEnd);
}

/// 차트 창에 해당하는 온습도 버킷.
///
/// 당일 창([todayBucketsProvider])과 **다른 구간**이니 혼용하지 말 것.
final chartBucketsProvider =
    FutureProvider.autoDispose<List<TelemetryBucket>>((ref) {
  final w = ref.watch(chartWindowProvider);
  return fetchChartBuckets(ref, w);
});

/// 차트에 바로 그릴 수 있게 정리된 데이터.
///
/// x 정규화 기준은 **창 끝([ChartWindow.end], 미래)**이다. 지금까지로 잡으면
/// 선이 오른쪽 벽에 붙어 미도래 밴드가 들어갈 자리가 없어진다.
final envChartDataProvider =
    FutureProvider.autoDispose<EnvChartData>((ref) async {
  // watch를 await 앞으로 — fetchChartBuckets와 같은 이유.
  final w = ref.watch(chartWindowProvider);
  final buckets = await ref.watch(chartBucketsProvider.future);
  return EnvChartData.from(buckets, from: w.start, to: w.end);
});

/// 차트가 보여주는 구간의 최고/최저.
///
/// **차트와 같은 창을 쓴다.** 요약의 숫자는 바로 아래 그래프를 설명하는 값이라,
/// 다른 창을 쓰면 서로 어긋난다 — 당일(07:00~) 창을 쓰던 동안, 그래프에는
/// 27~32℃ 곡선이 그려져 있는데 최고/최저는 `--`로 뜨는 화면이 실기기에서 나왔다.
final chartExtremesProvider =
    FutureProvider.autoDispose<EnvExtremes>((ref) async {
  return EnvExtremes.from(await ref.watch(chartBucketsProvider.future));
});

/// `commands`에서 [from]~[to] 구간의 원시 행을 읽는다.
///
/// 마커([fetchActuatorMarkers])와 제어 기록(buildControlLog)이 **같은 rows**를
/// 쓰므로 조회부를 한 벌로 둔다 — 쿼리를 두 벌로 복사하면 한쪽만 고쳐진 채로
/// 남는다.
///
/// Composite keyset pagination reads the whole requested interval. Failures
/// propagate; an unavailable page is never a successful empty/partial history.
Future<List<CommandHistoryRow>> fetchCommandRows(
  SupabaseClient client,
  String deviceId, {
  required DateTime from,
  required DateTime to,
}) =>
    CommandHistoryRepository(client).readPeriod(deviceId, from: from, to: to);

/// `commands`에서 [from]~[to] 구간의 기기 동작 마커를 읽는다.
///
/// 홈 미니 차트와 온습도 상세가 **서로 다른 구간**을 쓰므로 함수로 빼 둔다.
/// 조회는 [fetchCommandRows] 한 벌을 지난다.
Future<List<ActuatorMarker>> fetchActuatorMarkers(
  SupabaseClient client,
  String deviceId, {
  required DateTime from,
  required DateTime to,
}) async {
  final rows = await fetchCommandRows(client, deviceId, from: from, to: to);
  return ActuatorMarker.fromCommands(rows);
}

/// 차트 창의 기기 동작 마커.
final actuatorMarkersProvider =
    FutureProvider.autoDispose<List<ActuatorMarker>>((ref) async {
  // watch를 await 앞으로 — fetchChartBuckets와 같은 이유.
  final w = ref.watch(chartWindowProvider);
  final client = ref.watch(supabaseClientProvider);
  final deviceId = await ref.watch(currentDeviceIdProvider.future);
  if (deviceId == null) return const [];
  return fetchActuatorMarkers(client, deviceId, from: w.start, to: w.now);
});


/// 기기 목록에서 [deviceId] 한 대. 목록을 아직 모르거나 없으면 null.
Device? _deviceById(Ref ref, String deviceId) {
  final devices = ref.watch(deviceListProvider).valueOrNull ?? const [];
  for (final d in devices) {
    if (d.id == deviceId) return d;
  }
  return null;
}

/// [deviceId]의 히터(fan2) 칸을 쓸 수 있는가 — 기능 플래그 + 허브 기기.
/// nano(+카메라) 기기는 히터가 없어 비활성화한다(2026-11-30 사용자 결정,
/// 관훈님 회신). 기기 목록을 아직 모르면 비활성으로 본다.
final heaterAvailableForProvider =
    Provider.autoDispose.family<bool, String>((ref, deviceId) {
  if (!ref.watch(coolFanEnabledProvider)) return false;
  return _deviceById(ref, deviceId)?.isHub ?? false;
});

/// [deviceId]의 히터(fan2) 타이머 상한 ms([Device.fan2TimerMaxMs]). null =
/// 옛 허브(또는 기기 목록 미확인) → 히터 선택지 1·2시간
/// ([FanTimerDuration.heaterChoices]). 기기 목록이 다시 오면(capabilities를
/// 서버가 덮어쓴 뒤) 따라 바뀐다.
final fan2TimerMaxMsForProvider = Provider.autoDispose.family<int?, String>(
    (ref, deviceId) => _deviceById(ref, deviceId)?.fan2TimerMaxMs);

/// [deviceId]의 LED 자동 끄기 상한 ms([Device.ledTimerMaxMs]). null = 시간을
/// 지원하지 않거나 기기 목록 미확인 → LED 시간 줄을 그리지 않는다.
final ledTimerMaxMsForProvider = Provider.autoDispose.family<int?, String>(
    (ref, deviceId) => _deviceById(ref, deviceId)?.ledTimerMaxMs);

/// 현재 사육장의 [heaterAvailableForProvider].
final heaterAvailableProvider = Provider<bool>((ref) {
  final id = ref.watch(currentDeviceIdProvider).valueOrNull;
  return id != null && ref.watch(heaterAvailableForProvider(id));
});

/// 현재 사육장의 [fan2TimerMaxMsForProvider].
final fan2TimerMaxMsProvider = Provider<int?>((ref) {
  final id = ref.watch(currentDeviceIdProvider).valueOrNull;
  return id == null ? null : ref.watch(fan2TimerMaxMsForProvider(id));
});

/// [deviceId]의 온열 매트를 **일괄로** 다룰 수 있는가 — 시간 상한을 보고한 허브만.
/// 이전 허브는 고를 수 있는 시간이 달라 개별 시트에서 제어한다.
///
/// 일괄 제어 바의 분모·일괄 시트·일괄 예약의 '전체'가 모두 이 정의를 쓴다.
final bulkMatCapableProvider = Provider.autoDispose.family<bool, String>(
    (ref, deviceId) =>
        ref.watch(heaterAvailableForProvider(deviceId)) &&
        ref.watch(fan2TimerMaxMsForProvider(deviceId)) != null);

/// 일괄 시트의 실행 기기 — 이 기능이 있는 사육장 전부, 카드 홈 순서.
///
/// 명령 이력을 읽으므로 **일괄 시트가 열려 있는 동안만** 구독한다. 대상마다
/// 연결·텔레메트리를 함께 붙들고 있어 `BulkControl`이 그 값을 읽을 수 있다.
final bulkTargetsProvider = Provider.autoDispose
    .family<List<BulkTarget>, ScheduleDevice>((ref, device) {
  // 릴레이 히터는 새 화면에 없다(R25).
  if (device == ScheduleDevice.heater) return const [];
  final sets = ref.watch(orderedHomeSetsProvider);
  final now = clock.now();
  DateTime? nextEnd;
  final targets = <BulkTarget>[];
  for (final set in sets) {
    final id = set.device?.id;
    if (id == null) continue;
    if (device == ScheduleDevice.cool &&
        !ref.watch(bulkMatCapableProvider(id))) {
      continue;
    }
    final target = device == ScheduleDevice.mist
        ? _mistTarget(ref, id, set.homeLabel)
        : _powerTarget(ref, id, set.homeLabel, device, now);
    if (target == null) continue;
    targets.add(target);
    final end = target.endsAt;
    if (end != null &&
        end.isAfter(now) &&
        (nextEnd == null || end.isBefore(nextEnd))) {
      nextEnd = end;
    }
  }
  // 끝 시각이 지나는 것은 새 보고가 아니라 아무도 알려 주지 않는다. 그대로 두면
  // 끝난 실행과 예약이 계속 도는 것으로 남는다.
  if (nextEnd != null) {
    final timer = Timer(nextEnd.difference(now) + const Duration(seconds: 1),
        ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  return targets;
});

/// 지금 제어할 수 없는 연결이면 그 묶음, 연결돼 있으면 null.
TargetGroup? _unlinkedGroup(Ref ref, String deviceId, {required bool linked}) {
  final link = ref.watch(moduleLinkProvider(deviceId));
  if (linked) return null;
  return link == ModuleLink.unknown
      ? TargetGroup.checking
      : TargetGroup.offline;
}

/// 환기팬·온열 매트·LED. 그 기능이 없는 기기면 null.
BulkTarget? _powerTarget(Ref ref, String id, String name,
    ScheduleDevice device, DateTime now) {
  final run =
      ref.watch(deviceRunStateProvider((deviceId: id, device: device)));
  // 온열 매트가 있는지는 허브 보고로 이미 걸렀다. 여기서 미보고는 '모름'이다.
  if (run.state == ActuatorState.unavailable && device != ScheduleDevice.cool) {
    return null;
  }
  final activity = run.activity;
  final started = run.isOn && activity != null && activity.turnedOn;
  // 이력을 모르면 끝 시각과 '자동'은 말하지 않는다. 실행 id는 마지막으로 안
  // 것을 지킨다 — 재조회가 한 번 실패했다고 실행이 풀리면, 끄려고 누른 스위치가
  // '모두 켜기'가 된다.
  final known = started && run.activityKnown;
  return BulkTarget(
    deviceId: id,
    name: name,
    group: _unlinkedGroup(ref, id, linked: run.linked) ??
        switch (run.state) {
          ActuatorState.off => TargetGroup.off,
          ActuatorState.on => run.isScheduleRunning(now)
              ? TargetGroup.scheduled
              : TargetGroup.on,
          _ => TargetGroup.checking,
        },
    endsAt: known ? activity.endsAt : null,
    runId: run.bulkRunId(now),
    startedAt: started ? activity.issuedAt : null,
    auto: known && activity.origin == ActivityOrigin.auto,
  );
}

/// 분무는 순간 동작이라 켜짐·예약 작동 중이 없고, 명령 이력도 읽지 않는다.
BulkTarget? _mistTarget(Ref ref, String id, String name) {
  final state = ref.watch(
      telemetryStreamProvider(id).select((t) => t.valueOrNull?.relay));
  if (state == ActuatorState.unavailable) return null;
  final linked = ref.watch(moduleOnlineProvider(id));
  return BulkTarget(
    deviceId: id,
    name: name,
    group: _unlinkedGroup(ref, id, linked: linked) ??
        (state == null ? TargetGroup.checking : TargetGroup.off),
  );
}
