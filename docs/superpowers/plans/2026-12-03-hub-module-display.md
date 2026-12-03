# 허브모듈 표시(이름·전용 아이콘·스캔 판별) Implementation Plan (2차 — 검수 반영 `2026-12-03-hub-module-display-review-final.md`)

> **구현 방식 (CAOF):** Critical(파일 4개 이상). 계획 → `/검수` → 사용자 승인 → `flutter-dev` 구현 → analyze·테스트 → push. 브랜치 `feat/hub-group-pair`(작업 공간 `../tera-ai-flutter-hub-group-pair`). 앞 계획 `2026-11-30-hub-group-pair.md`의 후속이다.

**Goal:** 허브(카메라+사육장 한 몸 기기)를 앱 전체에서 "허브모듈"이라는 하나의 기기로 보이게 한다. 전용 아이콘을 쓰고, 기기 추가 스캔 목록에서도 일반 카메라와 구분하고, 새로 등록하면 "허브모듈 N"이라는 이름을 붙인다.

## 사용자 결정 (2026-12-03)
- 허브 그룹 브랜치를 iOS 재제출에 함께 넣는다. Android도 같은 버전으로 다음 제출.
- 표시 이름은 **허브모듈**(종류 표시·태그·문구 전부). 새 등록 기본 이름은 **허브모듈 N**.
- 사육장+카메라 아이콘 두 개를 나란히 보여 주는 방식은 쓰지 않고, **전용 아이콘**을 쓴다. 디자이너 파일은 `~/Downloads/Module.svg`(36×36, 원 배경 `#3C3C3C`, 흰 글리프 20×20 영역 x8·y8).
- 이미 등록된 허브 4대의 이름("카메라 N")은 그대로 둔다(사용자 이름인지 기본 이름인지 구분할 수 없다).

## 가정
- 확인(관훈님 회신 12-03, 운영 DB 조회):
  - 허브 BLE 광고 이름은 등록 전 `FB2_P4_CAM_HUB_<MAC4>`, 등록 후 `FB2_P4_CAM_HUB_R_<MAC4>`다(펌웨어 0.5.1+, 운영 허브 전부 해당). 일반 카메라는 `FB2_P4_CAM_<MAC4>`.
  - 서버 Stage W는 전부 배포됐다(이름·그룹 동기 트리거, 자리 409, 해제·삭제 묶기). PAIR_OK 전에 두 행 생성과 `cameras.device_id` 연결이 끝난다.
  - 서버는 앱이 보낸 이름을 카메라·사육장 두 행에 같이 쓴다(운영 허브 4쌍 모두 같은 이름).
  - 지금 앱은 `PairTargetKind.camera.matchesAdvName`이 `FB2_P4_CAM` 접두라 허브를 카메라로 본다(`pair_target_kind.dart:24-27`). 기본 이름 접두는 종류로만 정한다(`device_add_flow_controller.dart:94`).
  - 네트워크 관리 목록은 BLE 후보를 같은 종류의 행에 맞춘다(`network_manage.dart` `matchOwnedDevices`). 허브는 BLE 광고가 하나(카메라 종류)라 한 줄로 나오고, 지금은 카메라 아이콘이다.
  - `bleMatchesHardware`의 iOS 접미 정규식 `_([0-9A-Fa-f]{4})$`는 `_HUB_R_ab12`에도 맞는다.
  - 기억 저장소(`known_device_store.dart:51`)는 광고 이름까지 같아야 같은 기기로 본다. 허브는 등록 뒤 이름이 `_HUB_` → `_HUB_R_`로 바뀌어, 같은 폰에서 기기 추가를 다시 하면 기억이 안 맞는다 → JWT를 보내 재등록(새 행)될 수 있다. main에도 있는 동작이다.
- 미확인:
  - 일반 카메라도 등록 뒤 `_R_`가 붙는지 → 정규화는 `_R_` + 끝 4자리 형태 전부에 적용해도 안전하다(그 형태가 아니면 그대로).

## 선택지와 추천

