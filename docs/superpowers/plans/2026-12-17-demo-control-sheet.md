# 둘러보기 제어 시트 Implementation Plan

> **구현 방식 (CAOF):** Critical(lib 8개 파일). task마다 Implementer(`flutter-dev`)가 구현하고 메인이 diff·테스트를 확인한다. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 둘러보기 홈의 환기팬·분무·온열매트·LED 타일을 누르면 로그인한 앱과 같은 제어 시트가 올라오게 한다. 명령은 한 건도 보내지 않는다.

**Architecture:** 실제 `DeviceControlSheet`는 서버 provider에 묶여 있어 데모가 import할 수 없다(격리 가드). 그래서 실제 시트의 **겉모양 부품**(시트 틀, 즉시/예약 세그먼트, 전원 줄, CTA, 스위치)을 provider 없는 파일로 떼어 내 실제 시트와 데모 시트가 함께 쓴다. 칩·섹션·자동 토글·예약 편집기는 이미 provider 없는 공용 위젯이라 그대로 쓴다. 데모 시트는 `demoStateProvider`만 읽고 쓴다.

**Tech Stack:** Flutter, Riverpod(autoDispose Notifier), easy_localization.

**Spec:** 사용자 요청(2026-12-17) "홈 탭의 환기팬 분무 온열매트 led는 실제 로그인된거 처럼 바텀시트가 올라오는것도 보여야해". 선행 계획서 `docs/superpowers/plans/2026-12-17-demo-browse.md`(격리 원칙·안내 문구). 시트 규칙 `.claude/rules/cage-control.md` "제어 시트와 진입".

## 가정

- 확인:
  - 실제 타일을 누르면 `openDeviceControlSheet`가 루트 내비게이터에 투명 배리어 시트를 연다(`device_control_sheet.dart:66-86`).
  - 시트 부품 `_Segment`·`_PowerRow`·`_SheetCta`·`_MiniButton`(`:936-1117`)은 provider를 읽지 않는다. 다만 같은 파일이 provider를 import하고, `_PowerRow`가 쓰는 `ScheduleSwitch`는 `routine_settings_screen.dart:570`에 있어 함께 갇혀 있다.
  - `ScheduleSection`·`ScheduleChoiceChip`·`ScheduleEditorBody`(`schedule_editor_sheet.dart`), `AutoEnvToggle`(`auto_env_toggle.dart`, 단 `ScheduleSwitch` import 때문에 `routine_settings_screen.dart`를 끌고 온다), `scheduleDeviceColor`(`schedule_device_badge.dart`), `FanTimerDuration`·`MistDuration`·`ScheduleDevice`(domain)는 금지 경로에 닿지 않는다.
  - 온열매트 켤 때 확인 모달은 없다(2026-12-03 사용자 결정, `cage_control_actions.dart:230`). 켜진 동안 시간 칩은 잠긴다.
  - 자동 환기·분무는 공개 상태다(`kAutoEnvReleased = true`). 문구의 숫자는 적정 범위이고, 미설정이면 기획 v4 기본값 `EnvRange.tempDefault`(18~27℃)·`humidDefault`(40~80%)를 쓴다(서버 판정도 같은 기본값, `device_settings.dart:53-63`). 자동 기본값은 꺼짐이다.
  - 분무 시트는 "1회 분사 시작" 뒤에도 닫히지 않는다.
- 미확인: 시트 위에서 가입 유도 모달 → [회원가입] 이동 때 시트가 함께 사라지는지(Task 3 테스트로 확인).

## 선택지와 추천

1. **부품 공유 방식** — (A, 추천) 실제 시트 부품을 provider 없는 파일로 떼어 공유. 실제와 데모가 같은 모양을 유지한다. 비용은 실제 시트 파일 리팩터. (B) 데모 안에 모양을 복제. 파일은 적지만 Figma 수정이 데모에 안 따라간다.
2. **온열매트** — (A, 추천) 허브처럼 켤 수 있게. 6·8·12시간 + 계속, 권장사양 안내, 켜지면 칩 잠금. 지금은 '비활성' 타일이다. (B) 비활성 유지, 시트도 실제 비허브처럼 '끄기만' 안내.
3. **예약 탭** — (A, 추천) 실제처럼 예약 편집기를 보여 주고(데모엔 예약이 없어 실제 앱의 빈 목록과 같다) [예약 저장]을 누르면 가입 유도 모달. (B) 예약 탭을 누르는 즉시 가입 유도 모달.
4. **자동 환기·분무 줄** — (A, 추천) 실제처럼 보이고 누르면 화면에서만 바뀌고 안내. (B) 데모에서 뺀다(`ScheduleSwitch` 분리 불필요, lib 파일 2개 감소).
5. **LED 밝기 슬라이더** — (A, 추천) 실제 기기처럼 없음(모든 운영 기기가 밝기 미지원). (B) 데모만 슬라이더.

