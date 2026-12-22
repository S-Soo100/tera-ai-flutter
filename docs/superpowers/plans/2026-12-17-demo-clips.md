# 둘러보기 영상 추가 + 하이라이트·북마크 화면 Implementation Plan

> **구현 방식 (CAOF):** 이 계획을 task 단위로 구현한다. Critical 트랙(새 화면·라우트, 파일 4개 이상)이라 Implementer(`flutter-dev`) 분리, 메인이 diff·테스트를 직접 확인한다. 영상 압축(Task 1 Step 3)은 눈으로 확인할 일이 많아 메인이 한다. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 둘러보기 카메라 탭에 실제 사육 영상 8개를 더하고(총 9개), 하이라이트·북마크 입구 카드가 가입 모달 대신 데모 전용 하이라이트(4개)·북마크(3개) 화면을 열게 한다.

**Architecture:** 영상은 기존 데모 영상과 같은 규격(촬영 시각 띠를 잘라낸 1048×720)으로 압축해 `assets/demo/`에 번들한다. `DemoMedia.clips` 항목에 촬영 시각(원본 화면에 찍힌 시각을 읽은 값, const 문자열)을 더하고, 하이라이트·북마크는 그 목록의 순번 목록이다. 두 화면은 데모 폴더의 새 화면 하나(`DemoClipCollectionScreen`, 종류 enum)로 만들고, 칸을 누르면 기존 `/demo/clip/:index` 플레이어를 연다. provider·서버 접근 없음(격리 가드 그대로 통과).

**Tech Stack:** Flutter, GoRouter, video_player(기존 플레이어 재사용), ffmpeg.

**Spec:** 없음 — 사용자 요청(2026-12-17): "카메라탭에서 보일 영상만 몇개 추가하면 되겠다. 그리고 하이라이트랑 북마크도 추가할 영상으로 적당히 구성해봐. 이 폴더에서(`/Users/baek/도마뱀사진영상/02_동영상/`)". 앞선 데모 계획서 `docs/superpowers/plans/2026-12-17-demo-browse.md`(격리 원칙). 검수 결과 `docs/superpowers/plans/2026-12-17-demo-clips-review-final.md`.

## 가정

- 확인: 원본은 1280×960 약 60초 mp4, 아래 80px 띠에 촬영 시각이 찍혀 있다. 백스크린 원본은 카메라가 거꾸로 달려 화면 전체가 180° 뒤집혀 있고 시각 띠가 위에 거꾸로 있다.
- 확인: 기존 `drinking.mp4`(1048×720, 160KB)는 `물마심2.mp4`의 약 20초 지점부터 10초를 아래 80px 잘라(`crop=1280:880:0:0`) 줄인 것이다(PSNR 비교 최고 44dB, 썸네일에 시각 띠 없음). 촬영 시각 2026-09-28 19:46.
- 확인: 시험 압축(띠 미절단) 8개 합계 약 1.4MB(카메라낼름 488KB 최대, 나머지 92~160KB), 썸네일 28~64KB.
- 확인: 실제 북마크 카드 머리 `"yyyy. MM. dd · 오전/오후 h:mm"`, 썸네일 높이 180·r12·간격 20, 상단 여백 24, 좌우 12, 본문은 `SafeArea(top:false)`(`bookmarks_screen.dart:109,243,327`). 실제 하이라이트는 밤 묶음 머리 + 3열 `ClipGrid`, 실제 카메라 탭 목록은 최신순.
- 확인: `DateTime`은 const가 아니다 — 촬영 시각은 const 문자열로 둔다(검수 공통 지적).
- 확인: `tapEverythingInDemo`는 독 탭만 돌고 하위 화면을 바로 pop한다 → 새 화면은 칸별 명시 테스트로 검증한다(검수 공통 지적).
- 미확인: 없음.

## 선택지와 추천

