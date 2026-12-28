import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';

import '../../../core/theme/glass_palette.dart';
import '../../../core/theme/viva_colors.dart';
import '../../../core/theme/viva_line.dart';
import '../../../shared/domain/env_chart_data.dart';
import '../../../shared/domain/env_day.dart';
import '../../../shared/domain/env_extremes.dart';
import '../../../shared/domain/num_format.dart';
import '../../../shared/domain/week_range.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../../home/domain/env_daily_average.dart';
import '../../home/presentation/widgets/control_log_list.dart';
import '../../home/presentation/widgets/env_day_chart.dart';
import '../../home/presentation/widgets/env_range_bar.dart';
import '../../home/presentation/widgets/week_range_chart.dart';
import '../../my_cage/domain/telemetry_bucket.dart';
import '../domain/demo_fixture.dart';
import 'demo_home_tab.dart';

/// 둘러보기 온습도 상세(`/demo/env`) — 실제 온습도 상세(Figma §A.5·§A.6)
/// 모양을 데모 기록으로 그린다. 실제 화면은 provider·Repository를 읽어 데모에서
/// 쓸 수 없어 화면 틀만 복제하고, 그래프·범위 바·주 차트·제어 기록은 실제
/// 위젯([EnvDayChart]·[EnvRangeBar]·[WeekRangeChart]·[ControlLogList])을 쓴다.
///
/// - 하루 경계는 실제 화면과 같은 자정([EnvDay]), 주는 월요일 시작([WeekRange]).
/// - 날짜·주는 기록이 있는 날짜 범위(번들 fixture 전체, 현재 30일) 안에서만
///   오간다 — 첫날은 fixture 첫 칸에서 계산한다. 오늘은 [demoClockProvider]의
///   지금에서 자른다(그래프·최고최저·제어 기록).
/// - 오늘 값은 기록의 지금 칸, 지난 날은 지표별 유효 개수 가중 일평균(실제와
///   같은 [weightedDailyMean]). 개수가 없으면 평균을 만들지 않는다.
/// - 적정 구간(목표 온습도)은 데모 사육장 설정이 없어 그리지 않는다 — 임의
///   기본값을 채우지 않는다.
class DemoEnvDetailScreen extends ConsumerStatefulWidget {
  const DemoEnvDetailScreen({super.key});

  /// 데모 하위 경로 — `buildDemoRoute()`의 `env`.
  static const path = '/demo/env';

  static const closeKey = Key('demo_env_close');
  static const segmentDailyKey = Key('demo_env_segment_daily');
  static const segmentWeeklyKey = Key('demo_env_segment_weekly');
  static const dayPrevKey = Key('demo_env_day_prev');
  static const dayNextKey = Key('demo_env_day_next');
  static const weekPrevKey = Key('demo_env_week_prev');
  static const weekNextKey = Key('demo_env_week_next');

  @override
  ConsumerState<DemoEnvDetailScreen> createState() =>
      _DemoEnvDetailScreenState();
}

class _DemoEnvDetailScreenState extends ConsumerState<DemoEnvDetailScreen> {
  // 이 화면 안에서만 쓰는 UI 상태(보는 날·주, 세그먼트, 스크러버) — setState.
  late EnvDay _day;
  late WeekRange _week;
  bool _weekly = false;
  double? _scrubX;
  final _scrubAnchor = LayerLink();

  @override
  void initState() {
    super.initState();
    final now = ref.read(demoClockProvider)();
    _day = EnvDay.of(now);
    _week = WeekRange.containing(now);
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final now = ref.watch(demoClockProvider)();
    final cage = watchDemoCage(ref, now);
    return Scaffold(
      backgroundColor: glass.wallpaper,
      body: Column(
        children: [
          _topBar(glass),
          const SizedBox(height: 18),
          _segment(glass),
          const SizedBox(height: 16),
          Expanded(
            child: cage.when(
              loading: () => ListView(children: [
                _skeleton(glass, height: EnvDayChart.totalHeight),
              ]),
              error: (_, __) => ListView(children: [
                _noData(glass, height: EnvDayChart.totalHeight),
              ]),
              data: (fixture) => _weekly
                  ? _weeklyBody(glass, fixture, now)
                  : _dailyBody(glass, fixture, now),
            ),
          ),
        ],
      ),
    );
  }

  /// 기록의 첫날(자정). 기록이 비면 오늘.
  EnvDay _firstDay(DemoCageFixture fixture, DateTime now) {
    final buckets = fixture.buckets;
    return EnvDay.of(buckets.isEmpty ? now : buckets.first.bucket.toLocal());
  }

  // ── 상단바 (실제 화면과 같은 틀 — 설정 아이콘은 대상 기기가 없어 없다) ──

