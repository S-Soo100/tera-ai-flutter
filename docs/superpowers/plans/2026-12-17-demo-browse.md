# 둘러보기(데모) Implementation Plan

> **구현 방식 (CAOF):** 이 계획을 task 단위로 구현한다. Critical 트랙이라 Implementer(`flutter-dev`)에게 task별로 넘기고(GATE 4), 메인이 task마다 결과를 확인한다. Supabase 조회(Task 2 Step 1)는 MCP가 있는 메인이 한다. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 로그인 화면의 '둘러보기'를 누르면, 로그인하지 않은 사람이 앱 4탭(홈/카메라/마이크레/커뮤니티)을 데모 데이터로 만져 볼 수 있다. 서버로 가는 쓰기는 한 건도 없다.

**Architecture:**
- `lib/features/demo/`에 데모 전용 화면을 새로 만든다. 데모 화면은 Repository·Supabase·REST·WebRTC를 쓰지 않고, 앱 번들 안의 고정 데이터(fixture)만 그린다.
- 모양은 실제 앱의 provider 무관 위젯(차트·로그·그리드·독·제어 타일)을 그대로 가져다 맞춘다.
- 격리는 두 겹이다.
  - ① 정적: 데모 파일에서 시작한 import를 끝까지 따라가며, 허용 목록 밖의 패키지나 금지 경로에 닿으면 테스트가 실패한다.
  - ② 실행: HTTP 시도를 기록하는 상태에서 데모의 보이는 누를 곳을 모두 누르고, 시도 횟수가 0인지 확인한다.

**Tech Stack:** Flutter, go_router, flutter_riverpod(데모 내부 UI 상태만), video_player, fl_chart, easy_localization

**Spec:** 없음. 근거는 2026-12-17 사용자 답변("합의 내용")과 상위 세션의 지시다. Figma·Notion에는 튜토리얼·데모 기획이 없다(확인함). 독립 검수 결과는 `2026-12-17-demo-browse-review-final.md`에 있고, 이 판에 반영했다.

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
  - **공개 경로와 옛 둘러보기**
    - `/home`·`/community`는 이미 `kPublicPaths`에 있다(`lib/core/router/tab_branches.dart:51`).
    - 예전 '둘러보기'(`auth_browse`, `context.go('/home')`)는 `94fb12d0`(2026-09-16)에서 Figma에 없다는 이유로 지워졌다. ko.json 키 `auth_browse: "둘러보기"`는 남아 있다.
  - **재사용할 수 있는 위젯과 함수**
    - 4탭 루트 화면은 모두 Consumer라 통째로 재사용할 수 없다.
    - provider 무관 위젯(import를 끝까지 따라가도 금지 대상에 닿지 않음. 검수자가 추적 스크립트로 확인): `EnvDayChart`, `WeekRangeChart`, `ControlLogList`, `EnvRangeBar`, `ClipGrid`, `ActivityDayChart`·`ActivityWeekChart`, `GlassDock`·`GlassTabShell`·`GlassTabHeader`, `RedesignTabHeader`, `KeepScreenOnWhilePlaying`, `showVivaModal`
    - 순수 함수: `EnvChartData.from`, `weekTempRanges(List<TelemetryBucket>, WeekRange)`, `buildControlLog({commandRows: List<Map>, buckets: List<TelemetryBucket>, visibleFrom, visibleTo})`
  - **제어 그리드**
    - 실제 타일 순서는 환기팬 → 분무 → 온열매트(fan2, `device_cool_fan`) → LED → (히터 켜짐·잠김일 때만) 히터다(`cage_control_grid.dart:155-245`).
    - 온열매트는 허브가 아니면 '비활성'이고, 누르면 `showFeatureUnavailableToast`가 뜬다(`:196-216`).
    - 실제 타일을 누르면 제어 시트가 열린다(`:149 openDeviceControlSheet`).
  - `_DeviceTile`(`cage_control_grid.dart:326`)은 Stateless지만 private이고, 본문이 `CageControlGrid.loadingKey`(`:73`, `:452`)를 참조한다. `test/features/home/control_pending_test.dart:75`가 그 키를 쓴다.
  - **`buildControlLog` 입력 조건:** `status == 'acked' && result == 'ok'`인 행만 쓴다(`control_log.dart:163`). `source == 'timer'`는 이어짐, `'auto'`는 자동으로 구분한다(`:181-182`).
  - **텔레메트리 칸:** 일 평균은 유효 개수(`t_a_count`·`h_a_count`) 가중 평균이다. 개수가 null이면 '--'로 보인다(`env_detail_providers.dart:206-216`). `sample_count`는 필수다(`telemetry_bucket.dart:45-58`).
  - **오늘 자르기:** 실제 앱은 오늘을 `now`에서 자른다(`env_detail_providers.dart:55-57`). 주는 월요일 시작 달력 주다(`week_range.dart:14`).
  - **주의할 위젯 동작**
    - `RedesignTabHeader` 관리 버튼은 4항목 `PopupMenuButton`(`redesign_tab_header.dart:29-34, 162-180`)이고, 계정 버튼은 `/profile` push(`:220`)다.
    - `PostCard`의 `_AutoplayThumb`(`post_card.dart:260`)은 Consumer이고 Supabase `signedVideoUrl`을 부른다.
    - 가입 화면의 '이미 계정이 있으신가요?'는 `context.pop()`이다(`signup_screen.dart:255`).
    - `KeepScreenOnWhilePlaying`은 `screenWakeLockProvider`(`shared/providers/screen_wake_lock_provider.dart`)를 읽고, `TickerMode`로 보이는지 판단한다(`keep_screen_on.dart:37-40`).
    - Flutter `IndexedStack`은 숨긴 자식을 `Visibility(maintainAnimation: true)`로 둔다. 그래서 숨긴 탭의 티커·영상이 계속 돈다.
  - **버전과 훅:** pre-push 훅은 lib 변경이 있는데 `version:`이 오르지 않은 push를 막는다(`tools/git-hooks/pre-push:64-70`). 원격에 `origin/feat/demo-browse`가 이미 있다.
  - **데모 온습도 출처**
    - 테스트 계정(leegawnhun)의 `사육장 5`, `telemetry_30m`, KST 2026-10-03~10-09의 7일
    - 기준일 10-09
      - 30분 칸 47/48이 유효하다. 빈 칸은 07:30 하나(평균값 null, sample_count 593)다.
      - 온도는 47칸 모두 21~27℃ 안이다(평균 25.8℃).
      - 습도는 46칸이 45~85% 안이다(평균 55.2%).
    - 저장소 사육 정보(`assets/data/care_info/crested-gecko.json`: 쿨존 21~24, 핫존 26~29, "27℃ 이상 지속 시 스트레스", 습도 60~80, 분무 80%+ → 45~50% 건조)와 어긋나지 않는다.
    - 10-04는 센서 값이 전부 0(센티넬)이다.
  - **기준 사육장 기기 정보:** `capabilities = {board: mosfet, led_dimmable: true}`, 짝 카메라 0개 → 허브가 아니다. 데모 온열매트는 '비활성'이다.
  - **초기 제어 상태의 근거:** `telemetry_30m`에는 액추에이터 상태 칸이 없다. 10-09 전에 마지막으로 성공한 팬·LED 명령이 10-06 00:01 `led_off`·`fan_off`(acked/ok)이고, 10-09에는 명령이 없다. 그래서 환기팬·LED·분무는 모두 꺼짐으로 둔다(명령 이력에서 추론한 값).
  - **제어 기록:** 같은 기간에 수동 분무가 하루 1~3회 있다. 10-08은 08:36(수동 9초 + 이어짐 4초)과 20:15다. 10-09에는 명령이 없다. 10-03 12:09:12 분무는 `status=acked, result=expired`다.
  - `ffmpeg`·`ffprobe`가 있다(`/opt/homebrew/bin`). 기존 `assets/videos/mock_live.mp4`(364KB)도 있다.