1. **영상 구성(추천안)** — 목록 순서는 실제 카메라 탭처럼 촬영 최신순. 시작 초는 3초 간격 미리보기로 도마뱀이 움직이는 구간을 골랐고, 촬영 시각은 그 구간 시작 프레임의 시각 띠를 읽은 값(분 단위)이다.

   | 순번 | 원본 | 시작(초) | asset 이름 | 촬영 시각 | 하이라이트 | 북마크 |
   |---|---|---|---|---|---|---|
   | 0 | 줄타기_1119.mp4 | 0 | rope_climb | 2026-11-19 06:43 | ✅ | |
   | 1 | 줄타는거1.mp4 | 33 | rope_walk | 2026-11-19 04:32 | | |
   | 2 | petcam-ae1c72ef….mp4 | 15 | hanging | 2026-10-25 21:09 | ✅ | |
   | 3 | 카메라낼름_1007.mp4 | 44 | camera_lick | 2026-10-07 01:47 | ✅ | |
   | 4 | 물마심1.mp4 | 42 | drinking_2 | 2026-09-30 19:35 | | ✅ |
   | 5 | 물마심2.mp4 (기존 drinking, 그대로) | 약 20 | drinking | 2026-09-28 19:46 | | ✅ |
   | 6 | petcam-d04be27d….mp4 | 36 | wall_climb | 2026-09-24 05:23 | | ✅ |
   | 7 | 백드리프트.mp4 | 0 | back_drift | 2026-09-23 22:54 | | |
   | 8 | 0826 백스크린에파고들어가는거.mp4 | 6 | backscreen | 2026-08-26 00:29 | ✅ | |

   - 하이라이트 `[0, 2, 3, 8]`: 실제 정책(밤 20:00~08:00 영상만)에 맞는 밤 영상, 최신순.
   - 북마크 `[4, 5, 6]`: 북마크한 순서(가정) — 물 마시기 2개와 벽 타기.
   - 뺀 것: 시각이 안 보이거나 도마뱀이 잘 안 보이는 원본(싸움·추락·머리박기·자율급여·쳇바퀴·T2* 다수), 화면 녹화 .mov.
   - 라이브 루프(`DemoMedia.liveLoop`)는 `drinking.mp4` 그대로.
2. **촬영 시각 띠** — (A, 추천) 기존 영상처럼 잘라낸다. 9개 규격·비율이 같아지고, 화면 속 날짜와 데모 날짜가 부딪히지 않는다. (B) 남긴다(기존 영상만 띠 없음).
3. **북마크 카드 머리** — (A, 추천) 원본에 찍힌 실제 촬영 시각을 실제 앱 형식으로. 지어낸 시각이 아니다. (B) 머리 없이 썸네일만.
4. **하이라이트 화면 머리** — (A, 추천) 머리 없는 3열 그리드 하나. 실제 묶음 머리("어젯밤")는 실제 촬영 날짜와 어긋난다. (B) 촬영 밤마다 묶음(4묶음 × 1개).
5. **입구 카드 부제** — 하이라이트: "새 하이라이트"(실제는 안 본 묶음이 있을 때만 뜨지만 데모는 늘 뜬다). 북마크(실제는 북마크한 시각 기준인데 데모엔 그 시각이 없다): (A, 추천) "업데이트 정보 없음" — 지어내지 않는다. (B) "업데이트 오늘" — 방금 저장했다는 가정(검수 A가 지어낸 시각이라 반대).
6. **플레이어** — 기존 데모 플레이어(무음 반복, 1개 재생) 그대로. 다음 영상 넘김·북마크 버튼 없음(앞 계획서 결정 유지).

## 실패 시나리오

- 압축 결과가 크다 → 영상 1개 600KB 상한(넘으면 `-crf 30`), 합계(영상+썸네일) 3MB를 넘으면 멈추고 보고.
- 썸네일에 도마뱀이 안 보인다(카메라낼름은 1초 지점이 렌즈 근접 흐린 면) → 메인이 썸네일을 눈으로 보고 영상별로 `-ss`를 바꾼다.
- 백스크린을 180° 돌린 뒤 장면이 이상하다 → 돌린 프레임을 확인하고, 이상하면 이 영상을 빼고 보고.
- 칸 순번과 재생 순번이 어긋난다 → 테스트가 칸 → `/demo/clip/<매핑 순번>`을 순번이 다른 칸들로 확인한다.
- 새 화면이 실제 provider를 끌어온다 → 격리 가드가 잡는다. 가져오는 실제 위젯은 `CrecamDetailHeaderArea`·`CrecamDetailTopBar`·`ClipGrid`와 `shared/domain/am_pm_time.dart`뿐(검수 B가 provider 없음 확인).
- 촬영 시각을 시간대 변환하다 틀린다 → 시간대 없는 벽시계 문자열을 `DateTime.parse`(로컬)로 읽어 그대로 형식화한다.

