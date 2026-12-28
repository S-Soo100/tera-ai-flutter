import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/features/my_cage/data/supabase_module_control_repository.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_bucket.dart';

/// 일간 온습도 조회 — `telemetry_5m`이 먼저고 모자란 구간만 `telemetry_30m`.
Map<String, Object?> _row(String bucket, {required int count, double h = 40}) =>
    {
      'bucket': bucket,
      'sample_count': count,
      't_a_avg': 21.0,
      't_a_min': 21.0,
      't_a_max': 21.0,
      't_a_count': count,
      'h_a_avg': h,
      'h_a_min': h,
      'h_a_max': h,
      'h_a_count': count,
    };

void main() {
  final from = DateTime.utc(2026, 12, 27);
  final to = DateTime.utc(2026, 12, 27, 10, 12);

  /// 테이블 이름 → (상태 코드, 본문). 요청 주소는 [urls]에 쌓인다.
  SupabaseModuleControlRepository repoWith(
      Map<String, (int, Object)> tables, List<Uri> urls) {
    final client = SupabaseClient('https://test.supabase.co', 'test-key',
        httpClient: MockClient((request) async {
      urls.add(request.url);
      final (status, body) = tables[request.url.pathSegments.last]!;
      return http.Response(jsonEncode(body), status,
          request: request, headers: {'content-type': 'application/json'});
    }));
    addTearDown(client.dispose);
    return SupabaseModuleControlRepository(supabase: client);
  }

  final coarse = [_row('2026-12-27T09:30:00+00:00', count: 600)];
  final fine = [
    _row('2026-12-27T10:00:00+00:00', count: 100),
    _row('2026-12-27T10:05:00+00:00', count: 100),
  ];
  final raw = [
    {
      'ts': '2026-12-27T10:11:00+00:00',
      't_a': 21.5,
      'h_a': 39.6,
      'a_ok': true,
    },
  ];
  List<String> tablesOf(List<Uri> urls) =>
      [for (final u in urls) u.pathSegments.last]..sort();

  test('withTail: 두 집계를 한 번씩 읽고 원본은 마지막 5분 칸 끝부터', () async {
    final urls = <Uri>[];
    final rows = await repoWith({
      'telemetry_30m': (200, coarse),
      'telemetry_5m': (200, fine),
      'telemetry': (200, raw),
    }, urls)
        .telemetryDay('d1', from, to: to, withTail: true);

    expect(tablesOf(urls), ['telemetry', 'telemetry_30m', 'telemetry_5m']);
    final tail =
        urls.singleWhere((u) => u.pathSegments.last == 'telemetry');
    expect(tail.queryParametersAll['ts'],
        ['gte.2026-12-27T10:10:00.000Z', 'lt.2026-12-27T10:12:00.000Z']);
    expect([for (final b in rows) (b.bucket, b.width.inMinutes)], [
      (DateTime.utc(2026, 12, 27, 9, 30), 30),
      (DateTime.utc(2026, 12, 27, 10), 5),
      (DateTime.utc(2026, 12, 27, 10, 5), 5),
      (DateTime.utc(2026, 12, 27, 10, 10), 5),
    ]);
    expect(rows.last.hAvg, 39.6);
  });

  test('withTail이 아니면 원본을 읽지 않는다', () async {
    final urls = <Uri>[];
    final rows = await repoWith({
      'telemetry_30m': (200, coarse),
      'telemetry_5m': (200, fine),
    }, urls)
        .telemetryDay('d1', from, to: to);
    expect(tablesOf(urls), ['telemetry_30m', 'telemetry_5m']);
    expect(rows, hasLength(3));
  });

  for (final (status, code) in [(404, 'PGRST205'), (404, '42P01')]) {
    test('telemetry_5m이 없으면($code) 30분 자료로 대신한다', () async {
      final rows = await repoWith({
        'telemetry_30m': (200, coarse),
        'telemetry_5m': (status, {'code': code, 'message': 'no table'}),
        'telemetry': (200, raw),
      }, [])
          .telemetryDay('d1', from, to: to, withTail: true);
      // 5분 칸이 하나도 없으면 열린 칸도 30분으로 묶는다.
      expect([for (final b in rows) (b.bucket, b.width)], [
        (DateTime.utc(2026, 12, 27, 9, 30), TelemetryBucket.span),
        (DateTime.utc(2026, 12, 27, 10), TelemetryBucket.span),
      ]);
    });
  }

  test('다른 오류는 숨기지 않는다', () async {
    final repo = repoWith({
      'telemetry_30m': (200, coarse),
      'telemetry_5m': (500, {'code': 'XX000', 'message': 'boom'}),
    }, []);
    await expectLater(
        repo.telemetryDay('d1', from, to: to),
        throwsA(isA<PostgrestException>()
            .having((e) => e.code, 'code', 'XX000')));
  });
}
