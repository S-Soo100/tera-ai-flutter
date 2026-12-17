# 사육장 이름·LCD 문구 하나로 묶기 Implementation Plan

> **구현 방식 (CAOF):** 이 계획을 task 단위로 구현한다. Critical 트랙(파일 4개 이상)이라 Implementer `flutter-dev` 분리(GATE 4). Steps use checkbox (`- [ ]`) syntax for tracking.
> **개정 2(2026-12-17):** 독립 검수(`2026-12-17-group-lcd-name-unify-review-final.md`) 반영 + 사용자 추가 결정 A·B·C.

**Goal:** 앱에 보이는 사육장 이름과 사육 모듈 LCD 문구를 하나의 이름으로 묶는다. 어느 쪽에서 고쳐도 둘 다 바뀌고, 사용자가 이름을 고칠 때 LCD에 못 가면 아무것도 바뀌지 않는다.

**Architecture:** `LcdNameGate`가 기존 `fetchLinkStatus`로 기기의 LCD 대상 여부·온라인·확정 문구를 읽고, 문구를 보낸 뒤 서버 확정값이 바뀔 때까지 기다린다. 이름이 바뀌는 경로는 두 갈래다.
- **엄격(사용자가 이름을 고칠 때):** `saveWithLcdName`이 LCD를 먼저 보내고 확인되면 이름을 저장한다. 그룹 편집, 기기 이름 편집, LCD 문구 화면, 기존 그룹 합류에 쓴다.
- **뒤따름(등록 직후):** 저장은 지금처럼 하고 LCD는 나중에 맞춘다. 실패해도 등록·묶기는 유지한다(`sendLcdNameLater`). 자동 그룹과 단독 사육 모듈 등록에 쓴다.

**Tech Stack:** Flutter, Riverpod(StateNotifier), `SupabaseModuleControlRepository.fetchLinkStatus`, terra-server REST `POST /devices/{id}/lcd`, `clock`/`fake_async`.

**Spec:** 없음. 2026-12-17 사용자 결정(아래 "합의 내용")이 근거다.

## 합의 내용 (2026-12-17 사용자 결정)

**계기:** 여러 대를 쓰면 1번 사육장 LCD에는 "누구네 집", 앱 그룹 이름은 "1번 사육장"으로 떠서 어느 게 어느 건지 알 수 없다. 운영 조회(12-17, 읽기만): 그룹에 든 사육 모듈 중 LCD 문구가 그룹 이름과 다른 기기가 **활성 41대 중 27대**다.

1. **이름은 하나, 고치는 곳은 둘.** 앱 홈에 보이는 사육장 이름과 LCD 문구는 같은 값이다(그룹이면 그룹 이름, 그룹 밖이면 기기 이름 — `enclosure_set.dart:34`). 그룹·기기 이름을 고치면 LCD로 가고, LCD 문구 화면에서 고치면 그 이름이 바뀐다. LCD 입력도 이름 규칙(10자, 중복 금지)을 따른다.
2. **기존 불일치는 다음에 고칠 때만 맞춘다.**
3. **사용자가 이름을 고칠 때 기기가 오프라인이면 막는다.**
4. **사육 모듈을 그룹에 넣을 때 LCD도 그룹 이름으로 바꾼다.**
5. LCD 기본값 버튼은 없앤다 → 이미 없다(2026-09-16 결정). 할 일 없음.
6. **LCD 전송이 실패하면 이름도 바뀌지 않고 실패를 알린다.** 구현은 "LCD 먼저, 확인되면 저장"이다.
- **A.** 등록 직후 자동 그룹은 묶기를 그대로 하고 LCD는 뒤따른다. LCD가 실패해도 묶기는 유지한다.
- **B.** 그룹에서 빼거나 그룹을 지울 때 LCD는 그대로 둔다. 다음에 이름을 고칠 때 맞춰진다. 그동안의 불일치는 감수한다(검수에서 지적된 결과를 사용자에게 알린 뒤 결정).
- **C.** 사육 모듈 1대만 단독 등록할 때도 LCD를 기기 이름으로 뒤따라 맞춘다. 실패해도 등록은 유지한다.

