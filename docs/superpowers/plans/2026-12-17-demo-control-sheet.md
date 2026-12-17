# 둘러보기 제어 시트 Implementation Plan

> **구현 방식 (CAOF):** Critical(lib 8개 파일). task마다 Implementer(`flutter-dev`)가 구현하고 메인이 diff·테스트를 확인한다. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 둘러보기 홈의 환기팬·분무·온열매트·LED 타일을 누르면 로그인한 앱과 같은 제어 시트가 올라오게 한다. 명령은 한 건도 보내지 않는다.

**Architecture:** 실제 `DeviceControlSheet`는 서버 provider에 묶여 있어 데모가 import할 수 없다(격리 가드). 그래서 실제 시트의 **겉모양 부품**(시트 틀, 즉시/예약 세그먼트, 전원 줄, CTA, 스위치)을 provider 없는 파일로 떼어 내 실제 시트와 데모 시트가 함께 쓴다. 칩·섹션·자동 토글·예약 편집기는 이미 provider 없는 공용 위젯이라 그대로 쓴다. 데모 시트는 `demoStateProvider`만 읽고 쓴다.

**Tech Stack:** Flutter, Riverpod(autoDispose Notifier), easy_localization.

**Spec:** 사용자 요청(2026-12-17) "홈 탭의 환기팬 분무 온열매트 led는 실제 로그인된거 처럼 바텀시트가 올라오는것도 보여야해". 선행 계획서 `docs/superpowers/plans/2026-12-17-demo-browse.md`(격리 원칙·안내 문구). 시트 규칙 `.claude/rules/cage-control.md` "제어 시트와 진입". 검수 `docs/superpowers/plans/2026-12-17-demo-control-sheet-review-final.md`.

## 가정

- 확인:
  - 실제 타일을 누르면 `openDeviceControlSheet`가 루트 내비게이터에 투명 배리어 시트를 연다(`device_control_sheet.dart:66-86`).
  - 시트 부품 `_Segment`·`_PowerRow`·`_SheetCta`·`_MiniButton`(`:936-1117`)은 provider를 읽지 않는다. 다만 같은 파일이 provider를 import하고, `_PowerRow`가 쓰는 `ScheduleSwitch`는 `routine_settings_screen.dart:570`에 있어 함께 갇혀 있다.
  - `ScheduleSection`·`ScheduleChoiceChip`·`ScheduleEditorBody`(`schedule_editor_sheet.dart`), `AutoEnvToggle`(`ScheduleSwitch` import만 바꾸면), `scheduleDeviceColor`, `formatCountdownShort`(`home/domain/running_timer.dart`), `kAutoEnvReleased`(`home/domain/auto_env.dart`), `FanTimerDuration`·`MistDuration`·`ScheduleDevice`·`EnvRange`는 금지 경로에 닿지 않는다(검수 A가 떼어 낸 상태로 격리 규칙을 돌려 24개 파일·도달 0 확인).
  - 온열매트(fan2) 켤 때 확인 모달은 없다(2026-12-03 사용자 결정, `cage_control_actions.dart:226-232`). **`.claude/rules/cage-control.md` 48줄의 "켤 때 확인 모달"은 낡은 문장이다.** 켜진 동안 시간 칩은 잠긴다.
  - 실제 꺼진 환기팬 칩 기본은 30분(`fan_choice_store.dart:38`), 온열매트는 가장 짧은 시간. 칩 선택은 기기가 받아들였을 때(켜기·분사)만 저장된다 — 꺼진 채 칩만 바꾸고 닫으면 이전 값으로 돌아간다.
  - 자동 환기·분무 문구의 숫자는 적정 범위. 미설정이면 기획 v4 기본값 `EnvRange.tempDefault`(18~27℃)·`humidDefault`(40~80%)이고 서버 판정도 같다. 자동 기본값은 꺼짐.
  - 분무 시트는 시작 뒤에도 닫히지 않는다. `showVivaModal`·`ControlFeedback`은 루트에 떠 시트 위에 보이고, 데모엔 중첩 ProviderScope가 없어 시트와 그리드가 같은 `demoStateProvider`를 본다.
  - `tap_all`은 매 누름 뒤 페이지 없는 route를 닫는다 → 타일로 연 시트는 곧바로 닫히므로 기존 전체 누르기는 그대로 성립한다. 시트 내부는 별도 테스트로 누른다.
  - 병행: `feat/integrated-control`(통합 제어 세션)이 같은 시트에 일괄 제어를 더할 예정이다. 지금은 분석서뿐이라 이 계획을 먼저 병합하고, 그쪽은 떼어 낸 부품 위에서 작업한다(공유 노트에 남긴다).
