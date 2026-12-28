import '../../features/my_cage/domain/telemetry_bucket.dart';
import 'axis_bounds.dart';

/// 분무 한 번의 시각과 그 **직전에 실제로 잰** 온습도. 실측이 없는 지표는 null.
typedef EnvAnchor = ({DateTime at, double? temperature, double? humidity});

/// 통계 탭 24시간 차트에 바로 그릴 수 있게 정리된 데이터.
///
/// Figma `온습도 그래프 - 24시`(`docs/figma-final-design-transcript.md` §3.1)를
/// 따른다 — 온도는 **좌축**, 습도는 **우축**, 눈금 간격은 5.
///
/// 두 지표는 단위가 달라 같은 Y축에 못 올린다. 그래서 각자의 [AxisBounds]로
/// **0~1로 정규화해 그리고**, 축 라벨만 각 지표의 실제 눈금을 보여준다.
/// (Figma도 Y축 라벨을 6개 텍스트를 균등 배치한 컬럼으로 그렸다 — 눈금 개수가
/// 좌우로 달라도 각자 자기 범위를 선형으로 나눠 갖기 때문에 올바르다.)
class EnvChartData {
  /// 구간 시작 (x = 0).
  final DateTime from;

  /// 구간 끝 (x = 1).
  final DateTime to;

  /// 온도 축. 유효 데이터가 없으면 null.
  final AxisBounds? tempAxis;

  /// 습도 축. 유효 데이터가 없으면 null.
  final AxisBounds? humidAxis;

  /// 온도 점. x·y 모두 0~1 정규화.
  final List<({double x, double y})> tempPoints;

  /// 습도 점. x·y 모두 0~1 정규화.
  final List<({double x, double y})> humidPoints;

  const EnvChartData({
    required this.from,
    required this.to,
    required this.tempAxis,
    required this.humidAxis,
    required this.tempPoints,
    required this.humidPoints,
    this.anchorXs = const [],
  });

  /// 직전 실측을 넣은 분무의 x(0~1, 오름차순). [snap]이 여기에 먼저 붙는다.
  final List<double> anchorXs;

  /// 분무 시각에서 이만큼(경계 포함) 안을 짚으면 분무 시각에 맞춘다. 하루
  /// 524pt에서 약 4pt다 — 5분은 1.8pt라 조금만 빗나가도 분무 뒤 습도가 읽힌다.
  static const Duration anchorSnap = Duration(minutes: 11);

  /// 그릴 선이 하나라도 있는가. 점 1개짜리 선은 그려도 보이지 않으므로 제외한다.
  bool get hasData => tempPoints.length > 1 || humidPoints.length > 1;

  // ── 스크러버 조회 (Figma §3.1 "스크러버 툴팁") ──
  //
  // 손가락이 닿은 **곡선 위의 값**을 읽어준다. 원시 x를 그대로 쓰면 선과 점이
  // 어긋나 보이므로(버킷이 30분 간격이라 최대 15분어치 벌어진다), 먼저 가장
  // 가까운 데이터 지점으로 **맞춘 뒤**([snap]) 그 자리의 값을 읽는다.

  /// [x]를 맞출 위치 — [anchorSnap] 안에 분무가 있으면 가장 가까운 분무, 없으면
  /// 분무와 온도·습도를 통틀어 가장 가까운 데이터 지점. 그릴 점이 없으면 null.
  ///
  /// 분무에서 [anchorSnap] 안의 칸은 고르지 않는다. 그래야 맞춘 자리를 다시
  /// 맞춰도 그대로다 — 화면은 데이터가 바뀔 때마다 저장된 자리를 다시 맞춘다.
  double? snap(double x) {
    double? best;
    void consider(double candidate) {
      if (best == null || (candidate - x).abs() < (best! - x).abs()) {
        best = candidate;
      }
    }

    final total = to.difference(from).inMicroseconds;
    final reach = total > 0 ? anchorSnap.inMicroseconds / total + 1e-9 : 0.0;
    bool nearAnchor(double at) => anchorXs.any((a) => (a - at).abs() <= reach);

    anchorXs.forEach(consider);
    if (nearAnchor(x)) return best;
    for (final p in tempPoints.followedBy(humidPoints)) {
      if (!nearAnchor(p.x)) consider(p.x);
    }
    return best;
  }

  /// [x] 자리의 온도(실제 단위 ℃). 없으면 null.
  double? tempAt(double x) => _realValue(_nearest(tempPoints, x), tempAxis);

  /// [x] 자리의 습도(실제 단위 %). 없으면 null.
  double? humidAt(double x) => _realValue(_nearest(humidPoints, x), humidAxis);

  /// [x] 자리의 **정규화 y**(0~1). 스크러버 점을 곡선 위에 얹을 때 쓴다 —
  /// 값이 아니라 위치가 필요한 자리라 되돌리지 않는다.
  double? tempNormAt(double x) => _nearest(tempPoints, x)?.y;

  /// [x] 자리의 정규화 y. 습도 쪽.
  double? humidNormAt(double x) => _nearest(humidPoints, x)?.y;

