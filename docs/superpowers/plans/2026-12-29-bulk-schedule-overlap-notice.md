# 일괄 제어와 예약 겹침 안내 (R28) 구현 계획

> **구현 방식 (CAOF):** Critical. 승인 뒤 `flutter-dev`가 Task 단위로 구현하고 메인이 검수한다.

**Goal:** 일괄 제어와 예약이 겹치면 켜기 전·저장 전에 창으로 묻고, 무엇이 언제 꺼지고 이어지는지 서버의 실제 동작과 같게 알린다.

**Architecture:** 겹침 판단은 Flutter에 기대지 않는 순수 함수로 새 도메인 파일에 두고, 창 본문은 그 결과를 문장으로 바꾸는 한 곳에서 만든다. 일괄 시트(`_confirmOverlap`)와 예약 흐름(`_Flow`)이 이 둘을 함께 쓴다.

**Tech Stack:** Flutter, Riverpod, easy_localization. 새 패키지 없음.

**Spec:** `docs/handoffs/2026-12-24-integrated-control-overlap-questions.md`의 답변(R28), 서버 동작 `docs/handoffs/2026-12-22-integrated-control-server-request.md` 5절 5번. 검수: `2026-12-29-bulk-schedule-overlap-notice-review-final.md`(2026-12-29, 반영함).

## 가정

- 확인
  - 바꿀 화면은 `INTEGRATED_CONTROL`이 켜진 앱에서만 열린다. 기본값은 꺼짐이라 지금 배포되는 앱의 동작은 그대로다.
  - 서버는 일괄 타이머 중의 켜기·끄기 예약을 모두 건너뛴다. 타이머가 끝났을 때 건너뛴 켜기의 끄기 시각이 남았으면 다시 켠다(구현 완료, 배포 전).
  - 켜기에 `duration_ms`가 실린 옛 예약은 이어 가지 않는다. 끄기 짝이 없는 켜기 예약은 이어 가고 켜진 채 있다.
  - 예약 시각이 지났는데 아직 실행 전(30초 주기)이면 켜기 예약은 실행되고, 그 뒤에는 예약대로 꺼진다. 끄기 예약은 건너뛴다.
  - 표지(`led_timer_max_ms`)가 없는 LED에는 앱이 시간을 보내지 않는다(`bulk_control.dart`의 `timed`). 그래서 시간 있는 일괄과 겹치는 LED는 늘 표지가 있는 기기다.
  - `next_run_at`은 실행되면 다음 회차로 넘어간다. 지난 시각이 남아 있으면 아직 실행 전이다.
- 미확인
  - 온습도 조건이 걸린 예약은 이어 갈 때 조건에 걸리면 켜지지 않는다. 문구는 "예약대로 이어집니다"로 두고 조건은 따로 말하지 않는다.
  - 문구는 기획자 확인 전이다. 글자만 바꾸면 되게 만든다.

## 선택지와 추천

| 결정 | 선택지 | 추천 |
|---|---|---|
| 겹침 확인에 쓸 예약 목록 | 읽어 둔 목록 / 켤 때마다 서버에서 새로 읽기 | **새로 읽기.** 읽어 둔 목록은 이미 실행된 예약을 '아직 실행 전'으로 보게 한다. 한도 5초는 그대로 |
| 끄기 예약만 겹칠 때(예: 07:30에 1시간, 끄기 08:00) | 묻지 않기 / 묻기 | **묻기.** 08:00에 꺼지지 않고 08:30에 꺼진다. "겹치면 무조건" 결정에 맞춘다 |
| 한 사육장이 여러 예약과 겹칠 때 | 하나만 / 종류마다 한 줄 | **종류마다 한 줄.** 이어지는 예약만 말하면 건너뛴 예약을 숨긴다 |
| 일괄 제어 이력을 못 읽은 채 예약 저장 | 막기 / 안내 없이 저장 | **안내 없이 저장.** 이력은 안내에만 쓰이고, 저장 자체는 위험하지 않다 |

## 겹침 규칙