## 가정

- 확인:
  - 그룹당 사육 모듈은 최대 1대다(서버 트리거 `terra_group_slot_guard`).
  - 이름 상한 10자(`redesign_management.dart:127`) < LCD 상한(앱 20자, 서버 64자).
  - ACK가 오면 서버가 `devices.lcd_text`·`lcd_text_updated_at`을 확정한다. 운영 조회 12-17:
    - saver nano: 30일 16/16 ok
    - capabilities 없는 구 nano: 확정 이력이 있는 기기 23대
    - 허브(lcd=true): 30일 7건 중 6건 ok
    - ACK p90 1.5초
  - `fetchLinkStatus`(`supabase_module_control_repository.dart:74`)는 `isOnline`·`lcd`·`lcdSupport`를 주고, 해제됐거나 없는 기기는 null을 준다.
  - 서버 `is_online`은 180초 무응답 기준이라 실측 4~5분 늦게 바뀐다(`supabase_module_providers.dart:164-168`). 막 꺼진 기기는 오프라인 차단에 안 걸리고 35초 대기 뒤 실패한다.
  - 허브 이름 동기 트리거 `terra_hub_sync_name`은 그룹 이름·LCD와 무관하다. 그룹 밖 허브의 이름은 카메라 행으로 한 번 `rename`한다(`docs/handoffs/2026-11-30-hub-group-server-reply.md:23`).
  - 자동 그룹 실패 처리(`device_add_flow_controller.dart:667-680`): 카메라 단독 경로는 오류를 띄우지 않는다.
  - `origin/main` 버전은 `0.195.1+591`이다.
- 미확인:
  - `POST /devices/{id}/lcd` 응답에 명령 id가 있는지. `~/Downloads/APP_INTEGRATION.md`에도 LCD 항목이 없다. 이 설계는 명령 id를 쓰지 않는다.
  - 서버가 `lcd_text`를 보낸 문구와 똑같이 저장하는지. 비교할 때 양쪽을 trim하고, 실기에서 확인한다.
  - LCD 화면이 꺼짐 예약 중이거나 전원이 꺼진 상태에서도 `lcd_bitmap`에 ok ACK를 주는지. 실기에서 확인한다.
  - 등록 직후 `is_online`이 true가 되기까지 걸리는 시간. 뒤따름 경로는 60초 동안 기다린다.

## 선택지와 추천

- **ACK 확인:** `devices` 행을 1초마다 다시 읽고, 상한 35초가 지나면 한 번 더 읽는다. 명령 id는 응답 형식을 확인하지 못해 쓰지 않는다.
- **저장 실패 시 LCD 복원: 하지 않는다**(검수 공통 지적 1). 시간 초과는 서버에서 성공했을 수 있다. 다시 저장하면 "확정 문구가 이미 같음"으로 전송을 건너뛰고 저장만 하므로 저절로 맞춰진다.
- **새 그룹 이름:** LCD 대상이 있으면 앱이 계산한 이름을 `explicitName`으로 명시한다. 대상이 없으면 지금처럼 null을 보내 서버가 짓는다.

## 실패 시나리오