- 미확인: 시트 위 가입 모달 → [회원가입]에서 시트가 함께 사라지는지(Task 3 테스트).

## 선택지와 추천

1. **부품 공유** — (A, 채택) 실제 시트 부품을 provider 없는 파일로 떼어 공유. (B) 데모에 복제 — Figma 수정이 안 따라가 기각.
2. **온열매트·예약 탭·자동 줄·LED** — 요청("실제 로그인된 것처럼")으로 정해진 것으로 본다: 온열매트는 **허브 사육장처럼** 켜고 끌 수 있다(지금 데모는 비허브라 비활성 — 데모 사육장 전제가 바뀐다), 예약 탭은 편집기 + [예약 저장]=가입 유도, 자동 환기·분무 줄은 화면에서만 바뀜, LED는 밝기 슬라이더 없음(운영 기기 전부 미지원).
3. **팬·온열매트 타이머** — (A, 추천) 실제처럼 타일 부제 "켜짐 · N분 뒤 꺼짐" 카운트다운, 시간이 되면 꺼짐. (B) '켜짐'만, 꺼지지 않음.
4. **분무 단순화** — 실제의 2초 '실행 취소' 창과 잠금 꼬리 3초는 데모에서 뺀다. 시작하면 데모 안내가 뜨고 고른 초만큼 '작동 중', 그동안 칩·시작 버튼이 잠긴다.

## 실패 시나리오

- 부품 분리 중 실제 시트 모양·키가 바뀜 → 기존 `device_control_sheet_test`·`auto_env_toggle_test`·`cage_control_grid_test`·`cool_fan_disabled_test`·`control_pending_test`를 고치지 않고 통과해야 Task 1 완료.
- 떼어 낸 파일이 금지 경로를 끌고 옴 → Task 2에서 데모가 import하는 순간 `demo_isolation_test` 실패.
- 시트 안 버튼이 서버를 부름 → Task 2 `every sheet control stays offline`이 시트 4종 × 즉시/예약의 모든 조작을 누르고 HTTP 시도 0을 확인.
- 시트가 열린 채 가입 모달 → 가입 화면 이동 시 시트가 남음 → Task 3 테스트.
- 타이머·분무 Timer가 데모를 나간 뒤에도 돔 → notifier `ref.onDispose`에서 취소, 테스트 종료 시 pending timer 없음.
- 글자 2.0배에서 시트 넘침 → 시트 4종을 글자 크기 테스트에 넣는다.

## 유저 체험 시뮬레이션

1. 둘러보기 홈에서 '환기팬' 타일을 누른다 → 실제 앱과 같은 시트가 아래에서 올라온다. 위에 [즉시 작동 | 예약 작동], 그 아래 "전원 · 꺼짐" 스위치, "작동 시간" 칩(10분/30분/1시간/2시간/계속, 30분 선택됨), 선 아래 "자동 환기" 줄.
2. 1시간 칩을 누르면 선택만 바뀐다(안내 없음). 스위치를 켜면 "전원 · 켜짐"이 되고 "체험 중이라 실제 기기에는 전달되지 않아요"가 뜬다. 시트 뒤 타일은 "켜짐 · 1시간 뒤 꺼짐"(3A)이 된다.
3. 켜진 채 30분 칩을 누르면 선택이 바뀌고 안내가 뜬다(타이머가 30분으로 다시 시작). 같은 칩을 다시 누르면 아무 일도 없다.
4. 자동 환기 스위치를 누르면 켜지고 안내가 뜬다.
5. [예약 작동]을 누르면 예약 편집기가 보인다. [예약 저장]을 누르면 "가입하면 쓸 수 있는 기능이에요" 모달. [회원가입]이면 가입 화면, [취소]면 시트로 돌아온다.
6. 시트 바깥이나 뒤로가기를 누르면 시트가 닫힌다.
7. '분무' → 분사 시간 칩(3/5/9초) + [1회 분사 시작] + 자동 분무 줄. 시작하면 안내가 뜨고 고른 초만큼 타일이 '작동 중', 그동안 칩·시작이 흐려진다. 시트를 닫았다 열어도 같고, 시간이 지나면 풀린다.
8. '온열매트' → 스위치 + 6시간/8시간/12시간/계속 칩(6시간 선택됨) + 권장사양 안내. 켜면 칩이 잠기고 실제와 같은 잠금 안내가 보인다.
9. 'LED' → 전원 스위치만.
10. 꺼진 채 칩만 바꾸고 닫았다 열면 마지막으로 켰던(분사한) 값으로 돌아간다(실제와 같음). 둘러보기를 나갔다 오면 처음 상태다.