**서버와 같은 방식으로 판단한다.** 예약을 줄이나 짝으로 보지 않고, 그 기기·그 기능의 켜진 켜기·끄기 예약을 모두 **시각이 있는 사건**으로 편다. 짝 표시(`pair_id`)가 없는 옛 구간도 이렇게 해야 맞다(서버 `latest_schedule_events`). 시각은 요일과 시·분으로 계산하고 `nextRunAt`은 "아직 실행 전인가"에만 쓴다. 시각이 같으면 켜기가 나중이다. 켜기에 시간이 실린 옛 예약은 상태를 바꾸는 사건으로 치지 않고 `skipped`에만 쓴다.

`now` = 판단하는 순간, `until` = `now + 고른 시간`, `start` = 일괄 구간의 시작. `start`는 보통 `now`이고, 일괄 타이머가 도는 **LED**를 늘릴 때만 그 명령의 `issuedAt`이다(LED는 끄지 않고 이어 보내 서버가 한 구간으로 본다. 환기팬은 껐다 켜서 끊긴다).

**시간을 정해 켤 때**

| 종류 | 조건 | 본문 |
|---|---|---|
| `takesOver` | 켜기 사건이 `[now-10분, now]`이고 `nextRunAt`이 아직 그 시각(실행 전) | {이름}의 {20:00} 예약과 시간이 겹칩니다. 예약이 실행되면 {20:30}에 꺼집니다. 뒤에 끄기가 없으면 "예약이 실행되면 정한 시간에 꺼지지 않습니다" |
| `resumes` | `until` 이전의 마지막 사건이 켜기이고 그 시각이 `start` 이후 | {이름}의 {20:00} 예약과 시간이 겹칩니다. 일괄 제어가 끝나면 예약대로 이어집니다 |
| `inside` | `until` 이전의 마지막 사건이 켜기이고 그 시각이 `start` 이전(이미 예약 시간 안). 끄기 예약이 없으면 10분 안에 시작한 것만 | {이름}의 {20:00} 예약 시간 중입니다. 일괄 제어가 끝나면 꺼지고 다음 예약부터 실행됩니다 |
| `skipped` | `(now, until)`의 켜기 중 `resumes`가 아닌 것, 시간이 실린 옛 켜기 | {이름}의 {20:00} 예약과 시간이 겹칩니다. 이번 예약은 실행되지 않습니다 |
| `offSkipped` | `(now, until)`의 끄기 중, 앞선 켜기가 같은 구간에 없는 것 | {이름}의 {08:00} 끄기 예약과 시간이 겹칩니다. 이번 예약은 실행되지 않습니다 |

`takesOver`가 있으면 그 기기는 다른 종류를 말하지 않는다(일괄 타이머가 취소되어 나머지는 예약대로 간다). 그 밖에는 여러 종류가 함께 나올 수 있다.

**'계속'으로 켤 때:** 다음 끄기 사건이 있으면 `endsBySchedule`: "{이름}의 예약에 따라 {내일 08:00}에 꺼집니다". 시간이 실린 옛 켜기는 켜진 온열 매트가 무시하므로 꺼진다고 말하지 않는다.

**예약을 못 읽음:** 그 기기만 `unread`: "{이름}의 예약을 확인하지 못했습니다. 겹치는 예약이 있을 수 있습니다". **고른 기기만, 기기마다 5초 한도로** 읽는다(전체 목록을 읽으면 고르지 않은 한 대가 느려도 모두 못 읽은 것이 된다).

**확인 뒤:** 읽어 둔 예약으로 `now`를 새로 넣어 다시 판단한다. 종류나 시각이 달라졌으면 바뀐 내용으로 다시 묻는다. 창을 연 채 20:00이 지나면 "이어집니다"가 거짓이 되기 때문이다.

**예약을 저장·수정·켤 때:** 기기가 켜져 있고 최신 명령이 `ActivityOrigin.bulk`이며 `endsAt`이 `now` 뒤일 때만 본다. 저장한 뒤의 예약 전체(새 예약 포함, 줄어들 예약은 줄어든 뒤)를 사건으로 펴서, 새 예약의 켜기가 `(now, endsAt)`에 있으면:
- `endsAt` 이전의 마지막 사건이 새 예약의 켜기 → "{이름}의 일괄 제어가 {20:50}까지 작동 중입니다. 일괄 제어가 끝나면 예약대로 이어집니다"
- 아니면 → "{이름}의 일괄 제어가 {20:50}까지 작동 중입니다. {오늘 20:00} 예약은 실행되지 않고 다음 예약부터 실행됩니다"

