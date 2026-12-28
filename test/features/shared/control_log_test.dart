import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/auto_env.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_bucket.dart';
import 'package:vivanaut/shared/domain/actuator_marker.dart';
import 'package:vivanaut/shared/domain/control_log.dart';

Map<String, dynamic> row(
  String action,
  DateTime localAt, {
  String status = 'acked',
  String? source,
  String? reason,
  int? ms,
}) {
  return {
    'id': '${action}_${localAt.millisecondsSinceEpoch}',
    'action': action,
    'status': status,
    'result': 'ok',
    // 실 DB처럼 UTC 문자열로 준다 — 파서가 .toLocal()을 하는지 검증.
    'issued_at': localAt.toUtc().toIso8601String(),
    if (source != null) 'source': source,
    if (reason != null) 'reason': reason,
    if (ms != null) 'payload': {'duration_ms': ms},
  };
}

TelemetryBucket bucket(DateTime at, {double? t, double? h}) {
  return TelemetryBucket(
    bucket: at,
    sampleCount: 600,
    tAvg: t,
    tMin: t,
    tMax: t,
    hAvg: h,
    hMin: h,
    hMax: h,
  );
}

void main() {
  test('이어 보낸 분무(3초×3, 5초 간격)는 한 줄 9초로 합친다', () {
    final at = DateTime(2026, 9, 25, 9);
    Map<String, dynamic> mist(int sec, int ms) =>
        row('mist', at.add(Duration(seconds: sec)))
          ..['payload'] = {'duration_ms': ms};
    final log = buildControlLog(commandRows: [
      mist(0, 3000),
      mist(5, 3000),
      mist(10, 3000),
      // 한참 뒤 다른 분무는 따로.
      mist(120, 3000),
    ], buckets: []);
    expect(log, hasLength(2));
    expect(log.first.at, at);
    expect(log.first.sprayMs, 9000);
    expect(log.last.sprayMs, 3000);
  });

  test('서버가 이은 10초(5초 + 약 7초 뒤 5초)도 한 줄로', () {
    final at = DateTime(2026, 9, 25, 9);
    final log = buildControlLog(commandRows: [
      row('mist', at)..['payload'] = {'duration_ms': 10000},
      row('mist', at.add(const Duration(milliseconds: 7200)))
        ..['payload'] = {'duration_ms': 5000}
        ..['source'] = 'timer',
    ], buckets: []);
    // 서버 이음 행(source=timer)은 원래 10초 요청의 나머지 — 더하지 않는다.
    expect(log, hasLength(1));
    expect(log.single.sprayMs, 10000);
  });

  test('길이를 모르는 옛 분무(relay_toggle)끼리 합쳐도 0초로 쓰지 않는다', () {
    final at = DateTime(2026, 9, 25, 9);
    final log = buildControlLog(commandRows: [
      row('relay_toggle', at),
      row('relay_toggle', at.add(const Duration(seconds: 3))),
    ], buckets: []);
    expect(log, hasLength(1));
    expect(log.single.sprayMs, isNull);
  });

  test('acked failure is not rendered as successful operation', () {
    final at = DateTime(2026, 9, 3);
    final failed = row('fan_on', at)..['result'] = 'error';
    expect(buildControlLog(commandRows: [failed], buckets: []), isEmpty);
  });
  test('fan and cooling on-off pairs remain separate', () {
    final at = DateTime(2026, 9, 3);
    final log = buildControlLog(commandRows: [
      row('fan_on', at),
      row('fan2_off', at.add(const Duration(minutes: 1)))
    ], buckets: [
      bucket(at, t: 25, h: 60)
    ]);
    expect(log.last.kind, MarkerKind.cooling);
    expect(log.last.deltaTemperature, isNull);
  });
  test('prior-day on pairs before visible-day filtering', () {
    final start = DateTime(2026, 9, 3);
    final log = buildControlLog(
      commandRows: [
        row('fan_on', start.subtract(const Duration(minutes: 20))),
        row('fan_off', start.add(const Duration(minutes: 20)))
      ],
      buckets: [
        bucket(start.subtract(const Duration(minutes: 30)), t: 30, h: 60),
        bucket(start.add(const Duration(minutes: 30)), t: 25, h: 62)
      ],
      visibleFrom: start,
      visibleTo: start.add(const Duration(days: 1)),
    );
    expect(log, hasLength(1));
    expect(log.single.state, ControlLogState.off);
    expect(log.single.deltaTemperature, -5);
  });
  test('invalid or missing humidity does not discard valid temperature', () {
    final at = DateTime(2026, 9, 3, 1);
    final log = buildControlLog(
        commandRows: [row('fan_off', at)],
        buckets: [bucket(at, t: 25, h: double.infinity)]);
    expect(log.single.temperature, 25);
    expect(log.single.humidity, isNull);
  });
  test('ambiguous toggle breaks an earlier on-off pairing', () {
    final at = DateTime(2026, 9, 3, 1);
    final log = buildControlLog(commandRows: [
      row('fan_on', at),
      row('fan_toggle', at.add(const Duration(minutes: 1))),
      row('fan_off', at.add(const Duration(minutes: 2)))
    ], buckets: [
      bucket(at, t: 25, h: 60)
    ]);
    expect(log.last.deltaTemperature, isNull);
  });

  group('buildControlLog — 상태 매핑', () {
    test('on/off/mist/toggle을 상태로 읽는다', () {
      final at = DateTime(2026, 9, 2, 10);
      final log = buildControlLog(
        commandRows: [
          row('fan_on', at),
          row('heater_off', at.add(const Duration(minutes: 1))),
          row('mist', at.add(const Duration(minutes: 2))),
          row('led_toggle', at.add(const Duration(minutes: 3))),
        ],
        buckets: const [],
      );
      expect(log.length, 4);
      expect(log[0].kind, MarkerKind.fan);
      expect(log[0].state, ControlLogState.on);
      expect(log[1].kind, MarkerKind.heater);
      expect(log[1].state, ControlLogState.off);
      expect(log[2].kind, MarkerKind.mist);
      expect(log[2].state, ControlLogState.ran);
      expect(log[3].kind, MarkerKind.led);
      expect(log[3].state, ControlLogState.ran);
    });

    test('relay_on/off는 절대 명령이라 방향을 안다 (kind=mist)', () {
      final at = DateTime(2026, 9, 2, 10);
      final log = buildControlLog(
        commandRows: [
          row('relay_on', at),
          row('relay_off', at.add(const Duration(minutes: 5))),
        ],
        buckets: const [],
      );
      expect(log[0].state, ControlLogState.on);
      expect(log[1].state, ControlLogState.off);
    });

    test('acked가 아닌 행·모르는 action·lcd는 버린다', () {
      final at = DateTime(2026, 9, 2, 10);
      final log = buildControlLog(
        commandRows: [
          row('fan_on', at, status: 'pending'),
          row('fan_on', at, status: 'rejected'),
          row('lcd_bitmap', at),
          row('unknown_action', at),
        ],
        buckets: const [],
      );
      expect(log, isEmpty);
    });

    test('issued_at UTC 문자열은 로컬 시각으로 변환한다', () {
      final localAt = DateTime(2026, 9, 2, 23, 30);
      final log = buildControlLog(
        commandRows: [row('fan_on', localAt)],
        buckets: const [],
      );
      expect(log.single.at, localAt);
      expect(log.single.at.isUtc, isFalse);
    });

    test('시간 오름차순으로 정렬한다', () {
      final at = DateTime(2026, 9, 2, 10);
      final log = buildControlLog(
        commandRows: [
          row('fan_off', at.add(const Duration(hours: 2))),
          row('fan_on', at),
        ],
        buckets: const [],
      );
      expect(log[0].state, ControlLogState.on);
      expect(log[1].state, ControlLogState.off);
    });
  });

  group('buildControlLog — 온습도 매칭', () {
    test('가장 가까운 버킷의 tAvg/hAvg를 붙인다', () {
      final at = DateTime(2026, 9, 2, 10, 10);
      final log = buildControlLog(
        commandRows: [row('fan_on', at)],
        buckets: [
          bucket(DateTime(2026, 9, 2, 10), t: 28.5, h: 62.0), // 10분 이격
          bucket(DateTime(2026, 9, 2, 11), t: 30.0, h: 55.0), // 50분 이격
        ],
      );
      expect(log.single.temperature, 28.5);
      expect(log.single.humidity, 62.0);
    });

    test('30분 초과 이격이면 null', () {
      final at = DateTime(2026, 9, 2, 10);
      final log = buildControlLog(
        commandRows: [row('fan_on', at)],
        buckets: [bucket(DateTime(2026, 9, 2, 10, 31), t: 28.5, h: 62.0)],
      );
      expect(log.single.temperature, isNull);
      expect(log.single.humidity, isNull);
    });

    test('0값 센티넬 버킷은 매칭 후보에서 뺀다', () {
      final at = DateTime(2026, 9, 2, 10, 10);
      final log = buildControlLog(
        commandRows: [row('fan_on', at)],
        buckets: [
          bucket(DateTime(2026, 9, 2, 10), t: 0.0, h: 0.0), // 오프라인
          bucket(DateTime(2026, 9, 2, 10, 30), t: 29.0, h: 58.0),
        ],
      );
      expect(log.single.temperature, 29.0);
      expect(log.single.humidity, 58.0);
    });

    test('UTC 버킷 스탬프와 로컬 명령 시각을 같은 축에서 비교한다', () {
      final at = DateTime(2026, 9, 2, 10, 10);
      final log = buildControlLog(
        commandRows: [row('fan_on', at)],
        buckets: [bucket(DateTime(2026, 9, 2, 10).toUtc(), t: 27.0, h: 60.0)],
      );
      expect(log.single.temperature, 27.0);
    });
  });

  group('buildControlLog — 작동 직전 실제 측정값', () {
    RawEnvSample sample(DateTime at, {double? t, double? h, bool ok = true}) =>
        (ts: at.toUtc(), t: t, h: h, ok: ok);

    // 2026-12-27 제보 실측: 02:16 자동 분무(습도 39.6%)가 02:30 칸 평균 73.4%로
    // 표시되던 것.
    test('분무 뒤 평균이 아니라 직전 측정값을 쓴다', () {
      final at = DateTime(2026, 12, 27, 2, 16, 33);
      final log = buildControlLog(
        commandRows: [row('mist', at, source: 'auto', ms: 6000)],
        buckets: [
          bucket(DateTime(2026, 12, 27, 2), t: 20.5, h: 54.6),
          bucket(DateTime(2026, 12, 27, 2, 30), t: 20.0, h: 73.4),
        ],
        samples: [
          sample(at.subtract(const Duration(seconds: 5)), t: 21.1, h: 39.9),
          sample(at.subtract(const Duration(seconds: 2)), t: 21.0, h: 39.6),
          sample(at.add(const Duration(seconds: 1)), t: 20.9, h: 60),
        ],
      );
      expect(log.single.humidity, 39.6);
      expect(log.single.temperature, 21.0);
      expect(log.single.measuredHumidity, 39.6);
    });

    test('센서 오류·0값·60초 넘은 값은 건너뛰고 지표별로 고른다', () {
      final at = DateTime(2026, 12, 27, 9);
      DateTime before(int s) => at.subtract(Duration(seconds: s));
      final log = buildControlLog(
        commandRows: [row('fan_on', at)],
        buckets: [bucket(at, t: 25, h: 50)],
        samples: [
          sample(before(1), t: 99, h: 99, ok: false),
          sample(before(3), t: 24.5, h: 0),
          sample(before(61), t: 23, h: 41),
        ],
      );
      expect(log.single.temperature, 24.5);
      expect(log.single.humidity, 50); // 쓸 측정값이 없으면 기존 30분 평균.
      // 평균으로 채운 값은 실측이라고 내놓지 않는다.
      expect(log.single.measuredHumidity, isNull);
    });

    test('변화량은 켜짐·꺼짐을 같은 기준끼리만 뺀다', () {
      final on = DateTime(2026, 12, 27, 9);
      final off = DateTime(2026, 12, 27, 11);
      final rows = [row('fan_on', on), row('fan_off', off)];
      final buckets = [bucket(on, t: 25, h: 60), bucket(off, t: 24, h: 50)];
      final both = buildControlLog(commandRows: rows, buckets: buckets, samples: [
        sample(on, t: 26, h: 70),
        sample(off, t: 23, h: 45),
      ]);
      expect(both.last.deltaTemperature, -3);
      expect(both.last.deltaHumidity, -25);

      // 켜짐 쪽 원본이 이미 지워졌으면 둘 다 30분 평균으로 뺀다.
      final mixed = buildControlLog(
          commandRows: rows,
          buckets: buckets,
          samples: [sample(off, t: 23, h: 45)]);
      expect(mixed.last.temperature, 23);
      expect(mixed.last.deltaTemperature, -1);
      expect(mixed.last.deltaHumidity, -10);
    });
  });

  group('buildControlLog — 서버가 저장한 직전 값(commands.env_*)', () {
    final at = DateTime(2026, 12, 27, 2, 16, 33);
    RawEnvSample raw(DateTime ts, double t, double h) =>
        (ts: ts, t: t, h: h, ok: true);
    Map<String, dynamic> withEnv(Map<String, dynamic> r,
            {double? t, double? h, bool measured = true}) =>
        r
          ..['env_t_a'] = t
          ..['env_h_a'] = h
          ..['env_measured_at'] =
              measured ? '2026-12-26T17:16:31+00:00' : null;

    test('원본·30분 평균보다 서버가 저장한 값을 먼저 쓴다', () {
      final e = buildControlLog(
        commandRows: [withEnv(row('mist', at), t: 21, h: 39.6)],
        buckets: [bucket(at, t: 20, h: 46.5)],
        samples: [raw(at.subtract(const Duration(seconds: 2)), 21.3, 40.2)],
      ).single;
      expect(e.humidity, 39.6);
      expect(e.measuredHumidity, 39.6);
      expect(e.temperature, 21);
      expect(e.measuredTemperature, 21);
    });

    test('measuredTemperature는 30분 평균으로 채운 기록에서 null', () {
      final e = buildControlLog(
        commandRows: [row('mist', at)],
        buckets: [bucket(at, t: 20, h: 46.5)],
      ).single;
      expect(e.temperature, 20);
      expect(e.measuredTemperature, isNull);
    });

    test('한쪽만 NULL이거나 0 이하면 그쪽만 비운다', () {
      for (final missing in [null, 0.0]) {
        final e = buildControlLog(
          commandRows: [withEnv(row('mist', at), t: 21, h: missing)],
          buckets: [bucket(at, t: 20, h: 46.5)],
        ).single;
        expect(e.temperature, 21);
        expect(e.humidity, isNull);
        expect(e.measuredHumidity, isNull);
      }
    });

    test('적용 뒤 명령의 NULL은 평균으로 채우지 않는다 — 키가 없으면 채운다', () {
      final buckets = [bucket(at, t: 20, h: 46.5)];
      final settled = buildControlLog(
        commandRows: [withEnv(row('mist', at), measured: false)],
        buckets: buckets,
        snapshotSince: at.toUtc(),
      ).single;
      expect(settled.temperature, isNull);
      expect(settled.humidity, isNull);

      // 서버가 컬럼을 되돌린 경우.
      final reverted = buildControlLog(
        commandRows: [row('mist', at)],
        buckets: buckets,
        snapshotSince: at.toUtc(),
      ).single;
      expect(reverted.humidity, 46.5);
    });

    test('적용 1초 전 명령은 지금 방식대로 30분 평균', () {
      final e = buildControlLog(
        commandRows: [withEnv(row('mist', at), measured: false)],
        buckets: [bucket(at, t: 20, h: 46.5)],
        snapshotSince: at.add(const Duration(seconds: 1)).toUtc(),
      ).single;
      expect(e.humidity, 46.5);
      expect(e.measuredHumidity, isNull);
    });

    test('켜짐은 평균·꺼짐은 실측이면 변화량을 만들지 않는다', () {
      final off = at.add(const Duration(minutes: 40));
      final log = buildControlLog(commandRows: [
        row('fan_on', at),
        withEnv(row('fan_off', off), t: 19, h: 45),
      ], buckets: [
        bucket(at, t: 20, h: 70),
        bucket(off, t: 19.5, h: 50),
      ]);
      expect(log.last.humidity, 45);
      expect(log.last.deltaTemperature, isNull);
      expect(log.last.deltaHumidity, isNull);
    });

    test('이어진 분무는 첫 명령에 저장된 값을 쓴다', () {
      final e = buildControlLog(commandRows: [
        withEnv(row('mist', at, ms: 3000), t: 21, h: 39.6),
        withEnv(row('mist', at.add(const Duration(seconds: 5)), ms: 3000),
            t: 20.5, h: 58),
      ], buckets: const []).single;
      expect(e.sprayMs, 6000);
      expect(e.humidity, 39.6);
    });

    test('commandEnvSettled — 원본을 찾을 필요가 없는 명령', () {
      final since = at.toUtc();
      expect(commandEnvSettled(withEnv(row('mist', at), h: 39.6), null), isTrue);
      final empty = withEnv(row('mist', at), measured: false);
      expect(commandEnvSettled(empty, since), isTrue);
      expect(commandEnvSettled(empty, null), isFalse);
      expect(
          commandEnvSettled(empty, since.add(const Duration(seconds: 1))),
          isFalse);
      expect(commandEnvSettled(row('mist', at), since), isFalse);
    });
  });

  group('buildControlLog — 델타', () {
    test('off는 같은 kind의 직전 on과의 차이를 기록한다 (off쪽에만)', () {
      final on = DateTime(2026, 9, 2, 10);
      final off = DateTime(2026, 9, 2, 12);
      final log = buildControlLog(
        commandRows: [row('fan_on', on), row('fan_off', off)],
        buckets: [
          bucket(DateTime(2026, 9, 2, 10), t: 30.0, h: 50.0),
          bucket(DateTime(2026, 9, 2, 12), t: 25.0, h: 52.0),
        ],
      );
      expect(log[0].deltaTemperature, isNull); // on 로우엔 델타 없음
      expect(log[1].deltaTemperature, -5.0);
      expect(log[1].deltaHumidity, 2.0);
    });

    test('다른 kind의 on과는 짝짓지 않는다', () {
      final log = buildControlLog(
        commandRows: [
          row('heater_on', DateTime(2026, 9, 2, 10)),
          row('fan_off', DateTime(2026, 9, 2, 12)),
        ],
        buckets: [
          bucket(DateTime(2026, 9, 2, 10), t: 30.0, h: 50.0),
          bucket(DateTime(2026, 9, 2, 12), t: 25.0, h: 52.0),
        ],
      );
      expect(log[1].deltaTemperature, isNull);
    });

    test('짝 없는 off는 델타 없음', () {
      final log = buildControlLog(
        commandRows: [row('fan_off', DateTime(2026, 9, 2, 12))],
        buckets: [bucket(DateTime(2026, 9, 2, 12), t: 25.0, h: 52.0)],
      );
      expect(log.single.deltaTemperature, isNull);
      expect(log.single.temperature, 25.0); // 시점 온습도는 있다
    });

    test('on 하나에 off 둘 — 두 번째 off는 짝이 소진돼 델타 없음', () {
      final log = buildControlLog(
        commandRows: [
          row('fan_on', DateTime(2026, 9, 2, 10)),
          row('fan_off', DateTime(2026, 9, 2, 11)),
          row('fan_off', DateTime(2026, 9, 2, 12)),
        ],
        buckets: [
          bucket(DateTime(2026, 9, 2, 10), t: 30.0, h: 50.0),
          bucket(DateTime(2026, 9, 2, 11), t: 28.0, h: 51.0),
          bucket(DateTime(2026, 9, 2, 12), t: 25.0, h: 52.0),
        ],
      );
      expect(log[1].deltaTemperature, -2.0);
      expect(log[2].deltaTemperature, isNull);
    });

    test('ran(토글·분무)은 델타가 없고 on 짝도 깨뜨리지 않는다', () {
      final log = buildControlLog(
        commandRows: [
          row('fan_on', DateTime(2026, 9, 2, 10)),
          row('mist', DateTime(2026, 9, 2, 11)),
          row('fan_off', DateTime(2026, 9, 2, 12)),
        ],
        buckets: [
          bucket(DateTime(2026, 9, 2, 10), t: 30.0, h: 50.0),
          bucket(DateTime(2026, 9, 2, 11), t: 28.0, h: 51.0),
          bucket(DateTime(2026, 9, 2, 12), t: 25.0, h: 52.0),
        ],
      );
      expect(log[1].state, ControlLogState.ran);
      expect(log[1].deltaTemperature, isNull);
      expect(log[2].deltaTemperature, -5.0); // fan_on(10시)과 짝
    });

    test('시점 온습도가 한쪽이라도 null이면 그 지표 델타도 null', () {
      final log = buildControlLog(
        commandRows: [
          row('fan_on', DateTime(2026, 9, 2, 10)),
          row('fan_off', DateTime(2026, 9, 2, 12)),
        ],
        buckets: [
          // off 시각 근처에만 버킷 — on 시점 온습도가 null.
          bucket(DateTime(2026, 9, 2, 12), t: 25.0, h: 52.0),
        ],
      );
      expect(log[1].temperature, 25.0);
      expect(log[1].deltaTemperature, isNull);
      expect(log[1].deltaHumidity, isNull);
    });
  });

  group('buildControlLog — 서버 자동 명령', () {
    final t0 = DateTime(2026, 11, 5, 13, 30);

    test('자동 명령 표시 정보', () {
      final log = buildControlLog(commandRows: [
        row('fan_on', t0,
            source: 'auto', reason: 'auto_vent:humid_high', ms: 3600000),
      ], buckets: const []);
      expect(log.single.auto, isTrue);
      expect(log.single.reason, AutoEnvReason.ventHumidHigh);
    });

    test('reason 키가 없는 행(마이그레이션 전 서버)·사용자 명령은 자동 아님', () {
      final log = buildControlLog(commandRows: [
        row('fan_on', t0, source: 'app', ms: 1800000),
        row('mist', t0.add(const Duration(minutes: 5))),
      ], buckets: const []);
      expect(log.map((e) => e.auto), [false, false]);
      expect(log.map((e) => e.reason), [null, null]);
    });

    test('매시간 다시 켠 자동 환기는 한 줄 + 전체 지속 시간', () {
      final log = buildControlLog(commandRows: [
        row('fan_on', t0, source: 'auto', ms: 3600000),
        row('fan_on', t0.add(const Duration(minutes: 60, seconds: 5)),
            source: 'auto', ms: 3600000),
        row('fan_off', t0.add(const Duration(minutes: 90)),
            source: 'auto', reason: 'auto_vent_end'),
      ], buckets: const []);
      expect(
          log.map((e) => e.state), [ControlLogState.on, ControlLogState.off]);
      expect(log.last.duration, const Duration(minutes: 90));
    });

    test('리뷰4 — 보이는 창 앞에서 시작한 자동 환기는 창 안 첫 재켜짐부터 한 줄', () {
      // 자정 전(창 밖) 시작 → 창 안 재켜짐·꺼짐. 창 안 재켜짐이 창 밖 머리에
      // 흡수되면 그날 "켜짐" 줄·마커가 통째로 사라진다.
      final from = t0.add(const Duration(minutes: 30));
      final reOn = t0.add(const Duration(minutes: 60, seconds: 5));
      final off = t0.add(const Duration(minutes: 150));
      final log = buildControlLog(
        commandRows: [
          row('fan_on', t0, source: 'auto', ms: 3600000),
          row('fan_on', reOn, source: 'auto', ms: 3600000),
          row('fan_on', reOn.add(const Duration(minutes: 60, seconds: 5)),
              source: 'auto', ms: 3600000),
          row('fan_off', off, source: 'auto', reason: 'auto_vent_end'),
        ],
        buckets: const [],
        visibleFrom: from,
      );
      expect(
          log.map((e) => e.state), [ControlLogState.on, ControlLogState.off]);
      expect(log.first.at, reOn);
      expect(log.first.auto, isTrue);
      expect(log.last.duration, off.difference(reOn));
    });

    test('합친 자동 환기의 꺼짐 줄에 델타가 남는다', () {
      final log = buildControlLog(commandRows: [
        row('fan_on', t0, source: 'auto', ms: 3600000),
        row('fan_on', t0.add(const Duration(minutes: 60, seconds: 5)),
            source: 'auto', ms: 3600000),
        row('fan_off', t0.add(const Duration(minutes: 90)),
            source: 'auto', reason: 'auto_vent_end'),
      ], buckets: [
        bucket(t0, t: 30, h: 85),
        bucket(t0.add(const Duration(minutes: 90)), t: 27, h: 70),
      ]);
      expect(log.last.reason, AutoEnvReason.ventEnd);
      expect(log.last.deltaTemperature, -3);
      expect(log.last.deltaHumidity, -15);
    });

    test('재명령이 5분 늦어도 합친다', () {
      final log = buildControlLog(commandRows: [
        row('fan_on', t0, source: 'auto', ms: 3600000),
        row('fan_on', t0.add(const Duration(minutes: 66)),
            source: 'auto', ms: 3600000),
      ], buckets: const []);
      expect(log.length, 1);
    });

    test('재시도로 6분 늦은 재켜짐도 합친다(서버 회신 Q4 상한)', () {
      final log = buildControlLog(commandRows: [
        row('fan_on', t0, source: 'auto', ms: 3600000),
        row('fan_on', t0.add(const Duration(minutes: 66, seconds: 30)),
            source: 'auto', ms: 3600000),
      ], buckets: const []);
      expect(log.length, 1);
    });

    test('끝난 뒤 10분 지나 새로 켠 자동 환기는 새 줄(서버 회신 Q4)', () {
      // 서버는 자동 환기가 끝나면 10분은 다시 켜지 않는다 — 그 뒤의 켜짐은
      // 이어진 게 아니라 새 자동 환기다.
      final log = buildControlLog(commandRows: [
        row('fan_on', t0, source: 'auto', ms: 3600000),
        row('fan_on', t0.add(const Duration(minutes: 70)),
            source: 'auto', ms: 3600000),
      ], buckets: const []);
      expect(log.length, 2);
    });

    test('사이에 사용자 명령이 끼면 합치지 않는다', () {
      final log = buildControlLog(commandRows: [
        row('fan_on', t0, source: 'auto', ms: 3600000),
        row('fan_on', t0.add(const Duration(minutes: 10)),
            source: 'app', ms: 1800000),
        row('fan_on', t0.add(const Duration(minutes: 50)),
            source: 'auto', ms: 3600000),
      ], buckets: const []);
      expect(log.length, 3);
    });

    test('자동 꺼짐 뒤 자동 켜짐은 새 줄', () {
      final log = buildControlLog(commandRows: [
        row('fan_on', t0, source: 'auto', ms: 3600000),
        row('fan_off', t0.add(const Duration(minutes: 20)), source: 'auto'),
        row('fan_on', t0.add(const Duration(minutes: 30)),
            source: 'auto', ms: 3600000),
      ], buckets: const []);
      expect(log.map((e) => e.state),
          [ControlLogState.on, ControlLogState.off, ControlLogState.on]);
    });

    test('다른 기기 명령(냉각팬·분무)은 자동 환기 묶음을 끊지 않는다', () {
      final log = buildControlLog(commandRows: [
        row('fan_on', t0, source: 'auto', ms: 3600000),
        row('fan2_on', t0.add(const Duration(minutes: 10)), source: 'app'),
        row('mist', t0.add(const Duration(minutes: 20)), source: 'app'),
        row('fan_on', t0.add(const Duration(minutes: 60, seconds: 5)),
            source: 'auto', ms: 3600000),
      ], buckets: const []);
      expect(log.where((e) => e.kind == MarkerKind.fan), hasLength(1));
    });

    test('자동 분무 직후 손 분무는 따로', () {
      final log = buildControlLog(commandRows: [
        row('mist', t0, source: 'auto', ms: 3000),
        row('mist', t0.add(const Duration(seconds: 5)),
            source: 'app', ms: 3000),
      ], buckets: const []);
      expect(log.map((e) => e.auto), [true, false]);
    });
  });
}