## 근본 원인·전후 동작

- 전: 데모 타일을 누르면 바로 켜짐/꺼짐(환기팬·LED), 3초 작동 중(분무), 기능 없음 토스트(온열매트).
- 후: 네 타일 모두 시트가 열리고, 시트 안 조작으로만 상태가 바뀐다.

## 검증 방법

- `flutter test test/features/demo test/features/home test/core/router/demo_route_test.dart test/design/text_scale_overflow_test.dart test/regression` 통과, 이어서 전체 `flutter test`.
- `flutter analyze` 에러 0.
- iPhone 17e 시뮬레이터(로그아웃 상태)에서 체험 1~10을 직접 누르고 캡처. 로그인된 다른 시뮬레이터는 건드리지 않는다. 실제 시트와의 모양 동일성은 부품 공유로 보장한다.

## 사용자가 정할 것

선택지 3(추천 A). 그리고 선택지 2의 "데모 사육장을 허브로 바꿔 온열매트를 켤 수 있게" 확인.

## Global Constraints

- 데모는 명령·서버 쓰기를 한 건도 보내지 않는다. `features/demo`는 `cage_control_actions`·`*_providers.dart`·`/data/`·`core/network`·`core/supabase`에 닿지 않는다(`demo_isolation_test`).
- 안내는 `showDemoNotice(context)`(ControlFeedback). 스낵바 금지.
- 하드코딩 색·문자열 금지. 기존 ko.json 키 재사용, 새 키가 필요하면 ko.json에 추가.
- 릴레이 히터(`ScheduleDevice.heater`, `heater_on`) 시트는 데모에 없다. 온열매트는 fan2(`ScheduleDevice.cool`).
- 버전: Task 1 0.194.1+587(리팩터), Task 2 0.195.0+588, Task 3 build +1. CHANGELOG는 Task 3.
- 건드리지 않는 것: 실제 시트의 동작·문구·키·모양, `cage_control_actions.dart`, 실제 홈 그리드, 데모 홈 그리드 외 화면.

## Review Focus

1. 시트가 열린 채 가입 모달 → [회원가입]: 시트가 남지 않고 `/signup`. (Task 3)
2. 분무 중 시트를 닫았다 열기: 시작 버튼은 여전히 흐리고, 시간이 끝나면 풀린다. (Task 2)
3. 켜진 온열매트에서 칩을 누름: 아무것도 안 바뀐다. (Task 2)
4. 글자 2.0배에서 시트 4종이 넘치지 않는다. (Task 3)
5. 시트가 열린 채 앱을 백그라운드로 보냈다 오기·뒤로가기. (사용자 실기기 확인)

---

### Task 1: 시트 부품 분리 (실제 시트 동작 불변)

