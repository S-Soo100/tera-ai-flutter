# 일간 온습도 5분 그래프와 분무 직전 습도 점 Implementation Plan

> **구현 방식 (CAOF):** Critical 트랙. 사용자 승인 뒤 `flutter-dev`가 task 단위로 구현한다(`executing-plans`). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 온습도 상세 일간 화면에서 "습도 40%가 넘는데 자동 분무됐다"는 오해가 생기지 않게, 그래프를 5분 평균으로 바꾸고 분무 직전의 실제 습도를 점으로 찍는다. 제어 기록의 온습도는 일주일 뒤에도 바뀌지 않게 한다.

**Architecture:** 일간 데이터만 서버 새 테이블 `telemetry_5m`에서 읽고, 5분 자료가 없는 앞 구간은 `telemetry_30m`으로 잇는다. 제어 기록은 `commands.env_*`(서버가 명령 순간에 저장한 값)를 먼저 쓴다. 분무가 든 5분 칸은 습도선에서 빼고 그 자리에 분무 직전 실측값을 넣는다. 선·점·손가락 상자가 모두 같은 값을 가리킨다. 물방울 말풍선은 서버가 필요 없어 먼저 병합한다.

**Tech Stack:** Flutter, Riverpod, Supabase(PostgREST). 새 패키지 없음.

**검수:** [독립 2관점 검수 결과](2026-12-28-env-day-5m-chart-review-final.md)(반영 완료)

**Spec:** [서버 요청서](../../handoffs/2026-12-28-telemetry-5m-server-request.md), [서버 회신](../../references/2026-12-28-telemetry-5m-server-reply.md), `.claude/rules/env-telemetry.md`

## 가정

- 확인
  - 2026-12-28 11:45 KST 기준 운영 DB에 `telemetry_5m`과 `commands.env_*`가 없다(조회로 확인). 서버 PR 83은 열려 있다.
  - PR 83의 SQL은 끝난 칸만 만들고, `a_ok`이면서 0보다 큰 값만 집계한다. 컬럼 이름은 `telemetry_30m`과 같다(`TelemetryBucket.fromJson`을 그대로 쓸 수 있다).
  - 하루는 288행이라 PostgREST 상한 1,000행 안이다.
  - `CommandHistoryRepository`는 `.select()`로 전체 컬럼을 읽는다. `env_*`가 생겨도 조회를 고칠 필요가 없다.
  - 그래프 폭은 하루 524pt다. 5분은 약 1.8pt, 선 두께는 4pt다.
  - 12-27 '크랑이' 자료의 5분 평균은 습도 30.8~75.3%, 온도 19.3~22.3℃다. 습도 축은 30~80이 되고 1%는 3.2pt다.
  - 최근 14일간 한 기기의 하루 분무는 최대 13건이다.
- 미확인
  - 서버 적용 시각. `--` 표시의 기준이라 적용 뒤 서버팀에서 받아야 한다.
  - 실제 기기에서 5분 선이 얼마나 들쭉날쭉해 보이는지. Task 1에서 실제 자료로 먼저 그려 본다.

### 분무가 든 5분 칸

12-27 실제 자료다. 분무가 든 칸의 평균에는 분무 뒤 상승분이 섞인다.

| 분무 시각 | 직전 실제 습도 | 바로 앞 5분 칸 | 분무가 든 5분 칸 |
|---|---|---|---|
| 02:16:33 자동 | 39.6 | 39.8 | 58.4 |
| 05:22:05 자동 | 38.8 | 40.7 | 55.6 |
| 08:28:24 자동 | 39.3 | 40.1 | 46.6 |
| 11:51:01 자동 | 39.6 | 40.6 | 62.5 |
| 17:01:23 수동 | 30.8 | 30.8 | 51.8 |
| 20:39:27 자동 | 38.9 | 40.5 | 40.9 |