- 미확인:
  - **사육장 5에서 실제로 게코를 키웠는지는 데이터로 확인할 수 없다.** 개체·카메라 연결이 없고, 하루 1~3회 수동 분무와 분무 뒤 습도 상승이 사육 흔적과 맞을 뿐이다. → 사용자 결정 1
  - 위젯 테스트에서 `VideoPlayerController.asset().initialize()`가 바로 실패하는지, 끝없이 기다리는지. → Task 5 Step 1에서 확인한다. 기다린다면 `DemoLiveLoop`이 컨트롤러 팩토리를 주입받게 한다.
  - 사용자가 줄 영상·사진 파일의 개수·길이·용량

## 선택지와 추천

1. **실제 앱 위젯을 어디까지 공유할까**
   - (추천) 순수 시각 위젯만 공유하고, 나머지 Consumer 위젯은 데모에 복제한다.
     - `_DeviceTile`을 새 파일 `cage_device_tile.dart`의 public `CageDeviceTile`로 꺼낸다. `loadingKey`도 그 클래스로 옮긴다.
     - `RedesignTabHeader`에 선택 콜백을 더한다.
     - 이유: 제어 타일과 헤더가 화면 인상의 대부분이라, 복제하면 디자인이 바뀔 때마다 데모가 어긋난다.
   - (대안) 전부 복제한다.
2. **로그인 화면의 '둘러보기' 자리.** 지금 CTA는 y696~752, 가입 링크는 y752~808이고, 아래 안전영역까지 10pt뿐이다.
   - (추천) 가입 링크 아래에 '둘러보기'(높이 44)를 두고 CTA·가입 링크를 함께 44 위로 올린다(CTA y652, 가입 y708, `ctaReserved` +44). Figma 이탈이다.
   - (대안) 가입 링크 한 줄을 '회원가입 · 둘러보기' 두 버튼으로 나눈다.
3. **데모 날짜.** (추천) 값은 그대로 두고 날짜만 옮긴다(10-09 → 오늘).
   - 오늘은 `now`에서 자른다(그래프·최고최저·기록·현재값).
   - 주 차트는 실제 앱처럼 달력 주다. 지난주로 넘기면 나머지 날이 보인다.
4. **데모 내부 UI 상태.** (추천) `features/demo/presentation/demo_state.dart`에 autoDispose `Notifier` 하나를 둔다. 데모 밖 provider는 `screenWakeLockProvider`(영상 재생 중 화면 꺼짐 방지) 하나만 쓰고, 격리 테스트의 명시 예외로 둔다.
5. **제어 타일 조작.** 합의는 '화면에서만 반영'이다. 실제 앱은 타일을 누르면 제어 시트가 열린다.
   - (추천) 바로 토글하고 안내를 띄운다. 체험의 목적은 기능을 보여 주는 것이고, 시트를 복제하면 1117줄짜리 화면을 하나 더 유지해야 한다.
   - (대안) 데모용 간이 시트(켜기/끄기 두 버튼)를 연다. → 사용자 결정 3
6. **클립 재생.** (추천) 시크바 없는 전체 화면 반복 재생으로 한다. 실제 플레이어 규칙(시크바 썸·컨트롤러 누수)을 다시 구현하지 않는다.
7. **마이크레 활동 그래프.** (추천) 넣지 않고 개체 프로필만 보인다. 활동은 07:00~익일 07:00 귀속이고, 클립 계정과 온습도 계정이 달라 데이터가 섞인다.

## 실패 시나리오

- **재사용 위젯이 나중에 provider·Repository·새 패키지를 import하게 바뀐다** → 데모가 서버를 부를 수 있다. 대응: Task 1 격리 테스트가 끝까지 따라가 실패시킨다. 패키지는 허용 목록이라 새 패키지(예: `flutter_blue_plus`)도 걸린다.
- **repository가 실패를 삼켜 쓰기 시도가 '예외 0'으로 숨는다.** 대응: 실행 테스트는 HTTP 시도 횟수 0을 확인한다.
- **데모에서 실제 라우트(`/devices/add`, `/profile`, `/crecam/...`)로 넘어간다.** 대응:
  - 데모 안의 이동은 `/demo/...`로만 한다.
  - 계정이 필요한 것은 `showDemoSignupModal`로 보낸다.
  - 실행 테스트가 위치가 `/demo`를 벗어나지 않는지 확인한다.