## 실패 시나리오

- 부품 분리 중 실제 시트 모양·키가 바뀜 → 기존 `device_control_sheet_test`·`auto_env_toggle_test`·`cage_control_grid_test`·`cool_fan_disabled_test`를 고치지 않고 통과해야 Task 1 완료.
- 떼어 낸 파일이 금지 경로를 끌고 옴 → `demo_isolation_test`가 실패한다(데모가 import하는 순간 자동 검사).
- 시트 안 버튼이 서버를 부름 → `tap_all`이 시트 안까지 누르고 HTTP 시도 0을 확인한다.
- 시트가 열린 채 가입 모달 → 가입 화면 이동 시 시트가 남음 → Task 3 테스트.
- 글자 2.0배에서 시트 넘침 → 시트 4종을 글자 크기 테스트에 넣는다.

## 유저 체험 시뮬레이션

1. 둘러보기 홈에서 '환기팬' 타일을 누른다 → 실제 앱과 같은 시트가 아래에서 올라온다. 위에 [즉시 작동 | 예약 작동], 그 아래 "전원 · 꺼짐" 스위치, "작동 시간" 칩(10분/30분/1시간/2시간/계속), 선 아래 "자동 환기" 줄.
2. 30분 칩을 누르면 선택만 바뀐다(안내 없음). 스위치를 켜면 "전원 · 켜짐"이 되고 "체험 중이라 실제 기기에는 전달되지 않아요"가 뜬다. 시트 뒤 타일도 켜짐이 된다.
3. 켜진 채 1시간 칩을 누르면 선택이 바뀌고 안내가 뜬다. 같은 칩을 다시 누르면 아무 일도 없다.
4. 자동 환기 스위치를 누르면 켜지고 안내가 뜬다.
5. [예약 작동]을 누르면 예약 편집기(시간·반복)가 보인다. [예약 저장]을 누르면 "가입하면 쓸 수 있는 기능이에요" 모달이 뜬다. [회원가입]이면 가입 화면, [취소]면 시트로 돌아온다.
6. 시트 바깥이나 뒤로가기를 누르면 시트가 닫히고 홈이 보인다.
7. '분무'를 누르면 분사 시간 칩(3/5/9초) + [1회 분사 시작] + 자동 분무 줄. 시작을 누르면 안내가 뜨고, 고른 초만큼 타일이 '작동 중'이 되며 그동안 시작 버튼이 흐려진다. 시트는 열린 채다.
8. '온열매트'를 누르면 스위치 + 6시간/8시간/12시간/계속 칩 + 권장사양 안내. 켜면 칩이 잠기고 "켜진 동안은 시간을 바꿀 수 없어요" 류의 실제 안내가 보인다.
9. 'LED'를 누르면 전원 스위치만 있다.
10. 시트를 닫았다 다시 열면 고른 칩·켜짐 상태가 그대로다. 둘러보기를 나갔다 오면 처음 상태다.

## 근본 원인·전후 동작

- 전: 데모 타일을 누르면 바로 켜짐/꺼짐이 바뀌거나(환기팬·LED), 3초 작동 중(분무), 기능 없음 토스트(온열매트).
- 후: 네 타일 모두 시트가 열리고, 시트 안 조작으로만 상태가 바뀐다.

## 검증 방법

- `flutter test test/features/demo test/features/home test/core/router/demo_route_test.dart test/design/text_scale_overflow_test.dart test/regression` 통과, 이어서 전체 `flutter test`.
- `flutter analyze` 에러 0.
- iPhone 17e 시뮬레이터에서 위 체험 1~10을 직접 누르고 캡처한다. 실제 시트와 데모 시트를 나란히 비교할 로그인 계정 시뮬레이터는 건드리지 않으므로, 모양 비교는 위젯 키·부품 공유로 보장한다.

