# 둘러보기(데모) Implementation Plan

> **구현 방식 (CAOF):** 이 계획을 task 단위로 구현한다. Critical 트랙이라 Implementer(`flutter-dev`)에게 task별로 넘기고(GATE 4), 메인이 task마다 결과를 확인한다. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 로그인 화면의 '둘러보기'를 누르면, 로그인하지 않은 사람이 앱 4탭(홈/카메라/마이크레/커뮤니티)을 데모 데이터로 만져 볼 수 있다. 서버로 가는 쓰기는 한 건도 없다.

**Architecture:** `lib/features/demo/`에 데모 전용 화면을 새로 만든다. 데모 화면은 Repository·Supabase·REST·WebRTC를 쓰지 않고, 앱 번들 안의 고정 데이터(fixture)만 그린다. 모양은 실제 앱의 provider 무관 위젯(차트·로그·그리드·독)을 그대로 가져다 맞춘다. 격리는 두 겹이다. ① 정적: 데모 파일에서 시작하는 import를 끝까지 따라가 금지 대상에 닿으면 테스트가 실패한다. ② 실행: 네트워크를 막은 채 데모의 모든 누를 수 있는 곳을 눌러도 예외가 없다.

**Tech Stack:** Flutter, go_router, flutter_riverpod(데모 내부 UI 상태만), video_player, fl_chart, easy_localization

**Spec:** 없음. 근거는 2026-12-17 사용자 답변(이 문서 "합의 내용")과 상위 세션의 지시다. Figma·Notion에는 튜토리얼·데모 기획이 없다(확인함).

## 합의 내용 (2026-12-17 사용자 답변)

| 항목 | 결정 |
|---|---|
| 방식 | 데모 전용 화면을 따로 만든다 |
| 범위 | 홈, 카메라, 마이크레, 커뮤니티 4탭 |
| 튜토리얼 | 이번엔 만들지 않는다. 데모만 |
| 조작 | 화면에서만 반영한다. 제어는 화면 속 상태만 바뀌고 "체험 중이라 실제 기기에는 전달되지 않아요" 안내를 띄운다. 글쓰기·기기 추가처럼 계정이 필요한 것은 가입 유도 모달 |
| 온습도 | 실제 사육장 기록을 복사한다. 기준: 기록이 가장 많고, 평균 온도가 적절하고, 실제로 게코를 키운 사육장 |
| 영상·사진 | 사용자가 파일을 직접 준다 |
| 커뮤니티 | 데모용 가짜 글. 서버 변경 없음(비로그인은 `community_posts`·`community-media`를 읽을 수 없다. `posts_select`·`community-media read`는 `authenticated` 전용) |
| 나가기 | 뒤로가기만. 상단 체험 띠는 두지 않는다 |
| 분석 이벤트 | 없음. Clarity는 2026-09-25부터 꺼져 있다 |

## 가정

- 확인:
  - `/home`·`/community`는 이미 `kPublicPaths`에 있다(`lib/core/router/tab_branches.dart:51`). 예전 '둘러보기'(`auth_browse`, `context.go('/home')`)는 `94fb12d0`(2026-09-16 로그인 재설계)에서 Figma에 없다는 이유로 지워졌고, ko.json 키 `auth_browse: "둘러보기"`는 남아 있다.
  - 4탭 루트 화면은 모두 Consumer라 통째로 재사용할 수 없다. provider 무관으로 재사용할 수 있는 것: `EnvDayChart`(`EnvChartData`), `WeekRangeChart`(`List<DayMinMax>`), `ControlLogList`(`List<ControlLogEntry>`), `EnvRangeBar`, `ClipGrid`, `ActivityDayChart`·`ActivityWeekChart`, `GlassDock`·`GlassTabShell`·`GlassTabHeader`. 데이터 생성은 순수 함수 `EnvChartData.from`, `weekTempRanges`·`weekHumidRanges`, `buildControlLog`.
  - 제어 타일 `_DeviceTile`(`cage_control_grid.dart:326`)은 Stateless이고 문자열·색·콜백만 받지만 private이다. 같은 파일이 `cage_control_actions.dart`를 import한다.
  - `RedesignTabHeader`는 관리 메뉴(`/devices/add`)와 계정(`/profile`)으로 가는 push가 안에 고정돼 있다(`redesign_tab_header.dart:180`, `:220`).
  - `PostCard` 안의 `_AutoplayThumb`(`post_card.dart:260`)은 Consumer이고, 화면에 보이면 `signedVideoUrl`로 Supabase를 부른다. 그래서 재사용하지 않는다.
  - 실제 히터 타일은 히터가 켜져 있거나 잠겨 있을 때만 보인다(`cage_control_grid.dart:120`). 데모 기준 기록에는 히터 동작이 없어서 히터 타일이 보이지 않는다.
  - **데모 온습도 출처:** 테스트 계정(leegawnhun)의 `사육장 5`(`devices.device_id = terra-9e3f0f4a`), `telemetry_30m`, KST 2026-10-03~10-09의 7일.
    - 기준일 10-09: 30분 칸 47/48이 유효하고, 온도는 47칸 모두 21~27℃ 안(평균 25.8℃), 습도는 46칸이 45~85% 안(평균 55.2%).
    - 저장소 사육 정보(`assets/data/care_info/crested-gecko.json`: 쿨존 21~24, 핫존 26~29, "27℃ 이상 지속 시 스트레스", 습도 60~80, "저녁 분무 80%+ → 45~50%까지 건조")와 어긋나지 않는다.
    - 10-04는 센서 값이 전부 0(센티넬)이라 빈 날로 보인다. 실제 앱과 같은 표시라 그대로 둔다.
  - 같은 기간 제어 기록은 수동 분무가 하루 1~3회다(`commands`, `source=manual`·`timer`). 10-06 새벽에는 팬·LED 켜고 끄기가 있다.
  - `ffmpeg`·`ffprobe`가 설치돼 있다(`/opt/homebrew/bin`).