| 상황 | 엄격 경로 | 뒤따름 경로 |
|---|---|---|
| 확정 문구가 이미 새 이름과 같음 | 전송하지 않고 저장(오프라인이어도 됨) | 전송하지 않음 |
| `noLcd` 허브·그룹에 사육 모듈 없음 | LCD 단계 없이 저장 | 아무것도 안 함 |
| 기기 행 없음·해제됨 | `management_not_found` | 아무것도 안 함 |
| `isOnline == false` | 저장 안 함, `management_lcd_offline` | 2초 간격으로 최대 60초 기다린 뒤 포기 |
| 전송 요청 실패·35초 안에 확정 안 됨 | 저장 안 함, `management_lcd_failed` | 조용히 포기 |
| ACK만 잃었는데 기기는 새 문구를 띄움 | LCD만 새 이름이 된다. 다시 저장하면 재전송해 맞춘다 | — |
| LCD 확인 뒤 이름 저장 실패(시간 초과 포함) | 저장 오류를 그대로 보인다. LCD는 새 이름. 다시 저장하면 전송을 건너뛰고 저장 | — |
| 대기 중 화면 닫기·두 번 누르기 | `saving` 가드와 `PopScope`(기존)로 막는다 | 화면이 사라지면 `alive` 확인 뒤 중단 |

## 유저 체험 시뮬레이션

- **그룹 이름 바꾸기:** 그룹 편집에서 이름을 "누구네 집"으로 바꾸고 저장하면, 저장 중 상태가 1~2초 이어진 뒤 화면이 닫힌다. 홈 제목과 LCD가 함께 "누구네 집"이 된다.
  - 사육 모듈이 몇 분 전부터 꺼져 있었다면 바로 "사육 모듈이 연결돼 있지 않아 이름을 바꿀 수 없어요. 그룹에서 빼면 바꿀 수 있어요"가 뜨고 이름은 그대로다.
  - 방금 전원을 뽑았다면 서버가 아직 온라인으로 알고 있어 최대 35초 기다린 뒤 "LCD에 반영하지 못해 이름을 바꾸지 않았어요"가 뜬다.
- **LCD 문구 화면에서 바꾸기:** 홈 → LCD 표시 → 화면 표시 문구 줄. 이 줄에는 이름("1번 사육장")이 보인다.
  - 탭하면 입력칸에 "1번 사육장"이 채워져 있고, 카운터는 N/10이다. LCD가 다르면 입력칸 아래에 "지금 LCD: 누구네 집"이 보인다.
  - 손대지 않고 완료를 누르면 이름은 그대로 두고 LCD만 "1번 사육장"으로 맞춰진다.
  - 다른 그룹과 같은 이름이면 "이미 사용 중인 이름입니다."가 뜬다.
  - 성공하면 "이름과 LCD를 함께 바꿨어요" 스낵바가 뜨고 홈 이름도 바뀐다.
- **새 등록:**
  - 허브, 사육 모듈+카메라: 지금처럼 바로 묶이고 결과 화면이 뜬다. 몇 초에서 1분 안에 LCD가 `terra-…`에서 그룹 이름으로 바뀐다. LCD가 실패해도 화면에는 아무 표시가 없다.
  - 사육 모듈 1대: 같은 방식으로 LCD가 기기 이름이 된다.
- **기존 그룹에 사육 모듈 넣기:** 그룹 편집이나 등록 결과의 "합류"에서 사육 모듈을 넣으면 엄격 경로를 탄다. 꺼져 있으면 합류가 막힌다. 카메라만 합류할 때는 LCD를 건드리지 않는다.
- **빼기·그룹 삭제:** LCD는 옛 그룹 이름 그대로다(결정 B).
- **아무것도 안 고친 기존 사용자:** 업데이트 뒤에도 그대로다(결정 2).

## 근본 원인·전후 동작

- **원인:** LCD 문구는 기기별 자유 문구이고, 그룹 이름은 `enclosures.name`이다. 둘을 잇는 경로가 없다(`docs/references/2026-09-15-backend-redesign-reply.md §3.4`).
- **전:** 이름과 LCD를 따로 고친다. LCD는 20자 자유 문구이고, 중복은 안내 문구만 있다.
- **후:** 다섯 곳이 이름과 LCD를 함께 맞춘다. 엄격 4곳(그룹 편집, 기기 이름 편집, LCD 문구 화면, 등록 후 합류)과 뒤따름 1곳(등록 직후 자동 그룹·단독 등록)이다. LCD 화면은 10자 이름 편집기가 된다.