- **숨긴 탭의 영상·화면 꺼짐 방지가 계속 돈다.** 대응: 탭마다 `Offstage` + `TickerMode(enabled: 보이는 탭)`로 감싸고, 영상은 TickerMode가 꺼지면 멈춘다.
- **'고장 난 앱'처럼 보인다**(평균 `--`, 빈 기록, 미래 그래프). 대응:
  - fixture에 실제 칸을 모두 넣는다.
  - `now`에서 자른다.
  - Task 5 뒤 체크포인트에서 캡처를 사용자에게 보인다.
- **번들 용량.** 대응: 영상 하나 720p H.264·무음·10초 이하·1.5MB 이하, 데모 자산 합계 8MB 이하(Task 2에서 `du`로 확인).
- **사용자 파일에 개인정보(얼굴, 집 안, 다른 사람)가 찍혀 있다.** 대응: 넣기 전에 프레임 캡처를 보여 확인받는다.
- **기기 ID가 공개 번들에 들어간다.** 대응: 파일명은 `cage_week.json`이고 id류 칸은 넣지 않는다. 출처는 `tools/demo/export_demo_cage.sql` 주석에만 둔다.
- **버전 미증가로 push가 막힌다.** 대응: Task 1에서 버전을 올린다.

## 유저 체험 시뮬레이션

1. 앱을 처음 깔고 로그인 화면을 본다. 로그인 버튼 아래 '계정이 없으신가요? 회원가입', 그 아래 '둘러보기'가 있다.
2. '둘러보기'를 누르면 데모 홈이 뜬다. 아래 독은 실제 앱과 같은 4탭이고, 위에는 '사육 환경' 이름 하나가 보인다.
3. 홈 위쪽에는 반복 재생되는 라이브 영상(LIVE 표시)이 있다. 그 아래 현재 온습도가 보인다. 오후 3시 10분이면 기록의 15:00 칸 값이다.
4. 제어 타일은 환기팬·분무·온열매트·LED 순서다. 온열매트는 '비활성'이고, 누르면 실제 앱과 같은 '사용할 수 없는 기능' 안내가 뜬다.
5. '환기팬'을 누르면 타일이 켜짐으로 바뀌고, 아래에 "체험 중이라 실제 기기에는 전달되지 않아요"가 잠깐 뜬다. 다시 누르면 꺼진다. 분무는 누르면 3초 동안 '분무 중'이었다가 돌아온다.
6. 온습도 카드를 누르면 데모 환경 상세가 열린다.
   - 오늘 그래프는 지금 시각까지만 그려지고, 오늘 제어 기록은 '없음'이다.
   - 날짜를 하루 앞으로 넘기면 어제 08:36·20:15 분무가 보인다.
   - 주 막대는 이번 주 월~오늘이 차 있고, 지난주로 넘기면 나머지 날이 보인다. 센서가 꺼진 날은 빈 막대다.
   - 뒤로가기로 홈에 돌아온다.
7. 카메라 탭에는 라이브 영상과 받아 둔 클립 목록이 있다. 클립을 누르면 전체 화면으로 반복 재생되고, 뒤로가기로 목록에 돌아온다. 하이라이트·북마크 입구를 누르면 가입 유도 모달이 뜬다.
8. 마이크레 탭에는 예시 개체의 사진·이름·종이 보인다. 편집을 누르면 가입 유도 모달이 뜬다.
9. 커뮤니티 탭에는 예시 글 4개가 있다. 하트를 누르면 숫자가 +1 된다. 글쓰기(+)·댓글을 누르면 "가입하고 내 사육장 이야기를 나눠 보세요" 모달이 뜬다. [회원가입]을 누르면 데모를 떠나 로그인 화면 위에 가입 화면이 열린다. 가입 화면의 '이미 계정이 있으신가요?'는 로그인으로 돌아간다.
10. 어느 탭에서든 뒤로가기(안드로이드 버튼, iOS 가장자리 스와이프)를 누르면 로그인 화면으로 돌아가고, 데모에서 바꾼 상태는 사라진다.

## 근본 원인·전후 동작

없음(새 기능).

## 검증 방법

- `flutter analyze` 에러 0
- `flutter test test/features/demo/` 전부 통과(정적 격리, fixture, 실행 누르기)
- `flutter test test/features/auth/login_layout_test.dart test/design/text_scale_overflow_test.dart test/regression/redesign_baseline_guard_test.dart test/features/home/control_pending_test.dart`
- `flutter test` 전체(병합 전 1회)
- 시뮬레이터(iPhone 13 mini)에서 직접 확인: 로그인 → 둘러보기 → 4탭 → 제어 → 상세 → 뒤로 → 로그인. 캡처를 사용자에게 보인다. **Task 5 뒤 체크포인트**에서 홈·환경 상세 캡처로 한 번 확인받는다.
- 사용자만 확인 가능: 안드로이드 실기기 뒤로가기, 스토어 빌드 용량

## 사용자가 정할 것

1. **사육장 5(9/24~10/12 기록)에서 실제로 게코를 키웠는지.** 아니라면 키웠던 사육장을 알려 주세요.
2. **기준일.** (추천) 10-09: 온도가 모두 안전 범위 안이고, 오늘 기록은 비어 있다. (대안) 10-08: 오늘 기록에 분무 2회가 보이지만, 27℃를 넘는 칸이 4개(2시간)다.
3. **제어 타일 조작:** (추천) 바로 토글 + 안내. (대안) 간이 시트.
4. **로그인 배치:** (추천) 선택지 2의 추천안(Figma 이탈).
5. **데모 개체의 이름·종:** 사진과 함께 알려 주세요. 없으면 '크레'·크레스티드 게코로 한다.
6. **커뮤니티 예시 글 문구:** 부록 A
7. **영상·사진 파일:** 라이브 루프 1개(10초 안팎), 클립 3~5개, 개체 사진 1장, 커뮤니티 글 사진 2~3장
8. **옛 `/design-test`(재설계 전 공개 mock):** (추천) 데모 병합 뒤 삭제를 후속 작업으로 둔다. 이번 계획에서는 건드리지 않는다.