- 미확인:
  - **사육장 5에서 실제로 게코를 키웠는지는 데이터로 확인할 수 없다.** 개체·카메라 연결이 없다. 하루 1~3회 수동 분무와 분무 뒤 습도가 오르는 모양이 사육 흔적과 맞을 뿐이다. 사용자 확인이 필요하다(아래 "사용자가 정할 것" 1).
  - 사용자가 줄 영상·사진 파일의 개수·길이·용량
  - Hive를 초기화하지 않고 `Pet`(HiveObject)을 만들 수 있는지. 데모는 `Pet`을 쓰지 않고 자체 모델을 쓰므로 영향이 없게 설계했다.

## 선택지와 추천

1. **실제 앱 위젯을 어디까지 공유할까**
   - (추천) 순수 시각 위젯만 공유한다.
     - `_DeviceTile`을 새 파일 `cage_device_tile.dart`의 public `CageDeviceTile`로 꺼낸다. 실제 그리드는 그것을 쓴다.
     - `RedesignTabHeader`에 선택 콜백 `onManageTap`·`onAccountTap`을 더한다. null이면 지금처럼 push한다.
     - 나머지 Consumer 위젯은 데모에 복제한다.
     - 이유: 제어 타일과 헤더는 화면 인상의 대부분이라, 복제하면 디자인이 바뀔 때마다 데모가 어긋난다. 꺼내는 일은 이름과 파일만 바꿀 뿐이라 동작 위험이 작다.
   - (대안) 전부 복제한다. 실제 파일을 건드리지 않지만, 어긋남이 생기고 그 비용이 뒤로 밀린다.
2. **로그인 화면의 '둘러보기' 자리.** 지금은 CTA가 y696~752, 가입 링크가 y752~808에 있고, 아래 안전영역까지 10pt뿐이다.
   - (추천) 가입 링크 아래에 '둘러보기'(높이 44)를 두고, CTA와 가입 링크를 함께 44 위로 올린다. CTA는 y652가 된다. `login_layout_test.dart`의 CTA 기대값을 `Rect.fromLTWH(12, 652, 369, 56)`로 바꾸고, 이유를 주석으로 남긴다.
   - (대안) 가입 링크 한 줄을 '회원가입 · 둘러보기' 두 버튼으로 나눈다. Figma 좌표는 지키지만 문구를 줄여야 한다.
3. **데모 날짜.** (추천) 기록의 값은 그대로 두고 날짜만 오늘로 옮긴다. 10-09 → 오늘, 10-03 → 6일 전. '현재 온습도'는 오늘 지금 시각에 해당하는 칸의 값이다. 옛 날짜를 그대로 보이면 사용자가 '고장 난 앱'으로 읽는다.
4. **데모 내부 UI 상태.** (추천) `features/demo/presentation/demo_state.dart`에 autoDispose `Notifier` 하나를 둔다. 제어 켜짐, 좋아요가 여기 들어간다. 데모 밖 provider는 하나도 읽지 않는다. CLAUDE.md의 "앱 상태는 Riverpod"를 지키면서 격리 테스트로 잠근다.

## 실패 시나리오

- 재사용 위젯이 나중에 provider나 Repository를 import하게 바뀐다 → 데모가 Supabase를 부를 수 있다. 대응: Task 1 정적 격리 테스트가 import를 끝까지 따라가 CI에서 실패시킨다.
- 데모에서 실제 라우트(`/devices/add`, `/profile`, `/crecam/...`)로 넘어간다 → 비로그인이라 `/login`으로 튕기거나, 공개 경로(`/home`)의 실제 화면이 빈 상태로 뜬다. 대응:
  - 데모 화면의 모든 이동은 `/demo/...` 안에서만 한다.
  - Task 4의 '모두 누르기' 테스트가 `GoRouter` 위치가 `/demo`를 벗어나지 않는지 확인한다.
