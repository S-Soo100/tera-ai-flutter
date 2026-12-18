# 사육장 이름·LCD 문구 하나로 묶기 Implementation Plan

> **구현 방식 (CAOF):** 이 계획을 task 단위로 구현한다. Critical 트랙(파일 4개 이상)이라 Implementer `flutter-dev` 분리(GATE 4). Steps use checkbox (`- [ ]`) syntax for tracking.
> **개정 3(2026-12-18):** 사용자 결정 D1~D8로 "LCD 먼저, 확인되면 저장"(엄격 경로)을 버리고 **"이름 먼저 저장, LCD는 이 폰이 맞출 때까지 다시 보냄"** 한 경로로 바꿨다. 개정 2의 검수 지적(`2026-12-17-group-lcd-name-unify-review-final.md`) 가운데 엄격 경로·35초 ACK 대기에 관한 것은 대상이 없어졌고, 나머지(허브 대상 행, 카메라만 합류, 등록 흐름을 막지 않음, 필수 인자, Provider 위치, 기존 테스트 목록)는 유지한다.
> **구현 완료(2026-12-18):** 사용자 "구현해" 지시로 Task 2→1→3→4→5→6 순서로 구현했다. Task 6 Step 5(버전·CHANGELOG)는 Task 1 직후로 당겼다.

**Goal:** 앱에 보이는 사육장 이름과 사육 모듈 LCD 문구를 하나의 이름으로 묶는다. 어느 쪽에서 고쳐도 이름은 바로 바뀌고, LCD는 기기가 받을 수 있을 때 이 폰이 맞춘다.

**Architecture:** 이름을 바꾸는 모든 곳(그룹 편집, 기기 이름 편집, LCD 문구 화면, 등록·합류)은 지금처럼 이름을 서버에 저장한 뒤 `LcdNameSync.request(deviceRowId, owner)`를 부른다. `LcdNameSync`는 이 폰의 Hive 대기열에 "이 기기 LCD를 이 이름 주인(그룹 또는 기기)에 맞춰야 함"을 적고 곧바로 한 번 시도한다. 앱 루트의 `LcdNameSyncObserver`가 콜드 스타트, 백그라운드 복귀, 앱이 켜져 있는 동안 30초마다 대기열을 다시 확인해 온라인 기기에 **그 시점의 최신 이름**을 보낸다. 서버 확정 문구(`devices.lcd_text`)가 이름과 같아지면 대기열에서 지운다.

**Tech Stack:** Flutter, Riverpod, Hive(`app_settings` 박스), `SupabaseModuleControlRepository.fetchLinkStatus`, terra-server REST `POST /devices/{id}/lcd`, `clock`/`fake_async`.

**Spec:** 없음. 아래 "합의 내용"(2026-12-17·18 사용자 결정)이 근거다.

## 합의 내용

**계기:** 여러 대를 쓰면 1번 사육장 LCD에는 "누구네 집", 앱 그룹 이름은 "1번 사육장"으로 떠서 어느 게 어느 건지 알 수 없다. 운영 조회(12-17, 읽기만): 그룹에 든 사육 모듈 중 LCD 문구가 그룹 이름과 다른 기기가 **활성 41대 중 27대**다.

12-17 결정(개정 2에서 유지되는 것):
1. **이름은 하나, 고치는 곳은 둘.** 앱 홈에 보이는 사육장 이름과 LCD 문구는 같은 값이다(그룹이면 그룹 이름, 그룹 밖이면 기기 이름 — `enclosure_set.dart:34`). 그룹·기기 이름을 고치면 LCD로 가고, LCD 문구 화면에서 고치면 그 이름이 바뀐다.
2. **사육 모듈을 그룹에 넣을 때 LCD도 그룹 이름으로 바꾼다.** 카메라만 넣을 때는 LCD를 건드리지 않는다.
3. LCD 기본값 버튼은 없다(이미 없음, 2026-09-16).
4. **등록 직후** 자동 그룹은 묶기를 그대로 하고, 사육 모듈 1대 단독 등록도 등록을 그대로 한다. LCD는 뒤따른다.
5. **그룹에서 빼거나 그룹을 지울 때 LCD는 그대로 둔다.**

