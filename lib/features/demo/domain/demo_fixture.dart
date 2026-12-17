import 'dart:convert';

import '../../../shared/domain/control_log.dart';
import '../../my_cage/domain/telemetry_bucket.dart';

/// 번들 명령 한 건(`commands` 행에서 id류를 뺀 것).
typedef _DemoCommand = ({
  DateTime issuedAt,
  String action,
  Map<String, Object?>? payload,
  String? status,
  String? result,
  String? source,
});

/// 둘러보기(데모) 사육장 기록 — **합성** 30일 기록(`assets/demo/cage_month.json`,
/// JSON `synthetic: true`).
///
/// 실제 사용자 기록이 아니다. `tools/demo/generate_demo_cage.py`(고정 시드)가
/// 실제 사육장의 하루 모양과 크레스티드 게코 사육 정보 범위를 참고해 만들었다
/// (2026-12-17 사용자 결정, 계획서 Task 5b — 실제 기록엔 빈 칸 없는 7일이 없었다).
/// 데모 화면 전용이며 실제 사육장·목표값에는 쓰지 않는다.
///
/// [rebasedTo]는 **날짜만** 오늘로 옮기고 값은 바꾸지 않는다. 0 이하·null 값은
/// 실제 앱 파서([TelemetryBucket.fromJson])와 화면 규칙에 맡긴다.
class DemoCageFixture {
  /// 번들 자산 경로.
  static const assetPath = 'assets/demo/cage_month.json';

  /// 원본 기록의 시간대(KST). 기준일 문자열은 이 시간대의 날짜다.
  static const _sourceOffset = Duration(hours: 9);

  /// 기준일 자정의 순간. [parse] 직후에는 KST 기준일 자정, [rebasedTo] 뒤에는
  /// 기기 로컬 자정이다.
  final DateTime baseDay;

  /// 30분 칸(시간 오름차순). 기존 모델 그대로.
  final List<TelemetryBucket> buckets;

  final List<_DemoCommand> _commands;

  const DemoCageFixture._({
    required this.baseDay,
    required this.buckets,
    required List<_DemoCommand> commands,
  }) : _commands = commands;

  /// 번들 JSON을 읽는다. 모양이 어긋나면 [FormatException] — 번들 자산이라
  /// 조용히 빈 값으로 넘기지 않는다.
  factory DemoCageFixture.parse(String json) {
    final root = jsonDecode(json);
    if (root is! Map<String, Object?>) {
      throw const FormatException('demo fixture: root is not an object');
    }
    final baseDayText = root['base_day'];
    final baseDate =
        baseDayText is String ? DateTime.tryParse(baseDayText) : null;
    if (baseDate == null) {
      throw const FormatException('demo fixture: base_day missing');
    }

    final rawBuckets = root['buckets'];
    final rawCommands = root['commands'];
    if (rawBuckets is! List<Object?> || rawCommands is! List<Object?>) {
      throw const FormatException('demo fixture: buckets/commands missing');
    }

    final buckets = <TelemetryBucket>[
      for (final raw in rawBuckets)
        if (raw is Map<String, Object?>)
          TelemetryBucket.fromJson(raw)
        else
          throw const FormatException('demo fixture: bad bucket'),
    ]..sort((a, b) => a.bucket.compareTo(b.bucket));

    final commands = <_DemoCommand>[
      for (final raw in rawCommands) _parseCommand(raw),
    ]..sort((a, b) => a.issuedAt.compareTo(b.issuedAt));

    return DemoCageFixture._(
      baseDay: DateTime.utc(baseDate.year, baseDate.month, baseDate.day)
          .subtract(_sourceOffset),
      buckets: List.unmodifiable(buckets),
      commands: List.unmodifiable(commands),
    );
  }

  static _DemoCommand _parseCommand(Object? raw) {
    if (raw is! Map<String, Object?>) {
      throw const FormatException('demo fixture: bad command');
    }
    final issuedText = raw['issued_at'];
    final issuedAt =
        issuedText is String ? DateTime.tryParse(issuedText) : null;
    final action = raw['action'];
    if (issuedAt == null || action is! String) {
      throw const FormatException('demo fixture: command without time/action');
    }
    final payload = raw['payload'];
    String? text(Object? v) => v is String ? v : null;
    return (
      issuedAt: issuedAt,
      action: action,
      payload: payload is Map<String, Object?>
          ? Map<String, Object?>.unmodifiable(payload)
          : null,
      status: text(raw['status']),
      result: text(raw['result']),
      source: text(raw['source']),
    );
  }

