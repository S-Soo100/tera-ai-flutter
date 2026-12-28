import 'dart:async';
import '../domain/env_daily_average.dart';
import '../data/command_history_repository.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/supabase/supabase_provider.dart';
import '../../../shared/domain/actuator_marker.dart';
import '../../../shared/domain/control_log.dart';
import '../../../shared/domain/env_chart_data.dart';
import '../../../shared/domain/env_day.dart';
import '../../../shared/domain/env_extremes.dart';
import '../../../shared/domain/week_range.dart';
import '../../my_cage/domain/telemetry_bucket.dart';
import '../../my_cage/presentation/supabase_module_providers.dart';
import 'home_control_providers.dart';

/// 온습도 상세(`/env-detail`) 프로바이더 (계획서 2026-09-02 T3).
///
/// 하루 경계는 **자정**([EnvDay], B.4 결정)이다 — 홈 24h 차트의
/// [chartWindowProvider](6시간 전진 프레임)·어젯밤 리포트(07:00 경계)와
/// 다른 개념이니 혼용하지 말 것.

final envDetailWeeklyProvider = StateProvider.autoDispose<bool>((ref) => false);
final envDetailScrubProvider =
    StateProvider.autoDispose<double?>((ref) => null);

/// 상세 화면이 보고 있는 날. 페이저가 previous/next로 교체한다.
final envDetailDayProvider =
    StateProvider.autoDispose<EnvDay>((ref) => EnvDay.of(DateTime.now()));

/// 상세 화면이 보고 있는 주 (월요일 시작).
final envDetailWeekProvider = StateProvider.autoDispose<WeekRange>(
    (ref) => WeekRange.containing(DateTime.now()));

/// 오늘이면 1분마다, 지난 날이면 날짜가 바뀔 때만 [ref]를 다시 돌린다.
/// 그래프와 제어 기록이 같은 박자로 갱신된다. 첫 `await` 앞에서 부른다.
void _watchDayRefresh(Ref ref, EnvDay day) {
  ref.watch(envDetailNowProvider.select((value) {
    // 첫 틱 전에도 같은 키를 내야 열자마자 두 번 읽지 않는다.
    final now = value.valueOrNull ?? DateTime.now();
    // 오늘이면 분마다, 아니면 날짜가 바뀔 때만 키가 바뀐다.
    return day.containsNow(now)
        ? (now.year, now.month, now.day, now.hour, now.minute)
        : (now.year, now.month, now.day, null, null);
  }));
}

/// 보고 있는 날의 5분 칸(5분 자료가 없는 구간은 30분 칸). 기기가 없으면 빈 목록.
///
/// **오늘**은 마감 전 칸까지 원본으로 채우고(`telemetryDay(withTail: true)`)
/// 1분 틱마다 다시 읽는다 — 마감 칸만 읽으면 최고·최저·그래프가 30분 넘게
/// 늦어 현재값·실시간 알림과 어긋났다(2026-11-04). 지난 날은 날짜가 바뀔
/// 때만 다시 읽는다.
final envDayBucketsProvider =
    FutureProvider.autoDispose<List<TelemetryBucket>>((ref) async {
  // watch는 await 앞에서 (home_set_providers.dart 규칙).
  final repository = ref.watch(supabaseModuleControlRepositoryProvider);
  final day = ref.watch(envDetailDayProvider);
  _watchDayRefresh(ref, day);
  final deviceId = await ref.watch(currentDeviceIdProvider.future);
  if (deviceId == null) return const [];
  // 오늘은 아직 안 지난 시간을 물어볼 이유가 없다 — 끝을 now로 자른다.
  final now = DateTime.now();
  final to = day.end.isBefore(now) ? day.end : now;
  return repository.telemetryDay(deviceId, day.start,
      to: to, withTail: day.containsNow(now));
});

/// 그래프에 직전 실측을 넣을 분무 — 자동·수동 모두, 실측이 하나라도 있는 것만.
/// 30분 평균으로 채운 옛 기록은 넣지 않는다(분무 뒤 값이 섞여 있다).
List<EnvAnchor> mistAnchors(List<ControlLogEntry> log) => [
      for (final e in log)
        if (e.kind == MarkerKind.mist &&
            e.state != ControlLogState.off &&
            (e.measuredTemperature != null || e.measuredHumidity != null))
          (
            at: e.at,
            temperature: e.measuredTemperature,
            humidity: e.measuredHumidity,
          ),
    ];