## 검증 방법

- `flutter analyze` 에러 0.
- `flutter test test/features/my_cage/` 통과(새 테스트 + 고친 기존 테스트).
- 병합 전 `flutter test` 전체 1회.
- **사용자만 확인 가능(실기):** 종류별로 1대씩(saver nano, 구 nano, 허브) 확인한다.
  - ① 온라인일 때 그룹 이름을 바꾸면 LCD에 반영된다.
  - ② 몇 분 전부터 꺼진 기기는 차단 문구가 뜬다.
  - ③ LCD 화면에서 바꾸면 홈 이름에 반영된다. 손대지 않고 완료하면 LCD만 맞춰진다.
  - ④ 새 허브를 등록하면 LCD가 그룹 이름이 된다.
  - ⑤ 사육 모듈 1대를 등록하면 LCD가 기기 이름이 된다.
  - ⑥ LCD 꺼짐 예약 중에도 ACK가 오는지.

## 사용자가 정할 것

- 새 문구(Global Constraints의 ko.json 값). 바꾸고 싶으면 승인할 때 알려 주세요. 그 밖에는 없음(A·B·C 결정 완료).

## Global Constraints

- **이름 규칙:** `validateManagementName`(10자·중복)을 재사용한다. LCD 화면 상한 `_maxLcdTextLength`는 20 → **10**.
- **ACK 대기:** 1초 간격, 상한 **35초**, 상한이 끝날 때 한 번 더 읽는다.
  - 성공 조건: `updatedAt != baseline && text?.trim() == 보낸 문구.trim()`.
  - 상수 `kLcdNameAckTimeout = Duration(seconds: 35)`. `kLcdPendingWindow`(30초)는 홈 표시용이라 그대로 둔다.
- **뒤따름 대기:** 온라인이 될 때까지 2초 간격, 최대 **60초**. 온라인이 되면 `setText`를 한 번 보내고 ACK는 기다리지 않는다.
- **ko.json(Task 1에서 추가):**
  - `management_lcd_offline` = "사육 모듈이 연결돼 있지 않아 이름을 바꿀 수 없어요. 그룹에서 빼면 바꿀 수 있어요"
  - `management_lcd_failed` = "LCD에 반영하지 못해 이름을 바꾸지 않았어요. 다시 시도해 주세요"
  - `lcd_name_saved` = "이름과 LCD를 함께 바꿨어요"
  - `lcd_current_text` = "지금 LCD: {}"
  - `lcd_screen_description` → "이 이름이 앱과 사육장 LCD에\n함께 표시돼요"
- **로딩:** 기존 저장 중 상태를 쓴다. `CircularProgressIndicator`는 쓰지 않는다.
- **Provider 위치:** `presentation/`.
- **버전:** feat이므로 minor. **`0.196.0+592` 이상**으로 하고, 병합 직전에 main보다 한 칸 위로 다시 맞춘다. `CHANGELOG.md` "변경" 항목을 쓴다.
- **건드리지 않는 것:**
  - 그룹 빼기·삭제 경로(결정 B)
  - 홈 "LCD 표시" 줄의 `resolveLcdText` 우선순위
  - LCD 전원·사진·꺼짐 예약
  - 허브 이름 동기
  - 서버·DB

## Review Focus

1. **허브 그룹:** LCD 대상은 허브의 사육장(device) 행이다(카메라 행 id로 `/lcd`를 부르면 404). → Task 3 `hub group rename targets device row`.
2. **그룹 밖 허브 이름 변경:** 기기 편집과 LCD 화면 모두 `rename`은 카메라 행으로, LCD는 사육장 행으로 보낸다. → Task 3 `ungrouped hub rename sends to paired device`, Task 4 `ungrouped hub renames camera row`.
3. **그룹 안 사육 모듈의 기기 이름 변경:** LCD를 보내지 않는다. → Task 3 `grouped device rename does not touch lcd`.
4. **카메라만 합류:** LCD를 보내지 않는다. → Task 5 `camera join to group with module does not touch lcd`.
5. **LCD 화면 입력칸 처음 값:** LCD 실제 문구가 아니라 이름이고, 손대지 않고 완료하면 LCD만 맞춘다. → Task 4 `field starts with display name`, `untouched name with different lcd sends lcd only`.