- 번들 영상 때문에 앱 용량이 커진다. 대응: 영상 하나 720p H.264·무음·10초 이하·1.5MB 이하, 데모 자산 합계 8MB 이하. Task 2에서 `du`로 확인한다.
- 사용자가 준 파일에 개인정보(얼굴, 집 안, 다른 사람)가 찍혀 있다. 대응: 넣기 전에 프레임을 뽑아 사용자에게 보여 주고 확인받는다(Task 2 Step).
- 기준 기록에 0값(센티넬)이 섞인다 → 그래프에 0℃가 찍힌다. 대응: 실제 앱과 같이 `v > 0`만 쓴다. Task 2 테스트로 잠근다.
- 데모 영상이 재생되는 동안 화면 꺼짐 방지가 걸린 채로 남는다. 대응: 영상은 `KeepScreenOnWhilePlaying`으로만 감싼다(CLAUDE.md UI 규칙).

## 유저 체험 시뮬레이션

1. 앱을 처음 깔고 로그인 화면을 본다. 로그인 버튼 아래 '계정이 없으신가요? 회원가입', 그 아래 '둘러보기'가 있다.
2. '둘러보기'를 누르면 데모 홈이 뜬다. 아래 독은 실제 앱과 같은 4탭이다. 위에는 '사육 환경' 이름 하나가 보인다.
3. 홈 위쪽에는 반복 재생되는 라이브 영상(LIVE 표시)이 있다. 그 아래 현재 온습도가 보인다. 예를 들어 오후 3시면 기록의 15:00 칸 값이 보인다. 제어 타일은 분무·팬·LED 등이다.
4. '팬'을 누르면 타일이 켜짐으로 바뀌고 아래에 "체험 중이라 실제 기기에는 전달되지 않아요"가 잠깐 뜬다. 다시 누르면 꺼진다. 분무는 누르면 몇 초 동안 '분무 중'이었다가 돌아온다.
5. 온습도 카드를 누르면 데모 환경 상세가 열린다. 오늘 24시간 그래프, 일주일 최고·최저 막대, 제어 기록(분무 시각)이 보인다. 뒤로가기로 홈에 돌아온다.
6. 카메라 탭에는 라이브 영상과 받아 둔 클립 목록이 있다. 클립을 누르면 전체 화면으로 재생된다.
7. 마이크레 탭에는 예시 개체의 사진·이름·종이 보인다. 활동 그래프는 "사용자가 정할 것" 3의 결정에 따른다.
8. 커뮤니티 탭에는 예시 글 4개가 있다. 하트를 누르면 숫자가 +1 된다. 글쓰기(+)를 누르면 "가입하고 내 사육장 이야기를 나눠 보세요" 모달이 뜨고, [회원가입]을 누르면 가입 화면으로 간다.
9. 어느 탭에서든 뒤로가기(안드로이드 버튼, iOS 가장자리 스와이프)를 누르면 로그인 화면으로 돌아간다. 데모에서 바꾼 상태는 사라진다.

## 근본 원인·전후 동작

없음(새 기능).

## 검증 방법

- `flutter analyze` 에러 0
- `flutter test test/features/demo/` 전부 통과. 정적 격리, fixture, 모두 누르기 테스트가 여기 들어간다.
- `flutter test test/features/auth/login_layout_test.dart test/design/text_scale_overflow_test.dart test/regression/redesign_baseline_guard_test.dart`
- `flutter test` 전체(병합 전 1회)
- 시뮬레이터(iPhone 13 mini)에서 직접 확인: 로그인 → 둘러보기 → 4탭 → 제어 누르기 → 상세 → 뒤로 → 로그인. 화면은 캡처해 사용자에게 보인다.
- 사용자만 확인 가능: 안드로이드 실기기 뒤로가기, 실제 스토어 빌드 용량 증가 체감

## 사용자가 정할 것

1. **사육장 5(terra-9e3f0f4a, 9/24~10/12 기록)에서 실제로 게코를 키웠는지.** 아니라면 키웠던 사육장을 알려 주세요. 추천: 확인되면 이 기록으로 진행한다.
2. **로그인 화면 배치:** 추천은 선택지 2의 (추천). CTA를 44pt 올리는 Figma 이탈이다.
3. **마이크레 활동 그래프의 데이터:** 활동은 실제 클립의 움직임 기록이 필요하다.
   - 추천: 사용자가 준 클립의 원래 카메라에서 하루치 활동을 읽기만 해서 복사한다. 클립을 줄 때 어느 계정·카메라인지 알려 주세요.
   - 대안: 활동 그래프 없이 개체 프로필만 보인다.