칸은 시작 시각에 그린다. 그대로 두면 02:16 분무 자리를 짚었을 때 손가락 상자에 "오전 2:15 · 58.4%"가 뜬다. **분무 전 시각에 분무 뒤 습도**가 나와 제보와 같은 오해가 더 큰 숫자로 돌아온다. 그래서 P6으로 바꾼다.

## 선택지와 추천

| 결정 | 추천 | 버린 것과 이유 |
|---|---|---|
| P1. 5분 자료가 비거나 모자란 구간 | 30분 구간마다 고른다. 5분 칸 6개가 다 있거나 측정 수 합이 30분 칸 이상이면 5분, 아니면 30분 칸 하나 | 첫 5분 칸 앞만 30분으로 채우기: 집계가 멈춘 중간 구멍이 비고, 두 자료가 만나는 자리에서 선이 끊긴다 |
| P2. 선이 끊기는 기준 | 지금처럼 30분 초과 공백 | 5분 초과로 바꾸기: 빈틈이 1.8pt라 둥근 선 끝에 덮여 보이지 않고, 외톨이 칸만 사라진다 |
| P3. 점의 대상 | 모든 분무(자동·수동)의 **실측** 습도 | 30분 평균만 있는 옛 기록에도 점 찍기: 제보와 같은 오해를 다시 만든다 |
| P4. 테이블이 없을 때 | `PGRST205`·`42P01`만 30분 자료로 대신한다 | 대체 없음: 서버가 되돌리면 이미 배포된 앱의 일간 그래프가 통째로 사라진다. 다른 오류는 숨기지 않는다 |
| P5. 서버 적용 뒤 직전 값이 NULL | `--`. 단, 행에 `env_measured_at` 키가 있을 때만 | 30분 평균으로 채우기: 일주일 뒤 숫자가 바뀌는 문제가 되살아난다. 키를 보지 않기: 서버가 컬럼을 되돌리면 배포된 앱의 기록이 모두 `--`가 된다 |
| P6. 분무가 든 5분 칸 | 습도선에서 그 칸을 빼고 분무 시각에 직전 실측값을 넣는다 | 그대로 두기: 위 "58.4%" 문제. 칸을 끝 시각에 그리기: 02:16에서 가장 가까운 점이 02:15(39.8)가 되지만, 08:28처럼 칸 뒤쪽의 분무는 08:30(46.6)에 맞춰져 여전히 틀린다 |
| P7. 출시 순서 | 물방울 말풍선(Task 2)을 먼저 병합하고 나머지는 서버 적용 뒤 | 한 번에 병합: 직전 습도는 지금도 원본에서 7일치를 읽을 수 있는데 서버 일정에 묶인다 |

## 실패 시나리오

- **서버 적용이 늦어진다.** main에 병합하지 않는다. 말풍선(Task 2)은 이미 나가 있다. Task 3~5는 브랜치에서 기다리고, 병합 직전에 main을 받아 버전을 다시 맞춘다.
- **제어 기록 조회가 실패한다.** 점만 없고 그래프는 그대로 나온다.
- **5분 집계만 멈춘다.** 멈춘 구간은 30분 칸이 대신한다(P1). 최신 구간은 지금처럼 원본으로 채운다.
- **기기 시계가 60초 넘게 어긋났다.** 서버가 `env_*`를 NULL로 둔다. 그 기기는 기록이 `--`이고 점이 없다. Task 6에서 기기별 NULL 비율을 보고 병합 여부를 정한다.
- **제어 기록이 그래프보다 늦게 온다.** 점이 붙는 순간 선과 축 눈금이 한 번 바뀔 수 있다. 그래프를 늦추는 것보다 낫다고 보고 받아들인다.
- **점이 축 밖으로 나간다.** 실측값은 5분 평균보다 낮을 수 있다. 축 계산에 점의 값을 넣는다.
- **서버 적용 직전·직후 명령이 짝이 된다.** 켜짐은 평균, 꺼짐은 실측이면 변화량을 만들지 않고 `--`로 둔다(기존 `_envDelta` 규칙).