## Global Constraints

- **격리(Task 1 테스트로 잠근다)**
  - 데모 코드(`lib/features/demo/**`)에서 import를 직접·간접으로 따라가 닿는 외부 패키지는 허용 목록 안이어야 한다. 허용 목록: `flutter`, `flutter_riverpod`, `riverpod`, `go_router`, `easy_localization`, `video_player`, `fl_chart`, `intl`, `collection`, `meta`, `wakelock_plus`, `shimmer`, `flutter_svg`. Task 1에서 실제 import를 보고 확정하고, 늘릴 때는 이유를 주석으로 남긴다.
  - 데모 코드가 닿으면 안 되는 경로: `lib/core/network/`, `lib/core/supabase/`, `/data/`, `_providers.dart`, `_provider.dart`, `_controller.dart`, `_controllers.dart`, `cage_control_actions.dart`. 예외는 `lib/shared/providers/screen_wake_lock_provider.dart` 하나다.
- **히터·온열매트**
  - 데모는 히터 켜기 진입점을 만들지 않는다(CLAUDE.md).
  - 온열매트는 기준 사육장 기기 정보대로 '비활성'이다.
  - 히터 타일은 기준 기록에서 꺼짐 → 숨김이다.
- ~~온습도·제어 기록 수치는 기준 기록 그대로다.~~ → **2026-12-17 변경(Task 5b):** 데모 온습도·제어 기록은 합성 30일 데이터다(`tools/demo/generate_demo_cage.py`). 크레스티드 게코 사육 정보 범위 안에서 만들고, 화면에서 날짜만 오늘로 옮긴다. 실제 사용자 데이터·목표값에는 여전히 임의 수치를 채우지 않는다.
- 하드코딩 색 금지(`context.glass`·`Theme`), 하드코딩 문자열 금지(`assets/l10n/ko.json`), `CircularProgressIndicator` 금지, 고정 `TextScaler.linear` 금지
- 새 영상 플레이어는 `KeepScreenOnWhilePlaying`으로 감싸고, 탭이 안 보이면 멈춘다.
- 버전은 Task 1에서 `0.193.1+577` → `0.194.0+578`로 올린다. pre-push 훅은 push 범위마다 버전 상승을 보므로, 이후 lib를 바꾸는 task는 커밋에 빌드 번호 +1을 함께 넣는다(2026-12-17 실행 중 확인). `CHANGELOG.md`는 Task 9에서 쓴다. 병합 직전 main이 앞서 있으면 main보다 한 칸 위로 다시 올린다.
- 건드리지 않는 것:
  - 실제 4탭 화면의 동작
  - `cage_control_actions.dart`
  - `lib/features/dev/design_lab/`와 `/design-test`
  - 운영 DB(읽기 전용 조회 외 변경 없음)
  - 커뮤니티 RLS

## Review Focus

1. **데모 중 백그라운드 → 복귀(resume).** 기대: 데모에 그대로 있고 서버 시도가 0이다. → Task 4 실행 테스트에 `AppLifecycleState.paused→resumed`
2. **글자 크기 2.0배.** 기대: 데모 주요 화면 5개가 넘치지 않는다. → Task 9
3. **분무 연타.** 기대: 분무 중 두 번째 누름은 무시되고 안내는 한 번만 뜬다. → Task 5 `demo_mist_ignores_repeat_while_running`
4. **자정 무렵 진입.** 기대: 23:59면 23:30 칸, 00:10이면 00:00 칸이 보인다. 07:30 빈 칸 시각(07:40)이면 07:00 칸을 보인다. → Task 2 테스트
5. **데모 중 로그인 상태로 바뀐 뒤 뒤로가기.** 기대: `/login`으로 돌아가고 redirect로 `/home`. 데모 상태는 남지 않는다. → Task 4 `back from demo while authenticated goes home`

---

### Task 1: 데모 격리 가드 테스트 + 폴더 뼈대 + 버전

**Files:**
- Create: `lib/features/demo/demo.dart`(라이브러리 진입점)
- Modify: `pubspec.yaml`(`version: 0.194.0+578`)
- Test: `test/features/demo/demo_isolation_test.dart`

**Context:**
- Depends on: 없음
- Produces: 격리 테스트. 이후 모든 task가 이 테스트를 통과해야 한다.
- Must know:
  - 추적은 정적 문자열 분석이다. 상대경로, `package:vivanaut/`, `export`, `part`를 모두 따라간다.
  - 출발점은 `lib/features/demo/**/*.dart`다.
  - 외부 패키지는 `package:<이름>/`의 이름으로 판정하고, `dart:` 중 `dart:io`는 금지한다.
- Acceptance: `flutter test test/features/demo/demo_isolation_test.dart` 통과. 데모 파일에 `import '../../core/supabase/supabase_provider.dart';` 또는 `import 'package:flutter_blue_plus/flutter_blue_plus.dart';`를 넣으면 실패한다(확인 후 되돌린다).

- [x] **Step 1: 테스트**
  - `demo code reaches only allowed packages`: 허용 목록 밖 패키지나 `dart:io`에 닿으면 실패하고, 경로 사슬을 보인다.
  - `demo code never reaches forbidden paths`: Global Constraints의 금지 경로(예외 1개 제외)
  - `demo code has no server call text`: 도달한 파일 본문에 `Supabase.instance`, `.from('commands')`, `TerraRestClient`가 없다.
- [x] **Step 2:** 실행 → 통과. 금지 import 두 가지로 실패를 확인하고 되돌린다.
- [x] **Step 3:** 커밋 `test(demo): 데모 격리 가드 — 허용 패키지·금지 경로 추적 (0.194.0+578)` → push

### Task 2: 데모 fixture와 자산