**Files:**
- Create: `lib/features/home/presentation/widgets/schedule_switch.dart` — `ScheduleSwitch`를 그대로 옮긴다.
- Modify: `lib/features/home/presentation/routine_settings_screen.dart` — 클래스 삭제, `import 'widgets/schedule_switch.dart';`(자기 파일에서도 씀) + `export 'widgets/schedule_switch.dart';`(다른 import처·테스트 무변경).
- Modify: `lib/features/home/presentation/widgets/auto_env_toggle.dart` — `routine_settings_screen.dart` 대신 `schedule_switch.dart` import.
- Create: `lib/features/home/presentation/widgets/device_sheet_parts.dart`
- Modify: `lib/features/home/presentation/widgets/device_control_sheet.dart` — parts import + `export 'device_sheet_parts.dart' show DeviceControlTab;`

**Context:**
- Depends on: 없음
- Produces (`device_sheet_parts.dart`, import는 flutter·easy_localization·glass_palette·management_colors·management_widgets·schedule_switch·control_loading_overlay만):
  - `enum DeviceControlTab { immediate, scheduled }`
  - `abstract final class DeviceSheetKeys` — `surface`·`segment`·`immediateTab`·`scheduledTab`·`powerRow`·`powerSwitch`·`loading`(값은 지금 문자열 그대로). `DeviceControlSheet`의 같은 이름 static은 이 값을 가리킨다.
  - `Future<T?> showDeviceSheet<T>(BuildContext context, WidgetBuilder builder)` — 지금 `openDeviceControlSheet`의 showModalBottomSheet 옵션 그대로.
  - `DeviceSheetFrame({required Widget child})` — 지금 build의 ConstrainedBox(0.92)~SingleChildScrollView 패딩까지.
  - `DeviceSheetSegment({required DeviceControlTab tab, required ValueChanged<DeviceControlTab> onChanged})`
  - `DeviceSheetPowerRow({label, on, accent, onChanged, enabled=true, loading=false, unknown=false})`
  - `DeviceSheetCta({super.key, label, color, onPressed})`
- Must know: 순수 이동이다. 모양·키·문구를 바꾸지 않는다. 별도 격리 테스트는 만들지 않는다(Task 2의 `demo_isolation_test`가 검사).
- Acceptance: 기존 테스트가 수정 없이 통과 + analyze 0.

- [x] **Step 1:** 기준선 — `flutter test test/features/home test/regression test/design` 통과 확인.
- [x] **Step 2:** 위 Files대로 옮긴다.
- [x] **Step 3:** 같은 명령 PASS(테스트 파일 무수정), `flutter analyze` 에러 0.
- [x] **Step 4:** pubspec 0.194.1+587, 커밋 `refactor(home): 제어 시트 부품을 provider 없는 파일로 분리`.

### Task 2: 데모 제어 시트

**Files:**
- Modify: `lib/features/demo/presentation/demo_state.dart`
- Create: `lib/features/demo/presentation/widgets/demo_device_sheet.dart`
- Modify: `lib/features/demo/presentation/widgets/demo_control_grid.dart` — 분무 Timer(`_mistTimer`·`kDemoMistDuration`) 제거(만료는 notifier가). 타일 연결은 Task 3.
- Test: `test/features/demo/demo_device_sheet_test.dart`

