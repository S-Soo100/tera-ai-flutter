---
paths:
  - "lib/features/home/**"
  - "lib/features/my_cage/presentation/supabase_module_providers.dart"
  - "lib/features/my_cage/domain/device_command.dart"
  - "lib/features/my_cage/domain/telemetry_reading.dart"
  - "lib/shared/domain/actuator_marker.dart"
  - "lib/shared/domain/control_log.dart"
  - "lib/shared/domain/fan_actuator.dart"
  - "lib/core/config/feature_flags.dart"
---
# 사육장 제어 규칙

경위·수치·날짜: `docs/contracts/cage-control.md`. 절대 상태 명령, `cage_control_actions.dart` 경유, 히터 켜기 진입점 금지, 명령 매핑 두 곳은 CLAUDE.md에 있다.

데모(`features/demo`)는 명령을 보내지 않아 `cage_control_actions` 경유 대상이 아니다(2026-12-17).

## 제어 시트와 진입
- 제어 시트(`DeviceControlSheet`)에서 시작·정지는 전원 스위치가 한다. **꺼져 있을 때** 칩·슬라이더는 선택만 한다. 켜져 있을 때 다른 칩을 고르거나 슬라이더에서 손을 떼면 그 값으로 명령을 보낸다.
- 꺼진 환기팬은 시간 선택 → 시작으로 실행한다. 선택·취소만으로 명령을 보내지 않는다.
- 켜진 팬에서 이미 고른 칩을 다시 누르면 보내지 않는다. 실패하면 칩을 원복한다.
- 히터 타일은 켜짐·안전잠금일 때만 보인다(끄기·잠금 해제 진입점).
- 냉각팬: `FeatureFlags.coolFanEnabled`가 false면 이미 켜진 팬 끄기만 허용한다. fan2 미보고 보드는 타일·예약 목록에서 막는다.

## 확인 대기 (`control_pending.dart`)
- 명령은 `sendCageCommand(…, device:, expectOn:)`로 보낸다. 켜진 채 시간·밝기만 바꾸는 명령은 `expectOn: null`(ACK로 확인).
- 일괄 타이머가 도는 LED의 밝기만 바꿀 때는 새 실행으로 보내지 않는다. 그 실행의 `source_id`(`DeviceRunState.bulkRunId`)와 남은 시간을 함께 싣는다. 안 그러면 그 사육장만 일괄 실행에서 빠지고 서버의 예약 건너뛰기도 풀린다(2026-12-24 서버 합의).
- 대기 중에는 스위치·타일을 목표 상태 + shimmer로 그리고 **그 사육장의 제어 전체를 잠근다**(사용자 결정). 다른 제어 대기 중인 타일은 흐리게.
- 거절(`busy`/`error`)·미전달(`no_ack`/`expired`/`lost`)은 즉시 안내하고 원위치한다. ACK는 됐는데 상태 보고만 늦으면 조용히 해제한다.
- 8초 무ACK는 "실행되지 않았다"가 아니라 "응답이 늦어요"(`ControlOutcome.unconfirmed`)다.
- 시트·홈 제어 안내에 **스낵바를 쓰지 않는다.** 제어 시트가 루트 모달이라 스낵바는 시트 뒤에 그려진다. `ControlFeedback`을 쓴다(분무 '실행 취소' 포함).
- 연결 판정 `moduleLinkProvider`는 그 기기의 실시간 `is_online`(`deviceLinkStatusProvider`)을 본다. 목록 첫 기기·앱 시작 스냅샷으로 판정하지 않는다. `ModuleLink`가 unknown이면 "확인 중"으로 그리고 제어는 계속 막는다.