  /// 기준일이 [now]의 로컬 날짜가 되도록 모든 시각을 같은 만큼 옮긴다.
  ///
  /// 옮기는 양 = `now의 로컬 자정 − baseDay`. 원본은 KST 벽시계라, 옮긴 뒤의
  /// **로컬** 벽시계가 원본 KST 벽시계와 같다(기기 시간대와 무관하게 15:00 칸은
  /// 15:00에 보인다). 값은 바꾸지 않는다.
  DemoCageFixture rebasedTo(DateTime now) {
    final localMidnight = DateTime(now.year, now.month, now.day);
    final shift = localMidnight.difference(baseDay);
    return DemoCageFixture._(
      baseDay: localMidnight,
      buckets: List.unmodifiable([
        for (final b in buckets)
          TelemetryBucket(
            bucket: b.bucket.add(shift),
            sampleCount: b.sampleCount,
            tValidCount: b.tValidCount,
            hValidCount: b.hValidCount,
            tAvg: b.tAvg,
            tMin: b.tMin,
            tMax: b.tMax,
            hAvg: b.hAvg,
            hMin: b.hMin,
            hMax: b.hMax,
          ),
      ]),
      commands: List.unmodifiable([
        for (final c in _commands)
          (
            issuedAt: c.issuedAt.add(shift),
            action: c.action,
            payload: c.payload,
            status: c.status,
            result: c.result,
            source: c.source,
          ),
      ]),
    );
  }

  /// [buildControlLog] 입력 형식의 명령 행(시간 오름차순).
  ///
  /// `id`는 번들에 없다 — 배열 순서를 0 채운 문자열로 넣어 같은 시각 정렬을
  /// 고정한다.
  List<Map<String, Object?>> get commandRows => [
        for (var i = 0; i < _commands.length; i++)
          {
            'id': i.toString().padLeft(4, '0'),
            'issued_at': _commands[i].issuedAt.toUtc().toIso8601String(),
            'action': _commands[i].action,
            'payload': _commands[i].payload,
            'status': _commands[i].status,
            'result': _commands[i].result,
            'source': _commands[i].source,
          },
      ];

  /// [now] 이하에서 시작한 마지막 **유효** 칸(온도·습도 평균 중 하나라도 0 초과).
  /// 빈 칸(센서 미보고)은 건너뛴다. 없으면 null — 값을 지어내지 않는다.
  TelemetryBucket? currentBucket(DateTime now) {
    bool valid(double? v) => v != null && v.isFinite && v > 0;
    for (final b in buckets.reversed) {
      if (b.bucket.isAfter(now)) continue;
      if (valid(b.tAvg) || valid(b.hAvg)) return b;
    }
    return null;
  }

  /// [day]의 로컬 자정~다음 자정 칸(빈 칸 포함). 오늘이면 [now] 뒤에 시작하는
  /// 칸을 자른다 — 실제 앱처럼 아직 오지 않은 시간을 그리지 않는다.
  List<TelemetryBucket> bucketsOn(DateTime day, DateTime now) {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    return [
      for (final b in buckets)
        if (!b.bucket.isBefore(start) &&
            b.bucket.isBefore(end) &&
            !b.bucket.isAfter(now))
          b,
    ];
  }

  /// [day]의 제어 기록. 실제 앱과 같은 [buildControlLog]를 쓰고, 보이는 창은
  /// 하루 시작 ~ `min(하루 끝, now)`다. 짝짓기용 앞선 명령은 전부 넘긴다.
  List<ControlLogEntry> logOn(DateTime day, DateTime now) {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    return buildControlLog(
      commandRows: commandRows,
      // now 뒤 칸은 아직 없는 기록이다 — 명령 시점 온습도 매칭에서 뺀다.
      buckets: [
        for (final b in buckets)
          if (!b.bucket.isAfter(now)) b,
      ],
      visibleFrom: start,
      visibleTo: end.isBefore(now) ? end : now,
    );
  }
}
