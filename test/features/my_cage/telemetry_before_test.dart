import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/features/my_cage/data/supabase_module_control_repository.dart';

/// 제어 기록의 "작동 시점 온습도"용 원본 조회 — 명령 직전 60초만 읽는다.
void main() {
  test('명령마다 직전 60초 창을 묶어 읽고, 40건씩 나눈다', () async {
    final urls = <Uri>[];
    final client = SupabaseClient('https://test.supabase.co', 'test-key',
        httpClient: MockClient((request) async {
      urls.add(request.url);
      return http.Response(
          jsonEncode([
            {
              'ts': '2026-12-26T17:16:31+00:00',
              't_a': 21.0,
              'h_a': 39.6,
              'a_ok': true,
            },
          ]),
          200,
          request: request,
          headers: {'content-type': 'application/json'});
    }));
    addTearDown(client.dispose);
    final repo = SupabaseModuleControlRepository(supabase: client);

    expect(await repo.telemetryBefore('d1', const []), isEmpty);
    expect(urls, isEmpty);

    final first = DateTime.utc(2026, 12, 26, 17, 16, 33);
    final samples = await repo.telemetryBefore('d1', [
      for (var i = 0; i < 41; i++) first.add(Duration(minutes: i * 5)),
    ]);
    expect(urls, hasLength(2));
    final q = urls.first.queryParameters;
    expect(q['device_id'], 'eq.d1');
    expect(
        q['or'],
        startsWith('(and(ts.gte.2026-12-26T17:15:33.000Z,'
            'ts.lte.2026-12-26T17:16:33.000Z),'));
    expect(samples.first.h, 39.6);
    expect(samples.first.ok, isTrue);
  });
}
