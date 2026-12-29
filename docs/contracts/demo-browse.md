# 둘러보기(데모) 계약

> 로그인 화면의 '둘러보기'로 비로그인 사용자가 4탭(홈/카메라/마이크레/커뮤니티)을 데모 데이터로 체험하는 기능이다. 2026-12-17에 처음 만들었다.
> 이 문서에는 경위·수치·날짜를 적고, 지켜야 할 규칙은 `.claude/rules/demo-browse.md`에 적는다. 이 주제의 기록은 앞으로 이 문서에 이어서 적는다. 코드와 다르면 코드를 먼저 확인한 뒤 이 문서를 고친다.
> 계획서(구현 경위):
> - `docs/superpowers/plans/2026-12-17-demo-browse.md` — 본체
> - `2026-12-17-demo-control-sheet.md` — 제어 시트
> - `2026-12-17-demo-clips.md` — 영상·하이라이트·북마크
>
> 각 계획서의 검수 결과는 같은 폴더의 `*-review-final.md`에 있다.

## 사용자 결정 (2026-12-17)

| 항목 | 결정 |
|---|---|
| 방식 | 데모 전용 화면을 따로 만든다. 실제 화면에 데모 분기를 넣지 않는다 |
| 범위 | 홈, 카메라, 마이크레, 커뮤니티 4탭 |
| 튜토리얼 | 이번에는 만들지 않는다 |
| 조작 | 화면에서만 반영된다. 제어는 화면 속 상태만 바뀌고 "체험 중이라 실제 기기에는 전달되지 않아요" 안내를 띄운다. 글쓰기·기기 추가처럼 계정이 필요한 것은 가입 유도 모달을 띄운다(문구는 공통 문구로 확정, 테스트 때 바꿀 수 있음) |
| 제어 시트 | 홈의 환기팬·분무·온열 매트·LED 타일은 로그인했을 때와 같은 바텀시트를 연다. 타이머(카운트다운·자동 꺼짐)까지 포함한다("승인, 타이머 포함") |
| 온습도 | 처음에는 실제 사육장 기록을 복사했다. 빈 칸과 낮 습도 20%대 구간이 있어 **합성 30일**로 바꿨다("참고해서 적당히 적합하게 데이터를 1달치 만들어서 쓰자"). 습도 그래프가 흔들리는 것은 문제 삼지 않는다 |
| 영상·사진 | 사용자가 파일을 준다. 영상 원본은 `~/도마뱀사진영상/02_동영상`이고, 개체·커뮤니티 사진은 사용자가 나중에 채운다 |
| 하이라이트·북마크 | 추가한 영상으로 구성한다. 북마크 입구 카드 부제는 '업데이트 정보 없음'이다(올라온 시각을 지어내지 않는다) |
| 커뮤니티 | 데모용 가짜 글을 쓰고 서버는 바꾸지 않는다. 비로그인은 `community_posts`·`community-media`를 읽을 수 없다(`posts_select`·`community-media read`가 `authenticated` 전용) |
| 나가기 | 뒤로가기로만 나간다. 상단 체험 띠는 두지 않는다 |
| 분석 이벤트 | 없음. Clarity는 2026-09-25부터 꺼져 있다 |

## 구조

- 진입: `auth/presentation/login_screen.dart`의 텍스트 버튼 `login-browse`가 `context.push('/demo')`를 부른다(문구 키 `auth_browse`).
- 라우트: `core/router/app_router.dart`의 `buildDemoRoute()`. 실제 4탭 셸 밖의 최상위 경로이고, `kPublicPaths`에 들어 있는 공개 경로다. 하위 경로는 아래와 같다.
  - `/demo` — `DemoShell`, 4탭
  - `/demo/env` — 온습도 상세
  - `/demo/clip/:index` — 클립 반복 재생. 번호가 범위 밖이면 썸네일로 대신한다
  - `/demo/highlights`, `/demo/bookmarks` — `DemoClipCollectionScreen`
- 코드: `lib/features/demo/`
  - `domain/`
    - `demo_fixture.dart` — 온습도·제어 기록을 불러와 오늘 날짜로 옮긴다
    - `demo_media.dart` — 영상·썸네일·촬영 시각, 하이라이트·북마크 구성
    - `demo_posts.dart` — 커뮤니티 예시 글
  - `presentation/`
    - 탭 화면 4개와 셸
    - `demo_state.dart` — 화면 속 상태. autoDispose라 데모를 나가면 사라진다
    - `demo_notice.dart` — 체험 안내와 가입 유도 모달
- 자산: `assets/demo/`
  - `cage_month.json` — 합성 30일 데이터
  - `videos/*.mp4` — 9개
  - `images/*_thumb.jpg`
- 실제 앱과 함께 쓰는 겉모양 부품: 제어 시트의 겉모양을 provider가 없는 `home/presentation/widgets/device_sheet_parts.dart`·`schedule_switch.dart`로 분리해 실제 앱과 데모가 같이 쓴다. 실제 화면의 동작은 바꾸지 않았다.
- 제어 시트는 두 벌이다. 통합제어 스위치(`integratedControlProvider`)가 꺼져 있으면 `demo_device_sheet.dart`, 켜져 있으면 `demo_control_sheet.dart`(새 디자인). 새 시트는 provider가 없는 `home/presentation/widgets/control/control_parts.dart`·`control_stepper.dart`를 실제 앱과 함께 쓴다. 타이머가 도는 동안 시간은 잠긴다. 예약 저장은 가입 안내를 띄운다. 스위치를 켠 버전이 배포되면 옛 시트를 지운다.

## 서버 쓰기 0을 보장하는 장치

