# 히터(fan2) 켜기 방식 — 6·8·12시간 + 계속 켜기 구현 계획서

- 작성 2026-11-30, 트랙 **Critical**(lib 6곳 이상, 기존 동작 변경, 히터 = 생명 직결)
- 상태: `/검수` 전 → 사용자 승인 전. 구현하지 않음
- 경위·회신 원문 요약: `docs/superpowers/plans/2026-11-27-fan2-heater.md`

## 목표
허브 기기의 fan2 단자에 연결한 USB 전기장판(히터)을 **6시간 · 8시간 · 12시간 · 계속 켜기** 중에서 골라 켠다. 지금의 30분/1시간/2시간 냉각팬 타이머를 대체한다.

## 이미 끝난 것 (main)
- 0.188.0 아이콘(Figma Asset_v2 `local_fire_department`/`mode_heat_off`), 0.188.1 이름 "히터", 0.188.2 허브 아닌 기기는 히터 칸 비활성화(`heaterAvailableProvider` = 플래그 && `capabilities.hub`).

## 확정 사실 (관훈님 회신 2026-11-27·11-30, 펌웨어 코드 기준, 실기 미시험)
1. `fan2_on` + `duration_ms` → 그 시간 뒤 펌웨어가 끔. 상한: 허브 0.5.40+ = 12시간(43,200,000), 옛 허브 = 2시간(넘는 값은 ACK ok 후 2시간에 꺼짐).
2. `fan2_on`에 `duration_ms` 없음 → 끌 때까지 켜짐. 타이머 중에 보내면 타이머 취소 + 계속 켜짐.
3. 타이머 중 `duration_ms` 있는 `fan2_on` → **busy 무시**. 바꾸려면 `fan2_off` → `result = ok` 확인 → `fan2_on`. busy면 한 번만 재전송.
4. 성공 판정은 `result = ok`(`status = acked`에는 busy 거절도 포함). 앱의 `sendCageCommand`는 이미 `ControlOutcome.ok`(acked+ok)일 때만 true를 돌려준다.
5. 연결이 끊기면 켜진 채 남고 원격으로 끌 수 없다(명령 10초 만료). 온도 상한 차단 없음.
6. 재부팅 → 꺼짐, 타이머 소멸, `telemetry.fan2` OFF. 서버 재부팅 복원은 **시간 없는** 예약만.
7. 기기 구분 `devices.capabilities`: `hub` 없음 = nano(비활성, 완료) / `hub: true` + `fan2_timer_max_ms` 없음 = 옛 허브 / `fan2_timer_max_ms: 43200000` = 새 허브. 운영 허브 5대는 전부 옛 펌웨어, OTA 날짜 미정.

## 가정
- 확인: 위 1~7(회신 문서). `sendCageCommand` 반환 의미(코드 `cage_control_actions.dart:97`, `control_pending.dart:49`).
- 미확인: 실기 동작 전부. `fan2_timer_max_ms` 값이 43200000이 아닌 다른 수로 올 가능성 → 값 자체를 상한으로 쓴다(아래).

## 설계
### D1. 지원 시간 계산 (도메인, 순수 함수)
- `Device.fan2TimerMaxMs` = `capabilities['fan2_timer_max_ms']`(int, 없으면 null).
- 히터 시간 선택지 `HeaterDuration { h6, h8, h12 }` + 계속(null). **선택지 노출 = `minutes*60000 <= fan2TimerMaxMs`**. null(옛 허브)이면 시간 선택지 없음 → 계속 켜기만.
- 옛 허브 시트에는 "기기 펌웨어를 업데이트하면 6·8·12시간 타이머를 쓸 수 있어요" 한 줄.

### D2. 제어 시트 (히터 = `ScheduleDevice.cool`)
- 칩 줄: `6시간 · 8시간 · 12시간 · 계속`(환기팬 줄과 같은 칩 문법). 아이스팩 안내·"N 뒤" 종료 칩 제거.
- 시드: 진행 중 타이머 → 그 길이, 켜짐(타이머 없음) → 계속, 꺼짐 → 직전 저장값(없으면 **계속**? → 사용자 결정 U1).
- 선택만으로는 보내지 않는다(2026-09-14 결정 유지). 스위치 켜기 = 선택값으로 켜기.

### D3. 켜기 확인 (2단)
- 꺼진 히터를 켤 때마다 확인 모달(`showVivaModal`). 문구:
  - 시간: "히터를 {6시간} 켤까요? 과열은 개체에 위험하니 온도 변화를 지켜봐 주세요."
  - 계속: 위 + "끌 때까지 계속 켜져 있어요. 기기 연결이 끊기면 앱에서 끌 수 없어요."
