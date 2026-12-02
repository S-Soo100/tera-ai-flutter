# 허브 카메라·사육장 한 쌍 다루기 Implementation Plan (2차 — 검수 반영)

> **구현 방식 (CAOF):** 이 계획을 task 단위로 구현한다. Critical 트랙이라 Implementer(`flutter-dev`) 분리(GATE 4). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 허브(카메라 행 1 + 사육장 행 1, `cameras.device_id`로 연결)를 기기 관리·그룹 편집에서 한 덩어리로 다룬다. 등록하면 두 행이 같은 그룹에 들어가고, 넣기·빼기·이름·해제가 함께 움직이게 한다.

**Architecture:** DB 구성은 그대로 읽고(두 행 모두 인벤토리에 남긴다) 화면 표시만 합친다. `ManagementItem`에 짝 id(`pairedId`)를 두고, 인벤토리가 "표시용 목록"을 따로 낸다(허브 사육장 행은 숨기고 카메라 행이 대표). 저장 draft는 항상 두 키를 함께 담는다. 그래서 `p_device_id`·`p_camera_id`·`p_expected_members`에 둘 다 실린다.

**Tech Stack:** Flutter, Riverpod(StateNotifier), Supabase RPC(`redesign_*_v1`), easy_localization.

**Spec:** 이관훈님 서버 방안(2026-11-30, 요약·회신 `docs/handoffs/2026-11-30-hub-group-server-reply.md`), 사용자 결정 2026-11-30 "추천안대로 확정", 검수 `docs/superpowers/plans/2026-11-30-hub-group-pair-review-final.md`.

## 가정

- 확인:
  - 앱은 `cameras.device_id`를 읽지 않는다. 허브는 기기 관리에 사육장·카메라 2개로 보인다.
  - 운영 DB(2026-11-30 조회만 함): `cameras.device_id` 컬럼이 있다. 살아 있는 허브 쌍 5개는 모두 같은 그룹·같은 이름·같은 소유자이고 `capabilities.hub = true`다. 갈라진 쌍 0, nano 사육장과 허브 카메라가 섞인 그룹 0.
  - `managementInventoryProvider`는 autoDispose이고 매번 DB를 읽는다. 로컬 캐시는 없다.
  - `saveGroup`은 종류별 첫 id만 보낸다(`redesign_group_repository.dart:133-135`). `GroupEditDraft.select`는 같은 종류를 바꿔치기한다. `GroupEditDraft.existing`은 `members(groupId)`만 담는다(`redesign_management.dart:119-129`).
  - 허브 BLE 등록 결과는 카메라 1개뿐이라 자동 묶기(`device_add_flow_controller.dart:646`, `ids.length != 2`)를 안 탄다. 결과 화면의 제목·부제·버튼은 `confirmed == 1` 분기를 탄다(`device_add_flow_screen.dart:913-919, 951-953, 1009-1024`).
  - 그룹 카드는 구성원 행이 아니라 종류 아이콘을 그린다(`widgets/management_widgets.dart:395-399`).
  - `PT409`는 지금 전부 `management_members_changed`로 바뀐다(`redesign_group_repository.dart:236`).
  - `assignEnclosure`는 정의 2개와 테스트 fake 1개(`test/features/my_cage/camera_rotate_test.dart:34`) 말고는 호출하는 곳이 없다.
- 미확인 (회신 초안으로 서버에 묻는다):
  - U1: 허브 `PAIR_OK` 시점에 `cameras.device_id`가 채워져 있는지, 두 행이 그룹에 이미 들어가 있는지.
  - U2: 이름 동기 트리거(짝 이름을 같이 바꾸고 짝끼리는 중복 검사에서 제외)의 배포 시점.
  - U3: `redesign_remove_group_member_v1`(카메라 1개 빼기)이 짝도 같이 빼는지.
  - U4: 허브 해제를 묶는 배포 시점(카메라를 unlink하면 사육장도 같이 해제).
  - U5: `group_slot_taken`의 `message`가 정확히 그 값인지, `details` 형식이 `kind=device occupied_by=<uuid>`인지.

## 선택지와 추천