## 유저 체험 시뮬레이션

로그인 화면에서 둘러보기 → 카메라 탭. 라이브 아래 입구 카드 "하이라이트 · 새 하이라이트", "북마크 영상 · 업데이트 정보 없음". 아래 3열 그리드에 영상 9칸(줄 타기, 매달리기, 카메라 핥기, 물 마시기…), 영상 안에 날짜 띠는 없다. 칸을 누르면 그 영상이 무음으로 반복 재생되고 닫기로 돌아온다. 하이라이트 카드를 누르면 상단바 "하이라이트"와 뒤로 버튼, 그 아래 3열 4칸(밤 영상). 칸을 누르면 그 영상 재생. 북마크 카드를 누르면 상단바 "북마크", 카드 3장이 세로로: 머리 "2026. 09. 30 · 오후 7:35" + 넓은 썸네일, 마지막 카드는 홈 인디케이터에 붙지 않는다. 누르면 재생. 어디서도 가입 모달이 뜨지 않고 서버 요청은 없다. 뒤로는 카메라 탭으로.

## 근본 원인·전후 동작

- 전: 카메라 탭 영상 1개, 하이라이트·북마크 카드는 "업데이트 정보 없음"/"아직 없어요"이고 누르면 가입 모달.
- 후: 영상 9개(최신순), 두 카드는 데모 화면을 연다(위 시뮬레이션).

## 검증 방법

- `flutter analyze` 에러 0(기존 info 7개 외 새 이슈 0).
- `flutter test test/features/demo test/design/text_scale_overflow_test.dart test/regression` 통과, `flutter test` 전체 통과.
- 시뮬레이터(iPhone 17e, 로그아웃 상태): 카메라 탭 9칸·두 카드 부제, 하이라이트 4칸·북마크 3장, 칸 재생 몇 개, 뒤로 — 캡처해 사용자에게 보낸다.
- 압축 결과 크기 표와 썸네일 한 장 모음을 보고에 붙인다.

## 사용자가 정할 것

- 영상 구성 표(선택지 1) — 추천안대로 할지, 빼거나 더할 영상.
- 선택지 2~5 — 추천: 2A·3A·4A·5A.

## Global Constraints

- 압축: `ffmpeg -nostdin -ss <시작> -i in -an -vf "crop=1280:880:0:0,scale=-2:720" -c:v libx264 -crf 28 -t 10 -movflags +faststart out.mp4` → 1048×720. 백스크린만 `-vf "hflip,vflip,crop=1280:880:0:0,scale=-2:720"`. 썸네일: 압축본에서 `-ss <초> -frames:v 1 -q:v 4`(기본 1초, 도마뱀이 안 보이면 조정). 기존 `drinking.mp4`·`drinking_thumb.jpg`는 건드리지 않는다.
- 하드코딩 문자열·색 금지(`'key'.tr()`, `context.glass`). 쓸 키는 모두 ko.json에 있다(`crecam_highlights_title`, `crecam_bookmarks_title`, `crecam_highlights_new`, `crecam_update_unknown`).
- `CircularProgressIndicator` 금지. 영상 재생은 기존 `DemoClipPlayerScreen`만.
- 데모 안 이동은 `/demo/...`만(실제 `/crecam/...` 금지).
- `lib/` 변경 → `pubspec.yaml` minor 올림(feat), `CHANGELOG.md`에 한글 항목.
- 건드리지 않는 것: 실제 `HighlightsScreen`·`BookmarksScreen`·`CrecamScreen`, `DemoClipPlayerScreen` 재생 동작, `DemoLiveLoop`, 홈·제어 시트, `tap_all.dart`.

## Review Focus

1. 칸 순번 ↔ 재생 순번 — 하이라이트 `cellKey(1)`→`/demo/clip/2`, `cellKey(3)`→`/demo/clip/8`, 북마크 `cellKey(1)`→`/demo/clip/5`(순번 그대로·+1 버그와 구별) → Task 2 `collection cells open mapped clips`.
2. 두 화면 모든 칸·뒤로를 실제로 눌러도(빗맞으면 실패) 서버 요청 0, `/demo` 밖으로 안 나감 → Task 2 같은 테스트.
3. 글자 크게(2.0)에서 북마크 머리·입구 카드 부제가 넘치지 않는다 → Task 2 `text_scale_overflow_test.dart`.
4. 번들 경로·순번 표 무결성 → Task 1 기존 `media paths exist in bundle` 확장.
5. 북마크 마지막 카드가 홈 인디케이터에 붙지 않는다(SafeArea) → 시뮬레이터 캡처.