**Files:**
- Create: `tools/demo/export_demo_cage.sql`(읽기 전용 SELECT. 출처 장치·기간은 주석에만)
- Create: `assets/demo/cage_week.json`
- Create: `assets/demo/videos/*.mp4`, `assets/demo/images/*.jpg`(사용자 파일을 압축한 것. 받기 전에는 비워 둔다)
- Create: `lib/features/demo/domain/demo_fixture.dart`, `lib/features/demo/domain/demo_media.dart`
- Modify: `pubspec.yaml`(assets 3줄)
- Test: `test/features/demo/demo_fixture_test.dart`

**Context:**
- Depends on: Task 1. 사용자 결정 1·2. Step 1은 메인이 한다.
- Produces:
  - `class DemoCageFixture`
    - `parse(String json)`, `final DateTime baseDay` (기준일 KST 자정)
    - `DemoCageFixture rebasedTo(DateTime now)` — 모든 시각에 `now의 로컬 자정 − baseDay`를 더한다. 값은 바꾸지 않는다.
    - `List<TelemetryBucket> get buckets`(기존 모델로 바로 만든다), `List<Map<String, Object?>> get commandRows`(`buildControlLog` 입력 형식)
    - `TelemetryBucket? currentBucket(DateTime now)` — now 이하의 마지막 유효 칸
    - `List<TelemetryBucket> bucketsOn(DateTime day, DateTime now)` — 그날 칸. 오늘이면 now에서 자른다.
    - `List<ControlLogEntry> logOn(DateTime day, DateTime now)` — `buildControlLog(visibleFrom: 하루 시작, visibleTo: min(하루 끝, now))`
  - `abstract final class DemoMedia { static const String? liveLoop; static const List<({String video, String thumb})> clips; static const String? petPhoto; static const List<String> postPhotos; }` — 파일을 받기 전에는 null·빈 목록이다.
- Must know:
  - JSON 텔레메트리 칸: `bucket`(ISO UTC), `sample_count`, `t_a_avg/min/max`, `h_a_avg/min/max`, `t_a_count`, `h_a_count`. id류는 넣지 않는다. 0 이하 값은 센티넬이라 실제 앱 파서(`TelemetryBucket.fromJson`)에 맡긴다.
  - JSON 명령 칸: `issued_at`, `action`, `payload`, `status`, `result`, `source`. `lcd_bitmap`은 넣지 않는다. id 대신 배열 순서를 쓴다.
  - 영상 압축: `ffmpeg -i in -an -vf scale=-2:720 -c:v libx264 -crf 28 -t 10 -movflags +faststart out.mp4`. 썸네일은 `-ss 1 -frames:v 1 -q:v 4`
- Acceptance: 테스트 통과, `du -sh assets/demo` ≤ 8M, 영상별 `ffprobe` 길이 ≤ 10.5s

- [x] **Step 1 (메인):** SQL 작성 → 읽기 전용 실행 → JSON 저장. 7일 칸 = 336, 10-09 유효 칸 = 47, 명령은 같은 기간 `lcd_bitmap` 외 전부
- [x] **Step 2: 테스트** (모두 `now` 고정)
  - `parse keeps values`: 10-09 15:00 칸 `t_a_avg`가 SQL 결과값(Step 1에서 읽어 상수로 넣음)과 같다. `t_a_count`도 있다.
  - `rebase moves date only`: `now=2026-12-17 15:10` → `currentBucket.bucket`이 12-17 15:00 KST이고 값이 같다.
  - `rebase_at_23_59_uses_last_bucket`: 23:30 칸. `at_00_10`: 00:00 칸. `at_07_40_skips_empty_0730`: 07:00 칸
  - `today is cut at now`: `now=15:10` → `bucketsOn(today)`의 마지막이 15:00, 칸 수 31
  - `zero sentinel day stays empty`: `now=2026-12-17`(목)이면 10-04는 12-12(토)로 옮겨지고, `weekTempRanges(buckets, WeekRange.containing(12-12))`의 그날 항목이 비어 있다.
  - `log keeps only acked ok`: 10-03 12:09:12(`result=expired`)는 빠지고, 10-08 08:36 분무는 이어짐 4초와 한 항목으로 묶인다.
  - `media empty is safe`: `DemoMedia.clips`가 비어도 호출부에서 쓸 `DemoMedia.firstThumb`가 null을 돌려준다.
- [x] **Step 3:** 실패 확인 → 구현 → 통과
- [x] **Step 4 (파일을 받은 뒤):** 압축 → 프레임 캡처를 사용자에게 보여 개인정보 확인 → `assets/demo/`에 넣고 `DemoMedia`를 채운다.
- [x] **Step 5:** 커밋 `feat(demo): 데모 사육장 fixture — 실제 기록 7일, 날짜만 오늘로` → push

### Task 3: 실제 앱 시각 위젯 공유(동작 변경 없음)

**Files:**
- Create: `lib/features/home/presentation/widgets/cage_device_tile.dart`
  - `_DeviceTile`을 옮겨 `CageDeviceTile`로 이름을 바꾼다. 생성자는 그대로 둔다.
  - `static const loadingKey = Key('cage_control_loading')`
- Modify: `lib/features/home/presentation/widgets/cage_control_grid.dart`
  - private 클래스를 지운다.
  - `static const loadingKey = CageDeviceTile.loadingKey;`
- Modify: `lib/shared/widgets/redesign_tab_header.dart`
  - `final VoidCallback? onManageTap; final VoidCallback? onAccountTap;`를 더한다.
  - `onManageTap`이 있으면 팝업 메뉴 대신 같은 모양의 버튼이 바로 콜백을 부른다.
  - `onAccountTap`이 있으면 `/profile` push 대신 콜백을 부른다.
  - null이면 지금 그대로 동작한다.
- Test: `test/shared/redesign_tab_header_callbacks_test.dart`. 기존 `test/features/home/**`는 그대로 통과해야 한다.

**Context:**
- Depends on: Task 1
- Produces: `CageDeviceTile`(public, `loadingKey` 포함), `RedesignTabHeader(onManageTap:, onAccountTap:)`
- Must know: `cage_device_tile.dart`는 provider·`cage_control_actions.dart`를 import하지 않는다.
- Acceptance: 새 테스트, `control_pending_test.dart`, `test/features/home`, `test/regression` 통과, analyze 0

