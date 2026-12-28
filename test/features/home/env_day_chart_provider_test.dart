import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/presentation/env_detail_providers.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_bucket.dart';
import 'package:vivanaut/shared/domain/actuator_marker.dart';
import 'package:vivanaut/shared/domain/control_log.dart';
import 'package:vivanaut/shared/domain/env_chart_data.dart';
import 'package:vivanaut/shared/domain/env_day.dart';

void main() {
  final at = DateTime(2026, 12, 27, 2, 16, 33);

  group('mistAnchors', () {
    ControlLogEntry entry(MarkerKind kind, ControlLogState state,
            {double? t, double? h, bool auto = false}) =>
        ControlLogEntry(
          kind: kind,
          state: state,
          at: at,
          temperature: t ?? 20,
          humidity: h ?? 46.5,
          measuredTemperature: t,
          measuredHumidity: h,
          auto: auto,
        );

    test('자동·수동 분무는 모두 넣는다', () {
      final anchors = mistAnchors([
        entry(MarkerKind.mist, ControlLogState.ran, t: 21, h: 39.6, auto: true),
        entry(MarkerKind.mist, ControlLogState.on, t: 22, h: 30.8),
      ]);
      expect(anchors, [
        (at: at, temperature: 21.0, humidity: 39.6),
        (at: at, temperature: 22.0, humidity: 30.8),
      ]);
    });

    test('환기·분무 꺼짐·실측이 없는 분무는 뺀다', () {
      expect(
          mistAnchors([
            entry(MarkerKind.fan, ControlLogState.on, t: 21, h: 60),
            entry(MarkerKind.mist, ControlLogState.off, t: 21, h: 60),
            entry(MarkerKind.mist, ControlLogState.ran),
          ]),
          isEmpty);
    });

    test('습도만 있으면 온도는 비운다', () {
      expect(mistAnchors([entry(MarkerKind.mist, ControlLogState.ran, h: 39.6)]),
          [(at: at, temperature: null, humidity: 39.6)]);
    });

    test('이어진 3초 분무 3건은 첫 명령의 값 하나', () {
      final log = buildControlLog(commandRows: [
        for (var i = 0; i < 3; i++)
          {
            'id': 'm$i',
            'action': 'mist',
            'status': 'acked',
            'result': 'ok',
            'issued_at':
                at.add(Duration(seconds: i * 5)).toUtc().toIso8601String(),
            'payload': {'duration_ms': 3000},
            'env_t_a': 21.0 - i,
            'env_h_a': 39.6 + i * 10,
            'env_measured_at': at.toUtc().toIso8601String(),
          },
      ], buckets: const []);
      expect(mistAnchors(log), [(at: at, temperature: 21.0, humidity: 39.6)]);
    });
  });

  group('envDayChartDataProvider', () {
    TelemetryBucket cell(int minute, double h) => TelemetryBucket(
          bucket: DateTime(2026, 12, 27, 2, minute),
          sampleCount: 100,
          tAvg: 21,
          tMin: 21,
          tMax: 21,
          hAvg: h,
          hMin: h,
          hMax: h,
          width: TelemetryBucket.fineSpan,
        );
    double x(DateTime t) =>
        t.difference(DateTime(2026, 12, 27)).inMicroseconds /
        const Duration(days: 1).inMicroseconds;

    Future<EnvChartData> read(
        Future<List<ControlLogEntry>> Function() log) async {
      final container = ProviderContainer(overrides: [
        envDetailDayProvider.overrideWith((ref) => EnvDay.of(at)),
        currentDeviceIdProvider.overrideWith((ref) async => 'd1'),
        envDayBucketsProvider.overrideWith(
            (ref) async => [cell(10, 39.8), cell(15, 58.4), cell(20, 70)]),
        envDayControlLogProvider.overrideWith((ref) => log()),
      ]);
      addTearDown(container.dispose);
      final sub = container.listen(envDayChartDataProvider, (_, __) {});
      addTearDown(sub.close);
      await container.read(envDayChartDataProvider.future);
      await Future<void>.delayed(Duration.zero);
      return container.read(envDayChartDataProvider.future);
    }

    test('분무 자리에 직전 실측이 들어간다', () async {
      final d = await read(() async => [
            ControlLogEntry(
                kind: MarkerKind.mist,
                state: ControlLogState.ran,
                at: at,
                measuredTemperature: 21,
                measuredHumidity: 39.6),
          ]);
      expect(d.humidAt(x(at)), closeTo(39.6, 1e-6));
      expect(d.anchorXs, hasLength(1));
    });

    test('제어 기록이 실패해도 5분 평균으로 그린다', () async {
      final d = await read(() async => throw StateError('network'));
      expect(d.humidPoints, hasLength(3));
      expect(d.humidAt(x(at)), closeTo(58.4, 1e-6));
    });

    test('기기가 바뀌면 이전 기기의 분무 실측을 새 그래프에 넣지 않는다', () async {
      final device = StateProvider<String>((ref) => 'A');
      final container = ProviderContainer(overrides: [
        envDetailDayProvider.overrideWith((ref) => EnvDay.of(at)),
        currentDeviceIdProvider.overrideWith((ref) async => ref.watch(device)),
        envDayBucketsProvider.overrideWith((ref) async {
          await ref.watch(currentDeviceIdProvider.future);
          return [cell(10, 39.8), cell(15, 58.4), cell(20, 70)];
        }),
        envDayControlLogProvider.overrideWith((ref) async {
          final id = await ref.watch(currentDeviceIdProvider.future);
          if (id != 'A') throw StateError('network');
          return [
            ControlLogEntry(
                kind: MarkerKind.mist,
                state: ControlLogState.ran,
                at: at,
                measuredHumidity: 39.6),
          ];
        }),
      ]);
      addTearDown(container.dispose);
      final sub = container.listen(envDayChartDataProvider, (_, __) {});
      addTearDown(sub.close);
      Future<EnvChartData> settled() async {
        for (var i = 0; i < 5; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        return container.read(envDayChartDataProvider.future);
      }

      expect((await settled()).anchorXs, hasLength(1));
      container.read(device.notifier).state = 'B';
      expect((await settled()).anchorXs, isEmpty);
    });

    test('제어 기록이 늦어도 그래프를 기다리게 하지 않는다', () async {
      final never = Completer<List<ControlLogEntry>>();
      final d = await read(() => never.future)
          .timeout(const Duration(seconds: 5));
      expect(d.humidPoints, hasLength(3));
    });
  });
}