4. **데모 개체의 이름·종:** 사진과 함께 알려 주세요. 없으면 '크레'·크레스티드 게코로 한다.
5. **커뮤니티 예시 글 문구:** 부록 A 초안을 확인해 주세요.
6. **영상·사진 파일:** 라이브용 루프 1개(10초 안팎), 클립 3~5개, 개체 사진 1장, 커뮤니티 글 사진 2~4장. 받으면 Task 2에서 압축한 뒤 프레임 캡처로 확인받는다.

## Global Constraints

- 데모 화면 코드(`lib/features/demo/**`)는 다음을 import(직접·간접)하지 않는다:
  - `package:supabase_flutter`, `package:flutter_webrtc`, `package:http`
  - `lib/core/network/**`, `lib/core/supabase/**`
  - 모든 feature의 `data/**`, 모든 `*_providers.dart`, `*_controller.dart`
  - `home/presentation/cage_control_actions.dart`
- 데모는 히터 켜기 진입점을 만들지 않는다(CLAUDE.md "히터 켜기 진입점은 사용자 지시가 있을 때까지 만들지 않는다"). 히터 타일은 실제 앱 규칙대로 기준 기록에서 꺼짐 → 숨김이다.
- 온습도·제어 기록 수치는 기준 기록 그대로 쓴다. 날짜만 옮긴다. 값을 만들거나 다듬지 않는다.
- 하드코딩 색 금지(`context.glass`·`Theme`), 하드코딩 문자열 금지(`assets/l10n/ko.json`), `CircularProgressIndicator` 금지(shimmer), 고정 `TextScaler.linear` 금지
- 새 영상 플레이어는 `KeepScreenOnWhilePlaying`으로 감싼다.
- 버전 `0.193.1+577` → `0.194.0+578`(feat), `CHANGELOG.md`에 한글 패치노트. 병합 직전 main이 앞서 있으면 main보다 한 칸 위로 다시 올린다.
- 건드리지 않는 것:
  - 실제 4탭 화면의 동작
  - `cage_control_actions.dart`
  - `lib/features/dev/design_lab/`(옛 디자인 테스트)와 `/design-test` 라우트
  - 운영 DB(읽기 전용 조회 외 변경 없음)
  - 커뮤니티 RLS

## Review Focus

1. **데모 중 앱이 백그라운드로 갔다 돌아오는 경우**(resume). 기대: 데모에 그대로 있고 서버 호출이 없다. 회전·resume이 autoDispose를 버리는 함정이 있다(메모리 `project_rotation_resume_autodispose`). → Task 4 모두 누르기 테스트에 `AppLifecycleState.paused→resumed` 전환을 넣는다.
2. **글자 크기 2.0배.** 기대: 데모 홈·커뮤니티 카드가 넘치지 않는다. → Task 9에서 `text_scale_overflow_test.dart`에 데모 홈·커뮤니티를 추가한다.
3. **분무를 연타하는 경우.** 기대: 첫 분무가 끝나기 전 두 번째는 무시하고, 안내는 한 번만 뜬다. → Task 5 테스트 `demo_mist_ignores_repeat_while_running`
4. **자정 무렵 진입.** 기대: '현재 온습도'가 기준일 23:30 칸 값이고, 날짜를 옮긴 뒤에도 그래프의 오늘이 비지 않는다. → Task 2 테스트 `rebase_at_23_59_uses_last_bucket`
5. **이미 로그인한 사용자가 딥링크로 `/demo`에 들어오는 경우.** 기대: 데모가 그대로 열린다(공개 경로). 실제 계정 데이터는 섞이지 않는다. → Task 4 라우터 테스트 `authenticated_user_can_open_demo`

---

### Task 1: 데모 격리 가드 테스트 + 폴더 뼈대

**Files:**
- Create: `lib/features/demo/demo.dart`(빈 라이브러리 진입점: `DemoShell` export 자리)
- Test: `test/features/demo/demo_isolation_test.dart`

**Context:**
- Depends on: 없음
- Produces: `test/features/demo/demo_isolation_test.dart`. 이후 모든 task가 이 테스트를 통과해야 한다.
- Must know:
  - import 추적은 정적 문자열 분석이다. 상대경로와 `package:vivanaut/` 둘 다 해석한다. `export`도 따라간다.
  - 출발점은 `lib/features/demo/` 아래 모든 `.dart`다.
- Acceptance: `flutter test test/features/demo/demo_isolation_test.dart` 통과. 시험 삼아 데모 파일에 `import '../../core/supabase/supabase_provider.dart';`를 넣으면 실패해야 한다(확인 후 되돌린다).