- [x] **Step 1: 테스트**
  - `manage callback replaces popup`: 콜백을 주면 누를 때 메뉴가 열리지 않고 콜백이 1회 불린다.
  - `account callback replaces push`
  - `null callbacks keep popup and push`
- [x] **Step 2:** 실패 확인 → 구현 → 통과
- [x] **Step 3:** 커밋 `refactor: 제어 타일을 CageDeviceTile로 분리, 탭 헤더에 선택 콜백` → push

### Task 4: 데모 셸·라우트·로그인 진입점·안내

**Files:**
- Create: `lib/features/demo/presentation/demo_shell.dart` — `DemoShell`(StatefulWidget)
  - `Stack`에 4탭을 두고, 각각 `Offstage(offstage: i != index, child: TickerMode(enabled: i == index, child: tab))`로 감싼다.
  - 아래에 `GlassDock`을 둔다.
- Create: `lib/features/demo/presentation/demo_state.dart` — `demoStateProvider`(autoDispose `Notifier<DemoState>`). 필드: `Set<DemoActuator> on`, `DateTime? mistUntil`, `Set<int> likedPosts`
- Create: `lib/features/demo/presentation/demo_notice.dart`
  - `showDemoNotice(BuildContext)`: 스낵바, `demo_notice_not_sent`
  - `showDemoSignupModal(BuildContext)`: `showVivaModal`. `demo_signup_title`·`demo_signup_body`·`demo_signup_cta`. [회원가입]은 `context.go('/login'); context.push('/signup');`
- Modify:
  - `lib/core/router/tab_branches.dart`: `kPublicPaths`에 `'/demo'`
  - `lib/core/router/app_router.dart`: 최상위 `GoRoute(path: '/demo')`. 하위 `env`·`clip/:index`는 Task 5·6에서 더한다.
  - `lib/features/auth/presentation/login_screen.dart`: 가입 링크 아래 `TextButton(key: ValueKey('login-browse'))`, 높이 44, 문구 `auth_browse`, `context.push('/demo')`. 키보드가 열리면 숨긴다. `ctaBottom`의 Figma 기준에서 44를 더 올리고, `ctaReserved`에 44를 더한다.
  - `test/features/auth/login_layout_test.dart`: CTA `Rect.fromLTWH(12, 652, 369, 56)`, 가입 top 708, 둘러보기 top 764. 주석에 Figma 이탈 사유를 남긴다.
  - `assets/l10n/ko.json`
  - `.claude/rules/cage-control.md`: "데모(`features/demo`)는 명령을 보내지 않아 `cage_control_actions` 경유 대상이 아니다(2026-12-17)" 한 줄
- Test: `test/features/demo/demo_shell_test.dart`, `test/core/router/demo_route_test.dart`

**Context:**
- Depends on: Task 1, 3
- Consumes: `RedesignTabHeader(onManageTap:, onAccountTap:)` — 둘 다 `showDemoSignupModal`
- Produces: `DemoShell`, `demoStateProvider`, `showDemoNotice`, `showDemoSignupModal`, 탭 자리 4개(`DemoHomeTab`·`DemoCameraTab`·`DemoPetsTab`·`DemoCommunityTab`. 이 task에서는 빈 `GlassTabShell`)
- Must know:
  - 독 탭 이동은 index만 바꾼다.
  - 뒤로가기는 `/demo`를 pop한다. `PopScope`는 쓰지 않는다.
  - 실행 테스트 절차(Task 5~8에서도 같은 헬퍼를 쓴다: `test/features/demo/support/tap_all.dart`)
    1. `HttpOverrides.global`에 모든 요청의 시도를 세고 throw하는 클라이언트를 넣는다. Supabase는 초기화하지 않는다.
    2. 탭마다 보이는 탭 요소(`find.byType(InkWell)`, `GestureDetector`, `ButtonStyleButton`. 기본 `skipOffstage`)를 **매번 다시 찾아** i번째를 `ensureVisible` → tap → `pumpAndSettle`한다.
    3. 모달이 열렸으면 닫고, `/demo` 하위 화면이 열렸으면 pop해 탭으로 돌아온다. 가입 모달의 [회원가입]은 누르지 않는다.
    4. 끝나면 시도 횟수 0, 위치가 줄곧 `/demo`로 시작했는지 확인한다.
- Acceptance: 아래 테스트, `login_layout_test`, `text_scale_overflow_test`의 로그인 2.0배 케이스, Task 1 가드 통과

- [x] **Step 1: 테스트**
  - `login shows browse below signup and pushes /demo`
  - `unauthenticated user can open demo`: `resolveAppRedirect('/demo', authenticated: false, updateRequired: false) == null`
  - `tap everything stays in demo`: 위 절차. 중간에 `paused→resumed`를 한 번 보낸다.
  - `hidden tab tickers are off`: 홈 탭일 때 카메라 탭 서브트리의 `TickerMode.of`가 false다.
  - `signup from modal leaves demo`: [회원가입] 뒤 스택이 `/login`, `/signup`이고, pop하면 `/login`이다.
  - `back from demo returns to login`, `back from demo while authenticated goes home`
- [x] **Step 2:** 실패 확인 → 구현 → 통과
- [x] **Step 3:** 커밋 `feat(demo): 둘러보기 진입점·데모 셸·안내 모달` → push

### Task 5: 데모 홈 + 환경 상세 (→ 체크포인트)

**Files:**
- Create: `lib/features/demo/presentation/demo_home_tab.dart`
- Create: `lib/features/demo/presentation/demo_env_detail_screen.dart` — 날짜 이동(기준 7일 안), `EnvDayChart`·`WeekRangeChart`(주 이동)·`ControlLogList`·`EnvRangeBar`
- Create: `lib/features/demo/presentation/widgets/demo_live_loop.dart`
  - `VideoPlayerController.asset`, 무음 반복, LIVE 배지, `KeepScreenOnWhilePlaying`
  - `TickerMode`가 꺼지면 멈춘다.
  - `initialize()`가 실패하면 dispose하고 `glass` 배경색으로 폴백한다. `DemoMedia.liveLoop`가 null이어도 폴백한다.
