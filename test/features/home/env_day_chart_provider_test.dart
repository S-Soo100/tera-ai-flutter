import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/presentation/env_detail_providers.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_bucket.dart';
import 'package:vivanaut/shared/domain/actuator_marker.dart';
import 'package:vivanaut/shared/domain/control_log.dart';
import 'package:vivanaut/shared/domain/env_day.dart';

void main() {
  // 2026-12-28 사용자 결정 — 일간 그래프는 분무 자리까지 전부 30분 평균이다.
  test('분무 실측이 있어도 그래프는 30분 평균만 그린다', () async {
    final at = DateTime(2026, 12, 27, 2, 16, 33);
    TelemetryBucket cell(int hour, int minute, double h) => TelemetryBucket(
          bucket: DateTime(2026, 12, 27, hour, minute),
          sampleCount: 600,
          tAvg: 21,
          tMin: 21,
          tMax: 21,
          hAvg: h,
          hMin: h,
          hMax: h,
        );
    final container = ProviderContainer(overrides: [
      envDetailDayProvider.overrideWith((ref) => EnvDay.of(at)),
      currentDeviceIdProvider.overrideWith((ref) async => 'd1'),
      envDayBucketsProvider.overrideWith(
          (ref) async => [cell(1, 30, 41), cell(2, 0, 58.4), cell(2, 30, 70)]),
      envDayControlLogProvider.overrideWith((ref) async => [
            ControlLogEntry(
                kind: MarkerKind.mist,
                state: ControlLogState.ran,
                at: at,
                humidity: 39.6,
                measuredHumidity: 39.6),
          ]),
    ]);
    addTearDown(container.dispose);
    final log = container.listen(envDayLogViewProvider, (_, __) {});
    final chart = container.listen(envDayChartDataProvider, (_, __) {});
    addTearDown(log.close);
    addTearDown(chart.close);
    await container.read(envDayChartDataProvider.future);
    await Future<void>.delayed(Duration.zero);
    final d = await container.read(envDayChartDataProvider.future);

    expect(log.read().valueOrNull, hasLength(1));
    expect([for (final p in d.humidPoints) d.humidAt(p.x)!.round()],
        [41, 58, 70]);
    final x = at.difference(DateTime(2026, 12, 27)).inMicroseconds /
        const Duration(days: 1).inMicroseconds;
    expect(d.snap(x), closeTo(2.5 / 24, 1e-9));
  });
}
