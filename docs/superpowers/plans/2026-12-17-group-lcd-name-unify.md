# 사육장 이름·LCD 문구 하나로 묶기 Implementation Plan

> **구현 방식 (CAOF):** 이 계획을 task 단위로 구현한다. Critical 트랙(파일 4개 이상)이라 Implementer `flutter-dev` 분리(GATE 4). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 앱에 보이는 사육장 이름과 사육 모듈 LCD 문구를 하나의 이름으로 묶는다. 어느 쪽에서 고쳐도 둘 다 바뀌고, LCD에 못 가면 아무것도 바뀌지 않는다.

**Architecture:** 새 `LcdNameGate`(data)가 기기 행을 읽어 LCD 대상 여부·온라인·현재 문구를 알려 주고, 문구를 보낸 뒤 서버 확정값(`devices.lcd_text`·`lcd_text_updated_at`)이 바뀔 때까지 기다린다. 순수 함수 `saveWithLcdName`이 "LCD 먼저 → 확인되면 이름 저장 → 저장 실패면 LCD 원래대로"를 한 곳에서 처리하고, 이름이 바뀌는 네 곳(그룹 편집, 기기 이름 편집, LCD 문구 화면, 등록 직후 자동 그룹)이 이 함수를 거친다.

**Tech Stack:** Flutter, Riverpod(StateNotifier), Supabase(`devices` SELECT), terra-server REST `POST /devices/{id}/lcd`, `clock`/`fake_async`.

**Spec:** 없음 — 2026-12-17 사용자 결정(이 문서 "합의 내용")이 근거다.

## 합의 내용 (2026-12-17 사용자 결정)

계기: 여러 대를 쓰면 1번 사육장 LCD엔 "누구네 집", 앱 그룹 이름은 "1번 사육장"이라 어느 게 어느 건지 파악이 안 된다. 운영 조회(12-17, 읽기만): 그룹에 든 사육 모듈 중 LCD 문구가 그룹 이름과 다른 기기 **27대 / 활성 41대**.

1. **한 이름, 양쪽에서 고침.** 앱 홈에 보이는 사육장 이름(그룹이면 그룹 이름, 그룹 밖이면 기기 이름 — `enclosure_set.dart:34` 규칙)과 LCD 문구는 같은 값이다. 그룹·기기 이름을 고치면 LCD로 가고, LCD 문구 화면에서 고치면 그 이름이 바뀐다. LCD 입력도 이름 규칙(10자, 중복 금지)을 따른다.
2. **기존 불일치는 다음에 고칠 때만 맞춘다.** 일괄 전송·확인 모달 없음.
3. **기기가 오프라인이면 이름 변경을 막는다.**
4. **사육 모듈을 그룹에 넣을 때(그룹 편집·등록 직후 자동 그룹·기존 그룹 합류) LCD도 그룹 이름으로 바꾼다.** 오프라인이면 저장을 막는다.
5. **LCD 기본값 버튼은 없앤다** — 이미 2026-09-16 사용자 결정으로 없다(`lcd_setting_tile.dart` 주석). 할 일 없음.
6. **LCD 전송이 실패하면 이름도 바뀌지 않고 실패를 알린다.** 구현은 "LCD 먼저 보내고 확인되면 이름 저장"으로 한다 — 되돌릴 일이 이름 저장 실패(드묾) 한 경우로 줄어든다.

## 가정

- 확인:
  - 그룹당 사육 모듈 최대 1대(서버 트리거 `terra_group_slot_guard`, 메모리 `project_hub_group_pair`) → 그룹과 LCD는 1:1.
  - 이름 상한 10자(`redesign_management.dart:127`), LCD 앱 상한 20자·서버 64자 → 이름은 항상 LCD에 들어간다.
  - 서버가 기기 ok ACK 때 `devices.lcd_text`·`lcd_text_updated_at`을 확정한다. 운영 30일 `lcd_bitmap` 23건 중 ok 22건, ACK p90 **1.5초**(12-17 조회).
  - 허브 이름 동기 트리거 `terra_hub_sync_name`은 허브 카메라 행↔사육장 행 이름만 맞추고 그룹 이름·LCD와 무관하다.
  - 허브 짝은 그룹 저장 때 카메라·사육장 두 키를 함께 보낸다 → 그룹 draft 구성원에 사육장(device) 키가 있다.
  - `LcdSupport.fromCapabilities`(`lcd_screen_state.dart:454`) — `noLcd`(LCD 없는 허브)만 문구를 못 받는다. 나머지(구 nano 포함)는 문구 전송이 된다.
  - LCD 문구 화면의 `deviceId`는 `devices.id`(uuid)이고, `ManagementKey(kind: device).id`와 같은 값이다.