꺼진 예약을 고치는 것(켜지지 않음), 분무, '계속' 일괄은 묻지 않는다.

**문장 규칙:** 종류 순서는 `unread`, `takesOver`, `endsBySchedule`, `inside`, `skipped`, `offSkipped`, `resumes`. 종류·시작·끝이 모두 같은 사육장만 한 줄로 묶는다. 이름은 홈 순서로 2개까지 쓰고 나머지는 "외 {n}곳". 줄 사이는 줄바꿈이고 줄 수는 줄이지 않는다(창 본문은 스크롤되고 버튼은 늘 보인다). 날짜는 오늘이면 `20:00`, 내일이면 `내일 08:00`, 그 뒤면 `1월 2일 08:00`(저장 창의 시작 시각만 오늘도 `오늘 20:00`). 이름에 '사육장'이 든 집이 있어 이름 뒤에는 늘 "의"를 쓴다.

## 실패 시나리오

- **서버 배포 전에 공개:** "이어집니다"가 거짓이 된다 → 스위치 기본값을 그대로 두고, 출시 확인표 S1에 **서버 배포 확인**과 **`BULK_SOURCE=bulk`** 둘 다를 조건으로 적는다. `manual`로 보내면 서버가 예약을 건너뛰지 않아 모든 문구가 틀린다.
- **밝기만 바꿨는데 묻는다:** `_applyAdjust`는 '계속' 실행의 밝기만 바꿀 때도 `_confirmOverlap`을 지난다 → `_chosen == null`(시간을 안 바꿈)이면 확인을 건너뛴다.
- **환기팬 시간을 늘리면 앞서 건너뛴 예약을 잃는다:** 서버가 껐다 켠 것을 새 구간으로 본다 → 앱은 `inside`로 사실대로 알린다. 예약까지 이어 가려면 서버가 바뀌어야 한다(아래 '사용자가 정할 것').
- **예약이 방금 실행됐는데 아직 꺼짐으로 보인다:** `nextRunAt`이 이미 다음 회차라 '실행 전'이 아니다 → 시각으로 계산하므로 `inside`로 묻는다.
- **누른 뒤 최대 5초 동안 반응이 없어 보인다:** 읽는 동안 스위치를 잠근 모습을 시뮬레이터에서 확인하고, 멈춘 것처럼 보이면 목표 표시(`_depart`)를 먼저 그린다.

## 유저 체험 시뮬레이션

1. 거실에 20:00~08:00 온열 매트 예약이 있다. 19:50에 일괄 시트에서 6시간을 고르고 켠다. "'거실'의 20:00 예약과 시간이 겹칩니다. 일괄 제어가 끝나면 예약대로 이어집니다" 창이 뜬다. 취소하면 아무것도 보내지 않는다. 실행하면 01:50에 꺼졌다가 곧 다시 켜져 08:00에 꺼진다.
2. '계속'으로 켠다. "'거실'의 예약에 따라 내일 08:00에 꺼집니다" 창이 뜬다.
3. 인터넷이 불안정하다. 최대 5초 기다린 뒤 "예약을 확인하지 못했습니다" 창이 뜨고, 실행하면 켜진다.
4. 일괄로 20:50까지 켜 둔 환기팬에 20:00~20:30 예약을 저장한다. 저장 전에 "'거실'의 일괄 제어가 20:50까지 작동 중입니다. 오늘 20:00 예약은 실행되지 않고 다음 예약부터 실행됩니다"를 본다. 다른 예약과도 겹치면 같은 창 아래에 기존 안내가 이어진다. 창은 한 번만 뜬다.

## 근본 원인·전후 동작