## 유저 체험 시뮬레이션

사육자가 온습도 상세의 12월 27일을 연다. 습도선이 예전보다 잘게 움직이고, 분무 때마다 골짜기가 뚜렷하다. 위쪽 물방울 표시 아래, 골짜기 바닥에 흰 테두리의 파란 점이 있고 선이 그 점을 지난다. 물방울을 누르면 "오전 2:16 분무 · 직전 습도 39.6%"가 뜬다. 40% 아래에서 뿌렸다는 것을 여기서 안다. 아래 제어 기록의 같은 줄에도 39.6%가 있다.

그래프를 손가락으로 짚으면 지금과 같은 상자가 뜬다. 모양과 항목은 그대로다. 보통 자리는 5분 평균이고, 분무 자리는 "오전 2:16"과 직전 실측 39.6%다. 온도는 가장 가까운 5분 평균이다.

화면을 열어 둔 동안 자동 분무가 일어나면 1분 안에 물방울, 점, 기록 줄이 함께 생긴다.

위쪽 막대의 하루 최고·최저와 지난 날의 일평균도 5분 자료로 계산한다. 원본이 같아 보통 같은 숫자지만, 센서가 0을 보낸 구간이 있던 날은 조금 달라질 수 있다.

한 달 뒤 같은 날을 다시 열어도 점과 숫자가 같다. 서버 적용 일주일보다 더 옛날로 가면 점이 없고, 선은 예전처럼 30분 간격이다.

## 근본 원인·전후 동작

- **원인:** 자동 분무는 실측 40% 미만에서 정상 작동했다. 그래프가 30분 평균이라 분무 뒤 상승분이 섞여 직전 최저가 44~51%로 보였다.
- **전:** 12-27 자동 분무 5건의 직전 최저점이 30분 평균으로 모두 40%를 넘는다.
- **후:** 5분 평균은 39.8~40.7%로 내려간다. 그래도 4건은 40%를 조금 넘으므로 5건 모두에 실측 점(38.8~39.6%)을 찍는다.
- **남는 한계:** 이날 축에서 0.4%는 1.3pt다. 점만 보고 40% 아래인지 구분하기 어렵다. 숫자는 물방울 말풍선(결정 D2)과 제어 기록이 알려 준다.

## 검증 방법

- `flutter analyze` 에러 0, `flutter test` 전체 통과.
- 실제 12-27 자료로 그린 전후 그림을 사용자에게 보인다(Task 1).
- 서버 적용 뒤 운영 값 대조와 시뮬레이터 화면 확인(Task 6).
- 사용자만 확인 가능: 실기기에서 점을 알아볼 수 있는지.

## 사용자가 정할 것

- **D1. 점 모양** — Figma에 없다. 추천: 지름 8pt, 습도 파란색, 흰 테두리 2pt. 디자이너 확인은 병행한다.
- **D2. 물방울 말풍선에 직전 습도 넣기** — 추천: 넣는다. 점만으로는 40% 아래인지 읽기 어렵다(위 "남는 한계"). 손가락 상자의 모양은 바꾸지 않는다. 서버가 필요 없어 먼저 낼 수 있다.
- **D3. 분무 자리의 값** — 추천: 분무가 든 5분 평균(예: 58.4%) 대신 직전 실측값(39.6%)을 선과 손가락 상자에 쓴다. 상자의 모양은 그대로지만 그 자리의 숫자는 평균이 아니라 실측이 된다. 그대로 두면 분무 자리를 짚을 때 40%가 훌쩍 넘는 값이 나온다.

## Global Constraints