12-18 결정(이번 개정):
- **D1.** LCD 문구 상한이 20자 → 10자로 줄어도 된다(이름 규칙 10자·중복 금지를 따른다).
- **D2.** 지금 설정된 기기는 그대로 둔다. 이름을 바꾸거나 새로 등록할 때부터 맞춘다. (12-17 결정 "기존 불일치는 다음에 고칠 때만"과 같다.)
- **D3.** 사육 모듈이 **꺼져 있어도** 이름은 서버에 바로 바꾼다. 사육 모듈이 켜진 걸 앱이 알아채면 LCD를 다시 보낸다. (12-17 결정 "오프라인이면 막기"를 대체한다.)
- **D4.** 실패 안내는 "일시적인 오류가 생겼습니다. 다시 시도해 주세요" 하나로 한다.
- **D5.** 성공 안내는 지금 화면들의 안내를 그대로 쓴다.
- **D6.** LCD 화면 설명 등 기존 문구는 바꾸지 않는다(기획자 결정). "지금 LCD: …" 같은 새 표시도 넣지 않는다.
- **D7.** 켜져 있는데 LCD가 응답하지 않아도 꺼져 있을 때와 똑같이 한다. 이름은 바꾸고, 성공 안내를 보이고, LCD는 다시 보낸다. 기기 응답을 기다리며 화면을 붙잡지 않는다. (12-17 결정 "LCD 실패면 이름도 안 바꿈"을 대체한다.)
- **D8.** 다시 보낼 일은 **이름을 바꾼 폰에만** 기억한다. 그 폰에서 앱이 열려 있을 때만 다시 보낸다. 서버 쪽 재전송은 이번 범위가 아니다.
- **D9(구현 중 결정).** LCD 문구 화면의 꺼짐 안내 줄(`lcd_offline_note` "기기가 연결돼 있지 않아 지금은 보낼 수 없어요")은 D3 뒤로 사실과 맞지 않으므로 **숨긴다.** 문구 키는 바꾸지 않고 화면에서 그 줄만 뺀다.

**구현 중 바뀐 것(2026-12-18):**
- Task 3의 `saveGroup(…, explicitName:)`은 넣지 않는다. 개정 3에서는 대기열이 저장 뒤 인벤토리에서 최신 이름을 읽으므로 서버가 지은 기본 이름도 그대로 LCD로 간다. LCD 화면 경로도 `useDefaultName: false`라 `p_name`으로 이름이 넘어간다. 사용자에게 보이는 동작은 같다.
- `lcdNameSyncProvider`는 `Provider.autoDispose`다. 조합하는 `redesignGroupRepositoryProvider`가 autoDispose라서다.
- 버전·CHANGELOG는 pre-push 훅(`lib/` 변경 시 버전 필수) 때문에 Task 6에서 Task 1 직후로 당겼다(`0.197.0+594`).

## 가정

- 확인:
  - 그룹당 사육 모듈은 최대 1대다(서버 트리거 `terra_group_slot_guard`). 그래서 그룹과 LCD는 1:1이다.
  - 이름 상한 10자(`redesign_management.dart:127`)는 LCD 상한(앱 20자, 서버 64자)보다 짧다.
  - ACK가 오면 서버가 `devices.lcd_text`·`lcd_text_updated_at`을 확정한다. 운영 조회 12-17:
    - saver nano: 30일 16/16 ok
    - capabilities 없는 구 nano: 확정 이력이 있는 기기 23대
    - 허브(lcd=true): 30일 7건 중 6건 ok
    - ACK p90 1.5초
  - `fetchLinkStatus`(`supabase_module_control_repository.dart:74`)는 `isOnline`·`lcd`·`lcdSupport`를 주고, 해제됐거나 없는 기기는 null을 준다.
  - 서버 `is_online`은 180초 무응답 기준이라 실측 4~5분 늦게 바뀐다. 막 꺼진 기기에도 전송이 나가 30초 TTL로 사라진다. 그래서 재전송 간격을 늘려 가는 방식(아래 Global Constraints)을 쓴다.
  - 서버 명령 TTL은 30초다.
  - 허브는 카메라 행과 사육장(device) 행의 짝이다. LCD 대상은 사육장 행이고, 그룹 밖 허브의 이름은 카메라 행으로 `rename`한다.
  - 계정별 로컬 값의 저장·로그아웃 정리 방식은 `HiveLcdTextStore`(`lcd_text_store.dart`)와 `push_providers.dart:77-80`의 `clearAll()` 호출이 선례다.
  - 앱 루트 수명주기 훅의 선례는 `FanTimerResyncObserver`(`fan_timer_resync_observer.dart`, `app.dart:53`)다.
  - 둘러보기(데모)는 실제 서버 쓰기 0이 규칙이다(`.claude/rules/demo-browse.md`). 데모는 로그인하지 않은 상태이므로 계정이 없으면 대기열 처리기는 아무것도 하지 않는다.
  - `origin/main` 버전은 `0.196.1+593`이다(12-18).
- 미확인:
  - 서버가 `lcd_text`를 보낸 문구와 똑같이 저장하는지. 비교할 때 양쪽을 trim하고, 실기에서 확인한다.
  - LCD 화면이 꺼짐 예약 중일 때도 `lcd_bitmap`에 ok ACK를 주는지. 안 주면 꺼짐 시간 동안 재전송이 이어진다(간격을 늘려 가므로 부담은 작다). 실기에서 확인한다.