  Widget _topBar(GlassPalette glass) {
    return Container(
      decoration: BoxDecoration(color: glass.appBar),
      foregroundDecoration: BoxDecoration(
        border: Border(
            bottom: BorderSide(color: glass.border, width: kVivaHairline)),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 44,
          width: double.infinity,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(
                'env_detail_title'.tr(),
                style: TextStyle(
                  fontFamily: 'Pretendard',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 16 * -0.02,
                  height: 1.193359375,
                  color: glass.textPrimary,
                ),
              ),
              Positioned(
                left: 12,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    key: DemoEnvDetailScreen.closeKey,
                    onPressed: () => context.pop(),
                    padding: EdgeInsets.zero,
                    iconSize: 24,
                    icon: FigmaIcon.tinted(FigmaIcons.close,
                        color: glass.textSecondary, size: 24),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── 세그먼트 [일간|주간] ──

  Widget _segment(GlassPalette glass) {
    Widget half({
      required Key key,
      required String label,
      required bool selected,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            height: 28,
            alignment: Alignment.center,
            decoration: selected
                ? BoxDecoration(
                    color: glass.surfaceHeader,
                    borderRadius: BorderRadius.circular(14),
                  )
                : null,
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 14,
                height: 16.70703125 / 14,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                letterSpacing: 14 * -0.02,
                color: selected ? glass.textSecondary : glass.bodySecondary,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Container(
        height: 32,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: glass.outline,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            half(
              key: DemoEnvDetailScreen.segmentDailyKey,
              label: 'env_detail_daily'.tr(),
              selected: !_weekly,
              onTap: () => setState(() => _weekly = false),
            ),
            const SizedBox(width: 4), // Figma 1610:5526 두 칸 사이
            half(
              key: DemoEnvDetailScreen.segmentWeeklyKey,
              label: 'env_detail_weekly'.tr(),
              selected: _weekly,
              onTap: () => setState(() => _weekly = true),
            ),
          ],
        ),
      ),
    );
  }

  // ── 일간 ──

  Widget _dailyBody(GlassPalette glass, DemoCageFixture fixture, DateTime now) {
    final day = _day;
    final today = day.containsNow(now);
    final buckets = fixture.bucketsOn(day.date, now);
    final log = fixture.logOn(day.date, now);
    final chart = EnvChartData.from(buckets, from: day.start, to: day.end);
    final average = today ? null : _dailyAverage(buckets);

    return ListView(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      children: [
        _dayPager(glass, fixture, now),
        const SizedBox(height: 16),
        CompositedTransformTarget(
          link: _scrubAnchor,
          child: Semantics(
            label: (today ? 'env_value_realtime' : 'env_value_daily_mean').tr(),
            child: _valueBar(fixture, buckets, now, today, average),
          ),
        ),
        if (average != null && average.countUnavailable)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Text('env_average_unavailable'.tr(),
                style: TextStyle(fontSize: 12, color: glass.textTertiary)),
          ),
        const SizedBox(height: 21),
        if (!chart.hasData)
          _noData(glass, height: EnvDayChart.totalHeight)
        else
          EnvDayChart(
            data: chart,
            log: log,
            scrubX: _scrubX,
            onScrubChanged: (x) => setState(() => _scrubX = x),
            initialFraction: _nowFraction(day, now),
            scrubAnchor: _scrubAnchor,
          ),
        const SizedBox(height: 26),
        ControlLogList(entries: log),
      ],
    );
  }

  /// 실제 화면 `envDailyAverageProvider`와 같은 규칙 — 지표별 유효 개수 가중
  /// 평균. 값은 있는데 개수가 없는 칸이 있으면 평균을 만들지 않는다(`--`).
  static ({double? temperature, double? humidity, bool countUnavailable})
      _dailyAverage(List<TelemetryBucket> rows) {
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
  }

  /// 맨 위 범위 바 두 줄. 오늘은 기록의 지금 칸 값, 지난 날은 일평균. 양옆은
  /// 그날(오늘은 지금까지) 최저·최고. 적정 구간은 없다(클래스 doc).
  Widget _valueBar(
    DemoCageFixture fixture,
    List<TelemetryBucket> buckets,
    DateTime now,
    bool today,
    ({double? temperature, double? humidity, bool countUnavailable})? average,
  ) {
    double? temp;
    double? humid;
    if (today) {
      final current = fixture.currentBucket(now);
      temp = current?.tAvg;
      humid = current?.hAvg;
    } else {
      temp = average?.temperature;
      humid = average?.humidity;
    }
    if (temp != null && (!temp.isFinite || temp <= 0)) temp = null;
    if (humid != null && (!humid.isFinite || humid <= 0)) humid = null;
    var ex = EnvExtremes.from(buckets);
    // 실제 화면처럼 오늘은 지금 값을 최고·최저에 더한다.
    if (today) ex = ex.including(temperature: temp, humidity: humid);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EnvRangeBar(
            kind: EnvBarKind.temp,
            value: temp,
            low: ex.tempMin,
            high: ex.tempMax,
            range: null,
          ),
          const SizedBox(height: 12),
          EnvRangeBar(
            kind: EnvBarKind.humid,
            value: humid,
            low: ex.humidMin,
            high: ex.humidMax,
            range: null,
          ),
        ],
      ),
    );
  }

  /// 오늘이면 지금 시각의 하루 내 비율(초기 스크롤용), 지난 날은 0.
  static double _nowFraction(EnvDay day, DateTime now) {
    if (!day.containsNow(now)) return 0;
    final span = day.end.difference(day.start).inMicroseconds;
    if (span <= 0) return 0;
    return now.difference(day.start).inMicroseconds / span;
  }

  Widget _dayPager(GlassPalette glass, DemoCageFixture fixture, DateTime now) {
    final day = _day;
    final canPrev = day.date.isAfter(_firstDay(fixture, now).date);
    final canNext = !day.end.isAfter(now); // 오늘이면 내일은 없다.
    return _pager(
      glass,
      label: '${day.date.year}. ${day.date.month}. ${day.date.day}',
      prevKey: DemoEnvDetailScreen.dayPrevKey,
      nextKey: DemoEnvDetailScreen.dayNextKey,
      onPrev: canPrev
          ? () => setState(() {
                _day = day.previous;
                _scrubX = null; // 날짜가 바뀌면 스크러버 해제(§A.5).
              })
          : null,
      onNext: canNext
          ? () => setState(() {
                _day = day.next;
                _scrubX = null;
              })
          : null,
    );
  }

  // ── 주간 ──

  Widget _weeklyBody(
      GlassPalette glass, DemoCageFixture fixture, DateTime now) {
    final week = _week;
    // 이번 주는 지금까지만(아직 오지 않은 칸은 없는 기록이다).
    final buckets = [
      for (final b in fixture.buckets)
        if (!b.bucket.isAfter(now)) b,
    ];
    final temp = weekTempRanges(buckets, week);
    final humid = weekHumidRanges(buckets, week);
    final first = _firstDay(fixture, now);
    final canPrev = week.start.isAfter(first.date);
    final canNext = !now.isBefore(week.end); // 이번 주면 다음 주는 없다.
    final last = week.days.last;

    return ListView(
      padding:
          EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        _pager(
          glass,
          label: '${week.monday.year}. ${week.monday.month}. ${week.monday.day}'
              ' - ${last.month}. ${last.day}',
          prevKey: DemoEnvDetailScreen.weekPrevKey,
          nextKey: DemoEnvDetailScreen.weekNextKey,
          onPrev: canPrev ? () => setState(() => _week = week.previous) : null,
          onNext: canNext ? () => setState(() => _week = week.next) : null,
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: WeekRangeChart(
            rows: temp,
            accent: glass.tempAccent,
            valueColor: VivaColors.mainDark,
            iconAsset: 'redesign_v2/env_temperature',
            headerFormat: (v) =>
                'env_detail_temp_value'.tr(args: [formatCompact(v)]),
            axisFormat: (v, d) =>
                'stats_axis_temp'.tr(namedArgs: {'v': v.toStringAsFixed(d)}),
          ),
        ),
        const SizedBox(height: 40),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: WeekRangeChart(
            rows: humid,
            accent: glass.humidAccent,
            valueColor: VivaColors.subDark,
            ceiling: 100,
            iconAsset: 'redesign_v2/env_humidity',
            headerFormat: (v) =>
                'env_detail_humid_value'.tr(args: [formatCompact(v)]),
            axisFormat: (v, d) =>
                'stats_axis_humid'.tr(namedArgs: {'v': v.toStringAsFixed(d)}),
          ),
        ),
      ],
    );
  }

  // ── 공용 ──

  /// 날짜·주 페이저. 못 가는 쪽 버튼은 숨기되 자리는 남긴다(실제 화면과 같이
  /// 날짜가 가운데에 머문다).
  Widget _pager(
    GlassPalette glass, {
    required String label,
    required Key prevKey,
    required Key nextKey,
    required VoidCallback? onPrev,
    required VoidCallback? onNext,
  }) {
    Widget button(Key key, String icon, VoidCallback? onTap) => Visibility(
          visible: onTap != null,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: IconButton(
            key: key,
            onPressed: onTap,
            iconSize: 24,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            icon: FigmaIcon.tinted(icon, color: glass.textSecondary, size: 24),
          ),
        );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            button(prevKey, FigmaIcons.arrowPrevious, onPrev),
            Expanded(
              child: Center(
                child: Text(
                  // 숫자+구두점 조립이라 번역 키가 아니다(실제 화면과 같다).
                  label,
                  style: TextStyle(
                    fontFamily: 'Pretendard',
                    fontSize: 18,
                    height: 21.48046875 / 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 18 * -0.02,
                    color: glass.textSecondary,
                  ),
                ),
              ),
            ),
            button(nextKey, FigmaIcons.arrowNext, onNext),
          ],
        ),
      ),
    );
  }

  Widget _noData(GlassPalette glass, {required double height}) {
    return SizedBox(
      height: height,
      child: Center(
        child: Text(
          'env_detail_no_data'.tr(),
          style: TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: glass.textTertiary,
          ),
        ),
      ),
    );
  }

  /// 로딩은 shimmer 스켈레톤(CircularProgressIndicator 금지).
  Widget _skeleton(GlassPalette glass, {required double height}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Shimmer.fromColors(
        baseColor: glass.skeletonBase,
        highlightColor: glass.skeletonHighlight,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: glass.skeletonBase,
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}