- 미확인:
  - `POST /devices/{id}/lcd`가 명령 id를 돌려주는지(계약서 `~/Downloads/APP_INTEGRATION.md`가 지금 없다). → 쓰지 않는다. 확인은 `devices` 행 폴링으로 한다.
  - 운영 `devices.is_online`과 앱 화면의 온라인 판정(`moduleLinkProvider` = is_online AND 텔레메트리 최신)이 가끔 다를 수 있다. 오프라인 차단은 `is_online`으로 빨리 거르는 용도이고, 진짜 보증은 ACK 대기다(꺼진 기기는 ACK가 안 와 실패 → 아무것도 안 바뀜).

## 선택지와 추천

- **ACK 확인 방법:** (A) `devices` 행을 1초마다 다시 읽어 `lcd_text_updated_at`이 바뀌고 `lcd_text == 보낸 문구`인지 본다 ← **추천**, 운영에서 채워지는 것 확인됨. (B) 명령 id로 `commands` 행을 본다 — 응답 형식 미확인.
- **순서:** (A) LCD 먼저 → 확인 → 이름 저장 ← **추천**(결정 6). (B) 이름 먼저 → LCD → 실패 시 이름 되돌리기 — 구성원 변경까지 되돌려야 해서 실패 경로가 길다.
- **새 그룹 기본 이름:** 지금은 `p_name: null`로 서버가 이름을 짓는다. LCD 대상이 있으면 앱이 계산한 `draft.name`을 명시해 보낸다(이름을 알아야 먼저 보낼 수 있다). LCD 대상이 없으면 지금처럼 null.

## 실패 시나리오

| 상황 | 결과 |
|---|---|
| 저장 시점 `is_online == false` | 아무것도 안 보냄. `management_lcd_offline` 표시 |
| LCD 전송 요청 실패(네트워크·4xx·5xx) | 이름 저장 안 함. `management_lcd_failed` |
| 30초 안에 확정값이 안 바뀜 | 이름 저장 안 함. `management_lcd_failed`(LCD엔 늦게 반영될 수 있다 — 서버 명령 TTL 30초라 대개 버려진다) |
| LCD 확인 후 이름 저장 실패(중복 경합·네트워크) | 이전 확정 문구를 다시 보냄(최선, 결과 안 기다림). 이전 확정값이 `null`(기본 문구)이면 `clear`, 이전 값을 모르면(`updatedAt == null`) 아무것도 안 함. 저장 오류를 그대로 표시 |
| LCD 없는 허브(`noLcd`)·그룹에 사육 모듈 없음 | LCD 단계 없이 지금처럼 저장 |
| 새 이름이 이미 확정된 LCD 문구와 같음 | 전송 생략, 바로 저장 |
| 다른 폰·웹에서 이름 변경 | 범위 밖(그 경로는 LCD를 안 보낸다) |

## 유저 체험 시뮬레이션

- **그룹 이름 바꾸기:** 기기 관리 → 그룹 편집 → 이름을 "누구네 집"으로 → 저장. 버튼이 저장 중 상태로 1~2초 → 화면이 닫히고 홈 제목과 사육장 LCD가 모두 "누구네 집". 사육 모듈 전원이 꺼져 있으면 저장 버튼을 눌러도 닫히지 않고 "사육 모듈이 연결돼 있지 않아 이름을 바꿀 수 없어요"가 뜨며 이름은 그대로.
- **LCD 문구 화면에서 바꾸기:** 홈 → LCD 표시 → 화면 표시 문구. 입력칸에는 지금 앱 이름("1번 사육장")이 채워져 있다(LCD에 실제로 떠 있는 옛 문구가 아니라). 카운터는 N/10. 다른 그룹 이름과 같으면 완료가 실패하고 "이미 사용 중인 이름입니다."가 뜬다. 완료 → 1~2초 뒤 "이름과 LCD를 함께 바꿨어요" 스낵바, 홈 그룹 이름도 바뀜.
- **새 기기 등록 직후 자동 그룹:** 등록 완료 → 자동 묶기 → LCD가 기기 ID(`terra-…`)에서 "사육 환경 3"으로 바뀐다.
- **기존 그룹에 사육 모듈 넣기:** 그룹 편집 → 구성원에 사육 모듈 추가 → 저장 → 그 모듈 LCD가 그룹 이름으로 바뀐다.
- **아무것도 안 고친 기존 사용자:** 업데이트 뒤에도 LCD "누구네 집" / 앱 "1번 사육장" 그대로(결정 2). 한 번 고치는 순간 맞춰진다.