- 전: `_confirmOverlap`은 '계속'이면 통과, 못 읽으면 통과, 겹치면 "기존 예약은 실행되지 않고 일괄 제어만 실행됩니다" 한 가지. 막 지난 예약은 못 본다. 예약 저장은 일괄 제어를 모른다.
- 후: 위 규칙.

## 검증 방법

- `flutter analyze` 에러 0, `flutter test test/features/home` 통과, 마지막에 전체 `flutter test`.
- 시뮬레이터: 스위치를 켠 앱에서 창 9종(일괄 7, 저장 2)을 캡처한다. 글자 크기 2.0배에서도 넘치지 않는지 본다.
- 사용자만 확인 가능: 서버 배포 뒤 실제 기기로 S1.

## 사용자가 정할 것

**2026-12-29 사용자 결정: 아래 셋 모두 추천대로, 구현 승인(스위치는 켜지 않음).**

1. 여러 사육장이 겹칠 때 이름 개수. 추천: 2개까지 + "외 n곳".
2. 켜는 시각 앞뒤 10분 안에 예약 시작이 있어도 **결과가 달라지지 않으면** 묻지 않기. 두 경우다: '계속'으로 켜는데 끄기가 없는 예약, 10분 안에 끝나는 묶음에 더할 때 그 뒤에 시작하는 예약. 추천: 묻지 않기(알릴 내용이 없다).
3. 도는 환기팬의 시간을 늘렸을 때도 예약을 이어 가게 서버에 요청할지. 추천: 요청하기. 앱은 그 전까지 `inside`로 알린다.

'계속'으로 켤 때 매일 예약이 있으면 매번 묻는 것은 이미 정하신 대로다.

## Global Constraints

- `INTEGRATED_CONTROL`, `BULK_SOURCE` 기본값을 바꾸지 않는다.
- 문자열은 `assets/l10n/ko.json`. 확인 창은 `showVivaModal`. 제목과 버튼은 지금 것(`bulk_overlap_title`, `bulk_overlap_confirm`, `schedule_overlap_title`, `schedule_enable_title`)을 쓴다.
- 히터라는 글자를 새 화면에 쓰지 않는다. 명령 전송 경로(`cage_control_actions`, `bulk_control`)와 예약 쓰기(`ScheduleWriter`)는 건드리지 않는다.
- 건드리지 않는 것: 개별 제어 시트, 옛 홈·예약 화면, 서버 저장소, 스토어 배포.

## Review Focus

- 자정과 일요일 밤을 넘는 사건의 순서를 맞게 계산하는가.
- 짝 표시가 없는 옛 구간과 한쪽만 켜진 짝에서 서버와 같은 답이 나오는가.
- 밝기만 바꿀 때 창이 뜨지 않는가.
- 묶음에 사육장을 더하고 취소하면 체크가 되돌아가는가.
- 화면이 닫힌 뒤 답이 오면 아무것도 보내지 않는가.

---

### Task 1: 겹침 판단 (도메인)

**Files:** Create `lib/features/home/domain/overlap_notice.dart` · Modify `lib/features/home/domain/schedule_window.dart`(`schedulesFiringWithin` 삭제 — 쓰는 곳이 없어진다) · Test `test/features/home/overlap_notice_test.dart`, `schedule_window_test.dart`(그 그룹 삭제)

**Produces:**
```dart
enum OverlapKind { unread, takesOver, endsBySchedule, inside, skipped, offSkipped, resumes }
/// [at] 예약 시각, [endsAt] 꺼지는 시각(저장 창에서는 일괄이 끝나는 시각).
class OverlapNotice { final String deviceId; final OverlapKind kind; final DateTime? at; final DateTime? endsAt; } // 값 비교(==)
/// [schedules]가 null이면 못 읽은 기기.
List<OverlapNotice> bulkOverlaps(String deviceId, List<Schedule>? schedules, ScheduleDevice device, {required DateTime now, required Duration? duration, DateTime? spanStart});
/// [after]는 저장한 뒤의 켜진 예약 전체, [added]는 그중 새 예약(Schedule 또는 SchedulePair).
OverlapNotice? saveOverlap(String deviceId, List<Object> after, Object added, DateTime bulkEndsAt, {required DateTime now});
```