데모에서 실제 서버로 가는 쓰기, 특히 `commands` INSERT와 히터 명령은 한 건도 나가면 안 된다. 다음 두 테스트가 이것을 지킨다.

1. **import 추적 가드** — `test/features/demo/demo_isolation_test.dart`
   - `lib/features/demo/**`에서 import·export·part를 끝까지 따라가, 닿는 파일 전부를 정적으로 검사한다.
   - 외부 패키지는 허용 목록 안이어야 한다: `flutter`, `flutter_riverpod`, `riverpod`, `go_router`, `easy_localization`, `video_player`, `fl_chart`, `intl`, `collection`, `meta`, `wakelock_plus`, `shimmer`, `flutter_svg`. `dart:io`는 금지다.
   - 닿으면 안 되는 경로: `lib/core/network/`, `lib/core/supabase/`, `/data/`, `*_provider(s).dart`, `*_controller(s).dart`, `cage_control_actions.dart`.
     - 예외는 `lib/shared/providers/screen_wake_lock_provider.dart` 하나다(영상 재생 중 화면 꺼짐 방지).
   - 닿은 파일 본문에 `Supabase.instance`, `.from('commands')`, `TerraRestClient`가 있으면 실패한다.
2. **실행 가드** — `test/features/demo/support/tap_all.dart`
   - `HttpOverrides.global`로 모든 HTTP 시도를 세고 막는다. Supabase는 초기화하지 않는다.
   - 탭마다 보이는 누를 곳을 전부 누르고, 모달은 닫고, 하위 화면은 되돌아온다. 가입 모달의 [회원가입]은 누르지 않는다.
   - 끝나면 HTTP 시도가 0회이고, 위치가 줄곧 `/demo`로 시작했는지 확인한다. 셸·탭별·제어 시트 테스트(`test/features/demo/demo_*_test.dart`)가 이 헬퍼를 쓴다.

히터 쪽은 다음과 같다.
- 릴레이 히터(`heater_on`)는 데모에 없다. 히터 켜기 진입점은 만들지 않는다(CLAUDE.md).
- 데모 사육장은 허브가 있다고 보고, 온열 매트(fan2)를 화면 속에서만 6·8·12시간 또는 계속으로 켜고 끈다. 상한 `kDemoFan2TimerMaxMs`는 12시간이다.

## 데이터

- **온습도·제어 기록**
  - 생성기 `tools/demo/generate_demo_cage.py`가 `assets/demo/cage_month.json`을 만든다. 크레스티드 게코 사육 범위 안의 합성값이다.
  - 화면에서는 날짜만 오늘로 옮긴다(`DemoCageFixture.rebasedTo`). "지금"은 `DemoState`의 시계이고, 테스트에서는 고정 시각으로 덮는다.
  - "온습도·목표값에 임의 수치 금지" 규칙의 **데모 한정 예외**다. 실제 사용자 데이터에는 여전히 임의 수치를 채우지 않는다.
- **영상 9개**(`DemoMedia.clips`)
  - 원본에서 날짜 띠를 잘라내고(`crop=1280:880`) 1048×720, 10초로 만들었다.
  - 썸네일은 장면에 맞춰 따로 잘랐다. 예: `camera_lick`은 눈이 보이게 720×720.
  - 촬영 시각은 원본 메타데이터를 const 문자열(`shotAt`)로 둔다.
- **하이라이트·북마크**
  - 하이라이트는 밤 영상 4개(rope_climb, hanging, camera_lick, backscreen), 북마크는 3개(drinking_2, drinking, wall_climb)다.
  - **영상 파일 이름으로 가리킨다**(`highlightVideos`·`bookmarkVideos`). 번호로 가리키지 않으므로 영상을 추가하거나 순서를 바꿔도 구성이 바뀌지 않는다(0.196.1).
  - 북마크 카드 머리는 촬영 시각을 공용 형식 `formatClipStamp`(`clip_stamp_fmt`)로 그린다. 시각을 읽지 못하면 머리를 생략한다.

## 버전 기록

| 버전 | 병합 | 내용 |
|---|---|---|
| 0.194.0+586 | `f6f55f02` | 둘러보기 본체 — 4탭, 격리 가드, 합성 30일 |
| 0.195.0+590 | `85924772` | 홈 타일이 실제와 같은 제어 시트를 연다(타이머 포함) |
| 0.195.1+591 | `c276b343` | 리뷰 반영 — 잠든 사이 지난 타이머를 벽시계 기준으로 끈다(`expireDue`), 숨긴 탭에서는 tick을 멈춘다 |
| 0.196.0+592 | `d66842d9` | 카메라 영상 9개, 하이라이트·북마크 화면 |
| 0.196.1+593 | `4750af78` | 리뷰 반영 — 이름으로 가리키기, 썸네일 교체, 촬영 시각 안전 처리. 2026-12-18 TestFlight 업로드 |
| 0.197.3+597 | `43fca838` | 안드로이드 실기 확인에서 찾은 2건 — 로그인 키보드가 돌아올 때 저절로 열림, 제어 기록의 '분무 6초'. 분무 기록을 명령 한 번(3·5·9초)으로 바꿨다(온습도 값은 그대로) |

## 남은 것

- iPhone 실기기 확인. 안드로이드는 2026-12-21에 노트10+ 5G(안드로이드 12, 0.197.2+596)로 뒤로가기·영상 재생·잠금 후 타이머·비행기 모드·서버 명령 0을 확인했다.
- 개체·커뮤니티 사진(사용자가 나중에 채운다 — `DemoMedia`).
- 옛 `/design-test` 삭제(별도 후속).