---

### Task 1: 영상 압축·번들, `DemoMedia` 확장

**Files:**
- Create: `assets/demo/videos/{rope_climb,rope_walk,hanging,camera_lick,drinking_2,wall_climb,back_drift,backscreen}.mp4`, `assets/demo/images/<같은 이름>_thumb.jpg`
- Modify: `lib/features/demo/domain/demo_media.dart`, `lib/features/demo/presentation/demo_camera_tab.dart`(타입·클래스 주석), `lib/features/demo/presentation/demo_clip_player_screen.dart`(타입)
- Test: `test/features/demo/demo_fixture_test.dart`

**Context:**
- Depends on: 없음
- Produces:
  - `typedef DemoClip = ({String video, String thumb, String shotAt});` — `shotAt`은 `'2026-09-30T19:35'` 형식(시간대 없음, const).
  - `DemoMedia.clips: List<DemoClip>` const 9개, 위 표 순서.
  - `DemoMedia.highlightIndexes = <int>[0, 2, 3, 8]`, `DemoMedia.bookmarkIndexes = <int>[4, 5, 6]`(const).
  - `static DateTime shotTimeOf(DemoClip clip) => DateTime.parse(clip.shotAt);`
  - `firstThumbOf`는 `List<DemoClip>`을 받는다.
- Must know: 압축본·썸네일은 메인이 Step 3에서 만들어 둔다(구현자는 만들지 않는다). 카메라 탭 클래스 주석의 "촬영 시각이 없어 시간 머리줄을 두지 않는다"는 "촬영 시각은 북마크 머리에만 쓰고, 카메라 탭 그리드는 시간 머리줄 없이 최신순"으로 고친다.
- Acceptance: 아래 테스트 통과.

- [ ] **Step 1: 테스트** — 기존 `media paths exist in bundle`(demo_fixture_test.dart:148)에 더한다: `clips.length == 9`; `highlightIndexes`·`bookmarkIndexes` 각 값이 `0 <= i < 9`, 목록 안 중복 없음; 모든 `shotAt`이 `DateTime.tryParse` 성공; `clips`가 `shotTimeOf` 내림차순; `highlightIndexes`의 모든 촬영 시각이 20:00 이후 또는 08:00 이전.
- [ ] **Step 2: 실패 확인** — `flutter test test/features/demo/demo_fixture_test.dart` → FAIL.
- [ ] **Step 3 (메인): 압축** — 표의 시작 초로 Global Constraints 명령 실행, 썸네일 추출, 크기 표·썸네일 모음 확인(백스크린 회전 결과, 카메라낼름 썸네일 포함).
- [ ] **Step 4: `DemoMedia` 수정**과 타입 맞춤(Produces).
- [ ] **Step 5: 통과 확인** — `flutter test test/features/demo` → PASS.

### Task 2: 하이라이트·북마크 데모 화면과 입구 카드

**Files:**
- Create: `lib/features/demo/presentation/demo_clip_collection_screen.dart`
- Modify: `lib/features/demo/presentation/demo_camera_tab.dart`(카드 onTap·부제, `_DemoClipCell`을 공개 `DemoClipThumbCell`로), `lib/core/router/app_router.dart`(`buildDemoRoute` 하위 `highlights`·`bookmarks`)
- Test: `test/features/demo/demo_camera_test.dart`, `test/design/text_scale_overflow_test.dart`

**Context:**
- Depends on: Task 1
- Consumes: `DemoMedia.clips`, `highlightIndexes`, `bookmarkIndexes`, `shotTimeOf`, `DemoClipPlayerScreen.pathFor(int)`, `DemoClipPlayerScreen.closeKey`
- Produces:
  - `enum DemoCollection { highlights, bookmarks }`
  - `DemoClipCollectionScreen({super.key, required DemoCollection kind})` — 목록은 `DemoMedia`에서 직접 읽는다(주입 파라미터 없음).
  - `static String pathFor(DemoCollection kind)` → `/demo/highlights`, `/demo/bookmarks`
  - `static Key cellKey(int position)` = `ValueKey('demo_collection_cell_$position')`, `static const backKey = Key('demo_collection_back')`(`CrecamDetailTopBar.leadingKey`로 넘긴다)