**Context:**
- Depends on: Task 1
- Consumes: Task 1 부품, `ScheduleSection`·`ScheduleChoiceChip`·`ScheduleEditorBody`, `AutoEnvToggle`, `scheduleDeviceColor`, `FanTimerDuration.ventilationChoices`·`heaterChoices(kDemoFan2TimerMaxMs)`, `ScheduleDevice.coolDurationsFor(kDemoFan2TimerMaxMs)`, `MistDuration.values`, `EnvRange.tempDefault`·`humidDefault`, `formatCompact`, `kAutoEnvReleased`, `showDemoNotice`, `showDemoSignupModal`, `demoClockProvider`.
- Produces:
  - `const kDemoFan2TimerMaxMs = 12 * 3600000;`(데모 사육장 = 새 허브).
  - `DemoActuator`에 `heatMat` 추가(주석의 "온열매트 없음/히터 진입점" 설명도 고친다).
  - `DemoState`에 `fanChoice`(기본 `FanTimerDuration.m30`)·`heatMatChoice`(기본 `heaterChoices(...).first`), null=계속 — **켜기에 성공했을 때만 갱신**. `mistChoice`(기본 3초) — 분사를 시작했을 때만 갱신. `fanOffAt`·`heatMatOffAt`(`DateTime?`, 3A). `autoVent`·`autoMist`(false).
  - notifier: `turnOn(DemoActuator a, {FanTimerDuration? duration})`(fan·heatMat은 choice와 offAt 설정, led는 단순 켜기), `turnOff(DemoActuator a)`, `startMist(MistDuration d)`(분무 중이면 false), `toggleAutoVent()`·`toggleAutoMist()`. 만료(분무 종료·팬/온열매트 자동 꺼짐)는 **notifier가 `Timer`를 쥐고** 만료 때 상태를 풀며, 다시 켜거나 끄면 이전 Timer를 취소하고, `ref.onDispose`에서 모두 취소한다(고정 시계 테스트에서도 풀리도록 시계 비교가 아니라 Timer로). 시각 계산(offAt)은 `demoClockProvider`.
  - `Future<void> openDemoDeviceSheet(BuildContext context, ScheduleDevice device)` — fan·mist·cool·led만, 그 외는 `assert` + 아무것도 안 함. `showDeviceSheet`로 `DemoDeviceSheet`를 연다.
  - 키: 부품 키는 `DeviceSheetKeys.*`, 칩은 실제와 같은 `Key('fan_timer_${minutes}')`·`Key('fan_steady_on')`·`Key('mist_duration_${seconds}')`, `Key('device_sheet_mist_start')`, `Key('device_sheet_save_schedule')`, `Key('auto_vent_toggle')`·`Key('auto_mist_toggle')`.
- Must know:
  - 시트 안 칩 선택은 시트 로컬 상태로 시작값을 `DemoState`의 choice에서 받는다. 꺼짐: 칩은 선택만(안내 없음). 스위치 켜기 → `turnOn(선택값)` + 안내, 끄기 → `turnOff` + 안내. 켜진 환기팬에서 다른 칩 → `turnOn(새 값)` + 안내, 같은 칩 → 무시. 켜진 온열매트는 칩 `enabled: false` + `home_heater_locked_hint`, 권장사양 `home_heater_spec_hint`는 항상. 켤 때 확인 모달 없음.
  - 분무 중은 칩·시작 비활성. 2초 실행 취소 창 없음.
  - 자동 줄은 `kAutoEnvReleased`가 true일 때만. 숫자: 환기 `[humidDefault.max, tempDefault.max]`, 분무 `[humidDefault.min]`.
  - 예약 탭: `ScheduleEditorBody(device: device, coolDurations: device == cool ? coolDurationsFor(kDemoFan2TimerMaxMs) : null, onChanged: …)` + 예약 저장 CTA(초안 없으면 비활성) → `showDemoSignupModal`.
  - LED는 전원 줄만, 세그먼트는 있다.
  - 분무 타일 상태는 이제 `mistUntil` 대신 notifier가 관리하는 '분무 중' 값으로 그린다(그리드 Timer 제거).
- Acceptance: 아래 테스트 + `demo_isolation_test` + 기존 데모 테스트 PASS(분무 연타 테스트는 Task 3에서 다시 쓰므로 이 task에서 깨지면 그 이유를 보고).

- [x] **Step 1: 실패 테스트** (`demo_device_sheet_test.dart`, 시계 고정, 시트는 테스트 안에서 `openDemoDeviceSheet`로 연다):
  - `fan sheet: 30 min selected by default and chip selects only while off` — 30분 선택 표시, 1시간 탭 → 선택 이동, 안내 없음, fan 꺼짐.
  - `fan sheet: switch turns on with notice and offAt` — 1시간 선택 후 스위치 → fan 켜짐, `fanOffAt == now + 1h`, 'demo_notice_not_sent'.
  - `fan sheet: same chip while on does nothing`.
  - `fan timer expires` — 10분으로 켬 → `tester.pump(10분)` → fan 꺼짐.
  - `unsaved chip resets on reopen` — 꺼진 채 2시간 선택 → 닫고 열기 → 30분.
  - `heat mat: chips locked while on` — 켠 뒤 8시간 탭 → 6시간 그대로, `home_heater_locked_hint`.
  - `mist: start disables until duration passes` — 5초 → 시작 → 시작 비활성 → 닫고 열어도 비활성 → `pump(5s)` → 활성.
  - `auto vent toggles locally` — 줄 탭 → `autoVent` + 안내.
  - `scheduled tab save opens signup modal`.
  - `led sheet has no brightness slider` — `device_sheet_brightness_slider` 키 없음.
  - `every sheet control stays offline` — `installNetworkAttemptLog()` 아래 시트 4종 × 즉시/예약 탭의 위 키들을 모두 누르고 시도 0.