- 끄기는 확인 없이 바로 `fan2_off`.
- 켜진 채 시간 칩을 바꿀 때도 확인을 받는다(계속으로 바꿀 때 특히).

### D4. 켜진 채 시간 바꾸기 (`startFan` 히터 경로)
| 현재 | 새 선택 | 보내는 것 |
|---|---|---|
| 타이머 중 | 다른 시간 | `fan2_off` → ok면 `fan2_on`+duration. on이 busy면 1회 재전송 |
| 타이머 중 / 계속 | 계속 | `fan2_on`(duration 없음) 한 번 |
| 계속 | 시간 | `fan2_off` → ok → `fan2_on`+duration (계속 중 시간 on이 busy인지 미확인 → 안전하게 끄고 켬) |
- off는 성공했는데 on이 최종 실패하면 **히터는 꺼진 상태**다 → "히터가 꺼졌어요. 다시 켜 주세요" 안내 + 칩을 이전 값으로 되돌리지 않고 꺼짐으로 표시.
- 환기팬(fan)은 이번 범위 밖(같은 busy 문제가 있는지 관훈님 확인 필요 — 후속).

### D5. 타이머 표시·완료 알림
- 타일 카운트다운 `formatCountdownShort`가 시간 단위(예: 11:58)를 쓰는지 확인하고 필요하면 `h:mm`.
- 완료 알림 문구 `notif_cooling_timer_done_body`를 분 → "설정한 {6시간}이 지났어요. 히터가 꺼졌는지 확인해 주세요."
- 옛 허브: 앱이 시간을 보내지 않으므로 2시간 절단 문제는 생기지 않는다.

### D6. 예약
- 히터 시간 예약 칩 `coolDurations` [30,60,120] → [360,480,720], 기기 `fan2TimerMaxMs` 이하만. 옛 허브는 시간 예약 칩 없음 → **구간 예약(켜기/끄기 두 건)만**.
- 기존 30/60/120분 예약(사육장 14의 꺼진 1건)은 목록에 그대로 보이고, 수정 시 칩 미선택으로 저장 잠김(기존 동작).

### D7. 기록·차트 배지
- 36/28px 배지에 Figma 자산이 없다 → 사용자 결정 U2.

## 바꿀 파일
| 파일 | 내용 |
|---|---|
| `lib/features/my_cage/domain/device.dart` | `fan2TimerMaxMs` |
| `lib/features/home/domain/heater_duration.dart`(신규) | 6/8/12 + 지원 판정 |
| `lib/features/home/domain/schedule_device.dart` | 히터 예약 시간 360/480/720 |
| `lib/features/home/presentation/home_control_providers.dart` | 현재 기기 `fan2TimerMaxMs` provider |
| `lib/features/home/presentation/widgets/device_control_sheet.dart` | 히터 칩 줄·시드·안내 |
| `lib/features/home/presentation/cage_control_actions.dart` | 히터 켜기 확인, off→on 순서, busy 1회 재전송 |
| `lib/features/home/presentation/widgets/schedule_editor_sheet.dart` | 예약 칩·옛 허브 분기 |
| `lib/shared/domain/fan_timer_notification_plan.dart`·`assets/l10n/ko.json` | 알림 문구·라벨 |
| 테스트 | 아래 |
| `.claude/rules/cage-control.md`, `docs/contracts/cage-control.md`, CLAUDE.md "히터 켜기 진입점 보류" 문구 | 규칙 갱신 |

## 유저 체험 시뮬레이션
1. (새 허브) 홈 "히터 꺼짐" 탭 → 시트: 전원 스위치, 칩 `6시간 8시간 12시간 계속`(직전 값 선택됨).
2. 8시간 칩 → 선택만 바뀜. 스위치 켜기 → 모달 "히터를 8시간 켤까요? …" → [켜기] → 타일 shimmer → 기기 ok → "히터 8시간 타이머 켜짐", 타일 부제 "7:59 남음".
3. 켜진 채 계속 칩 → 모달(연결 끊김 경고 포함) → `fan2_on`(시간 없음) → "히터 켜짐 (계속)".
4. 켜진 채 12시간 칩 → 모달 → `fan2_off` ok → `fan2_on`+12h ok → "히터 12시간 타이머 켜짐". on 실패 시 "히터가 꺼졌어요. 다시 켜 주세요".
5. 스위치 끄기 → 확인 없이 `fan2_off`.
6. (옛 허브) 시트에 칩 없음, "펌웨어를 업데이트하면 6·8·12시간…" 한 줄. 스위치 켜기 → 계속 켜기 모달.
7. (nano) 타일 "비활성화"(완료된 0.188.2 동작).