---

### Task 1: LcdNameGate·saveWithLcdName·sendLcdNameLater + 문구 키

**Files:**
- Create: `lib/features/my_cage/data/lcd_name_gate.dart`
- Create: `lib/features/my_cage/presentation/lcd_name_providers.dart` (`lcdNameGateProvider`)
- Modify: `assets/l10n/ko.json`
- Test: `test/features/my_cage/lcd_name_gate_test.dart`

**Context:**
- Depends on: 없음
- Produces:
  - `abstract class LcdNameGate { Future<DeviceLinkStatus?> probe(String deviceRowId); Future<void> sendConfirmed(String deviceRowId, String text, {required DateTime? baseline}); Future<void> send(String deviceRowId, String text); }`
  - `class RestLcdNameGate implements LcdNameGate` — `({required SupabaseModuleControlRepository module, required LcdRepository lcd, Duration poll = const Duration(seconds: 1), Duration timeout = kLcdNameAckTimeout})`
  - `Future<T> saveWithLcdName<T>(LcdNameGate gate, {required String? deviceRowId, required String name, required Future<T> Function() save})` — 판정 순서: deviceRowId null → save / probe null → `management_not_found` / `lcdSupport == noLcd` → save / 확정 문구 == name(trim) → save / `!isOnline` → `management_lcd_offline` / `sendConfirmed` 실패 → `management_lcd_failed` / save(오류는 그대로, 복원 없음).
  - `Future<void> sendLcdNameLater(LcdNameGate gate, {required String deviceRowId, required String name, required bool Function() alive, Duration poll = const Duration(seconds: 2), Duration limit = const Duration(seconds: 60)})` — 예외를 밖으로 내지 않는다.
  - `final lcdNameGateProvider = Provider.autoDispose<LcdNameGate>` — 기존 module·lcd repository provider를 조합한다.
- Must know: 실패는 `ManagementFailure(key)`로 낸다. gate는 **필수 인자**다(null이면 우회 통로가 된다).
- Acceptance: `flutter test test/features/my_cage/lcd_name_gate_test.dart` PASS.

- [ ] **Step 1: 실패 테스트 작성**
  - `null device just saves`
  - `missing row throws management_not_found`
  - `noLcd skips lcd`
  - `same confirmed text saves even when offline`
  - `offline throws management_lcd_offline and does not save`
  - `send failure throws management_lcd_failed and does not save`
  - `send then save in order`(기록 `['send:누구네 집', 'save']`)
  - `save failure rethrows without resending`(전송 1회)
  - fake_async `sendConfirmed`:
    - 2초 뒤 확정 → 완료
    - `updatedAt`은 바뀌었지만 문구가 다름 → 계속 대기
    - 35초 동안 변화 없음 → 마지막 1회 읽기 후 `management_lcd_failed`
    - 35초 직후 마지막 읽기에서 확정 → 성공
  - fake_async `sendLcdNameLater`:
    - 오프라인 → 6초 뒤 온라인 → 전송 1회
    - 60초 동안 오프라인 → 전송 0회
    - `alive()`가 false가 됨 → 중단
    - 같은 문구 → 전송 0회
- [ ] **Step 2: 실패 확인** — 컴파일 실패.
- [ ] **Step 3: 구현** — 위 시그니처대로. ko.json 키 5개를 추가·수정한다.
- [ ] **Step 4: 통과 확인.**
- [ ] **Step 5: 커밋** — `feat(lcd): 이름 변경 전 LCD 전송·확인 게이트`.