- Create: `lib/features/demo/presentation/widgets/demo_env_summary_card.dart` — `EnvSummaryCard` 모양 복제
- Create: `lib/features/demo/presentation/widgets/demo_control_grid.dart`
  - `CageDeviceTile` 4개: 환기팬, 분무, 온열매트, LED
  - 온열매트: 상태 `device_state_disabled`, 누르면 실제 앱과 같은 `showFeatureUnavailableToast`. 이 함수의 파일이 가드를 통과하지 못하면 같은 문구의 데모 토스트로 바꾼다.
  - 다른 타일은 `demoStateProvider` 토글 + `showDemoNotice`
- Modify: `app_router.dart`의 `/demo` 아래 `env`
- Test: `test/features/demo/demo_home_test.dart`

**Context:**
- Depends on: Task 2, 4
- Consumes: `DemoCageFixture.rebasedTo(now)`, `.currentBucket`, `.bucketsOn`, `.logOn`, `.buckets` + `weekTempRanges`·`weekHumidRanges`, `demoStateProvider`, `showDemoNotice`, `CageDeviceTile`
- Must know:
  - 분무는 `kDemoMistDuration = Duration(seconds: 3)` 동안 '분무 중'이다. 그 사이 누름은 무시한다.
  - 예약 줄은 실제 앱의 '예약 없음' 모양이고, 누르면 `showDemoSignupModal`
  - LCD 줄은 넣지 않는다(기준 사육장 문구 비공개).
  - `now`는 `demoClockProvider`(데모 내부, 기본 `DateTime.now`)로 받아 테스트에서 고정한다.
- Acceptance: 테스트 통과, Task 1·4 테스트 재통과

- [x] **Step 1:** 영상 초기화 동작 확인(미확인 항목). 기다린다면 `DemoLiveLoop`에 `controllerFactory`를 주입받게 하고, 테스트는 실패하는 팩토리를 준다.
- [x] **Step 2: 테스트**
  - `home shows current bucket values`(15:10 → 15:00 칸 값)
  - `grid order and heat mat disabled`: 타일 라벨 순서 = 환기팬·분무·온열매트·LED, 온열매트 상태 = 비활성
  - `fan tap toggles locally and shows notice`
  - `demo_mist_ignores_repeat_while_running`
  - `env detail today has no log and yesterday shows mists`: 오늘 기록이 '없음'이고, 하루 전으로 넘기면 분무 항목 2개(08:36, 20:15)
  - `env detail today chart ends at now`
- [x] **Step 3:** 실패 확인 → 구현 → 통과 → Task 1·4 재실행
- [x] **Step 4:** 커밋 `feat(demo): 데모 홈·환경 상세` → push
- [x] **Step 5 (체크포인트):** 13 mini 시뮬레이터에서 홈·환경 상세(오늘·어제·지난주)를 캡처해 사용자에게 보이고, 확인을 받은 뒤 Task 6으로 간다.

### Task 5b: 데모 데이터를 합성 30일로 교체 (2026-12-17 체크포인트 뒤 추가)

**왜:** Task 5 체크포인트에서 사용자가 그래프 끊김을 지적했다(10-09 07:30 빈 칸).
- 실제 기록에는 빈 칸 없는 7일이 없다. 빈 칸 없는 날(9/26~10/1)은 기준일 낮 습도가 20%대라 첫인상에 맞지 않는다.
- 사용자 결정(원문): "참고해서 적당히 적합하게 데이터를 1달치 만들어서 쓰자"

**메인이 해 둔 것:**
- `tools/demo/generate_demo_cage.py`(고정 시드). 실제 기록의 하루 모양과 `crested-gecko.json` 범위를 참고했다.
- `assets/demo/cage_month.json`
  - 30일, 1440칸, 빈 칸 0
  - 30분 평균 온도 21.9~26.7℃, 습도 48~91%, 낮 습도 중앙값 58%
  - 명령 131건, 전부 acked/ok
  - `base_day = 2026-11-30`, `synthetic: true`
- `assets/demo/cage_week.json`, `tools/demo/export_demo_cage.sql`은 지웠다(스테이징만 됨).

**Files:**
- Modify: `lib/features/demo/domain/demo_fixture.dart`(`assetPath` → `assets/demo/cage_month.json`, 합성 데이터라는 주석)
- Modify: `test/features/demo/demo_fixture_test.dart`, `test/features/demo/demo_home_test.dart`
- Modify: `lib/features/demo/presentation/demo_env_detail_screen.dart`(날짜 이동 범위 7일 → fixture 날짜 범위 전체(30일), 주 이동도 그 범위)
- Modify: `pubspec.yaml`(빌드 번호 +1)

**Context:**
- Depends on: Task 5
- Must know: 기준일 값(KST 벽시계, 오늘로 옮긴 뒤 로컬 같은 시각)
  - 기준일 15:00 칸: `t_a_avg = 26.035`, `h_a_avg = 58.601`, `t_a_count = 591`
  - 기준일 23:30 칸: 23.458 / 69.101
  - 기준일 00:00 칸: 23.452 / 68.895
  - 명령(기준일 전날): 08:17:54 분무 3초 1회, 20:22:32·37·42 분무 3초 3회(한 줄 9초로 묶임)
  - 명령(기준일): 08:31:22 분무 3초 1회, 20:19:26·31·36 분무 3초 3회
- Acceptance: `flutter test test/features/demo test/core/router` 통과, 격리 가드 통과, analyze 0