- 손가락 표시 상자의 모양·항목을 바꾸지 않는다. 최저·최고를 넣지 않는다(2026-12-28 사용자 결정).
- 색은 `context.glass`, 문자열은 `assets/l10n/ko.json`. 글자 크기는 바꾸지 않는다.
- 명령 뒤의 측정값을 "작동 시점"으로 쓰지 않는다.
- 앱은 `env_*`를 INSERT에 넣지 않는다.
- 브랜치는 둘이다. Task 2는 `feat/mist-tooltip-humidity`에서 만들어 검증 뒤 바로 병합한다. Task 3~5는 `feat/env-day-5m-chart`이고 **main 병합은 Task 6의 운영 적용 확인 뒤에만 한다**("검증 뒤 자동 병합" 규칙의 예외).
- 건드리지 않는 것: 주간 그래프, 홈 그래프와 홈 오늘 최고·최저(`telemetry_30m` 유지), 둘러보기 데모(합성 30분 자료, 점 없음), 자동 분무 판정, 운영 DB.

## Review Focus

1. 분무 자리를 짚으면 분무 시각과 직전 실측값이 나온다. 바로 옆 5분 자리를 짚어도 분무 뒤 평균이 나오지 않는다 → Task 5.
2. 5분 집계에 중간 구멍이 있거나 하루의 일부만 있어도 선이 끊기거나 겹치지 않는다 → Task 3.
3. 실측 습도가 모든 5분 평균보다 낮아도 점이 그래프 안에 있다 → Task 5.
4. `env_measured_at`은 있는데 습도만 NULL이면 습도만 `--`이고 온도는 나온다 → Task 4.
5. 제어 기록이 실패하거나 늦어도 그래프는 나온다 → Task 5.

---

### Task 1: 실제 자료로 모양 먼저 확인

**Files:** 저장소에 남기지 않는다. 임시 파일은 세션 scratchpad에 둔다.

**Context:**
- Depends on: 없음
- Produces: 사용자가 확정한 D1과 D3
- Must know: 원본은 7일 뒤 지워진다. 2027-01-03 전에 자료를 뽑는다. 운영 DB는 SELECT만 한다. 기기는 `9bd83dfb-a6c3-4f5c-a63a-3f3b9924adde`.
- Acceptance: 12-27 하루를 ①지금(30분) ②5분 ③5분+실측 점으로 그린 PNG 3장과, 분무 6건 자리를 짚었을 때 ②·③의 상자에 나오는 시각·값 표를 사용자가 보고 D1·D3을 확정한다.

- [ ] **Step 1:** 12-27 자료를 30분·5분 평균과 분무 6건의 직전 습도로 뽑아 scratchpad에 저장한다.
- [ ] **Step 2:** 실제 `EnvDayChart`에 자료를 넣어 폭 548pt(전체 콘텐츠)와 393pt(폰)로 그린다. ③은 P6 규칙으로 손질한 자료를 넣고 점을 임시로 겹쳐 그린다.
- [ ] **Step 3:** 사용자에게 보내고 답을 기다린다. 5분 선이 지나치게 들쭉날쭉하면 여기서 멈추고 다시 정한다.

### Task 2: 물방울 말풍선에 직전 습도 (서버 없이 먼저 병합)

**Files:**
- Modify: `lib/shared/domain/control_log.dart`, `lib/features/home/presentation/widgets/env_day_chart.dart` (`_markers`), `assets/l10n/ko.json`, `pubspec.yaml`, `CHANGELOG.md`
- Test: `test/features/shared/control_log_test.dart`, `test/features/shared/env_day_chart_test.dart`

**Context:**
- Depends on: D2 승인. 거절되면 `measuredHumidity`만 Task 4로 옮긴다
- Produces: `ControlLogEntry.measuredHumidity` (`double?`) — 실측일 때만 값이 있고, 30분 평균으로 채웠으면 null
- Must know: 새 문자열은 `"env_detail_marker_mist_humid": "{} {} · 직전 습도 {}%"`(시각, 기기 이름, 습도)다. 습도는 `formatCompact`로 쓴다. 지금은 원본이 남은 약 7일치만 나온다.
- Acceptance: `flutter analyze` 에러 0, `flutter test` 전체 통과.