| 결정 | 선택지 | 추천(채택) · 이유 |
|---|---|---|
| 허브 판별 | `cameras.device_id` / `capabilities.hub` | **`cameras.device_id`**. 두 행을 잇는 구조 정보다. 앱 이름은 `isPairedHub`로 해서 `Device.isHub`(히터·LCD용)와 헷갈리지 않게 한다 |
| 대표 행 | 카메라 / 사육장 | **카메라**. BLE 등록과 Wi-Fi 변경이 카메라 경로다 |
| 인벤토리 | 두 행을 한 객체로 합침 / 두 행 유지 + `pairedId` | **두 행 유지**. expected_members가 DB 구성 그대로여야 한다(서버 확인 1번) |
| 편집기 위치 | "사육장" 칸 / 새 "허브" 칸 | **"사육장" 칸에 허브 태그**. 허브가 선택되면 카메라 칸 목록 대신 안내 한 줄 |
| 그룹 카드 | 표시 목록 / 전체 목록 | **전체 `members`**. 카드는 종류 아이콘이라 허브가 사육장·카메라 아이콘 둘 다로 정확히 보인다 |
| 출시 시점 | Task별 분할 병합 / 한 번에 | **서버 트리거(U2·U3·U4) 배포 확인 뒤 한 번에 병합**. 서버 트리거 1번이 원래 버그를 서버 쪽에서 고친다. 앱이 먼저 나가면 허브 사육장 이름을 고칠 길이 사라진다(회귀) |

## 실패 시나리오

1. **U1 실패(등록 직후 `device_id`가 비어 있음):** 자동 묶기가 짝을 못 찾아 `null`을 돌려준다. 결과 화면은 지금의 단일 카메라 흐름으로 간다. 합류 카드가 nano 그룹을 권하면 서버가 409를 내고, 새 안내 문구와 [새 그룹 만들기]가 뜬다. 데이터는 바뀌지 않는다.
2. **PAIR_OK 때 두 행 중 하나만 그룹에 있음:** 짝 등록에서는 그 그룹으로 합친다(실패로 처리하지 않는다).
3. **반쪽 상태(짝 한쪽만 그룹에 있음, 운영 0):** 편집기를 열면 `existing`이 짝을 보충해 두 키로 저장하고, 서버가 정리한다. 보충한 결과 사육장이 2대가 되면(nano 사육장과 허브 카메라가 섞인 그룹, 운영 0) 로컬 `management_one_per_kind`가 저장을 막는다. 사용자는 사육장 칸에서 하나를 골라 해소한다.
4. **`details`/`message` 형식이 다름(U5):** 종류를 못 읽으면 공용 문구 `management_slot_taken`을 띄운다. `message`가 다르면 지금처럼 `members_changed`로 떨어진다(데이터 안전).
5. **서버 배포 전에 병합하려는 유혹:** 병합 조건을 "회신에서 U2·U3·U4 배포 확인"으로 계획서에 고정한다. finish 전에 이 조건을 확인한다.

## 유저 체험 시뮬레이션

- **허브 등록:** 기기 추가 → Wi-Fi 입력 → 등록이 끝나면 결과 화면 제목은 "허브를 등록했어요", 부제는 "사육장과 카메라를 한 그룹에 묶었어요". [사육장 추가하기]는 나오지 않고 [도마뱀 등록하기]가 나온다. "사육장 2에 연결할까요?" 합류 카드는 뜨지 않는다. 홈에 새 그룹이 생기고 사육장 제어와 카메라가 함께 보인다.
- **기기 관리:** 그룹 카드는 지금처럼 사육장·카메라 아이콘. 미지정 목록에서는 허브가 한 줄(허브 태그).
- **그룹 편집 → 구성원 선택:** "사육장" 칸에 nano 사육장들과 "허브 3 [허브]"가 있다. 허브를 누르면 선택되고 "카메라" 칸 목록이 "허브에 카메라가 함께 들어 있어요" 한 줄로 바뀐다. nano 사육장을 누르면 허브가 풀리고 카메라 칸이 돌아온다. 허브가 다른 그룹에 있으면(사육장 행만 다른 그룹이어도) 이동 확인창이 뜬다.
- **검토 단계:** 구성원 목록에 허브 한 줄과 개체.
- **자리가 찬 그룹(서버 거절):** 저장 버튼 위에 "이 그룹에는 이미 사육장 기기가 있어요. 새 그룹을 만들어 넣어 주세요"와 [새 그룹 만들기]. 누르면 지금 편집 화면이 그 기기가 선택된 새 그룹 화면으로 바뀐다.
- **허브 이름 변경:** 허브 상세에서 바꾸면 홈 사육장·카메라 탭에도 같은 이름이 보인다(서버 트리거).
- **허브 삭제:** 확인창 "허브를 삭제하시겠습니까? 카메라와 사육장이 함께 해제돼요. …". 삭제하면 목록·홈·카메라 탭에서 둘 다 사라진다.
- **nano + 구형 카메라 사용자:** 사육장 1대 단독 등록은 지금과 같다. 카메라 1대 단독 등록은 짝을 찾는 조회가 한 번 늘 뿐 화면은 같다.