- [x] **Step 2:** FAIL 확인.
- [x] **Step 3:** 구현.
- [x] **Step 4:** `flutter test test/features/demo` PASS.
- [x] **Step 5:** pubspec 0.195.0+588, 커밋 `feat(demo): 데모 제어 시트`.

### Task 3: 그리드 연결·테스트·패치노트

**Files:**
- Modify: `lib/features/demo/presentation/widgets/demo_control_grid.dart` — 네 타일 `onTap: () => openDemoDeviceSheet(context, ScheduleDevice.x)`. 온열매트 타일은 실제 그리드(`cage_control_grid.dart:196-208`)처럼 켜짐이면 `heatOn`·`deviceHeatBg`·`deviceHeat`. 환기팬·온열매트 부제는 offAt이 있으면 `'home_tile_on_with_fmt'.tr(args: ['home_tile_off_in_fmt'.tr(args: [formatCountdownShort(남은 시간)])])`, 남은 시간은 offAt − `demoClockProvider()`, offAt이 있을 때만 1초 tick으로 다시 그린다(State가 쥔 `Timer.periodic`, dispose에서 취소). 쓰지 않게 된 import(`clip_toast` 등)와 클래스 doc 갱신.
- Modify: `test/features/demo/demo_home_test.dart` — `grid order and heat mat disabled`(:74-100) → 순서 + 온열매트 '꺼짐', `fan tap toggles locally and shows notice`(:102) → 타일 탭이 시트를 연다, `demo_mist_ignores_repeat_while_running`(:129-165) → 시트에서 분무 시작 후 시작 버튼 잠금으로 다시 쓴다.
- Modify: `test/design/text_scale_overflow_test.dart` — 데모 시트 4종(즉시) + 환기팬 예약 탭, 1.0/1.3/2.0.
- Modify: `test/features/demo/demo_device_sheet_test.dart` — `signup from sheet leaves no sheet`: 예약 저장 → [회원가입] → 위치 `/signup`, `DeviceSheetKeys.surface` 없음.
- Modify: `.claude/rules/cage-control.md` 48줄 "켤 때 확인 모달(계속은 연결 끊김 경고)" → "켤 때 확인 모달 없음(2026-12-03 사용자 결정, 과열 경고는 시트 권장사양 문구)".
- Modify: `CHANGELOG.md`, `pubspec.yaml`

**Context:**
- Depends on: Task 2
- Must know: `tap_all.dart`는 고치지 않는다(타일 탭 → 시트 → `_recover`가 닫음). 홈 그리드 외 데모 화면은 바꾸지 않는다. CHANGELOG `0.195.0+<최종>` — 2026-12-17, 분류 '변경': "둘러보기 홈에서 환기팬·분무·온열매트·LED를 누르면 로그인했을 때와 같은 제어 시트가 열립니다. 시트에서 바꾼 것도 실제 기기에는 전달되지 않습니다. 둘러보기 사육장을 온열매트를 쓸 수 있는 허브로 바꿔, 온열매트도 켜고 끌 수 있습니다."(3A면 "켠 시간이 지나면 꺼지고 타일에 남은 시간이 보입니다" 덧붙임)
- Acceptance: 검증 방법의 테스트 명령 전부 PASS, analyze 0.

- [x] **Step 1:** 테스트 수정·추가 → FAIL 확인.
- [x] **Step 2:** 그리드 연결.
- [x] **Step 3:** 테스트 PASS, 전체 `flutter test` PASS.
- [x] **Step 4:** 규칙 파일·CHANGELOG·build +1, 커밋 `feat(demo): 데모 홈 타일이 제어 시트를 연다`.