- [ ] **Step 1: 실패하는 테스트를 쓴다**
  - 직전 원본 39.6, 30분 평균 46.5 → `measuredHumidity` 39.6. 원본이 없으면 null이고 `humidity`는 46.5.
  - `measuredHumidity: 39.6`인 분무의 `Tooltip.message`에 `39.6`이 있다. null인 분무와 환기는 지금 문구 그대로다.
- [ ] **Step 2:** 두 테스트 파일을 돌려 실패를 확인하고, 구현한 뒤 통과를 확인한다.
- [ ] **Step 3:** 버전을 한 칸 올리고 CHANGELOG를 쓴 뒤 전체 검사를 돌린다. 커밋 `feat(home): 분무 표시에 직전 습도 보여주기`, main 병합.

### Task 3: 하루치 5분 자료 읽기

**Files:**
- Modify: `lib/features/my_cage/domain/telemetry_bucket.dart`
- Modify: `lib/features/my_cage/data/supabase_module_control_repository.dart`
- Modify: `lib/features/home/presentation/env_detail_providers.dart` (`envDayBucketsProvider`만)
- Test: `test/features/my_cage/telemetry_open_tail_test.dart`, `test/features/my_cage/telemetry_day_test.dart`(신규), `test/features/home/env_today_refresh_test.dart`

**Context:**
- Depends on: 없음
- Produces:
  - `static const TelemetryBucket.fineSpan = Duration(minutes: 5)`
  - `final Duration width` — 칸 길이. 생성자와 `fromJson(json, {Duration width = span})`의 기본값은 30분
  - `static List<TelemetryBucket> aggregate(Iterable<RawEnvSample> samples, {Duration width = span})`
  - `static List<TelemetryBucket> preferFine(List<TelemetryBucket> coarse, List<TelemetryBucket> fine)` — P1 규칙, 시간 오름차순
  - `Future<List<TelemetryBucket>> telemetryDay(String deviceId, DateTime from, {required DateTime to, bool withTail = false})`
- Must know:
  - `tailFrom`은 `closed.last.width`로 끝을 구한다. 기본값이 30분이라 주간·홈의 기존 호출은 바뀌지 않는다.
  - `telemetryDay`는 두 테이블을 동시에 읽는다. 원본 꼬리는 5분으로 묶는다. 5분 칸이 하나도 없으면 30분으로 묶는다.
  - `aggregate` 주석의 "서버 `telemetry_30m`과 같은 규칙"을 "`telemetry_5m`과 같은 규칙. `telemetry_30m`은 0 이하 값을 빼지 않는다"로 고친다.
  - 5분 칸에 `isPartial`(300 미만)을 쓰지 않는다.
- Acceptance: 아래 테스트와 기존 `telemetry_open_tail_test.dart`가 통과한다.

- [ ] **Step 1: 실패하는 테스트를 쓴다**
  - `preferFine`, 30분 칸 00:00·00:30·01:00(측정 수 각 600)과 5분 칸(각 100):
    - 5분 칸이 00:40부터 01:25까지 → `[00:00(30분), 00:30(30분), 01:00 … 01:25(5분)]`. 00:30 구간은 400 < 600이라 30분 칸이다.
    - 5분 칸이 00:00~00:25와 01:00~01:25에만 → 00:30은 30분 칸.
    - 00:30 칸의 측정 수가 400이고 5분 칸 네 개의 합도 400 → 5분 칸 네 개.
    - 어느 한쪽이 비면 다른 쪽 그대로. 30분 칸이 아직 없는 최신 구간은 5분 칸.
  - `aggregate(width: fineSpan)`: 00:04:59와 00:05:00 측정은 다른 칸(00:00, 00:05)이다.
  - `tailFrom`: 마지막이 5분 칸 00:05면 00:10, 30분 칸 00:30이면 01:00.
  - `telemetryDay`(MockClient): `telemetry_5m`과 `telemetry_30m`을 한 번씩 읽는다. `withTail: true`이고 마지막 칸이 5분 칸 10:05면 원본 조회가 10:10부터다. `withTail: false`면 원본을 읽지 않는다.
  - `telemetry_5m`이 `PGRST205`로 실패하면 30분 칸을 돌려준다. 500 오류면 예외가 그대로 나온다.
  - `env_today_refresh_test.dart`: 오늘은 `telemetryDay(withTail: true)`를 틱마다, 지난 날은 `withTail: false`를 한 번만 부른다. 홈 최고·최저 테스트는 그대로 둔다.