- [x] 실패하는 테스트: 규칙 표의 줄마다 하나씩, 경계(`nextRunAt == now`, `== until`, `now-10분`), 자정 넘김, 한쪽만 켜진 짝, 꺼진 예약, 다른 기능, `nextRunAt` null, '계속'에서 가장 이른 끄기, 짝 표시 없는 옛 구간(20:00 켜기 + 20:30 끄기에 21:00까지면 `skipped`), 사이에 낀 별도 끄기, 일괄 연장(환기팬 `inside`, LED `resumes`). 서버 `tests/test_bulk_resume.py`의 경우를 같은 입력으로 옮겨 결과가 맞는지 대조
- [x] 구현, 통과, 커밋

### Task 2: 창 본문

**Files:** Create `lib/features/home/presentation/overlap_notice_text.dart` · Modify `assets/l10n/ko.json`(`bulk_overlap_body` 삭제, 종류별 키 추가) · Test `test/features/home/overlap_notice_text_test.dart`

**Produces:** `String overlapNoticeText(List<OverlapNotice> notices, {required Map<String, String> names, required DateTime now, bool saving = false})`. `saving`이면 저장 창 문구를 쓰고 끝 시각은 기기마다 `OverlapNotice.endsAt`에서 읽는다.

- [x] 실패하는 테스트: 종류별 문장 전문, 이름 1·2·3개, 시작·끝이 같은 곳만 묶기, '사육장'으로 끝나는 이름, 오늘·내일·그 뒤 날짜
- [x] 구현, 통과, 커밋

### Task 3: 일괄 시트

**Files:** Modify `lib/features/home/presentation/widgets/control/bulk_general_tab.dart`(`_confirmOverlap`, `_applyAdjust`), `lib/features/home/presentation/all_schedules_provider.dart` · Test `test/features/home/control/bulk_general_tab_test.dart`(1084행 그룹)

**Consumes:** Task 1·2. **Produces:** `all_schedules_provider.dart`에 `Future<Map<String, List<Schedule>?>> readSchedulesOf(WidgetRef ref, Iterable<String> ids, {required Duration timeout})` — 고른 기기만 저장소에서 바로 읽고, 실패·시간 초과는 null.

- [x] 테스트를 새 동작으로 바꾸고 실패를 본다: '계속'도 묻기, 못 읽으면 묻고 실행하면 켜기, 취소하면 보내지 않기, 막 지난 예약, 밝기만 바꾸면 묻지 않기, 창을 연 채 예약 시각이 지나면 다시 묻기, 고르지 않은 기기의 읽기 실패는 무시, 겹침 없으면 묻지 않기
- [x] 구현, `flutter test test/features/home/control`, 커밋

### Task 4: 예약 저장·수정·켜기

**Files:** Modify `lib/features/home/presentation/schedule_flow.dart`(`saveScheduleFlow`, `toggleScheduleFlow`), `lib/features/home/presentation/schedule_actions.dart`(기기별 `bulkEndsAt` 읽기) · Test `test/features/home/schedule_flow_test.dart`

**Produces:** `Future<Map<String, DateTime>> ScheduleActions.bulkEnds(ScheduleDevice device, Iterable<String> deviceIds)` — 일괄 타이머가 도는 기기와 끝 시각. 모르는 기기는 넣지 않는다. 전체 한도 `_kWait` 한 번(기기들을 동시에 읽는다). `ScheduleActions.after(draft, deviceIds, {editing})`와 켜기용 짝 — 저장한 뒤의 예약 목록과 새 예약. 비공개 `_rowOf`·`_filled`·`_remainingDays`를 안에서 쓴다.

- [x] 실패하는 테스트: 두 문구, 기존 겹침과 합친 창 하나, 취소하면 쓰지 않음, 꺼진 예약 수정·분무·'계속' 일괄·이력 모름은 묻지 않음
- [x] 구현, 통과, 커밋

### Task 5: 마무리

- [x] 전체 테스트, 시뮬레이터 캡처, 버전 patch+build, CHANGELOG, `docs/contracts/cage-control.md`·`.claude/rules/cage-control.md`·확인표·README 갱신, main 병합