## 근본 원인·전후 동작

- 근본 원인: 앱이 허브 두 행의 연결을 모른다. 그래서 카메라만 `save_group`에 보낸다. `save_group`은 `p_device_id`에 없는 기기를 그룹에서 빼므로 사육장 행이 빠진다.
- 전: 허브를 그룹에 넣거나 편집해 저장하면 사육장 행이 빠질 수 있다. 목록에 2개로 보이고, 등록 뒤 합류 카드가 nano 그룹을 권한다.
- 후: 모든 저장이 두 키를 보낸다. 목록에 1개로 보이고, 등록하면 새 그룹에 함께 들어간다.

## 검증 방법

- 자동: `flutter analyze`(에러 0), `flutter test test/features/my_cage/`, `flutter test test/design/text_scale_overflow_test.dart`, `flutter test test/regression/`, 마지막에 `flutter test` 전체.
- 사용자만 확인 가능: 실기기 허브 등록 → 자동 그룹(U1에 따라 다름). 허브 이름 변경·삭제(서버 트리거 배포 뒤). 새 표시(허브 태그·안내 문구·결과 화면 문구)는 디자이너 확인 목록에 캡처로 올린다.

## 사용자가 정할 것

- 확정(2026-11-30): ① 허브 카드 1개 ② 허브 그룹에서 카메라 따로 고르기 숨김 ③ 이름은 서버 트리거로 ④ 해제 확인창에 함께 해제 문구 ⑤ 등록 시 자동 그룹, 합류 카드 생략.
- 이번 계획에서 새로 정한 것(승인 시 함께 확정): 서버 배포 확인 뒤 한 번에 병합. 결과 화면 문구 "허브를 등록했어요" / "사육장과 카메라를 한 그룹에 묶었어요".

## Global Constraints

- 하드코딩 문자열·색 금지(`ko.json` 키, `context.glass`). `CircularProgressIndicator` 금지, 고정 `TextScaler` 금지.
- 쓰기는 `redesign_*_v1` RPC와 REST unlink만 쓴다. 직결 UPDATE로 우회하지 않는다.
- 버전: 첫 `lib/` 커밋(Task 1)에서 `pubspec.yaml`을 main보다 minor 한 칸 올린다(build+1). CHANGELOG는 각 task 커밋에 한글로 덧붙인다(같은 버전 항목).
- 브랜치 `feat/hub-group-pair` 하나. **병합(finish)은 서버 회신에서 U2·U3·U4 배포 확인 뒤.** 그 전에는 push까지만 한다.
- 건드리지 않는 것: 홈(`home/`) 표시·제어, `cage_control_actions.dart`, `Device.isHub` 판단, BLE 프로토콜, nano + 구형 카메라 흐름, 서버 함수.

## Review Focus

1. 허브 그룹을 열고 아무것도 바꾸지 않고 저장 → `p_device_id = d1`, `p_camera_id = c1`, expected_members 2줄. → Task 3 `existing hub group resends both keys`.
2. 반쪽 상태(c1만 그룹 g, d1 미지정)로 g를 편집 → draft에 d1 보충, `expectedGroups[d1] == null`. → Task 3 `existing supplements missing partner`.
3. 사육장 1대 단독 등록 → autoGroup 호출 0(nano 흐름 불변). → Task 4 `single device skips auto group`.
4. 허브 등록 결과 화면에 `device_add_continue_kind` 없음, `device_add_pet` 있음. → Task 4 화면 테스트.
5. 짝 이름 제외 중복 검사. → Task 6 `rename hub ignores partner name`.

---

### Task 1: 짝 정보 읽기와 표시용 목록

**Files:**
- Modify: `lib/features/my_cage/domain/redesign_management.dart`, `lib/features/my_cage/data/redesign_group_repository.dart` (`load`), `pubspec.yaml`, `CHANGELOG.md`, `docs/supabase-schema.md`(cameras에 `device_id uuid → devices.id` 한 줄)
- Test: `test/features/my_cage/redesign_management_domain_test.dart`, `test/features/my_cage/redesign_group_repository_test.dart`

