import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_bucket.dart';
import 'package:vivanaut/shared/domain/env_chart_data.dart';

final _from = DateTime(2026, 8, 4, 19);
final _to = DateTime(2026, 8, 5, 7); // 12시간

TelemetryBucket _b(DateTime at, {double? t, double? h}) => TelemetryBucket(
      bucket: at,
      sampleCount: 1,
      tAvg: t,
      tMin: t,
      tMax: t,
      hAvg: h,
      hMin: h,
      hMax: h,
    );

EnvChartData _data(List<TelemetryBucket> buckets) =>
    EnvChartData.from(buckets, from: _from, to: _to);

void main() {
  group('축 산출', () {
    test('온·습도 축이 각자 범위로 잡힌다', () {
      final d = _data([
        _b(_from, t: 23.5, h: 58),
        _b(_to, t: 26, h: 72),
      ]);
      // 축은 데이터를 담되 지나치게 넓히지 않는다. 개수(6)는 고정,
      // 칸 크기는 데이터 폭에 맞춰 정해진다 — `axis_bounds_test` 참조.
      expect(d.tempAxis!.min, lessThanOrEqualTo(23.5));
      expect(d.tempAxis!.max, greaterThanOrEqualTo(26));
      expect(d.tempAxis!.ticks, hasLength(6));
      expect(d.humidAxis!.min, lessThanOrEqualTo(58));
      expect(d.humidAxis!.max, greaterThanOrEqualTo(72));
      expect(d.humidAxis!.ticks, hasLength(6));
    });

    test('습도 축은 100%를 넘지 않는다 — 40~92%는 0..120이 아니다', () {
      // 리뷰 지적(2026-11-03): 주간에만 상한을 넣어 일간은 20..120이었다.
      final d = _data([_b(_from, h: 40), _b(_to, h: 92)]);
      expect(d.humidAxis!.max, lessThanOrEqualTo(100));
      expect(d.humidAxis!.min, lessThanOrEqualTo(40));
      expect(d.humidAxis!.ticks, hasLength(6));
    });

    test('한쪽 지표만 있으면 다른 축은 null', () {
      final d = _data([_b(_from, t: 24), _b(_to, t: 26)]);
      expect(d.tempAxis, isNotNull);
      expect(d.humidAxis, isNull);
      expect(d.humidPoints, isEmpty);
    });
  });

  group('x 정규화 — 시간 위치', () {
    test('구간 시작은 0, 끝은 1', () {
      final d = _data([_b(_from, t: 24), _b(_to, t: 26)]);
      expect(d.tempPoints.first.x, 0);
      expect(d.tempPoints.last.x, 1);
    });

    test('중간 지점은 비율대로', () {
      // 19:00 + 3시간 = 22:00 → 3/12 = 0.25
      final d = _data([
        _b(_from, t: 24),
        _b(DateTime(2026, 8, 4, 22), t: 25),
        _b(_to, t: 26),
      ]);
      expect(d.tempPoints[1].x, closeTo(0.25, 1e-9));
    });

    test('구간 밖 버킷은 버린다 — 차트 밖으로 선이 삐져나가면 안 된다', () {
      final d = _data([
        _b(DateTime(2026, 8, 4, 12), t: 24), // from 이전
        _b(DateTime(2026, 8, 4, 20), t: 25),
        _b(DateTime(2026, 8, 5, 9), t: 26), // to 이후
      ]);
      expect(d.tempPoints, hasLength(1));
    });

    test('시간 순서가 뒤섞여 들어와도 정렬된다', () {
      final d = _data([
        _b(_to, t: 26),
        _b(_from, t: 24),
        _b(DateTime(2026, 8, 4, 22), t: 25),
      ]);
      expect(
          d.tempPoints.map((p) => p.x).toList(), [0, closeTo(0.25, 1e-9), 1]);
    });
  });

  group('y 정규화', () {
    test('축 min은 0, max는 1', () {
      final d = _data([_b(_from, t: 20), _b(_to, t: 30)]);
      expect(d.tempPoints.first.y, 0);
      expect(d.tempPoints.last.y, 1);
    });
  });

  group('0 센티넬 처리 — telemetry_30m의 0은 센서 오프라인이다', () {
    test('0인 점은 선에서 빠진다 — 바닥까지 내리꽂히면 안 된다', () {
      final d = _data([
        _b(_from, t: 24),
        _b(DateTime(2026, 8, 4, 22), t: 0),
        _b(_to, t: 26),
      ]);
      expect(d.tempPoints, hasLength(2));
      expect(d.tempPoints.every((p) => p.y >= 0 && p.y <= 1), isTrue);
    });

    test('0이 축 계산도 오염시키지 않는다', () {
      final d = _data([
        _b(_from, t: 0),
        _b(DateTime(2026, 8, 4, 22), t: 24),
        _b(_to, t: 26),
      ]);
      expect(d.tempAxis!.min, greaterThan(0)); // 0까지 늘어나지 않는다
    });
  });

  group('hasData', () {
    test('빈 버킷은 false', () {
      expect(_data(const []).hasData, isFalse);
    });

    test('점이 하나뿐이면 false — 선으로 보이지 않는다', () {
      expect(_data([_b(_from, t: 24)]).hasData, isFalse);
    });

    test('점 둘이면 true', () {
      expect(_data([_b(_from, t: 24), _b(_to, t: 26)]).hasData, isTrue);
    });

    test('전부 0이면 false', () {
      expect(_data([_b(_from, t: 0), _b(_to, t: 0)]).hasData, isFalse);
    });
  });

  group('스크러버 조회', () {
    // 19:00~07:00 12시간. 22:00 = 0.25, 01:00 = 0.5
    List<TelemetryBucket> sample() => [
          _b(_from, t: 24, h: 60),
          _b(DateTime(2026, 8, 4, 22), t: 26, h: 65),
          _b(DateTime(2026, 8, 5, 1), t: 28, h: 70),
          _b(_to, t: 25, h: 55),
        ];

    test('가장 가까운 데이터 지점으로 맞춘다 — 선과 점이 어긋나면 안 된다', () {
      final d = _data(sample());
      expect(d.snap(0.26), closeTo(0.25, 1e-9));
      expect(d.snap(0.49), closeTo(0.5, 1e-9));
    });

    test('맞춘 자리의 실제 온·습도를 돌려준다', () {
      final d = _data(sample());
      expect(d.tempAt(0.25), closeTo(26, 1e-9));
      expect(d.humidAt(0.25), closeTo(65, 1e-9));
    });

    test('정규화 값이 아니라 사람이 읽는 단위다', () {
      final d = _data(sample());
      expect(d.tempAt(0.5), closeTo(28, 1e-9));
      expect(d.humidAt(0.5), closeTo(70, 1e-9));
    });

    test('한쪽 지표만 있으면 다른 쪽은 null', () {
      final d = _data([_b(_from, t: 24), _b(_to, t: 26)]);
      expect(d.tempAt(0), isNotNull);
      expect(d.humidAt(0), isNull);
    });

    test('데이터가 없으면 snap도 null — 스크러버를 띄우지 않는다', () {
      expect(_data(const []).snap(0.5), isNull);
    });

    test('0 센티넬 자리는 건너뛰고 옆 실측을 집는다', () {
      final d = _data([
        _b(_from, t: 24),
        _b(DateTime(2026, 8, 4, 22), t: 0), // 센서 오프라인
        _b(_to, t: 26),
      ]);
      expect(d.snap(0.25), isNot(closeTo(0.25, 1e-9)));
      expect(d.tempAt(0.25), isNotNull);
    });

    test('시각은 구간을 비율로 나눈 값', () {
      final d = _data(sample());
      expect(d.timeAt(0), _from);
      expect(d.timeAt(1), _to);
      expect(d.timeAt(0.25), DateTime(2026, 8, 4, 22));
    });

    test('구간 밖 x를 넣어도 시각이 구간을 벗어나지 않는다', () {
      final d = _data(sample());
      expect(d.timeAt(-0.5), _from);
      expect(d.timeAt(1.5), _to);
    });
  });

  group('폭이 0인 구간', () {
    test('from == to면 점을 만들지 않는다 — 0으로 나누지 않는다', () {
      final d = EnvChartData.from(
        [_b(_from, t: 24)],
        from: _from,
        to: _from,
      );
      expect(d.tempPoints, isEmpty);
      expect(d.hasData, isFalse);
    });
  });

  // 2026-12-28 — 분무가 든 5분 평균에는 분무 뒤 상승분이 섞인다. 그 칸을 빼고
  // 분무 시각에 직전 실측을 넣는다.
  group('분무 자리의 직전 실측(anchors)', () {
    final day = DateTime(2026, 12, 27);
    final next = DateTime(2026, 12, 28);
    DateTime at(int h, int m, [int s = 0]) => DateTime(2026, 12, 27, h, m, s);
    double x(DateTime t) =>
        t.difference(day).inMicroseconds / next.difference(day).inMicroseconds;
    TelemetryBucket cell(DateTime t,
            {double? temp,
            double? humid,
            Duration width = TelemetryBucket.fineSpan}) =>
        TelemetryBucket(
          bucket: t,
          sampleCount: 100,
          tAvg: temp,
          tMin: temp,
          tMax: temp,
          hAvg: humid,
          hMin: humid,
          hMax: humid,
          width: width,
        );
    EnvChartData chart(List<TelemetryBucket> cells, List<EnvAnchor> anchors) =>
        EnvChartData.from(cells, from: day, to: next, anchors: anchors);
    List<double> humids(EnvChartData d) => [
          for (final p in d.humidPoints)
            d.humidAxis!.min + p.y * d.humidAxis!.span,
        ];
    List<double> temps(EnvChartData d) => [
          for (final p in d.tempPoints) d.tempAxis!.min + p.y * d.tempAxis!.span,
        ];
    Matcher near(List<double> v) => pairwiseCompare<double, double>(
        v, (a, b) => (a - b).abs() < 1e-6, 'close to');

    final mistCells = [
      cell(at(2, 10), temp: 20.97, humid: 39.8),
      cell(at(2, 15), temp: 20.5, humid: 58.4),
      cell(at(2, 20), temp: 20.01, humid: 70.0),
    ];

    test('분무가 든 5분 칸 대신 분무 시각에 직전 실측이 들어간다', () {
      final mist = at(2, 16, 33);
      final d =
          chart(mistCells, [(at: mist, temperature: 21.0, humidity: 39.6)]);
      expect(humids(d), near([39.8, 39.6, 70.0]));
      expect(temps(d), near([20.97, 21.0, 20.01]));
      expect(d.humidAt(x(mist)), closeTo(39.6, 1e-6));
      expect(d.humidAt(x(at(2, 15))), closeTo(39.6, 1e-6));
      expect(d.tempAt(x(mist)), closeTo(21.0, 1e-6));
      expect(d.anchorXs, [closeTo(x(mist), 1e-12)]);
      expect(d.timeAt(d.snap(x(at(2, 16)))!), mist);
    });

    test('온도 실측이 없으면 온도선은 5분 평균 그대로', () {
      final d = chart(mistCells,
          [(at: at(2, 16, 33), temperature: null, humidity: 39.6)]);
      expect(temps(d), near([20.97, 20.5, 20.01]));
      expect(humids(d), near([39.8, 39.6, 70.0]));
    });

    test('칸 뒤쪽의 분무도 옆 자리에서 분무 뒤 평균이 나오지 않는다', () {
      final d = chart([
        cell(at(8, 20), humid: 40.1),
        cell(at(8, 25), humid: 46.6),
        cell(at(8, 30), humid: 60),
      ], [
        (at: at(8, 28, 24), temperature: null, humidity: 39.3),
      ]);
      expect(d.humidAt(x(at(8, 25))), closeTo(39.3, 1e-6));
    });

    test('30분 칸은 남기고 실측을 더한다', () {
      final d = chart([
        cell(at(2, 0), humid: 46, width: TelemetryBucket.span),
        cell(at(2, 30), humid: 60, width: TelemetryBucket.span),
      ], [
        (at: at(2, 16, 33), temperature: null, humidity: 39.6),
      ]);
      expect(humids(d), near([46, 39.6, 60]));
    });

    test('실측이 모든 평균보다 낮아도 축 안에 있다', () {
      final d = chart([
        cell(at(5, 15), humid: 40),
        cell(at(5, 20), humid: 45),
        cell(at(5, 25), humid: 50),
      ], [
        (at: at(5, 22, 5), temperature: null, humidity: 38.8),
      ]);
      expect(d.humidAxis!.min, lessThanOrEqualTo(38.8));
      expect(humids(d), near([40, 38.8, 50]));
      expect(d.humidPoints.every((p) => p.y >= 0 && p.y <= 1), isTrue);
    });

    test('창 밖·0 이하·NaN인 실측은 버린다', () {
      final plain = chart(mistCells, const []);
      final d = chart(mistCells, [
        (
          at: day.subtract(const Duration(minutes: 1)),
          temperature: 5,
          humidity: 5
        ),
        (
          at: next.add(const Duration(minutes: 1)),
          temperature: 5,
          humidity: 5
        ),
        (at: at(2, 11), temperature: 0, humidity: -1),
        (at: at(2, 16), temperature: double.nan, humidity: double.nan),
      ]);
      expect(d.humidPoints, plain.humidPoints);
      expect(d.tempPoints, plain.tempPoints);
      expect(d.humidAxis!.min, plain.humidAxis!.min);
      expect(d.anchorXs, isEmpty);
    });

    group('snap', () {
      final cells = [
        for (var m = 0; m <= 90; m += 5)
          cell(at(20, 0).add(Duration(minutes: m)), temp: 20, humid: 45),
      ];
      final mist = at(20, 39, 27);
      DateTime snapped(EnvChartData d, DateTime t) => d.timeAt(d.snap(x(t))!);

      test('분무에서 11분 안은 분무 시각에 붙는다(경계 포함)', () {
        final d =
            chart(cells, [(at: mist, temperature: 21, humidity: 38.9)]);
        for (final t in [
          at(20, 40),
          at(20, 50),
          at(20, 29),
          mist.add(EnvChartData.anchorSnap),
          mist.subtract(EnvChartData.anchorSnap),
        ]) {
          expect(snapped(d, t), mist, reason: '$t');
        }
        expect(snapped(d, at(20, 55)), at(20, 55));
        // 11분을 막 벗어난 자리는 분무 옆 칸(20:50)이 아니라 그 다음 칸이다.
        expect(snapped(d, at(20, 50, 28)), at(20, 55));
      });

      test('맞춘 자리를 다시 맞춰도 그대로다', () {
        final d =
            chart(cells, [(at: mist, temperature: 21, humidity: 38.9)]);
        for (var m = 0; m <= 90; m++) {
          final once = d.snap(x(at(20, 0).add(Duration(minutes: m))))!;
          expect(d.snap(once), once, reason: '$m분');
        }
      });

      test('분무 두 건이 가까우면 더 가까운 쪽', () {
        final second = at(20, 48);
        final d = chart(cells, [
          (at: mist, temperature: 21, humidity: 38.9),
          (at: second, temperature: 21, humidity: 39.9),
        ]);
        expect(snapped(d, at(20, 42)), mist);
        expect(snapped(d, at(20, 45)), second);
      });

      test('분무가 없으면 가장 가까운 칸', () {
        final d = chart(cells, const []);
        expect(snapped(d, at(20, 38)), at(20, 40));
      });

      test('온도 점이 빈 자리는 습도 점에 맞춘다', () {
        final d = chart([
          cell(at(10, 0), temp: 20, humid: 45),
          cell(at(11, 0), humid: 46),
          cell(at(12, 0), temp: 20, humid: 47),
        ], const []);
        expect(snapped(d, at(11, 5)), at(11, 0));
      });
    });
  });
}
