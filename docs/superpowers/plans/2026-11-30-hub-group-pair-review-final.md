# 독립 검수 결과 (Claude 2관점 — 이종 아님)

대상: `docs/superpowers/plans/2026-11-30-hub-group-pair.md` (1차안). 검수자 A(반대 측)·B(4렌즈), 각자 새 컨텍스트, 정적 검토.

## 요약
- A: 20건, B: 22건 / 공통 지적: 9건
- 메인이 확인한 것: 코드(파일:줄)는 아래 각 항목에 적은 대로 확인했다. 운영 DB는 조회만 했다(2026-11-30): `cameras.device_id` 컬럼이 있다. 살아 있는 허브 쌍 5개는 모두 같은 그룹·같은 이름·같은 소유자다. 갈라진 쌍 0, nano 사육장과 허브 카메라가 섞인 그룹 0, 둘 다 미지정 0.

## 🔴 두 관점 공통 — 수정
1. `GroupEditDraft.existing`이 짝을 보충하지 않는다. 기존 그룹을 편집하면 짝이 실리지 않고, 반쪽 상태에서의 탭 규칙도 없다(`redesign_management.dart:119-129`) → Task 3에 "existing 짝 보충"과 "한쪽만 있어도 허브 선택으로 본다, 탭하면 둘 다 뺀다"를 넣는다. 운영에는 반쪽 데이터가 0이라 방어 목적이다.
2. 결과 화면의 단일 등록 분기를 고치지 않는다. 제목·부제·[사육장 이어 추가]·[도마뱀 등록하기] 조건 모두 해당한다(`device_add_flow_screen.dart:913-919, 951-953, 1009-1024`. `device_add_pet`은 `state.groupId`를 보지 않는다) → Task 4에 추가한다.
3. `ManagementGroupCard`는 행이 아니라 종류 아이콘을 그린다(`widgets/management_widgets.dart:395-399`) → 카드에는 전체 `members`를 그대로 넘겨 사육장·카메라 아이콘이 둘 다 보이게 한다. 한 줄 표시는 목록 행·편집기에만 적용한다.
4. `GroupEditorController.select`(`device_management_controller.dart:65-70`)가 Files에 없다 → Task 3에 추가하고, 시그니처를 `select(item, inventory)`로 단순화한다(B의 `pairs` 인자 제거 의견 채택).
5. Task 6을 나중에 병합할 방법이 없다(같은 브랜치 + finish 규칙) → 브랜치 하나로 두고, **서버 트리거(이름 동기·빼기·해제 묶기) 배포를 확인한 뒤 한 번에 병합**한다. 근거: 서버 트리거 1번이 그 자체로 원래 버그를 서버 쪽에서 고치므로 앱이 급하지 않다. 앱이 먼저 나가면 허브 사육장 이름을 고칠 길이 사라지는 회귀가 생긴다(A).
6. 버전·CHANGELOG를 마지막 task로 미뤘다 → pre-push가 막고(`tools/git-hooks/pre-push:64-69`) CLAUDE.md 규칙에도 어긋난다. 첫 `lib/` 커밋(Task 1)에서 minor를 올리고, CHANGELOG는 각 task 커밋에 덧붙인다.
7. `assignEnclosure` 삭제 시 `test/features/my_cage/camera_rotate_test.dart:34`의 fake override도 지워야 한다(grep 3줄 확인) → Task 7 Files에 추가한다.
8. `ManagementItem.isHub`가 `Device.isHub`(capabilities)와 이름이 같다 → `isPairedHub`로 바꾼다.
9. Step 1b `hub plus extra camera rejected locally`는 지금도 통과한다(`device_management_controller.dart:118-121`) → "실패 테스트"가 아니라 회귀 방지 테스트로 표기한다.