**Context:**
- Depends on: 없음
- Produces:
  - `ManagementItem.pairedId` (`String?`), `bool get isPairedHub => pairedId != null`
  - `ManagementInventory.pairOf(ManagementKey key) → ManagementItem?`
  - `ManagementInventory.displayItems` (허브 사육장 행 제외), `displayMembers(String groupId)`, `displayUngrouped` (기존 정렬 규칙과 같다)
  - `canAddGroup`은 `displayUngrouped`/`displayMembers` 기준으로 바꾼다
- Must know: `items`/`members`/`ungrouped`는 바꾸지 않는다. 쌍은 표시 대상 카메라의 `device_id`가 표시 대상 기기 id일 때만 맺는다. 두 카메라가 같은 기기를 가리키면 쌍을 맺지 않는다. devices 행의 `device_id`(하드웨어 문자열)와 cameras 행의 `device_id`(uuid FK)는 이름만 같으니 섞지 않는다.
- Acceptance: 아래 테스트 통과, `flutter analyze` 0.

- [x] Step 1: 실패 테스트 — 쌍 맺기(c1→d1, d1→c1). 짝 기기에 `unlinked_at`이 있으면 null. `displayUngrouped`에 d1 없음. 갈라진 쌍(c1∈g2, d1∈g1)이면 `displayMembers('g2')`에 c1이 있고, `members('g1')`에 d1이 있다. `canAddGroup`: 허브만 든 그룹 1개, 미지정 0이면 false.
- [x] Step 2: 실패 확인 `flutter test test/features/my_cage/redesign_management_domain_test.dart test/features/my_cage/redesign_group_repository_test.dart`
- [x] Step 3: 구현 + 버전·CHANGELOG·스키마 문서
- [x] Step 4: 통과 확인
- [x] Step 5: 커밋 `feat(my_cage): 허브 카메라·사육장 짝 읽기와 표시용 목록`

### Task 2: 목록에서 허브 한 줄로 표시

**Files:**
- Modify: `lib/features/my_cage/presentation/device_management_screen.dart:95-106`(미지정 목록만 `displayUngrouped`, 그룹 카드는 `members` 유지), `lib/features/my_cage/presentation/widgets/management_widgets.dart`(`ManagementItemRow`에 허브 태그), `assets/l10n/ko.json`(`"management_kind_hub": "허브"`), `CHANGELOG.md`
- Test: `test/features/my_cage/device_management_screen_test.dart`

**Context:**
- Depends on: Task 1
- Must know: 행 아이콘은 `ManagementItemIcon(kind)`다. 허브 대표 행은 `ManagementItemIcon(ManagementKind.device)` + `AppTag('management_kind_hub'.tr())`로 그린다. 그룹 카드(`ManagementGroupCard`)는 바꾸지 않는다.
- Acceptance: 미지정 허브 쌍 + nano 사육장 → 미지정 행 2개, "허브" 태그 1개. 허브 그룹 카드에 사육장·카메라 아이콘이 둘 다 보인다.

- [x] Step 1: 위젯 테스트 `hub pair renders one row`, `hub group card keeps both icons`
- [x] Step 2: 실패 확인 `flutter test test/features/my_cage/device_management_screen_test.dart`
- [x] Step 3: 구현
- [x] Step 4: 통과 + `flutter test test/design/text_scale_overflow_test.dart`
- [x] Step 5: 커밋 `feat(my_cage): 기기 관리에서 허브를 한 줄로`

### Task 3: 그룹 편집 — 허브를 한 덩어리로 선택·저장

**Files:**
- Modify: `lib/features/my_cage/domain/redesign_management.dart`(`GroupEditDraft.existing`, `select`, `requiresMoveConfirmation`), `lib/features/my_cage/presentation/device_management_controller.dart:65-70`(`GroupEditorController.select`), `lib/features/my_cage/presentation/group_editor_screen.dart:43-52, 91-107, 254-310`, `assets/l10n/ko.json`(`"management_hub_includes_camera": "허브에 카메라가 함께 들어 있어요"`), `CHANGELOG.md`
- Test: `test/features/my_cage/redesign_management_domain_test.dart`, `test/features/my_cage/redesign_management_controller_test.dart`, `test/features/my_cage/group_selection_layout_test.dart`