## 실패 시나리오
- off→on 사이 실패로 히터가 꺼진 채 남음 → 사용자는 켜진 줄 앎 → 저체온. 대책: 명시 안내 + 타일은 텔레메트리 기준 꺼짐.
- 계속 켜기 중 연결 끊김 → 끌 수 없음 → 과열. 대책: 확인 모달 경고(펌웨어 차단은 범위 밖).
- `fan2_timer_max_ms`를 잘못 읽어 옛 허브에 12시간 칩 노출 → 2시간에 꺼짐 → 저체온. 대책: 값 없거나 숫자 아니면 옛 허브로 처리, 테스트.
- 액션 매핑 누락 시 기록·차트에서 사라짐 → 기존 `fan2_*` 매핑 유지(새 action 없음).
- 재부팅 시 타이머·계속 모두 꺼짐 → 앱 표시는 텔레메트리 따라감(추가 작업 없음).

## 검증 방법 (구현 전 확정)
- `flutter analyze` 에러 0, `flutter test` 전체.
- 새/수정 테스트:
  - 도메인: `fan2TimerMaxMs` 파싱(없음/숫자/문자열), 선택지 노출(null→없음, 43200000→6·8·12, 28800000→6·8).
  - 시트: 새 허브 칩 4개·옛 허브 칩 없음+안내, 시드.
  - 액션: 켜기 확인 취소 시 미전송, 시간 켜기 payload, 계속 = payload 없음, 타이머 중 시간 변경 = off 후 on 순서, on busy 1회 재전송, off 실패 시 on 미전송, on 최종 실패 안내.
  - 예약: 칩 360/480/720, 옛 허브 시간 칩 없음.
  - 알림 문구 시간 단위.
- 사용자만 확인 가능: 새 펌웨어 허브 실기에서 6~12시간 유지·취소·시간 변경, 옛 허브 계속 켜기.

## 사용자가 정할 것
- U1. 꺼진 히터를 처음 열 때 기본 선택: **6시간(추천 — 끄는 걸 잊어도 스스로 꺼짐)** / 계속.
- U2. 기록·차트 작은 배지(36/28px): 40px Figma 아이콘 축소 사용(추천, 디자이너 확인 전 임시) / 디자이너 대기.
- U3. 배포 시점: 앱을 먼저 내도 운영 허브 5대는 계속 켜기만 보임(OTA 뒤 자동으로 6·8·12 노출). 먼저 배포(추천) / OTA 맞춰 배포.

## /검수 반영 (2026-11-30, 보고서 `reports/2026-11-30-fan2-heater-timer-review-final.md`)
- **D4 삭제(사용자 결정):** 히터가 켜진 동안 시간 칩을 잠근다. 바꾸려면 끄고 다시 켠다. off→on 연쇄·busy 재전송·중간 실패 처리는 만들지 않는다.
- **U1 결정:** 기본 선택은 가장 짧은 시간(새 허브 6시간, 옛 허브는 관훈님 회신 후 확정).
- **옛 허브 선택지:** 관훈님 회신 대기(제안: 1·2시간 + 계속). 예약도 2시간 이하 duration 예약 유지 제안(구간 예약은 끄기 유실 시 무기한 켜짐).
- **추가:** 텔레메트리 `fan2`가 OFF면 히터 카운트다운 숨김·완료 알림 취소(재부팅 가짜 카운트다운 방지).
- **추가:** 완료 알림을 시간 단위로 — `ScheduleFanDone`·서비스 문구 조립부까지 수정.
- **타입:** `FanTimerDuration`에 h6/h8/h12를 더해 재사용(새 타입 만들지 않음), i18n `home_timer_6h/8h/12h` 추가, Hive 직전값이 선택지에 없으면 기본값.
- **파싱:** `fan2_timer_max_ms`는 int > 0만 인정, 그 밖은 옛 허브.
- **CLAUDE.md:** "히터 켜기 진입점 보류"는 `heater_on` 릴레이 얘기라 지우지 않고, fan2 히터는 별개라고 적는다.
- **바꿀 파일 추가:** `routine_settings_screen.dart`, `fan_timer_duration.dart`, `cage_control_grid.dart`, `running_timer_chip.dart`, `fan_timer_notification_service.dart`, 관련 테스트.
- **확인 항목:** 기록·차트 라벨(`MarkerKind.cooling`)이 "히터"로 보이는지, capabilities 갱신이 앱 재시작 없이 반영되는지.
- 유저 시뮬레이션의 남은 시간 표기는 `7h 59m`(기존 `formatCountdownShort`).
- 관훈님 질문 발송(2026-11-30): 옛 허브 1·2시간 허용, capabilities 기록 시점, 예약 duration 전달, busy 시 기존 타이머 유지.
