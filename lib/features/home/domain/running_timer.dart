import '../../../shared/domain/fan_actuator.dart';
import '../../my_cage/domain/actuator_state.dart';

/// 발행 후 이 시간 안에 ACK가 안 오면 "기기에 닿지 않은 명령"으로 본다.
///
/// mist 블랙아웃(2026-09-07 핸드오프)으로 유실된 명령은 서버에 **영영
/// `sent`로 남는다** — `pending`→`expired` TTL은 있어도 `sent`에는 만료가
/// 없다(실DB 3건 실증). 정상 ACK는 1~3초에 온다. 서버가 `sent` 만료를
/// 구현하면(핸드오프 §2) 이 휴리스틱은 서버 상태 기반으로 교체한다.
const kCommandAckGrace = Duration(seconds: 15);

/// 팬 타이머 판정([RunningTimer.fanTimerFrom])에 쓰는 `commands` 컬럼.
///
/// 칩(`runningTimersProvider`)과 앱 열 때 알림 재동기화
/// (`FanTimerNotificationResync`)가 **같은 상수**로 읽는다 — 한쪽만 `source`를
/// 빠뜨리면 화면과 알림이 타이머 유무를 다르게 말한다. `source`는 서버 자동
/// 환기 명령을 가려내려고 넣었다(2026-11-05). `source_id`는 예약·일괄 실행을
/// 가리킨다(`ActuatorActivity`).
const kFanTimerColumns =
    'id, device_id, action, status, result, payload, issued_at, source, source_id';

/// PRD §4.2.1 진행 중 타이머 칩의 데이터 모델.
///
/// 서버에 타이머 상태 테이블은 **없다**(A안 확정, 2026-08-14 핸드오프 §1.3).
/// `fan_on` + `duration_ms`를 보내면 펌웨어가 스스로 끄고, 진행 중 여부는
/// `commands` 이력에서 `issued_at + duration_ms`로 계산한다 — 그래서
/// 다기기에서도 같은 값이 나온다. 배선은 [fanTimerFrom].
class RunningTimer {
  final String id;
  final String deviceId;

  /// 액추에이터 i18n 키. 기존 `module_actuator_*` 키를 그대로 쓴다.
  final String actuatorLabelKey;

  /// 사용자가 건 타이머 길이(분). 칩 문구 `팬 30분 타이머 가동 중`의 30.
  final int durationMinutes;

  final DateTime endsAt;

  const RunningTimer({
    required this.id,
    required this.deviceId,
    required this.actuatorLabelKey,
    required this.durationMinutes,
    required this.endsAt,
  });

  /// 남은 시간. 만료됐으면 [Duration.zero] — 음수 카운트다운을 막는다.
  Duration remaining(DateTime now) {
    final d = endsAt.difference(now);
    return d.isNegative ? Duration.zero : d;
  }

  bool isActive(DateTime now) => remaining(now) > Duration.zero;

  /// 발행 시각(근사) — [endsAt] − [durationMinutes]. 분 미만은 버린다.
  DateTime get startedAt => endsAt.subtract(Duration(minutes: durationMinutes));

  /// 히터(fan2) 이력 타이머가 실제로는 꺼진 것인가(최종 사양 2026-11-30 §5).
  ///
  /// 재부팅하면 펌웨어 타이머가 사라지고 `telemetry.fan2`는 OFF가 되지만
  /// `commands` 이력은 남아 최대 12시간 가짜 카운트다운·완료 알림이 남는다.
  /// 텔레메트리가 OFF로 확인됐고([fan2] == off), 명령 확인 대기 중이 아니고
  /// ([pending]), 발행한 지 [kCommandAckGrace]가 지났으면(ACK 뒤 상태 보고가
  /// 늦은 몇 초를 재부팅으로 오인하지 않게) true.
  bool staleByTelemetry(ActuatorState? fan2,
          {required bool pending, required DateTime now}) =>
      fan2 == ActuatorState.off &&
      !pending &&
      isActive(now) &&
      now.difference(startedAt) > kCommandAckGrace;