### Task 2: LCD 대상 찾기 (도메인)

**Files:**
- Modify: `lib/features/my_cage/domain/redesign_management.dart`
- Test: `test/features/my_cage/redesign_management_domain_test.dart`

**Context:**
- Depends on: 없음
- Produces:
  - `String? lcdDeviceOf(Iterable<ManagementKey> members)` — `kind == device` 키의 id. 없으면 null.
  - `String? lcdDeviceForItem(ManagementItem item)` — 사육장 행이면 자기 id, 허브 카메라 행(`isPairedHub`)이면 `pairedId`, 그 외는 null.
  - `bool lcdNameChanges(GroupEditDraft draft, ManagementInventory inventory)` — 새 그룹이면 사육장 키가 있을 때 true. 기존 그룹이면 이름이 원래와 다르거나 사육장 키가 새로 들어올 때 true. 카메라·도마뱀만 바뀌면 false.
- Acceptance: 도메인 테스트 PASS.

- [ ] **Step 1: 실패 테스트**
  - `hub group member resolves device row`
  - `camera-only group has no lcd device`
  - `adding device to existing group changes lcd`
  - `adding camera only does not change lcd`
  - `renaming group without device`(lcdDeviceOf null)
  - `unchanged group does not change lcd`
- [ ] **Step 2~4:** 실패 확인 → 구현 → PASS.
- [ ] **Step 5: 커밋** — `feat(management): LCD 대상 사육 모듈 찾기`.

### Task 3: 그룹·기기 편집 컨트롤러 (엄격)

**Files:**
- Modify: `lib/features/my_cage/presentation/device_management_controller.dart`
  - `GroupEditorController`·`DeviceEditorController` 생성자에 `LcdNameGate lcdGate` 필수 인자 추가
- Modify: 생성하는 세 곳에 `ref.watch(lcdNameGateProvider)`를 넘기고, ProviderScope key에 gate를 포함한다
  - `group_editor_screen.dart:59`
  - `pairing_pet_selection_screen.dart:49`
  - `device_detail_screen.dart:46`
- Modify: `lib/features/my_cage/data/redesign_group_repository.dart`
  - `saveGroup(…, {String? explicitName})` — 값이 있으면 `p_name`에 넣는다
- Test: `test/features/my_cage/redesign_management_controller_test.dart`(기존 생성 호출에 가짜 gate 추가)

**Context:**
- Depends on: Task 1, 2
- Must know:
  - `GroupEditorController.save`: `lcdNameChanges && lcdDeviceOf(state.members) != null`이면 `saveWithLcdName(… save: () => repo.saveGroup(state, explicitName: state.name.trim(), …))`. 아니면 지금 그대로.
  - `DeviceEditorController.save`: `item.groupId == null && lcdDeviceForItem(item) != null`일 때만 LCD를 경유한다.
  - `removeFromGroup`·`deleteGroup`은 바꾸지 않는다(결정 B).
- Acceptance: 컨트롤러 테스트 PASS.

- [ ] **Step 1: 실패 테스트**
  - `group rename sends lcd then saves with explicit name`
  - `hub group rename targets device row`
  - `offline group rename sets management_lcd_offline and keeps name`
  - `ungrouped hub rename sends to paired device`
  - `grouped device rename does not touch lcd`
  - `second save while waiting is ignored`
  - `new group without device keeps server default name`(`explicitName == null`)
  - `remove from group does not touch lcd`
- [ ] **Step 2~4:** 실패 확인 → 구현 → PASS.
- [ ] **Step 5: 커밋** — `feat(management): 그룹·기기 이름 변경 시 LCD 함께 반영`.

### Task 4: LCD 문구 화면 = 이름 편집 (엄격)