/// 보고 있는 날의 차트 데이터. x = 0(자정)~1(다음 자정) — 오늘의 미도래
/// 구간은 점이 없어 빈 영역으로 남는다(§A.5).
///
/// 분무 자리에는 제어 기록의 직전 실측을 넣는다. 기록은 **기다리지 않는다** —
/// 늦거나 실패하면 5분 평균만으로 그린다.
final envDayChartDataProvider =
    FutureProvider.autoDispose<EnvChartData>((ref) async {
  final day = ref.watch(envDetailDayProvider);
  final log = ref.watch(envDayLogViewProvider).valueOrNull ?? const [];
  final buckets = await ref.watch(envDayBucketsProvider.future);
  return EnvChartData.from(buckets,
      from: day.start, to: day.end, anchors: mistAnchors(log));
});

/// 보고 있는 날의 최고/최저. **차트와 같은 창**을 쓴다(어긋나면 요약이
/// 그래프를 설명하지 못한다 — chartExtremesProvider와 같은 교훈).
final envDayExtremesProvider =
    FutureProvider.autoDispose<EnvExtremes>((ref) async {
  return EnvExtremes.from(await ref.watch(envDayBucketsProvider.future));
});

/// 보고 있는 날의 사육장 제어 기록 (시간 오름차순).
///
/// 마커와 **같은 rows**([fetchCommandRows])에 그 날 버킷을 붙여 시점
/// 온습도·델타를 계산한다. 오늘은 1분마다 다시 읽는다.
final envDayControlLogProvider =
    FutureProvider.autoDispose<List<ControlLogEntry>>((ref) async {
  final day = ref.watch(envDetailDayProvider);
  final client = ref.watch(supabaseClientProvider);
  final repository = ref.watch(supabaseModuleControlRepositoryProvider);
  _watchDayRefresh(ref, day);
  final deviceId = await ref.watch(currentDeviceIdProvider.future);
  if (deviceId == null) return const [];
  final now = DateTime.now();
  final to = day.end.isBefore(now) ? day.end : now;
  final historyFuture = CommandHistoryRepository(client)
      .readWithContext(deviceId, from: day.start, to: to);
  final bucketsFuture = repository.telemetryHistory(
      deviceId, day.start.subtract(const Duration(minutes: 30)),
      to: to);
  final (history, buckets) = await (historyFuture, bucketsFuture).wait;
  // A very old start only needs its neighbouring buckets, not all telemetry
  // between that start and today. There are at most five short requests.
  final starts = <DateTime>{};
  for (final row in history.preceding) {
    final stamp = row['issued_at'];
    if (!isControlLogStart(row['action']) || stamp is! String) continue;
    final at = DateTime.tryParse(stamp);
    if (at != null &&
        at.isBefore(day.start.subtract(const Duration(minutes: 30)))) {
      starts.add(at);
    }
  }
  // 작동 직전의 실제 측정값. 서버가 이미 저장한 명령과 원본 보관 기간이 지난
  // 명령은 묻지 않는다.
  final rawSince = now.subtract(kRawTelemetryRetention);
  final samplesFuture = repository.telemetryBefore(deviceId, [
    for (final row in [
      ...history.preceding.where((r) => isControlLogStart(r['action'])),
      ...history.rows,
    ])
      if (!commandEnvSettled(row, kCommandEnvSnapshotSince))
        if (DateTime.tryParse('${row['issued_at']}') case final at?
            when at.isAfter(rawSince))
          at,
  ]);
  final contextFuture = Future.wait([
    for (final start in starts)
      repository.telemetryHistory(
          deviceId, start.subtract(const Duration(minutes: 30)),
          to: start.add(const Duration(minutes: 30, microseconds: 1))),
  ]);
  final (contextBuckets, samples) = await (contextFuture, samplesFuture).wait;
  return buildControlLog(
      commandRows: [...history.preceding, ...history.rows],
      buckets: [...buckets, ...contextBuckets.expand((rows) => rows)],
      samples: samples,
      snapshotSince: kCommandEnvSnapshotSince,
      visibleFrom: day.start,
      visibleTo: day.end);
});

/// 화면과 그래프가 읽는 제어 기록 — [envDayControlLogProvider]에서 **날짜나
/// 기기가 바뀌기 전의 값**을 뺀 것.
///
/// 오늘은 1분마다 다시 읽으므로 그동안, 또 한 번 실패해도 보던 기록을 유지해야
/// 한다. 하지만 Riverpod은 날짜·기기가 바뀐 재조회에도 이전 값을 붙여 준다 —
/// 그대로 쓰면 다른 날·다른 기기의 기록이 새 화면에 남는다.
final envDayLogViewProvider = NotifierProvider.autoDispose<EnvDayLogView,
    AsyncValue<List<ControlLogEntry>>>(EnvDayLogView.new);

