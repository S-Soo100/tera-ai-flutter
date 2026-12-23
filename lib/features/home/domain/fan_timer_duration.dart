/// 팬 일회성 타이머 길이 (PRD §4.2.1).
///
/// `fan_on` + `payload.duration_ms`로 보내면 **펌웨어가 시간 뒤 자동 OFF**한다
/// — 앱이 ON→지연 OFF로 흉내내면 앱이 백그라운드로 가는 순간 팬이 계속 돈다.
/// 계약 상한 2h(7,200,000ms), 취소는 `fan_off`
/// (`docs/backend-handoff-2026-08-14-summary.md` §1.3).
///
/// fan2 단자의 히터(전기장판, 2026-11-30 최종 사양)도 같은 타입을 쓴다 —
/// 허브 0.5.40+는 `capabilities.fan2_timer_max_ms`(12시간) 이하, 옛 허브는
/// 2시간 이하. 선택지는 [heaterChoices], 환기팬은 [ventilationChoices].
enum FanTimerDuration {
  m10(10),
  m30(30),
  h1(60),
  h2(120),
  h3(180),
  h6(360),
  h8(480),
  h12(720);

  const FanTimerDuration(this.minutes);

  final int minutes;

  Map<String, dynamic> get payload => {'duration_ms': minutes * 60000};

  /// 칩 라벨 i18n 키. `home_timer_10m` / `home_timer_1h` 식.
  String get labelKey =>
      minutes < 60 ? 'home_timer_${minutes}m' : 'home_timer_${minutes ~/ 60}h';

  /// 환기팬 시트 칩(10분·30분·1시간·2시간) — 계약 상한 2h.
  static const ventilationChoices = [m10, m30, h1, h2];

  /// LED 시간 선택지(30분·1·2·3시간 중 상한 이하, 2026-12-23 사용자 결정).
  /// 시간이 되면 서버가 끈다. [ledTimerMaxMs]가 null이면 그 기능이 없는 기기라
  /// 빈 목록이고, 화면은 시간 줄을 그리지 않는다 — 시간을 보내도 꺼지지 않는다.
  static List<FanTimerDuration> ledChoices(int? ledTimerMaxMs) => [
        if (ledTimerMaxMs != null)
          for (final d in const [m30, h1, h2, h3])
            if (d.minutes * 60000 <= ledTimerMaxMs) d
      ];

  /// 히터(fan2) 시간 선택지(최종 사양 2026-11-30 §1). [fan2TimerMaxMs]가 있으면
  /// (새 허브) 6·8·12시간 중 상한 이하, 없으면(옛 허브) 1·2시간. "계속"은
  /// 여기 넣지 않는다(null). 기본 선택은 이 목록의 첫 값(가장 짧은 시간).
  static List<FanTimerDuration> heaterChoices(int? fan2TimerMaxMs) {
    if (fan2TimerMaxMs == null) return const [h1, h2];
    final long = [
      for (final d in const [h6, h8, h12])
        if (d.minutes * 60000 <= fan2TimerMaxMs) d
    ];
    if (long.isNotEmpty) return long;
    // 상한이 6시간 미만으로 보고되면 "계속"만 남기지 않는다 — 자동으로 꺼지는
    // 짧은 타이머가 안전하다(메인 검증 2026-11-30).
    final short = [
      for (final d in const [h1, h2])
        if (d.minutes * 60000 <= fan2TimerMaxMs) d
    ];
    // 1시간 미만 상한은 비정상 보고로 보고 옛 허브 기준(1·2시간)으로 둔다 —
    // 빈 목록이면 "계속"만 남고 예약 편집기가 first에서 깨진다.
    return short.isNotEmpty ? short : const [h1, h2];
  }
}