- [x] **Step 1: 테스트 기대값을 새 데이터로 바꾼다**
  - `parse keeps values`: 기준일 15:00 칸 값과 `t_a_count`
  - `rebase moves date only`: `now=15:10` → 15:00 칸
  - `rebase_at_23_59_uses_last_bucket`·`at_00_10`: 각 칸 값
  - `at_07_40_skips_empty_0730`: 빈 칸이 없으니 **`at_07_40_uses_0730`**(07:30 칸)으로 바꾼다.
  - `today is cut at now`: 31칸 그대로
  - `zero sentinel day stays empty`: 센티넬 날이 없으니 **`no empty bucket in fixture`**(1440칸 모두 온도·습도 유효)로 바꾼다.
  - `log keeps only acked ok`: 이름을 **`log merges chained mists`**로 바꾼다. 기준일 전날은 08:17 3초와 20:22 9초 두 항목이다. `now=15:10`이면 기준일 오늘은 08:31 한 항목이다.
  - `env detail today has no log and yesterday shows mists`: 이름을 **`env detail today shows morning mist and yesterday shows two`**로 바꾼다. 오늘은 08:31, 어제는 08:17·20:22.
  - `home shows current bucket values`: 15:00 칸 값
- [x] **Step 2:** 실패 확인 → `assetPath`·날짜 범위 수정 → 통과
- [x] **Step 3:** 커밋 `feat(demo): 데모 온습도를 합성 30일 데이터로 교체`(메인이 넣은 자산·생성기·삭제 포함) → push

### Task 6: 데모 카메라

**Files:**
- Create: `lib/features/demo/presentation/demo_camera_tab.dart` — `DemoLiveLoop`, 하이라이트·북마크 입구 카드(누르면 `showDemoSignupModal`), `ClipGrid`로 `DemoMedia.clips`. 0개면 실제 앱 빈 상태 모양
- Create: `lib/features/demo/presentation/demo_clip_player_screen.dart` — `/demo/clip/:index`. 전체 화면 무음 반복 재생, 시크바 없음, `KeepScreenOnWhilePlaying`, 실패 폴백은 썸네일
- Test: `test/features/demo/demo_camera_test.dart`

**Context:**
- Depends on: Task 2, 4, 5(`DemoLiveLoop`)
- Must know: `initialize()`가 실패하면 catch에서 dispose한다(메모리 `project_video_player_controller_leak`).
- Acceptance: 테스트 통과

- [x] **Step 1: 테스트**
  - `lists bundled clips`(개수 = `DemoMedia.clips.length`)
  - `zero clips shows empty state`
  - `clip tap opens /demo/clip/0`(클립이 있을 때)
  - `highlight card opens signup modal`
  - `tap everything` 재실행
- [x] **Step 2:** 구현 → 통과 → 커밋 `feat(demo): 데모 카메라 탭·클립 반복 재생` → push

### Task 7: 데모 마이크레

**Files:**
- Create: `lib/features/demo/presentation/demo_pets_tab.dart` — 개체 헤더(사진·이름·종)는 `ActivityPetHeader`가 asset을 지원하지 않아 모양을 복제한다. 활동 그래프는 넣지 않는다(선택지 7).
- Test: `test/features/demo/demo_pets_test.dart`

**Context:**
- Depends on: Task 2, 4. 사용자 결정 5
- Acceptance: `shows pet name and species`, `edit opens signup modal`, `no photo shows placeholder` 통과

- [x] **Step 1~2:** 테스트 → 구현 → 커밋 `feat(demo): 데모 마이크레` → push

### Task 8: 데모 커뮤니티

**Files:**
- Create: `lib/features/demo/presentation/demo_community_tab.dart`
- Create: `lib/features/demo/presentation/widgets/demo_post_card.dart` — `PostCard` 모양 복제, 썸네일은 정지 이미지(사진이 없으면 글만)
- Create: `lib/features/demo/domain/demo_posts.dart` — 부록 A. 문구는 ko.json 키
- Test: `test/features/demo/demo_community_test.dart`

**Context:**
- Depends on: Task 2, 4
- Must know:
  - 작성자는 가상 닉네임이다.
  - 좋아요는 `demoStateProvider`. 댓글·신고·차단·글쓰기·작성자 모아보기는 `showDemoSignupModal`
- Acceptance: `shows four demo posts`, `like toggles count locally`, `compose opens signup modal`, `tap everything` 통과. Task 1 가드 통과(`community_providers.dart` 미도달)

- [x] **Step 1~2:** 테스트 → 구현 → 커밋 `feat(demo): 데모 커뮤니티` → push

### Task 9: 마무리 — 글자 크기·패치노트·병합

**Files:**
- Modify: `test/design/text_scale_overflow_test.dart`(데모 홈·환경 상세·카메라·마이크레·커뮤니티), `CHANGELOG.md`

**Context:**
- Depends on: Task 1~8
- Acceptance: analyze 0, `flutter test` 전체 통과, 시뮬레이터 전체 흐름 캡처를 사용자에게 보인다.

- [x] **Step 1:** 글자 크기 테스트 추가 → 통과
- [x] **Step 2:** `CHANGELOG.md` `0.194.0+578`, 분류 '추가'. 문안: "로그인 화면에 '둘러보기'를 추가했습니다. 로그인하지 않아도 홈·카메라·마이크레·커뮤니티를 예시 데이터로 둘러볼 수 있습니다. 둘러보기에서 누른 제어는 실제 기기에 전달되지 않습니다."
- [x] **Step 3:** 전체 테스트 → 커밋 → main이 앞서 있으면 버전을 다시 맞춘다 → `tools/worktree.sh finish feat/demo-browse`

---

## 부록 A. 커뮤니티 예시 글 초안 (사용자 확인 필요)

| 작성자(가상) | 본문 | 사진 |
|---|---|---|
| 크레맘 | 분무하고 나니까 바로 물방울 핥으러 나왔어요 | 사용자 제공 1 |
| 게코일기 | 밤 10시쯤부터 활발해지는 게 영상으로 보이니 신기하네요 | 사용자 제공 2 |
| 초보집사 | 저녁에 분무하면 습도가 올랐다가 아침까지 천천히 내려가요. 이 정도면 괜찮을까요? | 없음 |
| 볏도마뱀집 | 새 사육장 세팅 끝! 낮에는 25도 안팎으로 맞춰 뒀어요 | 사용자 제공 3 |

- 사육 수치는 크레스티드 게코 사육 정보(`crested-gecko.json`) 범위 안의 표현만 쓴다.
- 좋아요·댓글 수는 데모 상수다. 작은 수(2~12)로 한다.