## 사용자가 정할 것

위 선택지 2·3·4·5(추천은 모두 A). 1은 구현 방식이라 A로 진행한다.

## Global Constraints

- 데모는 명령·서버 쓰기를 한 건도 보내지 않는다. `features/demo`는 `cage_control_actions`·`*_providers.dart`·`/data/`·`core/network`·`core/supabase`에 닿지 않는다(`demo_isolation_test`).
- 안내는 `showDemoNotice(context)`(ControlFeedback). 스낵바 금지.
- 하드코딩 색·문자열 금지. 기존 ko.json 키를 재사용하고, 새 키가 필요하면 ko.json에 추가.
- 히터(릴레이 `heater_on`) 진입점은 만들지 않는다. 온열매트는 fan2이며 이 규칙 대상이 아니다.
- lib를 바꾸는 task마다 `pubspec.yaml` build +1(첫 task에서 0.195.0+587). CHANGELOG는 Task 3.
- 건드리지 않는 것: 실제 시트의 동작·문구·키·모양, `cage_control_actions.dart`, 실제 홈 그리드, 데모 4탭 중 홈 그리드 외 화면.

## Review Focus

1. 시트가 열린 채 가입 모달 → [회원가입]: 시트가 남지 않고 `/signup`. (Task 3 테스트)
2. 분무 중 시트를 닫았다 열기: 시작 버튼은 여전히 흐리고, 시간이 끝나면 풀린다. (Task 2 테스트)
3. 켜진 온열매트에서 칩을 누름: 아무것도 안 바뀐다(실제와 같은 잠금). (Task 2 테스트)
4. 글자 2.0배에서 시트 4종이 넘치지 않는다. (Task 3)
5. 앱을 백그라운드로 보냈다 오거나 다른 탭으로 갔다 와도 시트·상태가 깨지지 않는다(시트는 루트 모달이라 탭 전환 전에 닫혀야 한다). (사용자 확인)

---

### Task 1: 시트 부품 분리 (실제 시트 동작 불변)

**Files:**
- Create: `lib/features/home/presentation/widgets/schedule_switch.dart` — `ScheduleSwitch`를 그대로 옮긴다.
- Modify: `lib/features/home/presentation/routine_settings_screen.dart` — 클래스 삭제, `export 'widgets/schedule_switch.dart';`(다른 import처 5곳 무변경).
- Modify: `lib/features/home/presentation/widgets/auto_env_toggle.dart` — `routine_settings_screen.dart` 대신 `schedule_switch.dart` import.
- Create: `lib/features/home/presentation/widgets/device_sheet_parts.dart`
- Modify: `lib/features/home/presentation/widgets/device_control_sheet.dart`
- Test: `test/features/home/device_sheet_parts_isolation_test.dart`

**Context:**
- Depends on: 없음
- Produces (`device_sheet_parts.dart`, import는 flutter·easy_localization·glass_palette·management_colors·management_widgets·schedule_switch·control_loading_overlay만):
  - `enum DeviceControlTab { immediate, scheduled }` (device_control_sheet.dart는 `export 'device_sheet_parts.dart' show DeviceControlTab;`)
  - `abstract final class DeviceSheetKeys` — `surface`·`segment`·`immediateTab`·`scheduledTab`·`powerRow`·`powerSwitch`·`loading` (값은 지금 문자열 그대로). `DeviceControlSheet`의 같은 이름 static은 이 값을 가리킨다.
  - `Future<T?> showDeviceSheet<T>(BuildContext context, WidgetBuilder builder)` — 지금 `openDeviceControlSheet`의 showModalBottomSheet 옵션 그대로.
  - `class DeviceSheetFrame extends StatelessWidget { final Widget child; }` — 지금 build의 ConstrainedBox(0.92)~SingleChildScrollView 패딩까지.
  - `DeviceSheetSegment({required DeviceControlTab tab, required ValueChanged<DeviceControlTab> onChanged})`
  - `DeviceSheetPowerRow({label, on, accent, onChanged, enabled=true, loading=false, unknown=false})`
  - `DeviceSheetCta({super.key, label, color, onPressed})`
- Must know: 순수 이동이다. 모양·키·문구를 바꾸지 않는다. `redesign_baseline_guard_test`는 `device_control_sheet.dart` 존재만 본다.
- Acceptance: 기존 home 테스트가 수정 없이 통과 + 새 격리 테스트 통과 + analyze 0.