**Context:**
- Depends on: Task 1
- Produces:
  - `GroupEditDraft.existing(group, inventory)`: `members(group.id)`에 더해, 그 안의 각 키의 짝(`inventory.pairOf`)이 없으면 보충한다. `expectedGroups[짝] = 짝.groupId`.
  - `GroupEditDraft.select(ManagementItem item, ManagementInventory inventory) → GroupEditDraft`:
    - 허브(`item`이나 그 짝이 `isPairedHub`): 두 키 중 **하나라도** members에 있으면 둘 다 뺀다. 둘 다 없으면 기존 device·camera 키를 모두 빼고(뺀 키의 짝도 함께) 두 키를 넣는다. `expectedGroups`에 두 행의 현재 groupId를 넣는다.
    - 일반 행: 같은 종류를 바꿔치기할 때 빠지는 키에 짝이 있으면 그 짝도 뺀다.
  - `GroupEditDraft.requiresMoveConfirmation(item, inventory)`: 대표 행이나 짝 중 하나라도 `groupId != null && != this.groupId`이면 true.
  - `GroupEditorController.select(ManagementItem item, ManagementInventory inventory)`
- Must know:
  - 편집기 구성원 단계의 "사육장" 칸 = `displayItems` 중 device + 허브 대표(camera && isPairedHub). "카메라" 칸 = 허브가 아닌 camera. draft에 허브가 있으면 카메라 칸 목록 대신 `management_hub_includes_camera` 한 줄.
  - 허브 대표 행의 선택 표시 = 두 키 중 하나라도 members에 있음.
  - 검토 단계는 members에서 허브 사육장 키를 빼고 그린다.
  - `initialMember`를 적용할 때도 `select(member, inventory)`.
  - `saveGroup`은 바꾸지 않는다.
- Acceptance: 아래 테스트 통과.

- [ ] Step 1: 실패 테스트(domain) — `select hub adds both keys`, `select hub replaces nano device and camera`, `select nano device replaces hub`, `half selected hub tap removes both`, `existing supplements missing partner`, `move confirmation when partner in other group`
- [ ] Step 1b: 실패 테스트(controller) — `existing hub group resends both keys`(가짜 rpc가 `p_device_id=='d1'`, `p_camera_id=='c1'`, `p_expected_members` 길이 2를 받음). 회귀 방지(지금도 통과): `hub plus extra camera rejected locally`
- [ ] Step 1c: 실패 테스트(위젯) — `hub selected hides camera list`
- [ ] Step 2: 실패 확인 `flutter test test/features/my_cage/`
- [ ] Step 3: 구현
- [ ] Step 4: 통과 + `flutter test test/design/text_scale_overflow_test.dart`
- [ ] Step 5: 커밋 `feat(my_cage): 그룹 편집에서 허브를 한 덩어리로 선택`

### Task 4: 허브 등록 → 자동 그룹, 결과 화면, 합류 카드 생략

**Files:**
- Modify: `lib/features/my_cage/domain/device_add_flow.dart:385`(`DeviceAddAutoGroup` → `Future<String?>`), `DeviceAddState`에 `bool groupSettled`(기본 false), `lib/features/my_cage/presentation/device_add_flow_controller.dart:636-656`, `lib/features/my_cage/presentation/device_add_flow_route.dart:47-91`, `lib/features/my_cage/presentation/device_add_flow_screen.dart:116-145, 312-316, 913-919, 945-981, 1009-1024`, `assets/l10n/ko.json`, `CHANGELOG.md`
- Test: `test/features/my_cage/device_add_flow_test.dart`, `test/features/my_cage/device_add_route_integration_test.dart`, `test/features/my_cage/device_add_flow_screen_test.dart`

**Context:**
- Depends on: Task 1
- Produces:
  - 컨트롤러 `groupConfirmed`: 등록 id가 2개면 지금과 같다. **카메라 1개뿐이면** autoGroup을 호출한다. 그 밖(사육장 1개, 0개)은 호출하지 않는다. 끝나면 결과와 상관없이 `groupSettled: true`. 카메라 1개 경로에서 예외가 나거나 `null`이 오면 `groupError`를 켜지 않는다.
  - route autoGroup: 2개면 지금과 같다. 1개(카메라)면 `inventory.pairOf(camera)`가 있을 때 keys = {카메라, 짝}. 둘 다 미지정 → 새 그룹 저장(`nextManagementName`, `useDefaultName: true`, expectedGroups 두 키의 현재 groupId). 같은 그룹 → 그 id. **한쪽만 그룹 → 그 그룹으로 저장**(`GroupEditDraft.existing(그 그룹)` + select). 서로 다른 그룹 → `null`. 짝이 없으면 `null`.
  - 문구: `"device_add_hub_done": "허브를 등록했어요"`, `"device_add_hub_done_subtitle": "사육장과 카메라를 한 그룹에 묶었어요"`