## 🟡 단독 지적 — 채택/기각
- (A·B 모두 언급, 심각도 판단만 다름) 합류 카드의 `state.groupId != null` 가드는 경쟁 상태다(`device_add_flow_screen.dart:312-316`) → **채택**. 자동 묶기가 끝난 뒤(`groupSettled`)에 합류 판정을 하도록 바꾼다.
- (A) 단일 등록마다 autoGroup이 돌면 nano 흐름이 바뀌고, load가 실패하면 groupError가 뜬다 → **채택**. 사육장 1대 단독이면 호출하지 않는다. 카메라 1대 단독이면 짝을 찾다가 실패해도 조용히 `null`을 돌려준다(groupError 없음).
- (A·B) PAIR_OK 시점에 사육장 행이 이미 그룹에 들어가 있으면 "한쪽만 그룹 → 실패" 규칙 때문에 계속 오류가 난다 → **채택**. 짝 등록에서는 "한쪽만 그룹이면 그 그룹으로 합친다"로 바꾸고, 서버에도 질문한다.
- (A) 숨은 허브 사육장 행만 든 그룹이 nano 카메라 합류 후보가 된다 → **채택**. 후보 판정을 표시 기준으로 하고, 허브가 든 그룹은 뺀다.
- (B) `canAddGroup`이 허브 하나만 든 그룹도 "나눌 수 있음"으로 센다 → **채택**. 표시 기준으로 바꾼다.
- (A·B) 짝 사육장만 다른 그룹에 있으면 이동 확인창이 뜨지 않는다 → **채택**. 둘 중 어느 쪽이든 다른 그룹에 있으면 확인창을 띄운다.
- (A) [새 그룹 만들기]를 push하면 아래 편집기에 옛 draft가 남는다 → **채택**. `pushReplacement`로 바꾼다.
- (B) Task 5는 과잉이니 공용 문구 1개에 버튼은 빼자 → **기각**. 사용자가 2026-11-30에 서버 제안 문구와 버튼을 확정했다. 정규식 하나와 버튼 하나라 비용도 작다.
- (B) `message == 'group_slot_taken'`도 미확인이다 → **채택**. 서버 질문에 추가한다.
- (A) 등록 직후 두 행의 이름이 다를 수 있다 → **기각(확인됨)**. 운영 쌍 5개 모두 이름이 같다. 서버가 페어링 때 같은 이름을 넣는다.
- (A) cameras에 `device_id` 컬럼이 문서에 없다 → **해소**. 운영 DB에 컬럼이 있다. `docs/supabase-schema.md` 갱신을 Task 1에 포함한다.
- (B) Task 7 죽은 코드 삭제는 목표와 무관하다 → **부분 채택**. 같은 브랜치에 두되 별도 커밋으로 한다(서버가 `PATCH enclosure_id`를 막는 것과 짝이 되는 정리라서).

## 💡 직관 질문 답변
- 삭제해도 되는 것: `pairs` 인자(삭제함). Task 5 버튼은 사용자 결정이라 유지한다.
- 최대 리스크: 표시는 합쳤는데 저장은 숨은 행을 다루는 반쪽·갈라진 상태. 운영 데이터 0을 확인했다. existing 보충과 반쪽 탭 규칙으로 막는다.
- 먼저 프로토타입할 것: 운영 조회는 끝났다(위 요약). 다음은 Task 1과 Task 3의 existing 보충만 먼저 넣고, "허브 그룹을 그대로 저장하면 두 키가 나간다"를 단위 테스트로 확인한다.

## ❔ 확인 못 한 것
- PAIR_OK 직후(사용자가 아무것도 하기 전)의 두 행 그룹 배치. 운영 쌍 5개는 모두 같은 그룹이지만, 서버가 넣은 것인지 사용자가 나중에 묶은 것인지는 모른다 → 서버 질문.
- `/cameras/{id}/reboot`가 허브 보드 전체를 재시작하는지 → 이번 범위 밖. 서버 질문에만 넣는다.
- 서버 트리거와 `save_group`이 같은 트랜잭션에서 짝을 갱신할 때의 순서·재귀(서버 구현 영역).