  /// [rows](최신순) 중 [actions]에 드는 **최신 유효 명령** 한 행. 없으면 null.
  ///
  /// 타이머 판정([fanTimerFrom])과 "누가 켰나" 판정(`ActuatorActivity`)이 이
  /// 한 벌을 쓴다 — 거르는 규칙이 갈리면 화면끼리 다른 말을 한다. 거절·만료·
  /// `busy`/`error`·유예([kCommandAckGrace]) 초과 미ACK는 없는 명령이다.
  static Map<String, dynamic>? latestEffective(
    List<Map<String, dynamic>> rows,
    DateTime now, {
    required List<String> actions,
  }) {
    for (final r in rows) {
      if (!actions.contains(r['action'])) continue;
      final status = r['status'] as String?;
      if (!const ['acked', 'pending', 'sent'].contains(status)) continue;
      // ACK는 수신 확인일 뿐이다. busy/error인 명령은 팬을 켜거나 끄지 못했다.
      if (status == 'acked' && r['result'] != 'ok') continue;
      final issuedAt = DateTime.tryParse('${r['issued_at']}')?.toLocal();
      if (status != 'acked' &&
          issuedAt != null &&
          now.difference(issuedAt) > kCommandAckGrace) {
        continue; // 미ACK 유예 초과 — 기기에 닿지 못한 명령.
      }
      return r;
    }
    return null;
  }

  /// `commands` 이력 → 진행 중 팬 타이머 (A안: `issued_at + duration_ms`).
  ///
  /// [rows]는 fan 계열(`fan_on`/`fan_off`/`fan_toggle`) 명령을 **`issued_at`
  /// 내림차순**으로 담는다. 최신 유효 명령이 duration 붙은 `fan_on`이고 아직 안
  /// 끝났을 때만 타이머다 — 그 뒤에 off/toggle이 왔으면 취소된 것이고,
  /// `rejected`/`expired`는 기기에 닿지 않았으니 없는 셈 친다.
  ///
  /// `pending`/`sent`는 [kCommandAckGrace] **안에서만** 타이머로 본다 —
  /// 발행 직후 칩이 바로 떠야 사용자가 "걸렸다"를 확인하지만, 유예를 넘긴
  /// 미ACK는 mist 블랙아웃으로 유실돼 영영 `sent`로 남은 명령이다(2026-09-07).
  /// 그걸 계속 타이머로 치면 **실제로는 안 도는 팬**을 카운트다운한다.
  /// 유예 초과 미ACK는 fan_off여도 없는 셈 친다(대칭) — 유실된 off가 이전의
  /// 정상 타이머를 가짜로 취소하는 것도 막는다.
  ///
  /// 최신 유효 명령이 `source == 'auto'`(서버 자동 환기, 2026-11-05 계약)면
  /// 사용자 타이머가 아니다 → null. 서버는 자동 환기를 1시간짜리 `fan_on`으로
  /// 내는데, 이걸 타이머로 치면 사용자가 걸지 않은 카운트다운과 "타이머 끝"
  /// 알림이 뜬다. 그 아래의 사용자 타이머도 살리지 않는다 — 자동 명령이 팬
  /// 상태를 덮어썼으니 이전 타이머는 끝난 셈이다. 출시 스위치와 무관하다:
  /// 다른 폰에서 자동을 켜도 이 폰의 이력에 자동 행이 온다.
  static RunningTimer? fanTimerFrom(
    List<Map<String, dynamic>> rows,
    DateTime now, {
    FanActuator actuator = FanActuator.ventilation,
  }) {
    final r = latestEffective(rows, now, actions: actuator.actions);
    if (r == null) return null;
    if (r['source'] == 'auto') return null; // 서버 자동 환기 — 사용자 타이머 아님.
    if (r['action'] != actuator.onAction) return null;
    final payload = r['payload'];
    final ms = payload is Map ? (payload['duration_ms'] as num?) : null;
    if (ms == null) return null;
    final issuedAt = DateTime.tryParse('${r['issued_at']}')?.toLocal();
    if (issuedAt == null) return null;
    final t = RunningTimer(
      id: '${r['id']}',
      deviceId: '${r['device_id']}',
      actuatorLabelKey: actuator.labelKey,
      durationMinutes: ms.toInt() ~/ 60000,
      endsAt: issuedAt.add(Duration(milliseconds: ms.toInt())),
    );
    return t.isActive(now) ? t : null;
  }
}

/// 타일 부제용 짧은 카운트다운 — Figma 타일 "30m 56s 뒤 꺼짐", "1h 20m 뒤 꺼짐"
/// (1107:7995 Button/Enabled). 시간이 있으면 초는 생략한다.
String formatCountdownShort(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  if (h > 0) return '${h}h ${m}m';
  if (m > 0) return '${m}m ${s}s';
  return '${s}s';
}