- [ ] **Step 1: 테스트 작성**
  - `demo code never reaches forbidden imports`: `lib/features/demo/**`에서 시작해 도달 가능한 모든 파일을 모은다. 다음 중 하나에 닿으면 실패하고, 메시지에 경로 사슬(데모 파일 → … → 금지 파일)을 보인다.
    - 패키지: `package:supabase_flutter`, `package:flutter_webrtc`, `package:http/`
    - 경로: `lib/core/network/`, `lib/core/supabase/`, `/data/`, `_providers.dart`, `_controller.dart`, `cage_control_actions.dart`
  - `demo code has no Supabase or REST call text`: 도달 가능한 파일 본문에 `Supabase.instance`, `.from('commands')`, `TerraRestClient`가 없다.
- [ ] **Step 2: 실행.** 데모 파일이 1개라 통과. 금지 import를 넣어 실패를 확인하고 되돌린다.
- [ ] **Step 3: 커밋** `test(demo): 데모 격리 가드 — 금지 import 끝까지 추적`

### Task 2: 데모 자산과 fixture

**Files:**
- Create: `tools/demo/export_demo_cage.sql`(읽기 전용 SELECT. 출처 장치·기간을 주석에)
- Create: `assets/demo/cage_terra-9e3f0f4a_2026-10-03_09.json`
- Create: `assets/demo/videos/*.mp4`, `assets/demo/images/*.jpg`(사용자 제공 파일을 압축한 것)
- Create: `lib/features/demo/domain/demo_fixture.dart`
- Modify: `pubspec.yaml`(assets: `assets/demo/`, `assets/demo/videos/`, `assets/demo/images/`)
- Test: `test/features/demo/demo_fixture_test.dart`

**Context:**
- Depends on: Task 1. 사용자 결정 1·6. 파일을 받기 전에는 영상·사진 Step을 건너뛰고 fixture만 진행한다.
- Produces:
  - `class DemoCageFixture { List<DemoBucket> buckets; List<DemoCommand> commands; DateTime baseDay; }` — `baseDay` = 2026-10-09 KST 자정
  - `DemoCageFixture.parse(String json)`
  - `DemoCageFixture rebasedTo(DateTime now)` — 모든 시각에 `(now의 로컬 자정 − baseDay)`를 더한다. 값은 바꾸지 않는다.
  - `DemoBucket currentBucket(DateTime now)` — 오늘 now를 넘지 않는 마지막 유효 칸
  - `EnvChartData chartFor(DateTime day)`, `List<DayMinMax> weekTemps()`·`weekHumids()`, `List<ControlLogEntry> log()` — 기존 순수 함수(`EnvChartData.from`, `weekTempRanges`, `buildControlLog`)를 그대로 부른다.
  - `abstract final class DemoMedia { static const liveLoop; static const clips: List<({String video, String thumb, Duration at})>; static const petPhoto; static const postPhotos: List<String>; }` — 자산 경로 상수. 파일을 받기 전에는 `mock_live.mp4` 하나만 넣어 둔다.
- Must know:
  - JSON 칸: `bucket`(ISO UTC), `t_a_avg/min/max`, `h_a_avg/min/max`. 0 이하는 센서 오프라인 센티넬이라 null로 읽는다(메모리 `project_telemetry_chart`).
  - commands 칸: `issued_at`, `action`, `payload`, `result`. `result=ok`만 기록으로 쓴다. 실제 앱의 `buildControlLog` 입력 형식에 맞춘다.
  - `lcd_bitmap`은 넣지 않는다.
  - 영상 압축: `ffmpeg -i in -an -vf scale=-2:720 -c:v libx264 -crf 28 -t 10 -movflags +faststart out.mp4`, 썸네일 `-ss 1 -frames:v 1`.
- Acceptance:
  - `flutter test test/features/demo/demo_fixture_test.dart` 통과
  - `du -sh assets/demo` ≤ 8M
  - 영상별 `ffprobe` 길이 ≤ 10.5s

- [ ] **Step 1: SQL을 쓰고 읽기 전용으로 실행해 JSON 저장.** 7일 칸 수 = 336(10-04 포함), 기준일 유효 칸 = 47
- [ ] **Step 2: 테스트 작성**
  - `parse keeps values`: 10-09 KST 15:00 칸의 `t_a_avg`가 SQL 결과와 같다. 구현 전 SQL로 확인한 값을 상수로 넣는다.
  - `zero sentinel becomes null`: 10-04 칸이 모두 null이고, `weekTemps()`의 10-04 항목이 비어 있다.
  - `rebase moves date only`: `now = 2026-12-17 15:10` → `currentBucket.time == 2026-12-17 15:00`이고, 값이 10-09 15:00 칸과 같다.
  - `rebase_at_23_59_uses_last_bucket`: `now = 23:59` → 23:30 칸
  - `log has only ok commands`: 10-03 12:09:12의 `expired` 분무가 빠지고, 10-08 분무 2건(08:36, 20:15)이 어제 기록으로 남는다.