- Must know:
  - 결과 화면: `confirmed == 1 && state.groupId != null`이면 제목·부제를 위 두 키로 하고, `device_add_continue_kind`·`device_add_link_existing`을 숨기고, `device_add_pet`을 보인다(`_petChoice(state.groupId)`).
  - 합류 카드: `_maybeOfferJoin`은 `groupSettled`가 true로 바뀐 뒤에 판정한다(결과 단계 진입 때가 아니다). `state.groupId != null`이거나 새 기기가 허브(`pairOf != null`)면 띄우지 않는다. 후보 그룹 판정은 `displayMembers` 기준이고, 허브 대표 행이 든 그룹은 제외한다.
  - U1 실패 시 재시도 루프를 만들지 않는다.
  - 기존 테스트 '카메라만 등록 → 따로 사용 → 사육장 이어 추가'(`device_add_route_integration_test.dart:316` 부근)는 짝이 없으면 지금과 같은 흐름이어야 한다.
- Acceptance: 아래 테스트와 기존 device_add 테스트 전부 통과.

- [ ] Step 1: 실패 테스트 — controller: `single camera auto group sets groupId`, `single camera null keeps no error`, `single device skips auto group`(autoGroup 호출 0). route: `hub pair creates group with both keys`, `hub pair one side grouped joins that group`, `single camera without pair returns null`(rpc 호출 0). screen: `hub result shows pet button not continue`, `join card waits for settle and skips hub`
- [ ] Step 2: 실패 확인 `flutter test test/features/my_cage/device_add_flow_test.dart test/features/my_cage/device_add_route_integration_test.dart test/features/my_cage/device_add_flow_screen_test.dart`
- [ ] Step 3: 구현
- [ ] Step 4: 통과 + `flutter test test/features/my_cage/`
- [ ] Step 5: 커밋 `feat(my_cage): 허브를 등록하면 사육장과 함께 새 그룹으로`

### Task 5: `group_slot_taken` 안내와 [새 그룹 만들기]

**Files:**
- Modify: `lib/features/my_cage/data/redesign_group_repository.dart`(`_call`), `lib/features/my_cage/presentation/group_editor_screen.dart`(오류 표시부), `assets/l10n/ko.json`, `CHANGELOG.md`
- Test: `test/features/my_cage/redesign_group_repository_test.dart`, `test/features/my_cage/group_selection_layout_test.dart`

**Context:**
- Depends on: Task 3
- Produces: 실패 키 `management_slot_taken_device` / `management_slot_taken_camera` / `management_slot_taken`
- Must know:
  - 판별: `code == 'PT409' && message == 'group_slot_taken'`을 **기존 PT409 분기보다 먼저** 본다. `details`에서 `RegExp(r'kind=(device|camera)')`로 종류를 읽고, 못 읽으면 공용 키를 쓴다.
  - 문구:
    - `"management_slot_taken_device": "이 그룹에는 이미 사육장 기기가 있어요. 새 그룹을 만들어 넣어 주세요"`
    - `"management_slot_taken_camera": "이 그룹에는 이미 카메라가 있어요. 새 그룹을 만들어 넣어 주세요"`
    - `"management_slot_taken": "이 그룹에는 이미 같은 종류의 기기가 있어요. 새 그룹을 만들어 넣어 주세요"`
    - `"management_new_group_with_item": "새 그룹 만들기"`
  - 버튼: 편집기 `errorKey`가 위 셋 중 하나면 [새 그룹 만들기]를 보인다. 넣으려던 기기 = draft의 device·camera 키 중 `expectedGroups[key] != draft.groupId`인 것(허브면 대표 카메라 키, 아니면 첫 키). `context.pushReplacement('/groups/new', extra: key)`로 현재 편집기를 바꾼다.
  - 합류 카드(`LinkConfirmScreen`)는 문구만 보인다(`failureText`가 `ManagementFailure.key.tr()`이라 자동으로 적용된다).
  - REST 409는 처리하지 않는다(앱이 `PATCH enclosure_id`를 쓰지 않음).