- Must know:
  - 틀: `Scaffold(backgroundColor: glass.wallpaper)` + `CrecamDetailHeaderArea(child: CrecamDetailTopBar(title: …, leadingKey: backKey))`(달력·선택 버튼 없음, 뒤로는 기본 pop) + `Expanded(SafeArea(top: false, child: 본문))`.
  - 제목: `crecam_highlights_title` / `crecam_bookmarks_title`.
  - 하이라이트 본문: 좌우 12, 위 24, 아래 24, `ClipGrid` 3열, 칸은 `DemoClipThumbCell`.
  - 북마크 본문: `ListView.separated` 패딩 (12,24,12,24), 간격 20. 카드 = 머리 Text(`DateFormat('yyyy. MM. dd').format(t)` + ` · ` + `formatAmPmTime(t)`, 스타일은 실제 `_BookmarkCard` 머리를 그 파일에서 확인해 복제) + 8 + 높이 180 `ClipRRect(r12)` 썸네일(`BoxFit.cover`, 실패 시 `DemoClipThumbFallback`). 카드 전체가 누름 영역.
  - 칸·카드 누름 → `context.push(DemoClipPlayerScreen.pathFor(indexes[position]))`.
  - 입구 카드: 하이라이트 부제 `crecam_highlights_new`, 북마크 부제 `crecam_update_unknown`(선택지 5A). onTap → `context.push(DemoClipCollectionScreen.pathFor(...))`. 가입 모달 호출 제거(안 쓰게 된 import도).
  - 기존 테스트 `highlight card opens signup modal`은 새 동작 테스트로 바꾼다.
- Acceptance: 아래 테스트 통과, analyze 새 이슈 0.

- [ ] **Step 1: 테스트** (`demo_camera_test.dart`)
  - `entry cards open demo collections`: 카드 부제(`crecam_highlights_new`, `crecam_update_unknown`) 확인 → 하이라이트 카드 → `routerTopPath == '/demo/highlights'`, `cellKey(0..3)` 있음, `cellKey(4)` 없음, 가입 모달 없음 → `backKey` → `/demo`. 북마크 카드 → `/demo/bookmarks`, 카드 3장, 첫 카드 머리 = `'2026. 09. 30 · ${formatAmPmTime(DateTime(2026, 9, 30, 19, 35))}'` → `backKey` → `/demo`.
  - `collection cells open mapped clips`(네트워크 로그 설치): 두 화면 각각 모든 칸을 `ensureVisible` 후 `tester.tap`(warnIfMissed 기본값) → `routerTopPath == '/demo/clip/${매핑 순번}'` → `closeKey`로 닫고 컬렉션 경로로 돌아옴. 특히 하이라이트 `cellKey(1)`→`/demo/clip/2`, `cellKey(3)`→`/demo/clip/8`, 북마크 `cellKey(1)`→`/demo/clip/5`. 끝에 `network.attempts` 비어 있음.
  - 카메라 탭 그리드: 9칸, `clipKey(8)` 누름 → `/demo/clip/8`.
  - `text_scale_overflow_test.dart`: 두 화면을 2.0 배율로 그려 overflow 예외 없음(기존 데모 케이스 형식).
- [ ] **Step 2: 실패 확인** — `flutter test test/features/demo/demo_camera_test.dart` → 새 테스트 FAIL.
- [ ] **Step 3: 구현** — 위 Produces·Must know.
- [ ] **Step 4: 통과 확인** — `flutter test test/features/demo test/design/text_scale_overflow_test.dart test/regression` → PASS, `flutter analyze` 새 이슈 0.

### Task 3: 버전·패치노트·전체 확인 (메인)

- [ ] `pubspec.yaml` 0.196.0+592(병합 직전 main보다 위인지 확인 — 다른 세션이 먼저 병합하면 한 칸 위로), `CHANGELOG.md` `### 추가` 한글 항목.
- [ ] `flutter test` 전체 통과.
- [ ] 시뮬레이터 확인·캡처 → 커밋·push·`tools/worktree.sh finish feat/demo-clips`.