## 선택지와 추천

- **재전송 기억 위치(D8 결정):** 이 폰의 Hive. 서버 재전송은 서버 작업이 필요해 범위 밖이다.
- **다시 보낼 문구:** 대기열에 문구를 적지 않고 **이름 주인**(그룹 id 또는 기기 키)만 적는다. 보낼 때 인벤토리에서 그 주인의 최신 이름을 읽는다. 다른 폰에서 이름을 또 바꿔도 최신 이름이 간다.
- **이름 주인이 바뀐 경우:** 대기열에 적힌 주인과 지금 주인이 다르면(그룹에서 빠짐, 그룹 삭제, 다른 그룹으로 이동) 그 항목을 지운다. 그래야 "빼기·삭제는 LCD 그대로"(결정 5)가 지켜진다.
- **LCD 화면 입력 오류(10자 초과·중복) 표시:** 화면 문구를 바꾸지 않기 위해(D6) 완료를 누를 때 기존 `management_name_length`·`management_name_duplicate` 문구를 스낵바로 보인다. 입력칸 아래 안내 줄은 그대로 둔다.
- **실패 안내 범위(D4):** 이번에 새로 생기는 실패, 즉 LCD 문구 화면에서 이름 저장이 실패한 경우에 새 문구를 쓴다. 그룹 편집 화면의 기존 저장 실패 문구(`management_save_failed`·`management_save_timeout`)는 이 기능과 무관하게 이미 있던 것이라 그대로 둔다(2026-12-18 사용자 확정).

## 실패 시나리오

| 상황 | 동작 |
|---|---|
| 이름 저장(서버) 실패 | 이름 안 바뀜, 대기열에 안 넣음. LCD 화면은 D4 문구, 그룹 편집은 기존 문구 |
| 저장 성공 + 기기 꺼짐 | 성공 안내. 대기열에 남음. 켜진 걸 보면 보냄 |
| 저장 성공 + 켜짐 + ACK 없음 | 성공 안내. 1분 뒤부터 간격을 늘려 가며 다시 보냄 |
| 확정 문구가 이미 같은 이름 | 보내지 않고 대기열에서 지움 |
| `noLcd` 허브, 그룹에 사육 모듈 없음 | 대기열에 넣지 않음 |
| 기기 행 없음·해제됨(`fetchLinkStatus` null) | 대기열에서 지움 |
| 대기 중 그룹에서 뺌·그룹 삭제 | 주인이 달라져 대기열에서 지움. LCD는 마지막 상태 그대로 |
| 대기 중 다른 폰에서 이름을 또 바꿈 | 이 폰은 최신 이름을 보냄. 결과는 같아진다 |
| 로그아웃 | 대기열 전체 삭제(계정 격리) |
| 이 폰에서 앱을 안 열거나 다른 폰만 씀 | LCD는 옛 문구로 남는다(D8에서 감수) |
| 데모(로그인 전) | 대기열 처리 안 함, 서버 요청 0 |

## 유저 체험 시뮬레이션

- **그룹 이름 바꾸기(켜짐):** 그룹 편집에서 "누구네 집"으로 바꾸고 저장하면 지금처럼 바로 닫히고, 홈 제목이 바뀐다. 1~2초 안에 LCD도 "누구네 집"이 된다.
- **그룹 이름 바꾸기(꺼짐):** 똑같이 바로 저장되고 홈 제목이 바뀐다. LCD는 옛 문구 그대로다. 나중에 사육 모듈을 켜고 앱을 열어 두면(또는 앱으로 돌아오면) 30초 안팎에 LCD가 "누구네 집"으로 바뀐다.
- **LCD 문구 화면에서 바꾸기:** 홈 → LCD 표시 → 화면 표시 문구 줄. 이 줄에는 이름("1번 사육장")이 보인다.
  - 탭하면 입력칸에 "1번 사육장"이 채워져 있고 카운터는 N/10이다. 설명 문구는 지금 그대로다.
  - 이름을 바꿔 완료하면 지금처럼 "LCD에 전송했어요. 잠시 뒤 기기 화면에 반영됩니다."가 뜨고 홈 이름도 바뀐다. 꺼져 있어도 같다(완료 버튼이 꺼짐 때문에 비활성되지 않는다).
  - LCD가 이름과 다른 기존 기기에서 손대지 않고 완료를 누르면 이름은 그대로 두고 LCD만 이름으로 맞춘다.
  - 11자 이상이거나 다른 그룹과 같은 이름이면 완료를 누를 때 기존 오류 문구가 스낵바로 뜨고 화면은 그대로다.
  - 서버 저장이 실패하면 "일시적인 오류가 생겼습니다. 다시 시도해 주세요"가 뜬다.
