---
paths:
  - "lib/features/demo/**"
  - "assets/demo/**"
  - "tools/demo/**"
  - "test/features/demo/**"
  - "lib/features/auth/presentation/login_screen.dart"
  - "lib/features/home/presentation/widgets/device_sheet_parts.dart"
  - "lib/features/home/presentation/widgets/schedule_switch.dart"
---
# 둘러보기(데모) 규칙

경위·수치·날짜: `docs/contracts/demo-browse.md`.

- **데모에서 실제 서버로 가는 쓰기는 한 건도 나가면 안 된다**(특히 `commands` INSERT·히터 명령). `test/features/demo/demo_isolation_test.dart`(import 추적)와 `support/tap_all.dart`(HTTP 시도 0)가 지킨다. 가드를 고쳐서 통과시키지 않는다. 허용 패키지·예외 경로를 늘려야 하면 이유를 주석으로 남긴다.
- 데모는 실제 화면에 분기를 넣지 않고 `lib/features/demo/`에 따로 만든다. 실제 위젯을 재사용하려면 그 위젯이 provider·Repository·`/data/`를 import하지 않아야 한다. 필요하면 겉모양 부품을 provider 없는 파일로 분리한다(예: `device_sheet_parts.dart`·`schedule_switch.dart`). 공유 부품을 고치면 실제 화면과 데모가 함께 바뀐다.
- 히터 켜기 진입점을 만들지 않는다. 데모에 릴레이 히터(`heater_on`)는 없고, 온열 매트(fan2)는 화면 속 상태만 바뀐다.
- 데모 상태는 `demo_state.dart`(autoDispose)에만 둔다. 저장하지 않으므로 나가면 처음 상태로 돌아간다.
- 데모 온습도·제어 기록은 합성 30일 데이터다(사용자 결정). `assets/demo/cage_month.json`을 손으로 고치지 않고 `tools/demo/generate_demo_cage.py`를 고쳐 다시 만든다. 이 예외는 데모에만 적용되고, 실제 데이터에 임의 수치를 채우지 않는 규칙은 그대로다.
- 하이라이트·북마크는 영상 파일 이름으로 가리킨다(`DemoMedia.highlightVideos`·`bookmarkVideos`). 번호로 바꾸지 않는다. 시각을 모르는 값은 지어내지 않는다(북마크 입구 '업데이트 정보 없음').
- 데모 안 이동은 `/demo/...` 아래에서만 한다. 새 데모 화면은 `buildDemoRoute()`에 등록하고 `test/design/text_scale_overflow_test.dart`에 추가한다.