  /// [x] 자리의 시각.
  DateTime timeAt(double x) {
    final total = to.difference(from).inMicroseconds;
    if (total <= 0) return from;
    return from.add(
      Duration(microseconds: (total * x.clamp(0.0, 1.0)).round()),
    );
  }

  static ({double x, double y})? _nearest(
    List<({double x, double y})> pts,
    double x,
  ) {
    if (pts.isEmpty) return null;
    var best = pts.first;
    var bestGap = (best.x - x).abs();
    for (final p in pts) {
      final gap = (p.x - x).abs();
      if (gap < bestGap) {
        best = p;
        bestGap = gap;
      }
    }
    return best;
  }

  /// 정규화된 y를 사람이 읽는 값으로 되돌린다. 0.42를 보여줘봐야 의미가 없다.
  static double? _realValue(({double x, double y})? p, AxisBounds? axis) =>
      (p == null || axis == null) ? null : axis.min + p.y * axis.span;

  /// 칸 크기의 **하한**. 실제 칸 크기는 데이터 폭에 맞춰 정해진다.
  ///
  /// 1로 두면 축이 최소 5단위 폭이라 좁은 구간(예: 28.0~28.6℃)이 세로 10%만
  /// 쓰고 직선처럼 눕는다. 0.2까지 내려가면 같은 데이터가 50%를 쓴다.
  /// 그 아래로는 안 간다 — 라벨 소수점이 두 자리가 되어 축 컬럼을 넘친다.
  static const double tempStep = 0.2;
  static const double humidStep = 0.2;

  /// 버킷 목록에서 조립한다.
  ///
  /// **0 이하 값은 [AxisBounds]와 같은 이유로 버린다** — `telemetry_30m`의 0은
  /// 센서 오프라인 센티넬이지 실측이 아니다. 축뿐 아니라 **점에서도** 빼야
  /// 곡선이 바닥까지 내리꽂히지 않는다.
  ///
  /// [anchors]의 실측은 지표마다 따로 넣는다. 그 시각이 든 **5분 칸은 빼고**
  /// (평균에 분무 뒤 상승분이 섞인다) 분무 시각에 실측을 둔다. 30분 칸은 남긴다
  /// — 빼면 30분이 통째로 빈다. 창 밖이거나 쓸 수 없는 실측은 버린다.
  factory EnvChartData.from(
    List<TelemetryBucket> buckets, {
    required DateTime from,
    required DateTime to,
    List<EnvAnchor> anchors = const [],
  }) {
    final span = to.difference(from).inMicroseconds;

    bool valid(double? v) => v != null && v.isFinite && v > 0;
    double xOf(DateTime at) => at.difference(from).inMicroseconds / span;

    final inWindow = [
      if (span > 0)
        for (final a in anchors)
          if (xOf(a.at) >= 0 && xOf(a.at) <= 1) a,
    ];

    // 한 지표의 (시각, 값) — 분무가 든 5분 칸을 실측으로 바꾼 것.
    List<({DateTime at, double value})> series(
      double? Function(TelemetryBucket) pick,
      double? Function(EnvAnchor) measured,
    ) {
      final spots = [
        for (final a in inWindow)
          if (valid(measured(a))) (at: a.at, value: measured(a)!),
      ];
      bool replaced(TelemetryBucket b) =>
          b.width == TelemetryBucket.fineSpan &&
          spots.any((s) =>
              !s.at.isBefore(b.bucket) && s.at.isBefore(b.bucket.add(b.width)));
      return [
        for (final b in buckets)
          if (valid(pick(b)) && !replaced(b)) (at: b.bucket, value: pick(b)!),
        ...spots,
      ];
    }

    final temps = series((b) => b.tAvg, (a) => a.temperature);
    final humids = series((b) => b.hAvg, (a) => a.humidity);

    final tempAxis =
        AxisBounds.forValues([for (final s in temps) s.value], minStep: tempStep);
    // 습도는 100%를 넘지 않는다 — 넓은 날(40~92%) 축이 20..120이 되던 것.
    final humidAxis = AxisBounds.forValues([for (final s in humids) s.value],
        minStep: humidStep, ceiling: 100);

    List<({double x, double y})> points(
      List<({DateTime at, double value})> series,
      AxisBounds? axis,
    ) {
      if (axis == null || span <= 0) return const [];
      final out = <({double x, double y})>[];
      for (final s in series) {
        final x = xOf(s.at);
        if (x < 0 || x > 1) continue; // 구간 밖 버킷은 버린다.
        out.add((x: x, y: axis.normalize(s.value)));
      }
      out.sort((a, b) => a.x.compareTo(b.x));
      return out;
    }

    return EnvChartData(
      from: from,
      to: to,
      tempAxis: tempAxis,
      humidAxis: humidAxis,
      tempPoints: points(temps, tempAxis),
      humidPoints: points(humids, humidAxis),
      anchorXs: [
        for (final a in inWindow)
          if (valid(a.temperature) || valid(a.humidity)) xOf(a.at),
      ]..sort(),
    );
  }
}