- **새 등록:** 허브, 사육 모듈+카메라, 사육 모듈 1대 모두 지금처럼 바로 끝난다. LCD는 기기가 연결되면 그룹 이름(단독이면 기기 이름)으로 바뀐다. LCD가 늦어도 화면에는 아무 표시가 없다.
- **기존 그룹에 사육 모듈 넣기:** 합류는 지금처럼 바로 된다(꺼져 있어도). LCD는 그 그룹 이름으로 뒤따른다. 카메라만 합류하면 LCD는 그대로다.
- **빼기·그룹 삭제:** LCD는 옛 그룹 이름 그대로다.
- **아무것도 안 고친 기존 사용자:** 업데이트 뒤에도 그대로다(D2).

## 근본 원인·전후 동작

- **원인:** LCD 문구는 기기별 자유 문구이고, 그룹 이름은 `enclosures.name`이다. 둘을 잇는 경로가 없다(`docs/references/2026-09-15-backend-redesign-reply.md §3.4`).
- **전:** 이름과 LCD를 따로 고친다. LCD는 20자 자유 문구이고, 중복은 안내 문구만 있다. LCD 화면은 꺼진 기기면 완료가 비활성이다.
- **후:** 이름을 바꾸는 다섯 곳(그룹 편집, 기기 이름 편집, LCD 문구 화면, 등록 직후, 합류)이 저장 뒤 LCD 맞추기를 요청한다. LCD 화면은 10자 이름 편집기가 되고, 꺼져 있어도 저장된다.

## 검증 방법

- `flutter analyze` 에러 0.
- `flutter test test/features/my_cage/` 통과(새 테스트 + 고친 기존 테스트).
- `test/features/demo/` 통과(데모 격리 가드).
- 병합 전 `flutter test` 전체 1회.
- **사용자만 확인 가능(실기):** 종류별로 1대씩(saver nano, 구 nano, 허브) 확인한다.
  - ① 켜진 상태에서 그룹 이름을 바꾸면 LCD에 반영된다.
  - ② 꺼진 상태에서 바꾸면 이름은 바로 바뀌고, 켠 뒤 앱을 열어 두면 LCD가 따라온다.
  - ③ LCD 화면에서 바꾸면 홈 이름에 반영된다. 손대지 않고 완료하면 LCD만 맞춰진다.
  - ④ 새 허브를 등록하면 LCD가 그룹 이름이 된다.
  - ⑤ 사육 모듈 1대를 등록하면 LCD가 기기 이름이 된다.
  - ⑥ LCD 꺼짐 예약 중에도 ACK가 오는지.

## 사용자가 정할 것

없음. 마지막 미결이던 "그룹 편집 화면의 기존 저장 실패 문구도 D4 문구로 바꿀지"는 2026-12-18 사용자가 **기존 문구 유지**로 정했다(이 기능이 만든 실패가 아니고, 시간 초과 문구는 "목록에서 저장됐는지 확인"이라는 다른 행동을 안내한다).

## Global Constraints

- **이름 규칙:** `validateManagementName`(10자·중복)을 재사용한다. LCD 화면 상한 `_maxLcdTextLength`는 20 → **10**(D1).
- **대기열 저장:** Hive `app_settings` 박스, 키 `lcd_name_sync_<계정>_<사육장 행 id>`, 값은 JSON `{owner: 'group:<id>' | 'device:<id>' | 'camera:<id>', attempts: int, nextAt: ISO8601 | null, lastSent: String | null}`. `clearAll()`을 `push_providers.dart`의 로그아웃 정리 목록에 추가한다.
- **재전송 간격:** 온라인이고 확정 문구가 이름과 다를 때 보낸다. 보낸 뒤 다음 시도까지 1분, 2분, 4분, 8분, 16분, 이후 30분 고정. 이름(주인의 현재 이름)이 `lastSent`와 다르면 간격을 처음으로 돌린다. 포기 한도는 두지 않는다(주인이 바뀌거나 기기가 없어지거나 확정되면 지운다).
- **처리 시점:** 콜드 스타트 1회, `AppLifecycleListener.onResume`, 앱이 켜져 있고 대기열이 비어 있지 않은 동안 30초마다. 계정이 없으면(로그아웃·데모) 아무것도 하지 않는다.
- **ko.json(Task 1에서 추가, 이 하나뿐):** `lcd_name_failed` = "일시적인 오류가 생겼습니다. 다시 시도해 주세요"(D4). 그 밖의 기존 키(`lcd_screen_description`·`lcd_unique_hint`·`lcd_sent` 등)는 바꾸지 않는다(D5·D6).
- **로딩:** 기존 저장 중 상태를 쓴다. `CircularProgressIndicator`는 쓰지 않는다.
- **Provider 위치:** `presentation/`.
- **버전:** feat이므로 minor. **`0.197.0+594` 이상**으로 하고, 병합 직전에 main보다 한 칸 위로 다시 맞춘다. `CHANGELOG.md` "변경" 항목을 쓴다.
- **건드리지 않는 것:**
  - 그룹 빼기·삭제 경로(결정 5)
  - 홈 "LCD 표시" 줄의 `resolveLcdText` 우선순위
  - LCD 전원·사진·꺼짐 예약
  - 허브 이름 동기
  - LCD 화면 설명·안내 문구(D6)
  - 둘러보기(데모) 코드
  - 서버·DB