**Files:**
- Modify: `lib/features/my_cage/presentation/widgets/lcd_setting_tile.dart`(`_LcdScreen`)
- Modify: `lib/features/my_cage/presentation/widgets/device_setting_sheet.dart`
  - `submitAndClose`에 선택 인자 `String Function(Object error)? failureText` 추가(없으면 기존 `failureKey`)
- Modify: `lib/features/my_cage/presentation/lcd_settings_screen.dart:150-163`
  - '화면 표시 문구' 줄 값 = 이름
- Test: `test/features/my_cage/lcd_setting_tile_test.dart`, `lcd_settings_screen_test.dart`

**Context:**
- Depends on: Task 1, 3
- Must know:
  - **대상 찾기:** `managementInventoryProvider`에서 `ManagementKey(device, deviceId)`의 item을 찾는다.
    - 그룹에 있으면: 대상은 그룹, 중복 후보는 다른 그룹 이름, 저장은 `saveGroup(GroupEditDraft.existing(group, inventory).copy(name:, useDefaultName: false), explicitName: text)`.
    - 그룹 밖이면: 대상은 기기, 중복 후보는 `inventory.deviceNames(excluding:)`. 허브(`isPairedHub`)면 `rename`은 짝 카메라 행 키로 한다.
    - 인벤토리 로딩 중에는 완료를 비활성으로 둔다.
  - **입력칸 처음 값:** 대상의 현재 이름이다. `defaultText`·`lcdDisplayTextProvider`로 채우지 않는다. `defaultText` 인자는 제거한다.
  - **완료 비활성 조건:** `sending || !online || text.trim().isEmpty || (text.trim() == 현재 이름 && LCD 확정 문구 == 현재 이름)`.
  - **입력칸 아래:**
    - 검증 오류가 있으면 오류 문구를 오류색으로 보인다(`lcd_unique_hint` 자리).
    - 오류가 없고 LCD 확정 문구가 이름과 다르면 `lcd_current_text`.
    - 둘 다 아니면 기존 안내를 보인다.
  - **전송:**
    - `saveWithLcdName(gate, deviceRowId: deviceId, name: text, save: 이름이 그대로면 () async {} / 아니면 대상 저장)`.
    - 성공 키는 `lcd_name_saved`. 실패는 `failureText: (e) => e is ManagementFailure ? e.key.tr() : 'lcd_failed'.tr(args: ['$e'])`.
    - 성공 뒤 `managementMutationCompletedProvider()`를 부른다.
  - **유지:** `lcdPendingProvider`·`LcdTextStore` 저장(홈 "LCD 표시" 줄이 쓴다).
  - **고칠 기존 테스트**(`lcd_setting_tile_test.dart`):
    - 20자 상한(180·220행) → 10자
    - terra-ID로 채움(365행) → 이름으로 채움
    - 마지막 문구로 채움(397·430·464행) → 이름으로 채움 + `lcd_current_text` 표시
    - 안내 문구(303-307행) → 새 설명
    - 기대값만 바꾸고, 테스트를 지워서 우회하지 않는다.
- Acceptance: 두 테스트 파일 + `test/design/text_scale_overflow_test.dart` + `test/regression/redesign_baseline_guard_test.dart` PASS.

- [ ] **Step 1: 실패 테스트**
  - `field starts with display name`(그룹 "1번 사육장", LCD "누구네 집" → 입력칸 "1번 사육장", "지금 LCD: 누구네 집" 표시)
  - `untouched name with different lcd sends lcd only`(rename/saveGroup 0회, 전송 1회)
  - `counter shows N/10`
  - `duplicate group name blocks send`
  - `grouped device saves group name`
  - `ungrouped device renames device`
  - `ungrouped hub renames camera row`
  - `offline keeps button disabled`
  - `settings row shows name`
- [ ] **Step 2~4:** 실패 확인 → 구현과 기존 테스트 기대값 수정 → PASS.
- [ ] **Step 5: 커밋** — `feat(lcd): LCD 문구 화면에서 사육장 이름을 함께 바꾼다`.