## 분무
- `mist` + `payload.duration_ms`만 보낸다. **OFF는 보내지 않는다**(펌웨어가 스스로 끈다). 앱에서 지연 OFF로 펄스를 흉내 내지 않는다.
- 흐름은 시간 칩 → "1회 분사 시작" → 2초 실행 취소 창 → 분사. 선택지는 3/5/9초(기본 3초, 기기별 기억 `MistChoiceStore`).
- 즉시 분무는 명령 한 번(`kMistServerSupportsLong=true`). 3초 이어 보내기 경로(`sendMistWith`·`mistRunProvider`)는 되돌림용으로 남겨 둔다.
- 예약은 3·5초만. 9초 예약은 서버 `e2eba29` 운영 배포 확인 뒤 `kMistSchedulesSupportLong`을 켠다(그 전엔 400).
- 잠금은 분사 시간 + 3초(`MistLock.lockFor`). 8초 무응답이면 두 번 분사되지 않게 30초(`MistLock.unconfirmedHold`).
- 과거 `relay_toggle` 이력은 분무로 해석한다. 제어 기록은 이어진 분무를 한 줄로 합친다(`kMistChainGap`, `source='timer'` 이음 행은 더하지 않음).
- `capabilities.mist_max_ms`는 앱이 읽지 않는다.

## LED
- 밝기 슬라이더는 `Device.ledDimmable`이 true인 보드만. 펌웨어가 capabilities를 보고하지 않아 전 기기가 `relay`로 백필돼 있다. 앱은 분기만 갖고 기다린다.
- LED 실상태는 `telemetry.led`/`led_brightness`만 본다. 구 펌웨어(`unavailable`)는 "모름"으로 그리고 켜기/끄기 버튼을 둘 다 내놓는다. 로컬 추측 금지.

## 팬 타이머
- `fan_on` + `payload.duration_ms`(최대 2h). 자동 OFF는 펌웨어, 취소는 `fan_off`. 릴레이 히터(`heater_on`) 타이머는 미지원.
- **fan2 히터(전기장판, 허브 전용, 2026-11-30)**: `fan2_on` + `duration_ms`. 새 허브(`capabilities.fan2_timer_max_ms` int>0)는 6·8·12시간 중 상한 이하, 옛 허브는 1·2시간, 둘 다 + 계속(duration 없음). 기본은 가장 짧은 시간. 켤 때 확인 모달 없음(2026-12-03 사용자 결정, 과열 경고는 시트 권장사양 문구), 끄기는 확인 없음. **켜진 동안 시간 칩 잠금** — 타이머 중 시간 있는 `fan2_on`은 busy로 무시되고, 계속 중 시간 있는 on·타이머 중 시간 없는 on은 상태를 바꾼다. 허브 아닌 기기는 비활성(`heaterAvailableProvider`). 경위 `docs/superpowers/plans/2026-11-30-fan2-heater-timer.md`.
- 진행 표시는 타일 부제 카운트다운이다. 홈 상단 타이머 칩(구 `RunningTimerChip`, 2026-11-21 코드 삭제)을 되살리지 않는다.
- 남은 시간은 서버 상태가 아니라 `commands` 이력의 `issued_at + duration_ms`로 계산한다(`RunningTimer.fanTimerFrom`).
- 미ACK(`pending`/`sent`) 명령은 발행 15초(`kCommandAckGrace`)까지만 인정한다. `sent`는 publish 성공일 뿐이고 단절 중 명령은 영영 전달되지 않는다.
- 최신 유효 팬 명령이 `source='auto'`(서버 자동 환기)면 타이머가 아니다.

## 예약
- 쓰기는 REST만(`schedule_repository.dart`). 직결 INSERT는 RLS를 통과하지만 `next_run_at`이 없어 영영 안 돈다. `next_run_at`은 UTC라 `.toLocal()` 한 번만.
- 예약 액션은 절대 명령만 고를 수 있다. `*_toggle` 예약과 off+guard는 서버 400. 가드는 on쪽에만 건다.
- 구간 예약은 같은 `pair_id`로 on/off 2건(`addSpan`). 토글·수정도 두 행을 함께 바꾼다(`setPairEnabled`/`updateSpanTiming`). off가 실패하면 on을 원래 값으로 되돌린다. 삭제 뒤엔 목록을 다시 조회한다.
- 반쪽 켜짐(on만 enabled)은 **켜짐+경고**로 그린다. OFF로 숨기면 안 꺼지는 히터를 감춘다.
- 예약 목록 줄마다 마지막 실행 결과를 보인다(`scheduleLastRunsProvider`). 일괄 제어로 건너뛴 예약(`result='bulk_skipped'`, `source='guard'`)은 실패가 아니라 "일괄 제어로 건너뜀"으로 적는다.
- 예약 쓰기와 되돌리기 규칙은 `ScheduleWriter` 한 벌이다. 통합제어 화면(스위치 `INTEGRATED_CONTROL`)은 `schedule_flow.dart`를 거친다. 순서는 새 예약 → 기기 끄기 → 옛 예약 빼기이고, **끄지 못한 기기의 옛 예약은 남긴다**(도는 회차를 끝낼 끄기 예약이 거기 있다).