## 근본 원인·전후 동작

- 원인: LCD 문구는 기기별 자유 문구(`lcd_setting_tile.dart` "기기 이름과 연동되지 않는다"), 그룹 이름은 `enclosures.name`. 둘을 잇는 경로가 앱·서버 어디에도 없다(`2026-09-15-backend-redesign-reply.md §3.4`).
- 전: 이름과 LCD를 따로 고친다. LCD는 20자 자유 문구, 중복 안내만 있고 검사 없음.
- 후: 이름이 바뀌는 네 경로가 LCD를 먼저 맞추고 저장한다. LCD 화면은 이름 편집기가 된다(10자, 중복 검사).

## 검증 방법

- `flutter analyze` 에러 0.
- `flutter test test/features/my_cage/` 전부 통과 + 새 테스트(아래 task).
- 전체 `flutter test` 1회(병합 전).
- **사용자만 확인 가능(실기):** 온라인 사육 모듈로 그룹 이름 변경 → LCD 반영 / 전원 뽑고 변경 → 차단 문구 / LCD 화면에서 변경 → 홈 이름 반영 / 새 등록 자동 그룹 → LCD 기본 이름.

## 사용자가 정할 것

1. **그룹에서 사육 모듈을 빼거나 그룹을 지울 때 LCD.** 그 뒤 앱 이름은 기기 이름이 된다. 추천: **LCD는 건드리지 않는다**(다음에 이름을 고칠 때 맞춰짐 — 결정 2와 같은 원칙, 꺼진 기기 때문에 그룹 삭제가 막히지 않음). 다른 안: 빼기·삭제 때도 LCD를 기기 이름으로(오프라인이면 차단).
2. **새 문구 3개** (ko.json, 아래 Global Constraints) — 바꾸고 싶으면 승인 때 알려 주세요.

## Global Constraints

- 이름 규칙: `validateManagementName`(10자·중복) 재사용. LCD 화면 상한 `_maxLcdTextLength` 20 → **10**.
- ACK 대기: 폴링 간격 **1초**, 상한 `kLcdPendingWindow`(**30초**) 재사용. 성공 조건 = `updatedAt != baseline && text == 보낸 문구`.
- 오류 키(ko.json 추가): `management_lcd_offline` = "사육 모듈이 연결돼 있지 않아 이름을 바꿀 수 없어요", `management_lcd_failed` = "LCD에 반영하지 못해 이름을 바꾸지 않았어요. 다시 시도해 주세요", `lcd_name_saved` = "이름과 LCD를 함께 바꿨어요". `lcd_screen_description` → "이 이름이 앱과 사육장 LCD에\n함께 표시돼요".
- 로딩 표시는 기존 저장 중 상태를 쓴다. `CircularProgressIndicator` 금지.
- 버전: feat → `0.196.0+591`(병합 직전 main보다 한 칸 위로 재조정). `CHANGELOG.md`에 "변경" 항목.
- 건드리지 않는 것: 홈 "LCD 표시" 줄의 표시 우선순위(`resolveLcdText`), LCD 전원·사진·꺼짐 예약, 허브 이름 동기, 그룹 빼기·삭제(사용자 결정 1이 "건드리지 않음"일 때), 서버·DB.

## Review Focus

1. 허브모듈을 그룹에 넣거나 허브 그룹 이름을 바꿀 때 — LCD 대상은 허브의 **사육장(device) 행**이어야 한다(카메라 행 id로 `/lcd`를 부르면 404). → Task 3 테스트 `hub group rename targets device row`.
2. 그룹 밖 허브의 이름을 기기 편집에서 바꿀 때 — 편집 대상 item은 카메라 행이고 LCD는 `pairedId`(사육장 행)로 가야 한다. → Task 3 테스트 `ungrouped hub rename sends to paired device`.
3. 저장 중(최대 30초) 화면을 닫거나 두 번 누를 때 — `saving` 가드와 `mounted` 확인 유지. → Task 3 테스트 `second save while waiting is ignored`.
4. 그룹 안 사육 모듈의 **기기 이름**을 바꿀 때 — 앱 표시 이름이 아니므로 LCD를 보내면 안 된다. → Task 3 테스트 `grouped device rename does not touch lcd`.
5. LCD 화면 입력칸 처음 값이 LCD 실제 문구가 아니라 앱 이름인지(옛 "누구네 집"이 다시 저장되지 않게). → Task 4 테스트 `field starts with display name`.