- [ ] **Step 1: 실패 테스트** — `device_sheet_parts_isolation_test.dart`: `device_sheet_parts.dart`·`schedule_switch.dart`·`auto_env_toggle.dart`·`schedule_editor_sheet.dart`·`schedule_device_badge.dart`에서 시작한 프로젝트 내부 import 추적이 `_providers.dart`·`/data/`·`cage_control_actions.dart`·`core/network`·`core/supabase`에 닿지 않는다(추적 함수는 `demo_isolation_test.dart`의 것을 `test/support/`로 빼 공유해도 된다).
- [ ] **Step 2:** 실행 → `device_sheet_parts.dart` 없음 / `auto_env_toggle.dart`가 금지 경로 도달로 FAIL.
- [ ] **Step 3:** 위 Files대로 옮긴다.
- [ ] **Step 4:** `flutter test test/features/home test/regression test/design test/features/demo` PASS, `flutter analyze` 에러 0.
- [ ] **Step 5:** pubspec 0.195.0+587, 커밋 `refactor(home): 제어 시트 부품을 provider 없는 파일로 분리`.

### Task 2: 데모 제어 시트

**Files:**
- Modify: `lib/features/demo/presentation/demo_state.dart`
- Create: `lib/features/demo/presentation/widgets/demo_device_sheet.dart`
- Test: `test/features/demo/demo_device_sheet_test.dart`

**Context:**
- Depends on: Task 1
- Consumes: Task 1의 부품, `ScheduleSection`·`ScheduleChoiceChip`·`ScheduleEditorBody`(`schedule_editor_sheet.dart`), `AutoEnvToggle`, `scheduleDeviceColor`, `FanTimerDuration.ventilationChoices`·`heaterChoices(12 * 3600000)`, `MistDuration.values`, `ScheduleDevice.coolDurationsFor(12 * 3600000)`, `EnvRange.tempDefault`·`humidDefault`, `showDemoNotice`, `showDemoSignupModal`.
- Produces:
  - `DemoActuator`에 `heatMat` 추가.
  - `DemoState`에 `fanChoice`·`heatMatChoice`(`FanTimerDuration?`, null=계속), `mistChoice`(`MistDuration`, 기본 3초), `autoVent`·`autoMist`(bool, 기본 false). notifier에 `setFanChoice`·`setHeatMatChoice`·`setMistChoice`·`toggleAutoVent`·`toggleAutoMist`.
  - 초기 칩: 환기팬 10분(`ventilationChoices.first`), 온열매트 6시간(가장 짧은 시간, 실제 기본과 같음).
  - `startMist(now, until)`의 until은 고른 분사 시간.
  - `Future<void> openDemoDeviceSheet(BuildContext context, ScheduleDevice device)` — `showDeviceSheet`로 `DemoDeviceSheet` 연다.
  - `DemoDeviceSheet` 키: 부품 키(`DeviceSheetKeys.*`)를 그대로 쓰고, 칩은 실제와 같은 `Key('fan_timer_${minutes}')`·`Key('fan_steady_on')`·`Key('mist_duration_${seconds}')`, 분사 시작 `Key('device_sheet_mist_start')`, 예약 저장 `Key('device_sheet_save_schedule')`, 자동 줄 `Key('auto_vent_toggle')`·`Key('auto_mist_toggle')`.
- Must know:
  - 동작 규칙은 `.claude/rules/cage-control.md` "제어 시트와 진입"과 같다. 꺼짐: 칩은 선택만(안내 없음). 스위치 켜기/끄기 → 상태 + 안내. 켜진 환기팬에서 다른 칩 → 선택 + 안내, 같은 칩 → 무시. 켜진 온열매트는 칩 잠금(`enabled: false`) + `home_heater_locked_hint`. 권장사양 `home_heater_spec_hint`는 항상.
  - 분무 중(`mistUntil`이 지금 이후)은 칩·시작 버튼 비활성. 분무 종료 타이머는 지금처럼 그리드가 쥐지 말고, 시트가 닫혀도 끝나야 하므로 `demo_state`의 만료 시각을 보고 그리드·시트가 각각 그린다(만료 처리 방식은 구현자가 고르되, 시트를 닫아도 시간이 지나면 '작동 중'이 풀려야 한다).
  - 자동 문구 숫자: 환기 `[humidDefault.max, tempDefault.max]`, 분무 `[humidDefault.min]`, `formatCompact`로.
  - 예약 탭: `ScheduleEditorBody(device: device, onChanged: …)` + 예약 저장 CTA(초안 없으면 비활성, 실제와 같음) → `showDemoSignupModal`.
  - LED는 밝기 슬라이더 없이 전원 줄만, 세그먼트는 있다.