## Review Focus

1. **허브 그룹:** LCD 대상은 허브의 사육장 행이다(카메라 행 id로 `/lcd`를 부르면 404). → Task 3 `hub group rename queues device row`.
2. **빼기 직전 대기 항목:** 꺼진 기기의 그룹 이름을 바꾼 뒤 그 기기를 그룹에서 빼면, 나중에 켜져도 기기 이름이 LCD로 가면 안 된다. → Task 1 `owner changed drops entry without sending`.
3. **그룹 안 사육 모듈의 기기 이름 변경:** 홈에 보이는 이름이 아니므로 LCD 요청을 하지 않는다. → Task 3 `grouped device rename does not queue`.
4. **카메라만 합류:** LCD 요청을 하지 않는다. → Task 5 `camera join does not queue`.
5. **데모·로그아웃 상태:** 대기열 처리기가 서버 요청을 하지 않는다. → Task 1 `no account does nothing`, Task 6 데모 격리 테스트.

---

### Task 1: LcdNameSync(대기열 + 처리) + 문구 키

**Files:**
- Create: `lib/features/my_cage/data/lcd_name_sync_store.dart` — `LcdNameSyncStore`(추상) + `HiveLcdNameSyncStore`(`HiveLcdTextStore`와 같은 모양: `load`·`save`·`remove`·`entries(account)`·`clearAll`)
- Create: `lib/features/my_cage/data/lcd_name_sync.dart` — `LcdNameSync`
- Create: `lib/features/my_cage/presentation/lcd_name_sync_providers.dart` — `lcdNameSyncProvider`
- Modify: `lib/features/notification/presentation/push_providers.dart:77-80`(로그아웃 정리에 `HiveLcdNameSyncStore().clearAll()` 추가)
- Modify: `assets/l10n/ko.json`(`lcd_name_failed`)
- Test: `test/features/my_cage/lcd_name_sync_test.dart`

**Context:**
- Depends on: Task 2(`lcdNameOwnerOf`·`ownerName`). Task 2를 먼저 한다.
- Produces:
  - `sealed class LcdNameOwner` — `GroupOwner(String groupId)` / `ItemOwner(ManagementKey key)`. 직렬화 `'group:<id>'`·`'device:<id>'`·`'camera:<id>'`. (Task 2 파일에 둔다.)
  - `class LcdNameSync` — `({required LcdNameSyncStore store, required String? Function() account, required Future<DeviceLinkStatus?> Function(String deviceRowId) probe, required Future<void> Function(String deviceRowId, String text) send, required Future<ManagementInventory> Function() inventory, DateTime Function() now = clock.now})`
    - `Future<void> request(String deviceRowId, LcdNameOwner owner)` — 대기열에 쓰고(attempts 0, nextAt null) `runOne`을 한 번 부른다. 예외를 밖으로 내지 않는다.
    - `bool get hasPending` — 현재 계정의 대기 항목이 있는지(처리기 타이머용).
    - `Future<void> runAll()` — 계정의 모든 항목에 `runOne`. 실행 중이면 건너뛴다.
    - `Future<void> runOne(String deviceRowId)` 판정 순서:
      1. 계정 없음 → 아무것도 안 함
      2. `nextAt`이 지금보다 뒤 → 건너뜀
      3. `probe` null 또는 `lcdSupport == noLcd` → 지움
      4. 인벤토리에서 `lcdNameOwnerOf(inventory, deviceRowId)` ≠ 적힌 주인 → 지움
      5. 확정 문구(trim) == `ownerName`(trim) → 지움
      6. `!isOnline` → 그대로 둠
      7. `send` → attempts+1, `nextAt = now + 간격(attempts)`, `lastSent` 기록. `send` 예외도 같은 처리(다음에 다시)
  - `final lcdNameSyncProvider = Provider<LcdNameSync>` — 기존 `supabaseModuleControlRepositoryProvider`·`lcdRepositoryProvider`·`redesignGroupRepositoryProvider`·`lcdTextAccountProvider`로 조합한다.