---

### Task 1: LcdNameGate + saveWithLcdName

**Files:**
- Create: `lib/features/my_cage/data/lcd_name_gate.dart`
- Test: `test/features/my_cage/lcd_name_gate_test.dart`

**Context:**
- Depends on: 없음
- Produces:
  - `class LcdProbe { final LcdSupport support; final bool online; final DeviceLcdText lcd; }`
  - `abstract class LcdNameGate { Future<LcdProbe> probe(String deviceRowId); Future<void> sendConfirmed(String deviceRowId, String text, {required DateTime? baseline}); Future<void> restore(String deviceRowId, DeviceLcdText previous); }`
  - `class SupabaseLcdNameGate implements LcdNameGate` — 생성자 `({required Future<Map<String, Object?>?> Function(String id) loadRow, required LcdRepository lcd, Duration poll = const Duration(seconds: 1), Duration timeout = kLcdPendingWindow})`. `loadRow`는 `devices`에서 `id, capabilities, is_online, lcd_text, lcd_text_updated_at` 한 행.
  - `Future<T> saveWithLcdName<T>(LcdNameGate? gate, {required String? deviceRowId, required String name, required Future<T> Function() save})`
  - `final lcdNameGateProvider = Provider.autoDispose<LcdNameGate?>` — 로그아웃이면 null, 계정 id만 select-watch.
- Must know: 실패는 모두 `ManagementFailure(key)`로 던진다(호출 쪽이 이미 `errorKey`로 보여 준다). `restore`는 예외를 삼킨다. 타이머는 `clock`·`Future.delayed`로 써서 `fake_async`로 시험한다.
- Acceptance: `flutter test test/features/my_cage/lcd_name_gate_test.dart` 통과.

- [ ] **Step 1: 실패 테스트 작성** — 가짜 gate로 `saveWithLcdName` 순서를 고정한다.
  - `null gate or null device just saves` — save 1회, 전송 0회.
  - `noLcd skips lcd` — probe support `noLcd` → 전송 0회, save 1회.
  - `same confirmed text skips send` — `lcd.text == name && confirmed` → 전송 0회.
  - `offline throws management_lcd_offline and does not save`.
  - `send failure throws management_lcd_failed and does not save`.
  - `send then save in order` — 호출 기록이 `['send:누구네 집', 'save']`.
  - `save failure restores previous text and rethrows` — 이전 `DeviceLcdText('1번', updatedAt: t)` → `restore` 1회, save 오류가 그대로 나온다.
  - `SupabaseLcdNameGate.sendConfirmed`(fake_async): 행이 2초 뒤 `{lcd_text: '누구네 집', lcd_text_updated_at: t2}`로 바뀌면 완료 / 30초 동안 안 바뀌면 `management_lcd_failed` / `updatedAt`은 바뀌었지만 문구가 다르면 계속 기다린다.
  - `restore`: 이전 `text == null && confirmed` → `lcd.clear` 1회 / `updatedAt == null` → 호출 0회.
- [ ] **Step 2: 실패 확인** — `flutter test test/features/my_cage/lcd_name_gate_test.dart` → 컴파일 실패.
- [ ] **Step 3: 구현** — 위 시그니처. `probe`의 `online`은 `is_online == true`만 true. `support`는 `LcdSupport.fromCapabilities`.
- [ ] **Step 4: 통과 확인** — 같은 명령 PASS.
- [ ] **Step 5: 커밋** — `feat(lcd): 이름 변경 전 LCD 전송·확인 게이트`.

### Task 2: LCD 대상 찾기 (도메인)

**Files:**
- Modify: `lib/features/my_cage/domain/redesign_management.dart` (함수 추가)
- Test: `test/features/my_cage/redesign_management_domain_test.dart`