- [ ] **Step 2:** `flutter test test/features/my_cage test/features/home/env_today_refresh_test.dart` → 새 테스트가 실패한다.
- [ ] **Step 3:** 위 시그니처대로 구현하고 `envDayBucketsProvider`가 `telemetryDay`를 부르게 한다.
- [ ] **Step 4:** 같은 명령이 통과한다.
- [ ] **Step 5:** 커밋 `feat(home): 일간 온습도를 5분 집계로 읽기`

### Task 4: 제어 기록에 서버가 저장한 직전 값 쓰기

**Files:**
- Modify: `lib/shared/domain/control_log.dart`
- Modify: `lib/features/home/presentation/env_detail_providers.dart` (`envDayControlLogProvider`만)
- Modify: `lib/features/home/presentation/env_detail_screen.dart` (`logAsync.when`)
- Test: `test/features/shared/control_log_test.dart`, `test/features/home/env_day_control_log_provider_test.dart`(신규)

**Context:**
- Depends on: Task 2(`measuredHumidity`)
- Produces:
  - `final DateTime? kCommandEnvSnapshotSince` — 서버 적용 시각(UTC). **Task 6에서 채우기 전에는 null**
  - `buildControlLog(..., DateTime? snapshotSince)` 새 선택 인자
  - `bool commandEnvSettled(Map<String, Object?> row, DateTime? snapshotSince)` — 아래 표의 첫 두 경우면 true
- Must know: 값을 고르는 순서는 아래로 고정한다.

| 조건 | 온도·습도 |
|---|---|
| `env_measured_at`이 있다 | `env_t_a`·`env_h_a`. NULL이거나 0 이하인 쪽만 `--` |
| 행에 `env_measured_at` **키가 있고** 값은 NULL, `issued_at >= snapshotSince` | 둘 다 `--` |
| 그 밖(적용 전 명령, 키 없음, `snapshotSince`가 null) | 지금 방식: 직전 60초 원본 → 30분 평균 |

- 앞의 두 경우 `_Env.average`는 null이다. 그래야 변화량도 실측끼리만 뺀다.
- `telemetryBefore`에는 `commandEnvSettled`가 false인 명령만 넘긴다.
- 오늘은 `envDayBucketsProvider`와 같은 1분 키로 다시 읽는다. 화면은 `skipLoadingOnReload: true`로 두어 목록이 깜빡이지 않게 한다. 지난 날은 다시 읽지 않는다.
- Acceptance: 아래 테스트와 기존 `control_log_test.dart`가 통과한다.

- [ ] **Step 1: 실패하는 테스트를 쓴다**
  - `env_h_a: 39.6`이 있고 원본 표본은 40.2, 30분 평균은 46.5 → 습도 39.6, `measuredHumidity` 39.6.
  - `env_measured_at` 있음, `env_t_a: 21.0`, `env_h_a: null`, 30분 평균 46.5 → 온도 21.0, 습도 null.
  - `env_measured_at` null, `issued_at`이 `snapshotSince`와 같음, 평균 있음 → 둘 다 null. 같은 행에 키가 없으면 30분 평균 46.5.
  - 같은 행이 `snapshotSince`보다 1초 앞 → 30분 평균 46.5, `measuredHumidity` null.
  - 켜짐은 적용 전 평균만, 꺼짐은 `env_*` 실측 → 변화량 null.
  - 공급자: `env_measured_at`이 있는 명령만 있으면 `telemetryBefore`에 빈 목록이 간다. 오늘은 1분 틱에 다시 읽고 지난 날은 읽지 않는다.