- Must know: 계정 id는 `lcdTextAccountProvider`와 같은 값을 쓴다. 간격 표는 Global Constraints 그대로다.
- Acceptance: `flutter test test/features/my_cage/lcd_name_sync_test.dart` PASS.

- [x] **Step 1: 실패 테스트**
  - `request online sends owner name once`
  - `request offline keeps entry and sends nothing`
  - `comes online later sends latest owner name`(대기 중 이름이 바뀌면 최신 이름)
  - `confirmed same text drops entry without sending`
  - `missing device drops entry`
  - `noLcd drops entry`
  - `owner changed drops entry without sending`(그룹 → 그룹 밖)
  - `group deleted drops entry`
  - `backoff 1,2,4,8,16,30,30 minutes`(fake_async)
  - `name change resets backoff`
  - `send error keeps entry and schedules retry`
  - `no account does nothing`(probe·send 0회)
  - `runAll does not overlap`
  - `clearAll removes only sync keys`
- [x] **Step 2: 실패 확인** — 컴파일 실패.
- [x] **Step 3: 구현** — 위 시그니처대로. ko.json 키 1개 추가.
- [x] **Step 4: 통과 확인.**
- [x] **Step 5: 커밋** — `feat(lcd): 이름에 LCD를 맞추는 대기열`.

### Task 2: 이름 주인 찾기 (도메인)

**Files:**
- Modify: `lib/features/my_cage/domain/redesign_management.dart`
- Test: `test/features/my_cage/redesign_management_domain_test.dart`

**Context:**
- Depends on: 없음
- Produces:
  - `sealed class LcdNameOwner` / `GroupOwner` / `ItemOwner`(Task 1 설명 참고) + `encode()`·`static LcdNameOwner? decode(String)`.
  - `String? lcdDeviceOf(Iterable<ManagementKey> members)` — `kind == device` 키의 id. 없으면 null.
  - `String? lcdDeviceForItem(ManagementItem item)` — 사육장 행이면 자기 id, 허브 카메라 행(`isPairedHub`)이면 `pairedId`, 그 외는 null.
  - `LcdNameOwner? lcdNameOwnerOf(ManagementInventory inv, String deviceRowId)` — 그 사육장 행이 든 그룹이 있으면 `GroupOwner`, 없으면 홈에 보이는 이름을 가진 항목(허브면 짝 카메라 행)의 `ItemOwner`. 모르면 null.
  - `String? ownerName(ManagementInventory inv, LcdNameOwner owner)` — 그룹 이름 또는 항목 이름.
  - `bool lcdNameChanges(GroupEditDraft draft, ManagementInventory inventory)` — 새 그룹이면 사육장 키가 있을 때 true. 기존 그룹이면 이름이 원래와 다르거나 사육장 키가 새로 들어올 때 true. 카메라·도마뱀만 바뀌면 false.
- Acceptance: 도메인 테스트 PASS.

- [x] **Step 1: 실패 테스트**
  - `hub group member resolves device row`
  - `camera-only group has no lcd device`
  - `grouped device owner is group`
  - `ungrouped hub owner is camera row`
  - `owner encode decode round trip`
  - `adding device to existing group changes lcd`
  - `adding camera only does not change lcd`
  - `unchanged group does not change lcd`
- [x] **Step 2~4:** 실패 확인 → 구현 → PASS.
- [x] **Step 5: 커밋** — `feat(management): LCD 이름 주인 찾기`.

### Task 3: 그룹·기기 편집 컨트롤러

**Files:**
- Modify: `lib/features/my_cage/presentation/device_management_controller.dart`
  - `GroupEditorController`·`DeviceEditorController` 생성자에 `LcdNameSync lcdSync` 필수 인자 추가
- Modify: 생성하는 세 곳에 `ref.watch(lcdNameSyncProvider)`를 넘기고, ProviderScope key에 포함한다
  - `group_editor_screen.dart:59`
  - `pairing_pet_selection_screen.dart:49`
  - `device_detail_screen.dart:46`
- Modify: `lib/features/my_cage/data/redesign_group_repository.dart`
  - `saveGroup(…, {String? explicitName})` — 값이 있으면 `p_name`에 넣는다
- Test: `test/features/my_cage/redesign_management_controller_test.dart`(기존 생성 호출에 가짜 sync 추가)