class EnvDayLogView
    extends AutoDisposeNotifier<AsyncValue<List<ControlLogEntry>>> {
  /// 마지막으로 다 읽은 기록의 날짜와 기기.
  (EnvDay, String?)? _loaded;

  @override
  AsyncValue<List<ControlLogEntry>> build() {
    final key = (
      ref.watch(envDetailDayProvider),
      ref.watch(currentDeviceIdProvider).valueOrNull,
    );
    final log = ref.watch(envDayControlLogProvider);
    if (log.hasValue && !log.isLoading && !log.hasError) {
      _loaded = key;
      return log;
    }
    if (_loaded == key) return log;
    return log.isLoading
        ? const AsyncLoading()
        : AsyncError(log.error!, log.stackTrace!);
  }
}

/// 보고 있는 주의 요일별 온/습 min/max — 각각 **항상 7칸 고정**
/// (데이터 없는 요일은 min/max null). 기기가 없어도 7칸 빈 축을 준다.
final envWeekRowsProvider =
    FutureProvider.autoDispose<({List<DayMinMax> temp, List<DayMinMax> humid})>(
        (ref) async {
  final repository = ref.watch(supabaseModuleControlRepositoryProvider);
  final week = ref.watch(envDetailWeekProvider);
  final deviceId = await ref.watch(currentDeviceIdProvider.future);
  var buckets = const <TelemetryBucket>[];
  if (deviceId != null) {
    final now = DateTime.now();
    // 이번 주는 오늘의 마감 전 칸까지(일간과 같은 규칙, 2026-11-04).
    buckets = week.end.isBefore(now)
        ? await repository.telemetryHistory(deviceId, week.start,
            to: week.end)
        : await repository.telemetryHistoryWithTail(deviceId, week.start,
            to: now);
  }
  return (
    temp: weekTempRanges(buckets, week),
    humid: weekHumidRanges(buckets, week),
  );
});

/// 오늘 최고/최저·그래프를 다시 읽는 주기 — 마감 전 칸이 자라는 속도에 맞춘다.
const kEnvTodayRefresh = Duration(minutes: 1);

/// 홈 요약 카드의 오늘(자정~지금) 최고/최저 (§A.4 ③, B.4 결정).
///
/// 홈 24h 차트 창과 **다른 구간**이다 — 카드 문구가 "오늘"이라 자정 경계다.
/// 마감 전 칸까지 읽고 [kEnvTodayRefresh]마다 다시 읽는다(2026-11-04 — 전엔
/// 앱을 연 시점 값에 머물렀다). 사이 구간은 카드가 현재값을 더해 메운다.
final homeTodayExtremesProvider =
    FutureProvider.autoDispose<EnvExtremes>((ref) async {
  final repository = ref.watch(supabaseModuleControlRepositoryProvider);
  final day = ref.watch(_todayProvider);
  final refresh = Timer(kEnvTodayRefresh, ref.invalidateSelf);
  ref.onDispose(refresh.cancel);
  final deviceId = await ref.watch(currentDeviceIdProvider.future);
  if (deviceId == null) {
    return const EnvExtremes(
      tempMin: null,
      tempMax: null,
      humidMin: null,
      humidMax: null,
    );
  }
  final buckets = await repository.telemetryHistoryWithTail(deviceId, day.start,
      to: DateTime.now());
  return EnvExtremes.from(buckets);
});

/// "오늘"의 자정 경계 — **자정을 넘기면 스스로 무효화**한다.
///
/// 홈 [EnvSummaryCard]가 상시 watch라 autoDispose가 발동하지 않아, 타이머
/// 없이는 자정 이후에도 어제 창의 최고/최저가 남는다(리뷰 2026-09-03).
final _todayProvider = Provider.autoDispose<EnvDay>((ref) {
  final now = DateTime.now();
  final day = EnvDay.of(now);
  final timer = Timer(
    day.end.difference(now) + const Duration(seconds: 1),
    ref.invalidateSelf,
  );
  ref.onDispose(timer.cancel);
  return day;
});

/// Date changes are re-evaluated at midnight even while the detail stays open.
final envDetailNowProvider = StreamProvider.autoDispose<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream.periodic(const Duration(minutes: 1), (_) => DateTime.now());
});

typedef EnvDailyAverage = ({
  double? temperature,
  double? humidity,
  bool countUnavailable
});
final envDailyAverageProvider =
    FutureProvider.autoDispose<EnvDailyAverage>((ref) async {
  final rows = await ref.watch(envDayBucketsProvider.future);
  bool valid(double? value) => value != null && value.isFinite && value > 0;
  final missingT = rows.any((r) => valid(r.tAvg) && r.tValidCount == null);
  final missingH = rows.any((r) => valid(r.hAvg) && r.hValidCount == null);
  return (
    temperature: missingT
        ? null
        : weightedDailyMean(
            rows.map((r) => (mean: r.tAvg, validCount: r.tValidCount ?? 0))),
    humidity: missingH
        ? null
        : weightedDailyMean(
            rows.map((r) => (mean: r.hAvg, validCount: r.hValidCount ?? 0))),
    countUnavailable: missingT || missingH,
  );
});
