import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/core/supabase/supabase_provider.dart';
import 'package:vivanaut/features/home/presentation/env_detail_providers.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/my_cage/data/supabase_module_control_repository.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_bucket.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/shared/domain/env_day.dart';

class _Repo implements SupabaseModuleControlRepository {
  /// `telemetryBefore`에 넘어온 명령 시각. 기록을 한 번 읽을 때마다 한 줄.
  final before = <List<DateTime>>[];

  @override
  Future<List<TelemetryBucket>> telemetryHistory(String deviceId, DateTime from,
          {DateTime? to}) async =>
      const [];

  @override
  Future<List<RawEnvSample>> telemetryBefore(
      String deviceId, List<DateTime> instants) async {
    before.add(instants);
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

Map<String, Object?> _row(String id, String action, DateTime at,
        {double? humidity}) =>
    {
      'id': id,
      'action': action,
      'status': 'acked',
      'result': 'ok',
      'issued_at': at.toUtc().toIso8601String(),
      if (humidity != null) ...{
        'env_t_a': 21.0,
        'env_h_a': humidity,
        'env_measured_at': at.toUtc().toIso8601String(),
      },
    };

void main() {
  late _Repo repo;
  late StreamController<DateTime> ticks;
  late ProviderContainer container;

  /// 그 날의 명령과, 그 날 앞의 환기팬 명령.
  var rows = <Map<String, Object?>>[];
  var preceding = <Map<String, Object?>>[];

  setUp(() {
    repo = _Repo();
    rows = [];
    preceding = [];
    ticks = StreamController<DateTime>();
    final client = SupabaseClient('https://test.supabase.co', 'test-key',
        httpClient: MockClient((request) async {
      final q = request.url.queryParameters;
      final List<Object?> body;
      if (q['order']!.startsWith('issued_at.desc')) {
        body = q['action']!.contains('"fan_on"') ? preceding : const [];
      } else {
        body = q.containsKey('or') ? const [] : rows; // 둘째 쪽은 비어 있다.
      }
      return http.Response(jsonEncode(body), 200,
          request: request, headers: {'content-type': 'application/json'});
    }));
    container = ProviderContainer(overrides: [
      supabaseClientProvider.overrideWithValue(client),
      supabaseModuleControlRepositoryProvider.overrideWithValue(repo),
      currentDeviceIdProvider.overrideWith((ref) async => 'd1'),
      envDetailNowProvider.overrideWith((ref) => ticks.stream),
    ]);
    addTearDown(client.dispose);
  });
  tearDown(() {
    container.dispose();
    ticks.close();
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('서버가 값을 저장한 명령은 원본을 찾지 않는다', () async {
    final day = EnvDay.of(DateTime.now());
    rows = [_row('m1', 'mist', day.start, humidity: 39.6)];
    preceding = [
      _row('f0', 'fan_on', day.start.subtract(const Duration(minutes: 5)),
          humidity: 50),
    ];
    final sub = container.listen(envDayControlLogProvider, (_, __) {});
    addTearDown(sub.close);
    final log = await container.read(envDayControlLogProvider.future);
    expect(repo.before, [isEmpty]);
    expect(log.single.humidity, 39.6);
  });

  test('저장된 값이 없는 명령만 원본을 찾는다', () async {
    final day = EnvDay.of(DateTime.now());
    final old = day.start.add(const Duration(milliseconds: 1));
    rows = [
      _row('m1', 'mist', day.start, humidity: 39.6),
      _row('m2', 'mist', old),
    ];
    final sub = container.listen(envDayControlLogProvider, (_, __) {});
    addTearDown(sub.close);
    await container.read(envDayControlLogProvider.future);
    expect(repo.before.single.map((t) => t.toUtc()), [old.toUtc()]);
  });

  test('오늘은 1분 틱마다 다시 읽는다', () async {
    final sub = container.listen(envDayControlLogProvider, (_, __) {});
    addTearDown(sub.close);
    ticks.add(DateTime.now());
    await container.read(envDayControlLogProvider.future);
    expect(repo.before, hasLength(1));
    ticks.add(DateTime.now().add(const Duration(minutes: 1)));
    await settle();
    await container.read(envDayControlLogProvider.future);
    expect(repo.before, hasLength(2));
  });

  test('지난 날은 틱에 다시 읽지 않는다', () async {
    container.read(envDetailDayProvider.notifier).state =
        EnvDay.of(DateTime.now()).previous;
    final sub = container.listen(envDayControlLogProvider, (_, __) {});
    addTearDown(sub.close);
    ticks.add(DateTime.now());
    await container.read(envDayControlLogProvider.future);
    ticks.add(DateTime.now().add(const Duration(minutes: 1)));
    await settle();
    await container.read(envDayControlLogProvider.future);
    expect(repo.before, hasLength(1));
  });
}