- [ ] **Step 2:** `flutter test test/features/shared/control_log_test.dart test/features/home/env_day_control_log_provider_test.dart` → 실패한다.
- [ ] **Step 3:** 구현한다.
- [ ] **Step 4:** 같은 명령이 통과한다.
- [ ] **Step 5:** 커밋 `feat(home): 제어 기록에 서버가 저장한 직전 온습도 쓰기`

### Task 5: 분무 직전 습도 점, 문서, 버전

**Files:**
- Modify: `lib/shared/domain/env_chart_data.dart`
- Modify: `lib/features/home/presentation/env_detail_providers.dart` (`envDayChartDataProvider`만)
- Modify: `lib/features/home/presentation/widgets/env_day_chart.dart`
- Modify: `.claude/rules/env-telemetry.md`, `docs/contracts/env-telemetry.md`, `docs/superpowers/specs/2026-09-15-figma-redesign-approved-design.md`, `CHANGELOG.md`, `pubspec.yaml`
- Test: `test/features/shared/env_chart_data_test.dart`, `test/features/shared/env_day_chart_test.dart`, `test/features/home/env_day_chart_provider_test.dart`(신규)

**Context:**
- Depends on: Task 1(D1·D3), Task 2(`measuredHumidity`), Task 3(`width`)
- Produces:
  - `EnvChartData.humidMarks` — `List<({double x, double y})>`, 기본 `const []`
  - `EnvChartData.from(..., {List<({DateTime at, double value})> humidMarks = const []})`
  - `List<({DateTime at, double value})> mistHumidityMarks(List<ControlLogEntry> log)` in `env_detail_providers.dart` — `kind == mist`, `state != off`, `measuredHumidity != null`
- Must know:
  - P6 규칙: 점의 시각이 든 칸의 `width`가 5분이면 그 칸을 `humidPoints`에서 뺀다. 30분 칸은 남긴다. 점은 `humidPoints`에도 넣고 시간순으로 정렬한다. 온도선은 손대지 않는다.
  - `snap`은 온도와 습도 점을 **모두** 보고 가장 가까운 x를 고른다. 지금은 온도 점만 봐서 분무 시각에 맞춰지지 않는다. `EnvChart`를 쓰는 다른 화면은 두 지표의 x가 같아 결과가 같다.
  - 점의 값은 습도 축 계산에 넣는다. 하루 최고·최저와 일평균은 칸 자료로 계산하므로 영향이 없다.
  - `envDayChartDataProvider`는 `ref.watch(envDayControlLogProvider).valueOrNull ?? const []`로 읽는다. `.future`를 기다리면 기록 실패가 그래프를 지운다. `ref.watch`는 모두 첫 `await` 앞에 둔다.
  - 점은 선 위, 손가락 표시 아래에 그린다. x는 물방울의 펼친 자리가 아니라 실제 시각이다. `_DayPlotPainter.shouldRepaint`에 `humidMarks` 비교를 넣는다.
- Acceptance: `flutter analyze` 에러 0, `flutter test` 전체 통과. `_scrubBox` 코드에 변경이 없다(`git diff`로 확인).

- [ ] **Step 1: 실패하는 테스트를 쓴다**
  - `from`: 5분 칸 02:10(39.8)·02:15(58.4)·02:20(70.0), 점 02:16:33(39.6) → 습도선의 값은 39.8, 39.6, 70.0. 02:16:33 자리와 02:15 자리의 `humidAt`이 모두 39.6이고, 02:16 자리를 `snap`하면 `timeAt`이 02:16:33이다.
  - `from`: 08:20(40.1)·08:25(46.6)·08:30, 점 08:28:24(39.3) → 08:25 자리의 `humidAt`이 39.3.
  - `from`: 점이 30분 칸 안에 있으면 그 칸은 남고 점이 더해진다.
  - `from`: 습도 평균 40~50, 점 38.8 → `humidAxis.min <= 38.8`이고 점의 y가 0~1이다.
  - `from`: 창 밖 시각, 0 이하, NaN인 점은 버린다.
  - `mistHumidityMarks`: 자동·수동 분무 → 2개. 환기, `relay_off`, `measuredHumidity`가 null인 분무 → 0개. 3초 분무 3건을 이은 묶음 → 1개이고 첫 명령의 값.
  - 공급자: 제어 기록이 오류여도 `envDayChartDataProvider`가 값을 주고 `humidMarks`는 비어 있다.
  - 위젯: 점이 바뀌면 다시 그린다.