**Context:**
- Depends on: Task 1, 2
- Must know:
  - `GroupEditorController.save`: 저장은 지금 그대로 한다. 사육장 키가 있으면 앱이 계산한 이름을 `explicitName`으로 명시한다(없으면 지금처럼 null → 서버가 지음). 저장이 성공하고 `lcdNameChanges`이고 `lcdDeviceOf(members) != null`이면 `unawaited(lcdSync.request(그 행, GroupOwner(저장된 그룹 id)))`.
  - `DeviceEditorController.save`: 저장 성공 뒤 `item.groupId == null && lcdDeviceForItem(item) != null`일 때만 요청한다.
  - LCD 요청은 저장 결과·안내를 바꾸지 않는다(D5·D7).
  - `removeFromGroup`·`deleteGroup`은 바꾸지 않는다(결정 5).
- Acceptance: 컨트롤러 테스트 PASS.

- [x] **Step 1: 실패 테스트**
  - `group rename saves with explicit name then queues`
  - `hub group rename queues device row`
  - `save failure does not queue`
  - `ungrouped hub rename queues paired device with camera owner`
  - `grouped device rename does not queue`
  - `new group without device keeps server default name`(`explicitName == null`, 요청 0회)
  - `remove from group does not queue`
- [x] **Step 2~4:** 실패 확인 → 구현 → PASS.
- [x] **Step 5: 커밋** — `feat(management): 그룹·기기 이름을 바꾸면 LCD도 맞춘다`.

### Task 4: LCD 문구 화면 = 이름 편집

**Files:**
- Modify: `lib/features/my_cage/presentation/widgets/lcd_setting_tile.dart`(`_LcdScreen`)
- Modify: `lib/features/my_cage/presentation/widgets/device_setting_sheet.dart`
  - `submitAndClose`에 선택 인자 `String Function(Object error)? failureText` 추가(없으면 기존 `failureKey`)
- Modify: `lib/features/my_cage/presentation/lcd_settings_screen.dart:150-163`
  - '화면 표시 문구' 줄 값 = 이름
- Test: `test/features/my_cage/lcd_setting_tile_test.dart`, `lcd_settings_screen_test.dart`

**Context:**
- Depends on: Task 1, 2, 3
- Must know:
  - **대상 찾기:** `managementInventoryProvider`와 `lcdNameOwnerOf`로 주인을 찾는다.
    - 그룹이면 중복 후보는 다른 그룹 이름, 저장은 `saveGroup(GroupEditDraft.existing(group, inventory).copy(name:, useDefaultName: false), explicitName: text)`.
    - 그룹 밖이면 중복 후보는 `inventory.deviceNames(excluding:)`, 저장은 주인 키로 `rename`(허브면 카메라 행).
    - 인벤토리 로딩 중에는 완료를 비활성으로 둔다.
  - **입력칸 처음 값:** 주인의 현재 이름. `defaultText` 인자는 제거한다.
  - **완료 비활성 조건:** `sending || text.trim().isEmpty || (text.trim() == 현재 이름 && LCD 확정 문구 == 현재 이름)`. **`!online`은 조건에서 뺀다**(D3).
  - **입력 오류:** 완료를 누를 때 `validateManagementName`이 실패하면 그 키를 스낵바로 보이고 저장하지 않는다. 입력칸 아래 안내 줄과 설명 문구는 그대로 둔다(D6).
  - **완료:**
    - 이름이 바뀌었으면 저장하고, 실패하면 `lcd_name_failed`(D4).
    - 성공하면(또는 이름 그대로면) `lcdSync.request(deviceId, owner)`를 기다리지 않고 부른다.
    - 성공 안내는 기존 `lcd_sent`(D5). 성공 뒤 `managementMutationCompletedProvider()`를 부른다.
  - **유지:** `lcdPendingProvider`·`LcdTextStore` 저장(홈 "LCD 표시" 줄이 쓴다).
  - **고칠 기존 테스트**(`lcd_setting_tile_test.dart`):
    - 20자 상한(180·220행) → 10자
    - terra-ID로 채움(365행) → 이름으로 채움
    - 마지막 문구로 채움(397·430·464행) → 이름으로 채움
    - 오프라인이면 비활성인 기존 기대 → 활성
    - 기대값만 바꾸고, 테스트를 지워서 우회하지 않는다. 안내 문구 테스트(303-307행)는 바꾸지 않는다.
- Acceptance: 두 테스트 파일 + `test/design/text_scale_overflow_test.dart` + `test/regression/redesign_baseline_guard_test.dart` PASS.

- [x] **Step 1: 실패 테스트**
  - `field starts with display name`
  - `untouched name with different lcd queues only`(rename/saveGroup 0회, 요청 1회)
  - `counter shows N/10`
  - `duplicate group name shows snackbar and does not save`
  - `grouped device saves group name then queues`
  - `ungrouped hub renames camera row`
  - `offline still saves and shows lcd_sent`
  - `save failure shows lcd_name_failed and does not queue`
  - `settings row shows name`
