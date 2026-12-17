# 독립 검수 결과 (Claude 2관점 — 이종 아님)

대상: `docs/superpowers/plans/2026-12-17-demo-browse.md`(커밋 `1eb0d9b5` 초안)
목표: 로그인 '둘러보기'로 비로그인 사용자가 4탭을 데모 데이터로 체험한다. 실제 서버 쓰기는 0건이다.

## 요약
- A(반대 측): 21건, B(4렌즈): 25건. 공통 지적 11건.
- 메인이 실물로 확인한 것:
  - `control_log.dart:163`(status·result 필터), `:181-182`(source)
  - `cage_control_grid.dart:73, 452`(loadingKey), `:194-216`(온열매트 타일, 허브가 아니면 비활성)
  - `signup_screen.dart:255`(`context.pop()`)
  - `keep_screen_on.dart:40`(`screenWakeLockProvider`)
  - Flutter `IndexedStack`이 `Visibility(maintainAnimation: true)`로 감싸는 것
  - `tools/git-hooks/pre-push:64-70`(lib 변경이 있는데 버전을 올리지 않으면 차단)
  - 기준일 10-09의 무효 칸은 07:30 하나(운영 DB 읽기 전용 조회)

## 🔴 두 관점 공통 — 수정

1. **commands fixture 칸이 모자라 제어 기록이 비게 된다.** `status`·`source`·순서 키를 넣는다. `expired`는 `result` 값이다(10-03 12:09:12 행은 `status=acked, result=expired`). A가 "status 값"이라 한 것은 틀렸지만, 칸이 빠졌다는 결론은 맞다.
2. **텔레메트리 fixture에 `sample_count`·`t_a_count`·`h_a_count`가 빠졌다.** 없으면 일 평균이 `--`로 보인다. → 넣는다.
3. **온열매트(fan2 히터) 타일이 계획에 없다.** 라벨 목록도 실제와 다르다. → 실제 순서(환기팬·분무·온열매트·LED)로 고친다. 온열매트는 기준 사육장이 허브가 아니므로 실제 앱처럼 '비활성'으로 그리고, 누르면 실제와 같은 '사용할 수 없는 기능' 안내를 띄운다. 데모에 히터 켜기 진입점은 생기지 않는다.
4. **`_DeviceTile`이 `CageControlGrid.loadingKey`를 참조한다.** 그대로 옮기면 격리 가드에 걸린다. → 키를 `CageDeviceTile.loadingKey`로 옮기고, `CageControlGrid.loadingKey`는 그 값을 가리키게 둔다(`control_pending_test.dart:75` 유지).
5. **오늘 그래프·최고최저·제어 기록에 미래 시각이 섞인다.** → `now`에서 자른다. 실제 앱의 `env_detail_providers.dart:55-57`과 같은 규칙이다.
6. **주 차트는 월요일 시작 달력 주인데, 7일 fixture와 어긋난다.** → 실제 앱처럼 이번 주는 월~오늘만 차게 두고, 지난주로 넘기면 나머지가 보인다. 테스트는 `now`를 고정한다.
7. **가입 유도에서 `context.go('/signup')`을 쓰면 가입 화면의 `pop()`이 깨진다.** → `context.go('/login')` 뒤에 `context.push('/signup')`. 데모를 떠나 [로그인, 가입] 스택이 된다.
8. **IndexedStack에서 숨긴 탭의 영상·화면 꺼짐 방지가 계속 돈다.** 모두 누르기 테스트도 숨긴 탭 위젯을 찾는다. → 탭마다 `Offstage` + `TickerMode(enabled: 보이는 탭)`로 감싼다. 영상은 TickerMode가 꺼지면 멈춘다.
9. **로그인 배치 변경이 CTA 하나로 끝나지 않는다.** → `signup.top` 752→708, `ctaReserved`에 +44, 글자 2.0배 로그인 케이스도 재확인한다.
10. **`RedesignTabHeader` 관리 버튼은 4항목 팝업 메뉴다.** → `onManageTap`이 있으면 메뉴 없이 버튼이 바로 콜백을 부른다고 정한다.
11. **번들 파일명·내용에 실제 기기 ID가 들어간다.** → 파일명은 `assets/demo/cage_week.json`, 내용에서 id류 칸을 뺀다. 출처는 레포의 SQL 주석과 계획서에만 남긴다.

## 🟡 단독 지적 — 채택/기각