- [ ] **Step 2:** `flutter test test/features/shared test/features/home/env_day_chart_provider_test.dart` → 실패한다.
- [ ] **Step 3:** 구현한다. 치수 상수는 `EnvDayChart.humidMarkRadius = 4`, `humidMarkStroke = 2`, 색은 `glass.humidAccent`와 `glass.deviceGlyph`(D1이 바뀌면 그 값).
- [ ] **Step 4:** 같은 명령이 통과한다.
- [ ] **Step 5:** 규칙 문서의 "일간 그래프와 손가락 표시 상자는 30분 평균 그대로 둔다"를 "일간 그래프는 5분 평균, 분무 자리는 직전 실측. 상자의 모양과 항목은 그대로"로 고친다. Task 4의 순서표를 규칙과 승인 설계 문서에 옮긴다.
- [ ] **Step 6:** 버전을 main보다 한 칸 올리고 CHANGELOG를 쓴다. 전체 검사를 돌리고 커밋한 뒤 브랜치를 push한다. **병합하지 않는다.**

### Task 6: 운영 적용 확인과 병합

**Files:**
- Modify: `lib/shared/domain/control_log.dart` (`kCommandEnvSnapshotSince`), `pubspec.yaml`, `CHANGELOG.md`, `docs/handoffs/README.md`

**Context:**
- Depends on: Task 1~5, **서버팀의 운영 적용과 적용 시각 회신**
- Must know: 적용 시각은 서버팀이 준 값과, 새 명령에 `env_measured_at`이 처음 들어온 시각을 대조한다. 어긋나면 늦은 쪽을 쓴다. 이른 쪽을 쓰면 트리거가 생기기 전 명령이 `--`가 된다.
- 12-27 확인은 2027-01-03 02:10 KST 전에 적용됐을 때만 할 수 있다. 늦었으면 채워진 7일 가운데 자동 분무가 있는 가장 이른 날로 바꿔 같은 방법으로 확인한다.
- Acceptance: 아래 확인이 모두 맞은 뒤 병합한다.

- [ ] **Step 1:** 운영 조회(SELECT): 12-27 02:10 KST 칸이 평균 39.8, 최저 39.3, 최고 40.3이다. 12-27 분무 6건의 `env_h_a`가 위 표와 같거나, `env_measured_at` 시각의 원본과 같다.
- [ ] **Step 2:** 새 명령의 `env_h_a`가 `env_measured_at` 시각의 원본과 같다. 적용 뒤 24시간의 명령에서 기기별 `env_measured_at` NULL 비율을 본다. 켜져 있던 기기가 대부분 NULL이면 병합을 멈추고 서버팀과 원인을 확인한다.
- [ ] **Step 3:** main을 받아 버전을 main보다 한 칸 위로 맞추고, `kCommandEnvSnapshotSince`를 채운 뒤 전체 테스트를 다시 돌린다.
- [ ] **Step 4:** 시뮬레이터에서 오늘, 12-27, 채우기 첫날, 그보다 앞 날짜를 연다. 오늘은 최신 구간이 비지 않고, 12-27은 점이 6개이고 각 점을 짚으면 직전 실측이 나온다. 채우기 첫날은 선이 끊기지 않고, 그보다 앞 날짜는 30분 선이고 점이 없다. 캡처를 남긴다.
- [ ] **Step 5:** 색인을 갱신하고 main에 병합한다. 사용자에게 `/code-review`와 실기기 확인을 요청한다.