### Task 5: 등록 흐름 — 합류(엄격)·자동 그룹·단독 등록(뒤따름)

**Files:**
- Modify: `lib/features/my_cage/presentation/device_add_flow_screen.dart:197-204`(합류 `onPrimary`)
- Modify: `lib/features/my_cage/presentation/device_add_flow_route.dart:48-110`(자동 그룹 `save` 뒤)
- Modify: `lib/features/my_cage/presentation/device_add_flow_controller.dart:655-663`(사육 모듈 단독이면 `_settleGroup` 전에 뒤따름 호출 — Route가 넘기는 콜백으로)
- Test: `test/features/my_cage/device_add_flow_test.dart`, `device_add_flow_screen_test.dart`

**Context:**
- Depends on: Task 1, 2
- Must know:
  - **합류:** 들어오는 기기가 사육 모듈(`lcdNameChanges`가 true)일 때만 `saveWithLcdName(… explicitName: 그 그룹 이름)`. 카메라만 합류하면 지금 그대로. 실패 문구는 기존 `failureText` 경로(`ManagementFailure.key.tr()`)로 그대로 뜬다.
  - **자동 그룹:** `saveGroup`은 지금 그대로 둔다(이름은 서버 기본값, 멱등 키 규칙도 그대로). 성공 뒤 `repository.load()`로 그룹 이름을 읽고, 사육장 행이 있으면 `unawaited(sendLcdNameLater(gate, deviceRowId:, name: 그룹 이름, alive: () => alive))`.
  - **단독 사육 모듈:** 등록 결과의 사육장 행 id와 인벤토리의 기기 이름으로 `sendLcdNameLater`를 부른다.
  - 뒤따름은 화면에 아무것도 띄우지 않고 등록 결과를 바꾸지 않는다.
- Acceptance: 두 테스트 파일 PASS.

- [ ] **Step 1: 실패 테스트**
  - `auto group saves then sends group name later`(저장 1회 → 전송 1회, 순서 저장 먼저)
  - `auto group lcd failure keeps group`
  - `single nano registration sends device name later`
  - `module join sends that group name before saving`
  - `camera join to group with module does not touch lcd`
  - `offline module join shows management_lcd_offline`
- [ ] **Step 2~4:** 실패 확인 → 구현 → PASS.
- [ ] **Step 5: 커밋** — `feat(device-add): 등록·합류 때 LCD를 이름에 맞춘다`.

### Task 6: 문서·버전

**Files:**
- Modify: `pubspec.yaml`, `CHANGELOG.md`
- Modify: `docs/contracts/cage-control.md`(LCD 문구 절 — "이름과 LCD는 하나다. 엄격 경로는 `saveWithLcdName`, 등록 직후는 `sendLcdNameLater`. 빼기·삭제는 LCD를 건드리지 않음(2026-12-17 사용자 결정)")
- Modify: `.claude/rules/cage-control.md` — 같은 한 줄

**Context:**
- Depends on: Task 1~5
- Acceptance: `flutter analyze` 에러 0, `flutter test` 전체 PASS.

- [ ] **Step 1: 버전·CHANGELOG** — 버전은 main보다 한 칸 위로, `0.196.0+592` 이상. CHANGELOG "변경"에 적는다:
  - 사육장 이름과 LCD 문구가 하나로 묶임
  - 그룹·기기 이름이나 LCD 문구 어느 쪽에서 바꿔도 함께 바뀌고, 사육 모듈이 꺼져 있으면 바꿀 수 없음
  - 새로 등록한 사육 모듈의 LCD에는 앱 이름이 표시됨
  - 이미 다르게 써 둔 LCD는 다음에 이름을 고칠 때 맞춰짐
- [ ] **Step 2: 검증** — `flutter analyze`, `flutter test` 실행.
- [ ] **Step 3: 커밋** — `chore(release): 사육장 이름·LCD 통일`.