- Acceptance: 아래 테스트 + `demo_isolation_test` PASS.

- [ ] **Step 1: 실패 테스트** (`demo_device_sheet_test.dart`, 시계는 `demoClockProvider` 고정):
  - `fan sheet: chip selects only while off` — 30분 칩 탭 → 선택 표시, 안내 없음, `demoState.on`에 fan 없음.
  - `fan sheet: switch turns on with notice` — 스위치 탭 → `on.contains(fan)`, 'demo_notice_not_sent' 텍스트.
  - `fan sheet: same chip while on does nothing` — 켠 뒤 같은 칩 → 안내 추가 없음.
  - `heat mat: chips locked while on` — 켠 뒤 8시간 칩 탭 → 선택 그대로, `home_heater_locked_hint` 보임.
  - `mist: start disables until duration passes` — 5초 칩 → 시작 → 시작 버튼 비활성 → 시트 닫고 다시 열어도 비활성 → 5초 진행 후 활성.
  - `auto vent toggles locally` — 줄 탭 → `autoVent == true` + 안내.
  - `scheduled tab save opens signup modal` — 예약 탭 → 저장 탭 → 'demo_signup_title'.
  - `led sheet has no brightness slider`.
- [ ] **Step 2:** FAIL 확인.
- [ ] **Step 3:** 구현.
- [ ] **Step 4:** `flutter test test/features/demo` PASS.
- [ ] **Step 5:** build +1, 커밋 `feat(demo): 데모 제어 시트`.

### Task 3: 그리드 연결·전체 누르기·글자 크기·패치노트

**Files:**
- Modify: `lib/features/demo/presentation/widgets/demo_control_grid.dart` — 네 타일 `onTap: () => openDemoDeviceSheet(context, ScheduleDevice.x)`. 온열매트 타일은 실제 그리드(`cage_control_grid.dart:196-208`)처럼 켜짐이면 `heatOn`·`deviceHeatBg`·`deviceHeat`, 상태 켜짐/꺼짐. 분무 상태는 `mistUntil` 기준.
- Modify: `test/features/demo/support/tap_all.dart` — 타일로 연 시트 안의 누를 수 있는 것도 모두 누르고 시트를 닫는다(HTTP 0·`/demo` 유지 단언은 그대로).
- Modify: `test/features/demo/demo_home_test.dart` — 기존 '타일 탭 = 즉시 토글' 단언을 '타일 탭 = 시트'로 바꾼다.
- Modify: `test/design/text_scale_overflow_test.dart` — 데모 시트 4종(즉시 탭) + 환기팬 예약 탭, 1.0/1.3/2.0.
- Modify: `CHANGELOG.md`, `pubspec.yaml`
- Test: `test/features/demo/demo_device_sheet_test.dart`에 `signup from sheet leaves no sheet` 추가 — 예약 저장 → 모달 [회원가입] → 위치 `/signup`, `DeviceSheetKeys.surface` 없음.

**Context:**
- Depends on: Task 2
- Must know: 홈 위 세 타일 외 다른 데모 화면은 바꾸지 않는다. CHANGELOG `0.195.0+<최종>` — 2026-12-17, 분류 '변경': "둘러보기 홈에서 환기팬·분무·온열매트·LED를 누르면 로그인했을 때와 같은 제어 시트가 열립니다. 시트에서 바꾼 것도 실제 기기에는 전달되지 않습니다. 온열매트도 켜고 끌 수 있게 했습니다."(선택지 결과에 맞춰 문장 조정)
- Acceptance: 검증 방법의 테스트 명령 전부 PASS, analyze 0.

- [ ] **Step 1:** 테스트 수정·추가 → FAIL 확인.
- [ ] **Step 2:** 그리드 연결.
- [ ] **Step 3:** 테스트 PASS, 전체 `flutter test` PASS.
- [ ] **Step 4:** CHANGELOG·build +1, 커밋 `feat(demo): 데모 홈 타일이 제어 시트를 연다`.