- [ ] **Step 3: 실패 확인 → `demo_fixture.dart` 구현 → 통과**
- [ ] **Step 4: 사용자 파일 압축.** 프레임 캡처를 사용자에게 보여 개인정보가 없는지 확인받는다. 그 뒤 `assets/demo/`에 넣는다.
- [ ] **Step 5: 커밋** `feat(demo): 데모 사육장 fixture — 사육장 5 기록 7일, 날짜만 오늘로`

### Task 3: 실제 앱 시각 위젯 공유(동작 변경 없음)

**Files:**
- Create: `lib/features/home/presentation/widgets/cage_device_tile.dart` — `_DeviceTile`을 옮기고 `CageDeviceTile`로 이름을 바꾼다. 생성자는 지금 그대로.
- Modify: `lib/features/home/presentation/widgets/cage_control_grid.dart:326` — 클래스를 지우고 새 파일을 import
- Modify: `lib/shared/widgets/redesign_tab_header.dart` — `final VoidCallback? onManageTap; final VoidCallback? onAccountTap;`를 더한다. null이면 지금의 push(`:180`, `:220`), 아니면 콜백
- Test: 기존 `test/features/home/**`, `test/shared/**` 그대로. 새 테스트 `test/shared/redesign_tab_header_callbacks_test.dart`

**Context:**
- Depends on: Task 1
- Produces: `CageDeviceTile`(public), `RedesignTabHeader(onManageTap:, onAccountTap:)`
- Must know:
  - `cage_device_tile.dart`는 `cage_control_actions.dart`·provider를 import하지 않아야 한다. Task 1 가드가 데모에서 이 파일을 쓸 때 확인한다.
  - 실제 화면의 동작·모양은 바뀌지 않는다.
- Acceptance: 새 테스트 통과, `flutter test test/features/home test/regression` 통과, analyze 0

- [ ] **Step 1: 테스트** `header uses callbacks when given`(콜백을 주면 push 없이 콜백만 불린다), `header pushes when callbacks null`(기존 동작)
- [ ] **Step 2: 실패 확인 → 구현 → 통과**
- [ ] **Step 3: 커밋** `refactor: 제어 타일을 CageDeviceTile로 분리, 탭 헤더에 선택 콜백`

### Task 4: 데모 셸·라우트·로그인 진입점·안내

**Files:**
- Create: `lib/features/demo/presentation/demo_shell.dart` — `DemoShell`(StatefulWidget, `IndexedStack` 4탭 + `GlassDock`)
- Create: `lib/features/demo/presentation/demo_state.dart` — `demoStateProvider`(autoDispose `Notifier<DemoState>`)
- Create: `lib/features/demo/presentation/demo_notice.dart`
  - `showDemoNotice(BuildContext)`: 스낵바, 키 `demo_notice_not_sent`
  - `showDemoSignupModal(BuildContext)`: `showVivaModal`, 키 `demo_signup_title`·`demo_signup_body`·`demo_signup_cta`. [회원가입]은 `context.go('/signup')`
- Modify: `lib/core/router/tab_branches.dart` — `kPublicPaths`에 `'/demo'`
- Modify: `lib/core/router/app_router.dart` — 최상위 `GoRoute(path: '/demo', builder: DemoShell)`. 하위 `env`, `clip/:index`는 Task 5·6이 더한다.
- Modify: `lib/features/auth/presentation/login_screen.dart` — 가입 링크 아래 `TextButton(key: ValueKey('login-browse'), onPressed: () => context.push('/demo'))`, 문구 `auth_browse`. 키보드가 열리면 숨긴다. CTA 배치는 사용자 결정 2를 따른다.
- Modify: `test/features/auth/login_layout_test.dart`(CTA 기대값), `assets/l10n/ko.json`
- Test: `test/features/demo/demo_shell_test.dart`, `test/core/router/demo_route_test.dart`

**Context:**
- Depends on: Task 1, 3
- Consumes: `CageDeviceTile`, `RedesignTabHeader(onManageTap:, onAccountTap:)`
- Produces:
  - `DemoShell`, `demoStateProvider`, `showDemoNotice`, `showDemoSignupModal`
  - 탭 화면 자리 4개(`DemoHomeTab`, `DemoCameraTab`, `DemoPetsTab`, `DemoCommunityTab`). 이 task에서는 빈 `GlassTabShell`이다.
- Must know:
  - 데모 탭 헤더의 관리·계정 버튼은 `showDemoSignupModal`로 연결한다.
  - 독 탭 이동은 셸 안의 index만 바꾼다(라우트 변경 없음).
  - 뒤로가기는 `/demo` 라우트를 pop한다. `PopScope`는 쓰지 않는다.