## 통합제어 (스위치 `INTEGRATED_CONTROL`, 기본 꺼짐)
결정·경위: `docs/contracts/cage-control.md`의 같은 이름 절. 스위치가 꺼진 앱은 옛 홈·시트·예약 화면 그대로다.
- 스위치는 `integratedControlProvider`로만 읽는다. 켜는 조건은 `docs/design-audits/2026-12-22-integrated-control/RESULTS.md`의 출시 확인표가 모두 '확인'일 때다. `kBulkCommandSource`는 서버가 `bulk`를 받기 전에 바꾸지 않는다(명령이 전부 거절된다).
- 새 진입점(카드 아이콘, 일괄 시트)도 전송은 `cage_control_actions.dart`를 거친다. 여러 대는 `bulk_control.dart`가 기기마다 한 건씩 보낸다. 다시 보내기는 사용자가 마지막으로 원한 것을 뒤집지 않는다.
- 타이머가 도는 동안과 예약 작동 중에는 시간을 잠근다. 고른 기기가 모두 '계속'이면 따로 켠 것이어도 일괄 시트에서 시간을 바꿀 수 있고, 바꾸면 새 일괄 실행으로 묶는다(2026-12-28). 일부만 바뀌면 고른 기기를 모두 선택에 남긴다 — 실패한 기기가 켜진 채 끄기 대상에서 빠지면 안 된다. 자동 환기로 켜진 기기가 섞이면 잠근다. 온열 매트는 켜져 있으면 늘 잠근다. 끄기는 언제나 허용한다.
- 한 번의 일괄 실행은 `commands.source_id`(앱이 만든 uuid)로 묶는다. 시트의 구성원·남은 시간은 이 이력에서 읽고 폰에 저장하지 않는다.
- 예약은 사육장마다 따로다. 한 사육장 화면에서 바꾸면 그 사육장 행에만 쓴다. 저장·켜기 전에 목록을 서버에서 새로 읽는다.
- 일괄 제어와 예약이 겹치면 **무조건 묻는다**(사용자 결정 R28). 판단은 `overlap_notice.dart` 한 곳이고 서버 `bulk_resume`과 같아야 한다 — 한쪽만 바꾸지 않는다. "예약대로 이어집니다"는 서버 배포 확인과 `BULK_SOURCE=bulk` 뒤에만 공개한다.
- 새 화면에 릴레이 히터 줄·잠금 표시·"히터" 글자를 넣지 않는다.
- 카드 홈은 사육 모듈이 2대 이상 30대 이하일 때만이고 하단 탭바가 없다. 라이브는 가운데 카드 하나만 켠다.

## 화면
- 연결이 끊긴(`ModuleLink.offline`) 사육장의 기기는 마지막 보고로 켜짐·꺼짐을 말하지 않는다. 흐린 꺼짐 그림 + "상태 모름"이다(2026-12-29 사용자 결정, 카드 홈·지금 홈 공통).
- 못 하는 이유를 화면에서 밝힌다(정지형 가드·히터 타이머 각주, `DeviceOfflineNotice`). 회색 버튼만 두지 않는다.
- `lcd_bitmap`/`lcd_clear`는 차트 마커·제어 기록에서 의도적으로 제외한다(액추에이터 동작이 아님).
- LCD 문구 = 사육장 이름(그룹이면 그룹 이름, 그룹 밖이면 기기 이름. 10자·중복 금지). 이름을 저장하는 곳은 저장 뒤 `LcdNameSync.request`를 거친다(LCD를 직접 보내지 않는다). 꺼져 있어도 이름은 저장한다. 그룹 빼기·삭제는 LCD를 그대로 둔다. 대기열은 앱을 켤 때·복귀할 때·홈에서 보는 기기가 켜질 때만 처리한다 — 주기 확인(타이머)을 되살리지 않는다(2026-12-18 사용자 결정).