**Context:**
- Depends on: 없음
- Produces:
  - `String? lcdDeviceOf(ManagementInventory inventory, Iterable<ManagementKey> members)` — 구성원 중 `kind == device`인 키의 id(그룹당 최대 1개). 없으면 null.
  - `String? lcdDeviceForItem(ManagementItem item)` — 사육장 행이면 자기 id, 허브 카메라 행(`isPairedHub`)이면 `pairedId`, 그 외 null.
  - `bool lcdNameChanges(GroupEditDraft draft, ManagementInventory inventory)` — 이름이 원래와 다르거나, 사육장 키가 원래 그룹 구성원에 없다가 새로 들어오면 true. 새 그룹은 사육장 키가 있으면 true.
- Acceptance: 도메인 테스트 통과.

- [ ] **Step 1: 실패 테스트** — `hub group member resolves device row`(허브 쌍 두 키 → device id), `camera-only group has no lcd device`, `adding device to existing group changes lcd`, `renaming group without device does not change lcd`, `unchanged group does not change lcd`.
- [ ] **Step 2~4:** 실패 확인 → 구현 → `flutter test test/features/my_cage/redesign_management_domain_test.dart` PASS.
- [ ] **Step 5: 커밋** — `feat(management): LCD 대상 사육 모듈 찾기`.

### Task 3: 그룹·기기 편집 컨트롤러 연결

**Files:**
- Modify: `lib/features/my_cage/presentation/device_management_controller.dart` (`GroupEditorController.save`, `DeviceEditorController.save`, 생성자에 `LcdNameGate? lcdGate` 선택 인자)
- Modify: 두 컨트롤러를 만드는 곳(`group_editor_screen.dart`의 override, `DeviceEditorController` 생성 위치)에서 `ref.watch(lcdNameGateProvider)` 전달
- Modify: `lib/features/my_cage/data/redesign_group_repository.dart` `saveGroup`에 `{String? explicitName}` — 주어지면 `p_name`에 그 값
- Test: `test/features/my_cage/redesign_management_controller_test.dart`

**Context:**
- Depends on: Task 1, 2
- Must know:
  - `GroupEditorController.save`: 기존 검증 뒤, `lcdNameChanges`가 true이고 `lcdDeviceOf`가 있으면 `saveWithLcdName(gate, deviceRowId:…, name: draft.name.trim(), save: () => repo.saveGroup(state, explicitName: draft.name.trim(), …))`. 아니면 지금 그대로(`useDefaultName`이면 null).
  - `DeviceEditorController.save`: `item.groupId == null`이고 `lcdDeviceForItem(item)`이 있을 때만 LCD 경유. 그룹 안 기기 이름은 LCD와 무관.
  - 그룹 빼기·삭제는 바꾸지 않는다(사용자가 정할 것 1의 추천안 기준. 다른 안으로 정해지면 이 task에 `removeFromGroup`·`deleteGroup` 경로 추가).
  - 대기 중 `state.saving == true`라 두 번째 save는 무시된다(기존 가드).
- Acceptance: `flutter test test/features/my_cage/redesign_management_controller_test.dart` PASS.

- [ ] **Step 1: 실패 테스트** — 가짜 gate·repo로: `group rename sends lcd then saves with explicit name`, `hub group rename targets device row`, `offline group rename sets management_lcd_offline and keeps name`, `ungrouped hub rename sends to paired device`, `grouped device rename does not touch lcd`, `second save while waiting is ignored`, `new group without device keeps server default name`(`explicitName == null`).
- [ ] **Step 2~4:** 실패 확인 → 구현 → PASS.
- [ ] **Step 5: 커밋** — `feat(management): 그룹·기기 이름 변경 시 LCD 함께 반영`.

### Task 4: LCD 문구 화면 = 이름 편집

**Files:**
- Modify: `lib/features/my_cage/presentation/widgets/lcd_setting_tile.dart` (`_LcdScreen`)
- Modify: `assets/l10n/ko.json` (Global Constraints의 키)
- Test: `test/features/my_cage/lcd_setting_tile_test.dart`