- Acceptance: 아래 테스트 통과, `login_layout_test` 통과, Task 1 가드 통과

- [ ] **Step 1: 테스트**
  - `login shows browse below signup and pushes /demo`: 로그인 화면에서 `login-browse`를 누르면 위치가 `/demo`다.
  - `unauthenticated user can open demo`: `resolveAppRedirect('/demo', authenticated: false, updateRequired: false) == null`
  - `authenticated_user_can_open_demo`: 같은 조건에서 `authenticated: true`도 null
  - `tap everything stays in demo`
    - 준비: `HttpOverrides.global`에 모든 요청이 throw하는 클라이언트를 넣는다. Supabase는 초기화하지 않는다(접근하면 throw).
    - 동작: 4탭마다 화면의 `InkWell`·`GestureDetector`·`ButtonStyleButton`을 모두 한 번씩 누르고 `pumpAndSettle`. 모달이 열리면 닫는다.
    - 기대: 예외 0, 라우터 위치가 늘 `/demo`로 시작한다(가입 모달의 [회원가입]은 누르지 않는다).
    - 중간에 `AppLifecycleState.paused→resumed`를 한 번 보낸다.
  - `back from demo returns to login`
- [ ] **Step 2: 실패 확인 → 구현 → 통과**
- [ ] **Step 3: 커밋** `feat(demo): 둘러보기 진입점·데모 셸·안내 모달`

### Task 5: 데모 홈 + 환경 상세

**Files:**
- Create:
  - `lib/features/demo/presentation/demo_home_tab.dart`
  - `lib/features/demo/presentation/demo_env_detail_screen.dart`
  - `lib/features/demo/presentation/widgets/demo_live_loop.dart` — `VideoPlayerController.asset`, 무음·반복, LIVE 배지, `KeepScreenOnWhilePlaying`
  - `lib/features/demo/presentation/widgets/demo_env_summary_card.dart` — `EnvSummaryCard` 모양 복제
  - `lib/features/demo/presentation/widgets/demo_control_grid.dart` — `CageDeviceTile`로 분무·팬·LED·환기 등, 실제 그리드의 타일 순서와 라벨
- Modify: `app_router.dart`의 `/demo` 아래 `env`
- Test: `test/features/demo/demo_home_test.dart`

**Context:**
- Depends on: Task 2, 4
- Consumes: `DemoCageFixture.rebasedTo(now)`, `.currentBucket`, `.chartFor`, `.weekTemps`·`.weekHumids`, `.log`, `demoStateProvider`, `showDemoNotice`
- Must know:
  - 제어 타일의 초기 상태는 기준 기록의 그 시각 상태다(10-09에 제어 명령이 없어서 모두 꺼짐).
  - 분무는 `payload.duration_ms` 대신 데모 상수 `kDemoMistDuration = Duration(seconds: 3)` 동안 '분무 중'이다.
  - 히터 타일은 없다(Global Constraints).
  - 위젯 테스트에는 video_player 플랫폼이 없어 `initialize()`가 실패한다. `DemoLiveLoop`은 실패하면 컨트롤러를 dispose하고 정지 썸네일(`DemoMedia.clips.first.thumb` 또는 `GlassPalette` 배경)로 그린다. 모두 누르기 테스트는 이 폴백 위에서 돈다.
  - 예약 줄은 지금 기기 기록에 예약이 없어서 실제 앱의 '예약 없음' 모양으로 둔다. 누르면 `showDemoSignupModal`.
- Acceptance:
  - 테스트 통과
  - 시뮬레이터에서 홈 캡처가 실제 홈과 같은 구성이다(헤더·라이브·온습도·제어·예약 순).

- [ ] **Step 1: 테스트**
  - `home shows current bucket values`: `now` 고정, 표시 온도가 fixture 값과 같다.
  - `fan tap toggles locally and shows notice once`
  - `demo_mist_ignores_repeat_while_running`
  - `env card opens demo env detail with log`: `/demo/env`에 분무 시각이 보인다.
- [ ] **Step 2: 실패 확인 → 구현 → 통과 → Task 1·4 테스트 재실행**
- [ ] **Step 3: 커밋** `feat(demo): 데모 홈·환경 상세`

### Task 6: 데모 카메라

**Files:**
- Create:
  - `lib/features/demo/presentation/demo_camera_tab.dart` — 라이브 루프, 하이라이트·북마크 입구 카드(누르면 `showDemoSignupModal`), `ClipGrid`로 번들 클립
  - `lib/features/demo/presentation/demo_clip_player_screen.dart` — `/demo/clip/:index`, 전체 화면, 시크바 썸은 조작 중에만(메모리 `feedback_seekbar_thumb_on_interaction_only`)
- Test: `test/features/demo/demo_camera_test.dart`