| 결정 | 선택지 | 추천 · 이유 |
|---|---|---|
| 허브 판별(등록 전) | BLE 이름 접두 `FB2_P4_CAM_HUB` / 새 `PairTargetKind.hub` 종류 | **이름 접두 + `DeviceAddCandidate.isHub` getter**. 등록·Wi-Fi·기억·서버 경로가 모두 카메라와 같아 종류를 늘리면 분기 수십 곳이 흔들린다. 표시만 바꾼다 |
| 허브 판별(등록 후) | `ManagementItem.isPairedHub`(짝 연결) 유지 | **유지**. 서버가 연결 실패 시 등록을 500으로 막는다 |
| 아이콘 자산 | 36×36 원본 그대로 / 글리프만 | **글리프만** `assets/icons/hub_module.svg`(원 rect·mask 제거, `viewBox="8 8 20 20"`). `ManagementItemIcon`이 원(라이트 `textSecondary`=#3C3C3C)과 색을 그린다 |
| 아이콘 API | `ManagementItemIcon(kind, hub: true)` / 새 위젯 | **`ManagementItemIcon.hub()` 이름 붙은 생성자**. 원·크기·색을 공유한다 |
| 그룹 카드 | 사육장+카메라 두 아이콘(지금) / 허브모듈 아이콘 하나 | **허브모듈 아이콘 하나**(+개체 아이콘). 사용자가 두 아이콘 조합이 부적합하다고 했다 |
| 기억 이름 비교 | 정확히 같음(지금) / `_R_` 정규화 | **이번엔 보류**(검수: Wi-Fi만 변경 경로의 허브 동작 근거 없음). 관훈님 확인 뒤 |
| 기존 허브 이름 | 일괄 변경 / 그대로 | **그대로**(사용자 결정) |

## 바뀌는 화면 (유저 체험 시뮬레이션)
- **기기 추가 → 스캔 목록:** 근처에 허브와 일반 카메라가 있으면 허브 줄은 허브모듈 아이콘 + "허브모듈", 일반 카메라 줄은 카메라 아이콘 + "카메라". 고르는 규칙(사육장 1 + 카메라 1)은 지금과 같다.
- **등록 진행·결과:** 허브를 등록하면 이름이 "허브모듈 1"(이미 있으면 다음 번호). 결과 제목 "허브모듈을 등록했어요", 부제 "사육장과 카메라를 한 그룹에 묶었어요", 버튼 [도마뱀 등록하기].
- **기기 관리:** 그룹 카드는 허브가 든 그룹이면 허브모듈 아이콘 하나(+개체가 있으면 개체 아이콘). '그룹 없음' 목록의 허브 줄은 허브모듈 아이콘 + 이름 + "허브모듈" 태그.
- **그룹 편집:** '사육장' 칸의 허브 줄이 허브모듈 아이콘 + 태그. 고르면 '카메라' 칸이 "허브모듈에 카메라가 함께 들어 있어요".
- **기기 상세:** 기기 정보 줄과 그룹 설정 줄이 허브모듈 아이콘 + 태그. 삭제 확인창 "허브모듈을 삭제하시겠습니까? 카메라와 사육장이 함께 해제돼요…".
- **네트워크 관리:** 허브 줄이 허브모듈 아이콘(이름은 사용자가 붙인 이름 그대로).
- **도마뱀 등록(허브 등록 결과 → [도마뱀 등록하기]):** 그룹 고르기 카드의 허브 그룹은 허브모듈 아이콘 하나. 등록 뒤 연결 확인은 "허브모듈 · 허브모듈 1" 한 줄.
- **자동 묶기가 실패한 허브:** 제목 "허브모듈을 등록했어요", 부제는 기존 단일 문구, [사육장 추가하기] 없음.
- **바뀌지 않는 것:** 홈 사육장 제어·카메라 탭(이름만 보인다), 일반 카메라·nano 사육장 흐름 전부.

## 실패 시나리오
1. 펌웨어 0.5.1 이전 허브(이름에 `_HUB_` 없음): 스캔에서는 카메라로 보이고 기본 이름이 "카메라 N"이다. 등록 뒤에는 짝 연결로 허브모듈로 보인다. 회신상 운영에는 없다.
2. 등록 뒤 짝 연결이 비었음(서버 장애): 결과 화면이 단일 카메라 흐름으로 가지만 이름은 "허브모듈 N"이다. 기능 손상은 없다.
3. `_R_` 정규화가 다른 기기를 같은 기기로 착각: 기억 키는 BLE 주소(physicalId)별이라 주소가 달라지지 않는 한 섞이지 않는다. 이름 비교는 추가 확인일 뿐이다.
4. 글리프가 20을 꽉 채워 nav 아이콘(24→20 축소)보다 커 보일 수 있다 → 그룹 카드·상세를 글자 1.0·2.0으로 캡처해 확인한다.
5. 도마뱀 등록 화면의 허브 판별(`Device.isHub` + 같은 그룹 카메라)은 갈라진 짝에서 다른 카메라와 섞이면 허브 아이콘이 잘못 나올 수 있다(운영 0).

## 순서·버전 (검수 반영)
- 시작 전 main(`fa58f29d`, iOS 비공개 API 수정, 0.190.6+565)을 브랜치에 병합하고, 그 커밋에서 빌드를 570으로 올린다(0.191.0 유지). pre-push 훅이 push 범위에 `+version:`을 요구하므로 **모든 Task를 끝낸 뒤 한 번에 push**한다.
- CHANGELOG 0.191.0 항목 제목을 +570으로, "허브"를 "허브모듈"로 고치고 "그룹 카드는 지금처럼 사육장·카메라 아이콘" 문장은 새 동작으로 다시 쓴다(미배포 릴리스라 정정).

## Task 8: 허브모듈 판별·이름·문구
**Files:** `lib/features/my_cage/domain/pair_target_kind.dart`(`kHubAdvPrefix = 'FB2_P4_CAM_HUB'`, `isHubAdvName`), `lib/features/my_cage/domain/device_add_flow.dart`(`DeviceAddCandidate.isHub`, 순수 함수 `deviceAddNamePrefixKey(DeviceAddCandidate) → 'device_add_device'|'device_add_camera'|'management_kind_hub'`), `lib/features/my_cage/presentation/device_add_flow_controller.dart`(`namePrefix` 타입 `String Function(DeviceAddCandidate)`, provider는 `deviceAddNamePrefixKey(c).tr()`), `assets/l10n/ko.json`(값 변경·키 추가), 테스트 대역(device_add_flow_test.dart 92·236·491·533·587·797·896·1389, device_add_flow_screen_test.dart:41, device_add_flow_layout_test.dart:38, remaining_ui_capture_test.dart:100 — 새 시그니처로, 종류 비교는 `c.kind`로)
- ko.json 값 변경: `management_kind_hub` "허브모듈", `device_add_hub_done` "허브모듈을 등록했어요", `management_hub_includes_camera` "허브모듈에 카메라가 함께 들어 있어요", `management_delete_confirm_hub` 앞부분 "허브모듈을 삭제하시겠습니까?". 키 추가: `device_add_hub_device_done` "허브모듈, 사육장 추가완료"(허브+nano 동시 등록).
- 테스트: `FB2_P4_CAM_HUB_ab12`·`FB2_P4_CAM_HUB_R_ab12` → isHub true, `FB2_P4_CAM_ab12` → false, 카메라 종류 `matchesAdvName`은 셋 다 true. `deviceAddNamePrefixKey` 세 경우. 컨트롤러: 허브 후보 등록 이름이 주입 접두 + 번호.
- 커밋: `feat(my_cage): 허브를 허브모듈로 판별하고 기본 이름을 허브모듈 N으로`

## Task 9: 허브모듈 전용 아이콘·기기 추가/관리 화면
**Files:** `assets/icons/hub_module.svg`(원본에서 원 rect·mask 제거, `viewBox="8 8 20 20"`, 경로 그대로), `widgets/management_widgets.dart`(`ManagementItemIcon`에 `final bool hub`, `ManagementItemIcon.hub()`는 kind=device·hub=true. `ManagementItemRow`, `ManagementGroupCard`), `device_detail_screen.dart`(181·429 근처, 그룹 설정 목록 482-490), `device_add_flow_screen.dart`(`_kind(PairTargetKind)` → `_kindLabel(DeviceAddCandidate)`로 스캔 줄 636·결과 줄 1216 모두, 아이콘 632·네트워크 줄 1597은 `candidate.isHub`, 결과 화면 제목·버튼), `docs/ble-provisioning-protocol.md`(광고 이름 표에 허브 두 이름)
- 그룹 카드·그룹 설정 목록: **같은 그룹 안에 짝 두 행이 모두 있으면** 사육장·카메라 아이콘 대신 허브모듈 아이콘 하나(개체 아이콘은 그대로). 갈라진 짝은 각 행을 원래 종류 아이콘으로.
- 기기 관리 행·상세: 허브(짝 있음)면 허브모듈 아이콘 + "허브모듈" 태그.
- 결과 화면: 제목·[사육장 추가하기] 숨김은 `candidate.isHub` 기준. 부제 "사육장과 카메라를 한 그룹에 묶었어요"는 `groupId != null`일 때만, 아니면 기존 단일 부제. 허브+nano 동시 등록 제목은 `device_add_hub_device_done`.
- 테스트: 의도 변경으로 고칠 것 — `hub pair renders one row`(`.hub` 판정), `hub group card keeps both icons` → `hub group card shows hub icon`. 새 테스트 — 갈라진 짝 카드, 스캔 목록 허브 줄 "허브모듈"·hub 아이콘/일반 카메라 그대로, 결과 화면(자동 묶기 실패한 허브도 [사육장 추가하기] 없음), 상세 그룹 설정 목록. `text_scale_overflow_test`에 허브 상세(기기 정보 줄 태그 4자, 글자 2.0) 추가.
- 커밋: `feat(my_cage): 허브모듈 전용 아이콘`

## Task 9b: 도마뱀 등록 화면의 허브 그룹
**Files:** `lib/features/my_pets/presentation/widgets/pet_form_state.dart`(`PetFormGroupOption.hasHub`, `hubName`), `pet_form_route.dart:98-101`(`hasHub = set.device?.isHub == true && set.camera != null`), `widgets/pet_form_screen.dart:1186-1193`(허브면 허브모듈 아이콘 하나), `:1219-1232`(허브면 연결 확인 한 줄 "허브모듈 · 이름", 아이콘은 hub 글리프)
- 판별 근거: 이 화면은 `EnclosureSet`(Device·Camera 객체)만 받고 짝 id가 없다. 그룹당 사육장 1·카메라 1(서버 자리 규칙)이고 허브 사육장 행은 `capabilities.hub`(=`Device.isHub`, 운영 허브 전부 true)라, "허브 사육장 + 카메라가 같은 그룹"이면 허브로 본다. 갈라진 짝(운영 0)에서 다른 카메라와 섞이면 허브 아이콘이 잘못 나올 수 있다 — 실패 시나리오에 적는다.
- `LinkConfirmRow`가 글리프 이름을 받으면 `hub_module`을 넘긴다(받는 형식 확인 후).
- 테스트: 허브 그룹 옵션 아이콘 하나, 연결 확인 한 줄. nano+카메라 그룹은 그대로.
- 커밋: `feat(my_pets): 도마뱀 등록 화면에서 허브모듈 그룹을 한 기기로`

## 이번 출시에서 뺀 것 (검수 반영)
- **Task 10(`_HUB_R_` 이름 정규화):** 넣으면 허브가 처음으로 "Wi-Fi만 변경" 경로를 타는데, 허브 펌웨어가 JWT 없이 Wi-Fi만 받을 때 두 행을 유지하는지 근거가 없고, 결과·경고 문구가 카메라 전용이다. main에도 있는 기존 동작이라 이번 출시의 회귀가 아니다. 관훈님 확인 뒤 별도 작업.
- 허브 상세의 재시작·Wi-Fi 약함 문구("카메라 재시작"), 마이페이지 기기 재시작 목록의 허브 사육장 행 → 후속.

## 검증 방법
- 자동: `flutter analyze`(에러 0), `flutter test test/features/my_cage/`, `flutter test test/design/text_scale_overflow_test.dart test/regression/`, 마지막에 `flutter test` 전체.
- 직접 확인: 시뮬레이터로 기기 관리·그룹 편집·상세 캡처해 아이콘 모양·위치 확인(허브 데이터가 있는 계정이 필요하다 → 없으면 위젯 골든 대신 테스트 화면 캡처).
- 사용자만 확인 가능: 실기기 허브 스캔 목록 표시·등록 이름·재진입 시 "이미 등록됨", 디자이너의 아이콘 확인.

## 사용자가 정할 것
- 그룹 카드·그룹 설정·도마뱀 등록 화면을 허브모듈 아이콘 하나로 바꾸는 것(추천안, Task 9b 포함).
- Task 10을 이번 출시에서 빼는 것(추천: 뺀다, 관훈님 확인 뒤).