**Context:**
- Depends on: Task 1, 3(`saveGroup(explicitName)`)
- Must know:
  - 화면은 `managementInventoryProvider`로 이 기기(`ManagementKey(device, deviceId)`)의 item을 찾는다. 그룹에 있으면 대상=그룹(이름·중복 후보=다른 그룹 이름), 없으면 대상=기기(중복 후보=`inventory.deviceNames(excluding:)`). 허브면 item은 사육장 행이지만 그룹 밖 이름 변경은 카메라 행으로 `rename`해야 서버 트리거가 짝을 맞춘다(허브 짝은 카메라 행으로 한 번만 `rename_item` — 회신 문서 23행).
  - 입력칸 처음 값 = 위 대상의 현재 이름. `lcdDisplayTextProvider`·`defaultText`로 채우지 않는다.
  - `_maxLcdTextLength` = 10. 완료 시 `validateManagementName` 오류를 입력칸 아래 안내 줄 자리에 보인다(키 `lcd_unique_hint` 자리 재사용, 오류면 오류색).
  - 전송: `saveWithLcdName(gate, deviceRowId: deviceId, name: text, save: 그룹이면 saveGroup(GroupEditDraft.existing(...), explicitName: text) / 기기면 repo.rename(...))`. 성공 키 `lcd_name_saved`, 실패는 `ManagementFailure.key`를 보인다. 성공 뒤 `managementMutationCompletedProvider`를 불러 홈 이름을 갱신한다.
  - 인벤토리 로딩 중엔 완료 비활성(스켈레톤 규칙).
  - 기존 `lcdPendingProvider`·`LcdTextStore` 저장은 유지(홈 "LCD 표시" 줄이 쓴다).
- Acceptance: `flutter test test/features/my_cage/lcd_setting_tile_test.dart test/features/my_cage/lcd_settings_screen_test.dart` PASS, `test/design/text_scale_overflow_test.dart` PASS.

- [ ] **Step 1: 실패 테스트** — `field starts with display name`(그룹 "1번 사육장", LCD 서버값 "누구네 집" → 입력칸 "1번 사육장"), `counter shows N/10`, `duplicate group name blocks send`, `grouped device saves group name`, `ungrouped device renames device`, `offline keeps button disabled`(기존 동작 유지).
- [ ] **Step 2~4:** 실패 확인 → 구현 → PASS.
- [ ] **Step 5: 커밋** — `feat(lcd): LCD 문구 화면에서 사육장 이름을 함께 바꾼다`.

### Task 5: 등록 직후 자동 그룹·그룹 합류

**Files:**
- Modify: `lib/features/my_cage/presentation/device_add_flow_route.dart:48-62` (`save`)
- Modify: `lib/features/my_cage/presentation/device_add_flow_screen.dart:197-204` (`onPrimary`)
- Test: `test/features/my_cage/device_add_flow_test.dart`, `device_add_flow_screen_test.dart`

**Context:**
- Depends on: Task 1, 2, 3
- Must know: 두 곳 모두 `lcdDeviceOf(inventory, draft.members)`가 있으면 `saveWithLcdName`로 감싸고 `explicitName: draft.name`. 새 그룹이면 이름은 `nextManagementName('management_default_group'.tr(), 기존 그룹 이름)`. 멱등 키 규칙(구성마다 하나)은 그대로. LCD 실패면 그룹이 안 만들어지고 기존 실패 문구 자리에 `management_lcd_failed`가 뜬다 — "따로 쓰기"로 넘어갈 수 있는 기존 흐름 유지.
- Acceptance: 두 테스트 파일 PASS.

- [ ] **Step 1: 실패 테스트** — `auto group sends default group name to lcd`, `join existing group sends that group name`, `lcd failure leaves devices ungrouped`.
- [ ] **Step 2~4:** 실패 확인 → 구현 → PASS.
- [ ] **Step 5: 커밋** — `feat(device-add): 자동 그룹 때 LCD에 그룹 이름`.

### Task 6: 문서·버전

**Files:**
- Modify: `pubspec.yaml`, `CHANGELOG.md`, `docs/contracts/cage-control.md`(LCD 문구 절 — "이름과 LCD는 하나, 경로 `saveWithLcdName`" 한 줄)
- Context: Depends on: Task 1~5. Acceptance: `flutter analyze` 에러 0, `flutter test` 전체 PASS.

- [ ] **Step 1:** 버전 `0.196.0+591`(main 확인 후 한 칸 위), CHANGELOG "변경: 사육장 이름과 LCD 문구가 하나로 묶임 — 어느 쪽에서 바꿔도 함께 바뀌고, 사육 모듈이 꺼져 있으면 바꿀 수 없음. 기존에 다르게 쓴 LCD는 다음에 이름을 고칠 때 맞춰짐".
- [ ] **Step 2:** `flutter analyze` → 0 errors, `flutter test` → All tests passed.
- [ ] **Step 3: 커밋** — `chore(release): 0.196.0 사육장 이름·LCD 통일`.