- [x] **Step 2~4:** 실패 확인 → 구현과 기존 테스트 기대값 수정 → PASS.
- [x] **Step 5: 커밋** — `feat(lcd): LCD 문구 화면에서 사육장 이름을 함께 바꾼다`.

### Task 5: 등록·합류

**Files:**
- Modify: `lib/features/my_cage/presentation/device_add_flow_screen.dart:197-204`(합류 `onPrimary`)
- Modify: `lib/features/my_cage/presentation/device_add_flow_route.dart:48-110`(자동 그룹 `save` 뒤)
- Modify: `lib/features/my_cage/presentation/device_add_flow_controller.dart:655-663`(사육 모듈 단독이면 Route가 넘기는 콜백으로 요청)
- Test: `test/features/my_cage/device_add_flow_test.dart`, `device_add_flow_screen_test.dart`

**Context:**
- Depends on: Task 1, 2
- Must know:
  - **합류:** 저장은 지금 그대로. 들어온 기기가 사육 모듈(`lcdNameChanges` true)이면 저장 뒤 `GroupOwner(그 그룹)`으로 요청한다. 카메라만 합류하면 요청하지 않는다.
  - **자동 그룹:** `saveGroup`은 지금 그대로(이름은 서버 기본값, 멱등 키 규칙도 그대로). 성공 뒤 사육장 행이 있으면 `GroupOwner(새 그룹 id)`로 요청한다. 그룹 id를 저장 결과에서 못 얻으면 `repository.load()`로 찾는다.
  - **단독 사육 모듈:** 등록 결과의 사육장 행 id와 `ItemOwner(device 키)`로 요청한다.
  - 요청은 기다리지 않고, 등록 결과·화면을 바꾸지 않는다.
- Acceptance: 두 테스트 파일 PASS.

- [x] **Step 1: 실패 테스트**
  - `auto group saves then queues group owner`(저장 먼저)
  - `auto group save failure does not queue`
  - `single nano registration queues device owner`
  - `module join saves then queues that group`
  - `camera join does not queue`
- [x] **Step 2~4:** 실패 확인 → 구현 → PASS.
- [x] **Step 5: 커밋** — `feat(device-add): 등록·합류 때 LCD를 이름에 맞춘다`.

### Task 6: 앱 루트 처리기 + 문서·버전

**Files:**
- Create: `lib/features/my_cage/presentation/lcd_name_sync_observer.dart` — `LcdNameSyncObserver`(`FanTimerResyncObserver`와 같은 모양: 콜드 스타트 1회, `onResume`, `hasPending`일 때 30초 `Timer.periodic`, dispose에서 정리)
- Modify: `lib/app.dart:53` 부근 — 기존 observer 안쪽에 감싼다
- Modify: `pubspec.yaml`, `CHANGELOG.md`
- Modify: `docs/contracts/cage-control.md`(LCD 문구 절 — "이름과 LCD는 하나다. 이름 저장 뒤 `LcdNameSync`가 이 폰 대기열로 맞춘다. 빼기·삭제는 LCD를 건드리지 않음(2026-12-17·18 사용자 결정)")
- Modify: `.claude/rules/cage-control.md` — 같은 한 줄
- Test: `test/features/my_cage/lcd_name_sync_observer_test.dart`

**Context:**
- Depends on: Task 1~5
- Must know: 처리기는 `lcdNameSync.runAll()`만 부른다. 계정 판단은 `LcdNameSync` 안에 있다. 데모 격리 가드(`test/features/demo/`)를 고치지 않는다.
- Acceptance: `flutter analyze` 에러 0, `flutter test` 전체 PASS.

- [x] **Step 1: 실패 테스트** — `runs once on start`, `runs on resume`, `ticks every 30s only while pending`, `stops timer on dispose`.
- [x] **Step 2~4:** 실패 확인 → 구현 → PASS.
- [x] **Step 5: 버전·CHANGELOG** — main보다 한 칸 위, `0.197.0+594` 이상. CHANGELOG "변경":
  - 사육장 이름과 LCD 문구가 하나로 묶임
  - 그룹·기기 이름이나 LCD 문구 어느 쪽에서 바꿔도 함께 바뀜. 사육 모듈이 꺼져 있으면 이름만 먼저 바뀌고, 켜진 뒤 앱을 열면 LCD가 따라옴
  - LCD 문구는 이름 규칙(10자, 다른 사육장과 같은 이름 금지)을 따름
  - 새로 등록한 사육 모듈의 LCD에는 앱 이름이 표시됨
  - 이미 다르게 써 둔 LCD는 다음에 이름을 고칠 때 맞춰짐
- [x] **Step 6: 검증** — `flutter analyze`, `flutter test` 실행.
- [x] **Step 7: 커밋** — `feat(lcd): 앱이 켜져 있는 동안 LCD 이름 맞추기 + 릴리스`.