**Context:**
- Depends on: Task 2, 4
- Consumes: `DemoMedia.clips`(Task 2의 `demo_fixture.dart`에 `List<({String video, String thumb, Duration at})>`로 둔다)
- Must know: 컨트롤러 `initialize()`가 실패하면 catch에서 dispose한다(메모리 `project_video_player_controller_leak`).
- Acceptance: 테스트 통과, 시뮬레이터에서 클립을 재생하고 뒤로가면 목록으로 돌아온다.

- [ ] **Step 1: 테스트** `camera tab lists bundled clips`(개수 = 번들 수), `clip tap opens /demo/clip/0`, `highlight card opens signup modal`
- [ ] **Step 2: 실패 확인 → 구현 → 통과**
- [ ] **Step 3: 커밋** `feat(demo): 데모 카메라 탭·클립 재생`

### Task 7: 데모 마이크레

**Files:**
- Create: `lib/features/demo/presentation/demo_pets_tab.dart` — 개체 헤더는 `ActivityPetHeader`가 asset을 지원하지 않아 데모용으로 복제한다. 활동 그래프는 사용자 결정 3에 따른다(`ActivityDayChart`·`ActivityWeekChart` 재사용 또는 생략).
- Test: `test/features/demo/demo_pets_test.dart`

**Context:**
- Depends on: Task 2, 4. 사용자 결정 3·4
- Must know: 활동 데이터를 복사한다면 Task 2와 같은 방식이다. `tools/demo/export_demo_activity.sql`로 읽기만 하고, 출처 카메라·날짜를 주석에 남긴다.
- Acceptance: 테스트 통과(이름·종 표시, 편집 버튼 → 가입 모달)

- [ ] **Step 1~3:** 테스트 → 구현 → 커밋 `feat(demo): 데모 마이크레`

### Task 8: 데모 커뮤니티

**Files:**
- Create:
  - `lib/features/demo/presentation/demo_community_tab.dart`
  - `lib/features/demo/presentation/widgets/demo_post_card.dart` — `PostCard` 모양 복제, 썸네일은 정지 이미지
  - `lib/features/demo/domain/demo_posts.dart` — 부록 A 문구를 ko.json 키로
- Test: `test/features/demo/demo_community_test.dart`

**Context:**
- Depends on: Task 2, 4
- Must know:
  - 작성자는 가상 닉네임이다. 실제 사용자 이름·사진을 쓰지 않는다.
  - 좋아요는 `demoStateProvider`. 댓글·신고·차단·글쓰기는 `showDemoSignupModal`
- Acceptance: 테스트 통과, Task 1 가드 통과(`community_providers.dart` 미도달)

- [ ] **Step 1: 테스트** `shows four demo posts`, `like toggles count locally`, `compose opens signup modal`
- [ ] **Step 2~3:** 구현 → 커밋 `feat(demo): 데모 커뮤니티`

### Task 9: 마무리 — 글자 크기·버전·패치노트·병합

**Files:**
- Modify: `test/design/text_scale_overflow_test.dart`(데모 홈·커뮤니티 추가), `pubspec.yaml`(`0.194.0+578`), `CHANGELOG.md`

**Context:**
- Depends on: Task 1~8
- Acceptance: `flutter analyze` 0, `flutter test` 전체 통과, 시뮬레이터 흐름 캡처를 사용자에게 보인다.

- [ ] **Step 1:** 글자 크기 테스트 추가·통과
- [ ] **Step 2:** 버전·패치노트. 분류는 '추가'. 문안: "로그인 화면에 '둘러보기'를 추가했습니다. 로그인하지 않아도 홈·카메라·마이크레·커뮤니티를 예시 데이터로 둘러볼 수 있습니다. 둘러보기에서 누른 제어는 실제 기기에 전달되지 않습니다."
- [ ] **Step 3:** 전체 테스트 → 커밋 → `tools/worktree.sh finish feat/demo-browse`

---

## 부록 A. 커뮤니티 예시 글 초안 (사용자 확인 필요)

| 작성자(가상) | 본문 | 사진 |
|---|---|---|
| 크레맘 | 분무하고 나니까 바로 물방울 핥으러 나왔어요 | 사용자 제공 1 |
| 게코일기 | 밤 10시쯤부터 활발해지는 게 영상으로 보이니 신기하네요 | 사용자 제공 2 |
| 초보집사 | 습도가 저녁에 올랐다가 아침에 내려가는 게 정상인가요? | 없음 |
| 레오와크레 | 새 사육장 세팅 끝! 온도 26도 근처로 맞춰 뒀어요 | 사용자 제공 3 |

- 사육 수치를 말하는 글(3·4번)은 저장소 사육 정보 범위 안의 표현만 쓴다.
- 좋아요·댓글 수는 데모 상수이고, 실제 숫자로 보이게 꾸미지 않는다. 작은 수(2~12)로 한다.