- Acceptance: `PT409/group_slot_taken/kind=camera` → `management_slot_taken_camera`. 다른 PT409 → `management_members_changed` 유지. details 없음 → `management_slot_taken`. 위젯: 저장 실패 후 버튼이 보이고, 누르면 `/groups/new`로 바뀐다.

- [ ] Step 1~5: 실패 테스트 → 실패 확인(`flutter test test/features/my_cage/redesign_group_repository_test.dart test/features/my_cage/group_selection_layout_test.dart`) → 구현 → 통과 → 커밋 `feat(my_cage): 그룹 자리가 찼을 때 새 그룹 만들기 안내`

### Task 6: 허브 이름·빼기·해제

**Files:**
- Modify: `lib/features/my_cage/domain/redesign_management.dart`(`deviceNames`), `lib/features/my_cage/presentation/device_management_controller.dart:150-170`, `lib/features/my_cage/presentation/device_detail_screen.dart:355-375`(확인창·종류 라벨), `assets/l10n/ko.json`, `CHANGELOG.md`
- Test: `test/features/my_cage/redesign_management_controller_test.dart`, `test/features/my_cage/redesign_management_domain_test.dart`

**Context:**
- Depends on: Task 1
- Produces: `ManagementInventory.deviceNames({ManagementKey? excluding})`는 `excluding`의 짝 키도 뺀다.
- Must know:
  - 허브 상세는 대표 카메라 행(`/devices/camera/{id}`)이다. 이름 변경은 대표 행 `rename` 1회(U2 트리거가 짝을 맞춘다). 해제는 대표 행 `unlink` 1회(U4). 그룹에서 빼기도 대표 행 `removeMember` 1회(U3). **U3 회신이 "짝을 안 뺀다"면** 짝에도 `removeMember`를 이어 호출하도록 이 task에서 바꾼다.
  - 확인창: `isPairedHub`면 `"management_delete_confirm_hub": "허브를 삭제하시겠습니까?\n카메라와 사육장이 함께 해제돼요. 다시 등록하면 새 기기가 되어 이름·그룹·예약·기록이 이어지지 않아요. Wi-Fi만 바꾸려면 삭제하지 말고 [네트워크 관리]를 쓰세요"`
  - 종류 라벨은 `isPairedHub`면 `management_kind_hub`.
- Acceptance: `rename hub ignores partner name`(카메라를 사육장 행 이름과 같게 저장 → 오류 없음, `redesign_rename_item_v1` 1회 `p_kind=='camera'`). 일반 카메라는 다른 기기와 이름이 같으면 여전히 `management_name_duplicate`.

- [ ] Step 1~5: 실패 테스트 → 실패 확인(`flutter test test/features/my_cage/redesign_management_controller_test.dart`) → 구현 → 통과 → 커밋 `feat(my_cage): 허브 이름 변경·함께 해제 안내`

### Task 7: 쓰지 않는 직결 그룹 배정 삭제

**Files:**
- Modify: `lib/features/my_cage/data/camera_repository.dart:66-73`, `lib/features/my_cage/data/supabase_module_control_repository.dart:101-108`, `test/features/my_cage/camera_rotate_test.dart:33-34`(fake override)

**Context:**
- Depends on: 없음(같은 브랜치, 별도 커밋)
- Must know: 지우기 전 `grep -rn "assignEnclosure" lib test` 결과가 정확히 3줄인지 확인한다. 서버가 `PATCH enclosure_id`를 막는 것과 짝이 되는 정리다.
- Acceptance: `flutter analyze` 0, `flutter test` 전체 통과, `test/regression/redesign_baseline_guard_test.dart` 통과.

- [ ] Step 1: grep 확인 → 삭제 → `flutter analyze` → `flutter test`
- [ ] Step 2: 커밋 `chore(my_cage): 쓰지 않는 직결 그룹 배정 삭제`

### 병합

- [ ] 서버 회신으로 U2·U3·U4 배포 확인(U1·U5 답에 따라 Task 4·5 보정) → `flutter analyze` 0 + `flutter test` 전체 → `tools/worktree.sh finish feat/hub-group-pair`. 보고에 실기기 확인과 `/code-review`가 남았다고 적는다.