- (A) **pre-push가 Task 1의 첫 lib push를 막는다** — 채택. Task 1에서 버전을 `0.194.0+578`로 올린다. CHANGELOG는 같은 브랜치의 Task 9에서 쓴다(병합은 한 번).
- (A) **기준일 10-09에는 제어 명령이 없어 '환경 상세에 분무 시각이 보인다'가 성립하지 않는다** — 채택. 상세에 날짜 이동(7일 안)을 두고, 오늘은 '기록 없음', 어제(10-08)는 분무 2회로 고친다. 기준일을 10-08로 바꾸는 대안은 사용자 결정으로 올린다.
- (A) **파일을 받기 전에는 `DemoMedia.clips`가 비어 `.first`가 StateError** — 채택. 폴백은 배경색이고, 클립 0개면 카메라 탭은 빈 상태를 그린다. 0개 테스트를 추가한다.
- (A) **SQL 실행 주체** — 채택. fixture 추출(Task 2 Step 1)은 Supabase MCP가 있는 메인이 한다. Implementer는 JSON을 받는다.
- (A) **cage-control 규칙과 충돌** — 채택. `.claude/rules/cage-control.md`에 "데모는 명령을 보내지 않아 경유 대상이 아니다" 한 줄을 넣는다.
- (A) **부록 A의 '레오와크레'·26℃** — 채택. 크레스티드 범위의 문구와 닉네임으로 바꾼다.
- (A) **글자 크기 테스트 범위** — 채택. 데모 주요 화면 전부(홈·환경 상세·카메라·마이크레·커뮤니티)를 넣는다.
- (B) **금지 목록 방식 가드에 구멍이 있다**(flutter_blue_plus 등 미포함, `_provider.dart` 단수, `_controllers.dart`) — 채택.
  - 패키지는 **허용 목록**으로 바꾼다(flutter, flutter_riverpod, go_router, easy_localization, video_player, fl_chart, intl, collection, meta, wakelock_plus, shimmer, flutter_svg, 그리고 실제 import를 보고 확정).
  - 경로 금지에 `_provider.dart`·`_controllers.dart`를 더한다.
  - 예외는 `shared/providers/screen_wake_lock_provider.dart` 하나만 명시한다.
- (B) **모두 누르기 테스트가 "예외 0"만 보면 삼킨 쓰기를 못 잡는다** — 채택. HTTP 시도 횟수를 기록해 0인지 확인한다. 누르기는 매번 다시 찾고(보이는 것만), `ensureVisible`로 맞춘 뒤 누르고, 열린 모달·화면을 닫아 탭으로 돌아온다.
- (B) **실제 타일은 제어 시트를 여는데 데모는 바로 토글한다** — 사용자 결정으로 올린다. 합의(화면에서만 반영) 안이지만 체험이 실제와 다르다.
- (B) **`MockLivePlayer` 재사용** — 부분 채택. 같은 패턴(무음 루프, 실패 폴백, TickerMode 정지)을 데모 위젯으로 만든다. `dev/design_lab`에서 import하지 않는다(그 폴더는 정리 후보).
- (B) **범위가 크다 → 단계 분할** — 채택. Task 5 뒤에 체크포인트를 둔다(홈·환경 상세 캡처를 사용자 확인). 카메라 클립 재생은 시크바 없는 전체 화면 반복 재생으로 줄여, 시크바·컨트롤러 규칙 재구현을 피한다.
- (B) **마이크레 활동 데이터 복사는 고비용이고 다른 계정이 섞인다** — 채택. 추천을 '그래프 없이 프로필만'으로 바꾼다.
- (B) **`/design-test`와 공개 mock이 두 갈래가 된다** — 사용자 결정으로 올린다(데모 병합 뒤 옛 랩 삭제를 후속 작업으로).
- (B) **Review Focus 5(로그인 사용자 딥링크)의 실익이 낮다** — 채택. "데모 중 다른 경로로 로그인 상태가 되면 뒤로가기 → /login → /home redirect" 흐름으로 바꾼다.
- (B) **초기 액추에이터 상태의 근거** — 채택. `telemetry_30m`에는 상태 칸이 없다. 10-09 직전의 마지막 팬·LED 명령이 10-06 00:01 `led_off`·`fan_off`(acked, ok)라 꺼짐으로 둔다는 추론을 명시한다.

## 💡 직관 질문 답변
- **삭제 가능:** 마이크레 활동 복사 파이프라인, 데모 전용 시크바 플레이어. 둘 다 이번 계획에서 뺐다.
- **최대 리스크:** 첫인상이 '고장 난 앱'처럼 보이는 것. 평균 `--`, 빈 기록, 미래 그래프가 원인이다. → 🔴 1·2·5·6과 체크포인트로 막는다.
- **먼저 프로토타입:** 실제 칸을 담은 fixture를 실제 순수 함수에 통과시켜 데모 홈·환경 상세를 13 mini에서 캡처한다. → Task 2·5 순서와 체크포인트가 이것이다.

## ❔ 확인 못 한 것
- 위젯 테스트에서 `VideoPlayerController.asset().initialize()`가 바로 실패하는지, 끝없이 기다리는지. Task 5 첫 실행에서 확인하고, 대기라면 테스트에서 영상 위젯을 주입으로 바꾼다.
- 사육장 5가 허브인지. 온열매트 표시가 이것에 달렸다. 구현 전에 `devices.capabilities`를 읽기 전용으로 확인한다.
- 기기 ID 노출의 보안 영향. 번들에서 빼는 것으로 대응해 판단을 미룰 필요가 없어졌다.
