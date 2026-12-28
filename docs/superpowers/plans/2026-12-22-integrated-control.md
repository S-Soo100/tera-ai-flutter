# 통합제어 Implementation Plan

> **구현 방식 (CAOF):** Critical(새 화면·새 시트·서버 의존, lib 20개 이상). task마다 Implementer(`flutter-dev`)가 구현하고 메인이 diff·테스트를 확인한다. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 사육 모듈이 2대 이상인 사용자가 홈에서 모든 사육장을 카드로 보고, 환기팬·분무·온열 매트·LED를 한 번에 켜고 끄고, 여러 사육장에 같은 예약을 걸 수 있게 한다. 개별 제어 시트도 같은 새 디자인으로 바꾼다.

**Architecture:** 명령과 예약은 지금처럼 기기별로 한 건씩 보내고 앱이 결과를 모은다(일괄 명령 API 없음). 한 번의 일괄 실행은 `commands.source_id`(앱이 만든 uuid)로 묶는다. 예약은 사육장마다 따로이고, 일괄 예약 목록은 내용이 같은 것을 앱이 모아 그린다(R20). 새 시트·홈·예약 화면은 새 파일로 만들고 출시 스위치 하나(`integratedControlProvider`)로 옛 화면과 바꾼다. 스위치가 꺼진 앱은 지금과 똑같이 동작한다.

**Tech Stack:** Flutter, Riverpod, GoRouter, Hive, easy_localization, Supabase(Realtime·`commands` 직결), terra-server REST(예약·설정).

**Spec:** `docs/superpowers/specs/2026-12-22-integrated-control-figma-v2.md`(§0 결정 R1~R27이 최우선, 미정 D7은 확인 목록 D 표). 수치 원본 `docs/design-audits/2026-12-22-integrated-control/figma-structure.md` + `figma/*.png`. 앱 기본안 A1~A9·B1~B9 `docs/handoffs/2026-12-22-integrated-control-designer-questions.md`. 서버 요청 S1~S3 `docs/handoffs/2026-12-22-integrated-control-server-request.md`.

## 가정

- 확인:
  - `commands`에는 이미 `source_id uuid`(FK 없음)가 있고 INSERT RLS는 기기 소유와 `issued_by`만 본다. `source` CHECK에는 `bulk`가 없다(2026-12-22 운영 조회).
  - 예약이 낸 명령은 `source='schedule'`(재부팅 복원 `'restore'`) + `source_id = schedules.id`다. 최근 30일 두 종류 모두 `source_id` 누락 0건. → "예약 작동 중"은 시간 추정이 아니라 **그 기능의 최신 유효 명령이 예약이 낸 켜기이고 기기가 켜져 있음**으로 판정한다.
  - `schedules`에는 묶음 컬럼이 없다. 켜진 예약은 팬 3대·LED 2대·분무 15대뿐이고, 꺼 둔 팬 예약이 93쌍 있다.
  - 온열 매트를 쓰는 새 허브는 7대이고 상한은 모두 12시간이다.
  - 2대 이상 계정 17개(2대 11, 3대 3, 6·9·15대 각 1) + 시험용으로 보이는 96대 1개.
  - `/home/routines`는 셸 밖 최상위 라우트라 독이 없고, `/home`은 셸 안이다(`app_router.dart:275`, `:666`).
  - 헤더 슬라이더 아이콘은 지금 헤더의 기기 관리 버튼과 같은 아이콘이다(`FigmaIcons.management` = `discover_tune`). 동작도 그대로 둔다.
  - `Schedule.daysOfWeek`는 1=월…7=일, `nextRunAt`은 로컬 시각이다.
- 미확인(괄호는 확인하는 곳):
  - `fan_on`·`fan2_on`이 10분 단위가 아닌 `duration_ms`(예: 남은 37분 12초)를 받는가(Task 0 실기). → **`fan_on`은 받는다**(97초 → 97.6초에 꺼짐, 2026-12-23). `fan2_on`은 시험하지 않았다.
  - terra-server가 `source='manual'`인 명령의 `source_id`를 무시하는가(서버 회신. S2 배포 뒤에는 `bulk`를 쓰므로 상관없어진다).
  - 작동 중인 예약의 스위치만 끄면 기기가 켜진 채 남는가. 코드 규칙(on/off 두 행을 함께 끔)에서 추론했다(Task 0 실기). → **켜진 채 남는다**(2026-12-23).
  - 같은 분에 끄기·켜기 예약이 겹칠 때의 순서(서버 회신). 앱은 맞닿은 구간을 겹침으로 보지 않는다.
  - Realtime 채널 수 한도. 기기마다 2개를 쓰므로 15대면 30개 남짓이다. 사육 모듈이 30대를 넘는 계정(지금 96대 하나)은 카드 홈을 열지 않고 지금 홈을 쓴다(`kIntegratedHomeMaxModules = 30`).
  - 사용자가 켠 환기팬에 서버 자동 환기가 `fan_on`을 또 내는가. 내면 그 기기는 일괄 구성원에서 빠진다(Task 0에서 이력 조회). → 30일 2,072건 중 많아야 2건.

## 선택지와 추천

1. **출시 방법** — (A, 추천) `--dart-define=INTEGRATED_CONTROL=true`로만 켜지는 스위치 뒤에 만들고 묶음마다 main에 병합한다. (B) 다 끝날 때까지 브랜치에 둔다. 2026-09-18에 오래 둔 브랜치 때문에 재설계가 main에서 빠진 사고가 있었고, 홈·시트는 다른 작업도 자주 고친다. Q9(한 번에 출시)는 스위치를 마지막에 한 번 켜는 것으로 지킨다. (C) 개별 시트만 먼저 내고 카드 홈·일괄은 서버 S1~S3 뒤에 낸다. 서버를 기다리지 않아도 되지만 Q9를 바꾸는 일이라 추천하지 않는다.
2. **일괄 예약 저장** — (A, 추천) 기기별 REST로 따로 만든다(R20, 2026-12-23. 묶음 표시 `batch_id`는 쓰지 않는다). 일부 실패하면 성공한 사육장은 두고 실패한 사육장 이름을 보여 준다. 기기 하나의 on/off 짝은 지금의 되돌리기 규칙이 지킨다. (B) 서버에 트랜잭션 API를 요청하고 기다린다. 서버 일이 커지고, 일부만 저장된 상태도 기기별로는 온전해 위험하지 않다.
3. **일괄 실행의 소속** — (A, 추천) `source_id` 묶음. 다른 폰에서도 같고, 개별로 다시 조작한 사육장은 최신 명령이 바뀌어 저절로 빠진다. (B) 이 폰에만 기억. 재설치·다른 폰에서 사라진다.
4. **카드 영상** — **2026-12-23 사용자 결정: (B), 다른 폰이 보는 카메라는 사진만(스펙 R8·R9).** 아래 (B)의 두 문제는 Task 8의 자동 라이브 규칙으로 막는다. (A) 카드는 최근 영상 사진 + 재생 버튼. 누르면 그 카드만 그 자리에서 라이브가 되고, 다른 카드를 누르면 앞의 것은 사진으로 돌아간다. (B) 화면 가운데 카드가 저절로 라이브. 스크롤만 해도 연결이 카드마다 30초씩 남아 겹치고(`kWebRtcHiddenGrace`), 다른 폰이 보는 카메라에서 멈추면 '시청 기기 전환하기' 모달이 저절로 뜬다. (C) 모두 라이브. 데이터와 시청 제한 문제.
5. **카드 "이름 >"** — **2026-12-23 기획자 답: 그 사육장의 기존 홈을 연다(스펙 R18).** 이름·온습도가 있는 흰 박스 전체가 눌린다. 기존 홈 본문을 그대로 쓰므로 모듈 화면 설정·온습도 상세·예약 줄도 거기 있다. `device_detail_screen.dart`는 고치지 않는다. 왼쪽 위 뒤로가기로 새 홈에 돌아온다(R27). 크레캠만 있는 카드는 카메라 상세로 간다(D7).
6. **둘러보기(데모)** — (A, 추천) 출시 직전 task에서 데모 시트도 스테퍼로 바꾼다. (B) 옛 칩으로 둔다. 2026-12-17에 "실제 로그인된 것처럼"을 요청받았다.
7. **일부만 켜져 있을 때의 일괄 스위치** — **2026-12-23 기획자안으로 확정(스펙 R5·R6): 모두 켜져야 켜짐이고, 섞여 있으면 꺼짐이며 누르면 묻지 않고 모두 켠다.** 켜진 기기의 긴 타이머는 R6이 지킨다. 한계: 섞인 상태에서 한 번에 모두 끌 수 없다. 켜진 곳만 골라 끈다.

## 실패 시나리오

- **5대 중 1대만 거절·무응답** → 전체를 "켜짐"으로 말하지 않는다. "'레오파드 사육장' 기기 오류가 발생하여 4대만 실행합니다"(R15). 실패한 사육장은 묶음 구성원에 들지 않는다.
- **일괄 끄기 일부 실패** → 실패한 사육장 이름을 밝히고 **실행 기기를 끄지 못한 사육장으로 바꿔** 시트를 켜짐으로 둔다. 다시 누르면 그 사육장에만 끄기가 간다. 선택을 그대로 두면 섞인 상태라 "꺼짐"으로 보이고, 끄려고 누른 것이 모두 켜기가 된다. 연결이 끊긴 구성원은 끌 수 없으므로 "연결 끊김"으로 이름을 밝힌다. 켜진 온열 매트를 껐다고 믿게 하면 안 된다.
- **명령 이력 조회 실패**(타이머 중인지 모름) → 켜진 기능의 시간 조작은 잠그고 끄기는 연다. 시간 없음으로 간주해 시간 조작을 열지 않는다.
- **예약 목록 조회 실패** → '예약 없음'으로 그리지 않고 다시 시도를 보인다(지금 규칙). 즉시 일괄 켜기는 막지 않는다(겹침 안내만 빠진다). 예약 **저장**은 목록을 읽지 못한 사육장이 대상에 있으면 막고 이름을 밝힌다. 겹침을 모르고 저장하면 R4가 조용히 깨진다.
- **작동 중인 예약 중지에서 끄기 명령 실패** → 예약을 비활성화하지 않는다(끄기 예약까지 사라지면 계속 켜져 있다). "기기를 끄지 못해 예약을 그대로 뒀어요".
- **끄기는 됐는데 비활성화 실패** → 기기는 꺼졌고 예약은 남았다고 알린다.
- **새 예약 저장 뒤 옛 예약 삭제 실패(R4)** → 둘 다 남는다. 겹친 채 남았다고 알리고 목록을 다시 읽는다. 순서는 항상 새 예약 → (필요하면) 끄기 → 삭제다.
- **일괄 예약 수정이 일부만 성공·옛 버전 앱이 한 대만 수정** → 시각이 달라진 사육장은 다른 줄로 나뉘어 보인다. 대표 시각 하나로 뭉뚱그리지 않는다.
- **시트를 연 채 예약이나 다른 폰이 켬** → 켜짐/꺼짐이 바뀌는 순간 이력을 다시 읽어 '예약 작동 중' 잠금이 걸린다.
- **여러 사육장 예약의 폰 알림이 기기 수만큼 뜸** → 알림 id를 동작·시각·요일 기준으로 만들어 한 번만 울린다.
- **서버 S1~S3가 없는 채 스위치를 켬** → LED가 정한 시간에 꺼지지 않고, 겹친 예약이 실행되는데 화면은 "실행되지 않는다"고 말한다. → Task 10이 서버 확인 전에는 출시를 막는다.
- **온열 매트 여러 대를 '계속'으로** → 기본값이 '계속'이다(R2, 2026-12-23 사용자 결정). 일괄 켜기도 묻지 않고 바로 켠다.
- **스위치 꺼진 앱이 달라짐** → 기존 홈·시트·예약 테스트를 고치지 않고 통과해야 한다.

## 유저 체험 시뮬레이션

**사육장 1대**
1. 홈은 지금과 같다. 환기팬 타일을 누르면 새 시트가 열린다. [일반|예약], "실행 시간 〈 계속 〉", "꺼짐" 스위치, 선, 자동 환기.
2. 오른쪽 화살표를 누르면 계속 → 10분 → 30분 → 1시간 → 2시간 → 계속으로 돈다. 꺼져 있으면 값만 바뀐다. 스위치를 켜면 "켜짐 · 1h 59m 뒤 종료"가 되고 화살표와 시간이 흐려져 눌리지 않는다. 바꾸려면 끄고 다시 켠다.
3. '계속'으로 켰으면 화살표가 살아 있다. 30분으로 바꾸고 1.5초 두면 그 시간으로 다시 걸리고 잠긴다.
4. 예약이 도는 중에 열면 맨 위에 "예약 일정이 작동 중입니다" 카드가 있고 시간은 잠겨 있다. 스위치는 켜짐이고 끌 수 있다. 끄면 카드가 사라진다. 내일 예약은 그대로다.

**사육장 5대(4대 연결, 1대 꺼짐)**
5. 홈이 카드 목록이다. 위에 [전체 ⇅][크랑이네 사육장][레오파드 사육장]… 칩, 카드마다 최근 영상 사진·"이름 >"·온도·습도·아이콘 4개. 스크롤을 멈추면 화면 가운데 카드 하나만 사진이 라이브로 바뀐다. 가족이 다른 폰으로 보고 있는 카메라면 흐려진 사진 위에 "다른 기기에서 시청 중"과 [여기서 시청하기]가 보인다. 버튼을 누르면 이 폰에서 라이브가 나온다. 연결 안 된 사육장은 이름이 흐리고 아이콘이 눌리지 않는다. 하단 탭바는 없고 맨 아래에 "일괄 제어" 시트만 오르내린다(R26). 바를 아래로 밀면 제목 줄만 남는다.
6. [거실] 칩을 누르면 '전체'가 풀리고 거실 카드만 보인다. [레오파드]도 누르면 둘 다 보인다. 아래 일괄 제어 시트는 그대로 있고 "2/5 켜짐" 숫자도 바뀌지 않는다. '전체'를 누르면 카드가 모두 돌아온다. '전체'인 채 한 번 더 누르면 순서 변경 화면이다. 끌어서 바꾸고 뒤로 가면 저장돼 있다.
7. 카드의 환기팬 아이콘을 누르면 제목이 "크랑이네 사육장"인 개별 시트가 열린다. 이름과 온습도가 있는 흰 박스를 누르면 그 사육장의 기존 홈이 열린다. 여기에는 하단 탭바가 있고, 왼쪽 위 뒤로가기를 누르면 새 홈으로 돌아온다.
8. 일괄 제어에서 "환기팬 2/5 켜짐"을 누르면 "환기팬 일괄 제어" 시트다. 실행 기기 '전체 기기', 스위치와 글자는 꺼짐이다. 시간을 2시간으로 하고 스위치를 누르면 묻지 않고 모두 켠다. 꺼진 2대와 남은 시간이 30분이던 1대는 지금부터 2시간이 되고, '계속'으로 켜져 있던 1대는 그대로 둔다. 한 사육장에 1시간 뒤 시작하는 환기 예약이 있으면 "일괄 제어를 실행할까요? 일부 사육장의 기존 예약과…" 모달이 뜬다. [일괄 제어 실행]을 누르면 연결된 4대에 켜기가 나가고 잠시 로딩이 흐른 뒤 "켜짐 · 1h 59m 뒤 종료"가 된다.
9. 한 대가 응답하지 않으면 "'레오파드 사육장' 기기 오류가 발생하여 3대만 실행합니다"가 뜬다.
10. 1시간 뒤 다시 연다. "켜짐 · 59m 58s 뒤 종료". 실행 기기를 눌러 4번 사육장의 체크를 풀고 뒤로 가면 4번만 꺼지고 나머지는 남은 시간 그대로 돈다. 다시 체크하고 뒤로 가면 4번이 남은 59분만 돈다. 마지막 한 대의 체크는 풀리지 않는다. 온열 매트를 이렇게 더해도 묻지 않는다.
11. 온열 매트 일괄 시트는 '계속'으로 시작한다. 스위치를 누르면 묻지 않고 바로 켜진다. 이미 켜져 있던 사육장은 결과 안내에 "그대로 둠: 거실"로 나온다. 통합 허브가 아닌 사육장은 목록에 없다.
12. 분무 일괄은 3초/5초/9초를 고르고 [1회 분사 시작] → 2초 실행 취소 창 하나 → 모든 대상에 한 번씩 나간다.
13. LED도 실행 시간(30분·1·2·3시간·계속)을 고른다. 시간이 되면 서버가 끈다. 켜 둔 중에 밝기를 바꿔도 끝나는 시각은 그대로다.

**예약**
14. 일괄 시트의 [예약]에는 2대 이상에 걸린 환기팬 예약만 "12:00~15:30 / 매일 / 전체 / 자세히"로 보인다. [자세히]를 누르면 "크랑이 사육장, 레오파드 사육 ···, 거실"이 펼쳐진다.
15. [새 예약 추가]의 예약 기기는 일괄에서 오면 '전체', 개별에서 오면 그 사육장 1개다. 눌러서 바꿀 수 있다.
16. 저장할 때 3번 사육장에 겹치는 예약이 있으면 "예약을 저장할까요? '3번 사육장'에 이미 등록된 예약과 겹칩니다…" 창이 뜬다. 취소하면 편집기로 돌아온다. 확인하면 새 예약이 저장되고 3번 사육장의 옛 예약에서 겹치는 요일만 빠진다(매일 10~14시에 월요일 12~13시를 저장하면 옛 예약은 화~일로 남는다). 남는 요일이 없으면 옛 예약이 사라진다. 그 옛 예약이 일괄 예약이었다면 다른 사육장 것은 남는다.
17. 지금 도는 예약의 스위치를 끄면 기기가 먼저 꺼지고 예약이 꺼진다. 도는 예약 10:00~14:00을 12시에 10:00~18:00으로 덮으면 기기는 켜진 채 이어지고 18시에 꺼진다.
18. 홈의 "예약 설정 >"은 전체 화면 '기기 예약 설정'이고 [일괄 예약] 칩이 골라져 있다. 사육장 칩을 누르면 그 사육장의 예약이 모두 보인다. 여기서 끄거나 고치거나 지우면 그 사육장만 바뀐다.

## 근본 원인·전후 동작

- 전: 홈은 한 사육장만 보여 준다. 켜진 환기팬에서 다른 시간을 누르면 바로 다시 걸린다. 작동 중인 예약의 스위치를 끄면 기기는 그대로 둔다.
- 후: 2대 이상은 카드 홈. 타이머 중 시간은 잠긴다(끄고 다시 켜야 바뀐다, 1대 사용자도 같다). 작동 중인 예약을 끄거나 지우면 기기도 꺼진다.
- **사육장 1대 사용자에게도 바뀌는 것:** ① 켜진 환기팬의 시간을 바꾸려면 끄고 다시 켜야 한다(지금은 칩 한 번). ② 직전 값이 없을 때 환기팬 기본값이 30분에서 '계속'이 된다(Figma "실행 시간 디폴트: 계속", 이전 사용자 결정 30분을 바꾼다). ③ 직전 값이 없을 때 온열 매트 기본값도 가장 짧은 시간에서 '계속'이 된다.

## 검증 방법

- 자동: 각 task의 테스트. 묶음 병합 전 `flutter analyze` 에러 0 + `flutter test` 전체.
- 회귀: 스위치 꺼짐 상태의 기존 `test/features/home`·`test/regression`·`test/features/demo`가 **수정 없이** 통과.
- Figma 대조: 시트 4종 × 일괄/개별, 홈 카드 3종, 순서 변경, 예약 화면을 393 폭으로 캡처해 `figma-structure.md` 값과 표로 비교(`.claude/rules/figma-review.md`). 남은 차이는 보고한다.
- 시뮬레이터: 가짜 데이터 화면으로 체험 5~18. 실제 기기에 명령을 보내지 않는다.
- 사용자만 가능: 실기 2대 이상에서 ① 일괄 켜기·끄기 ② 남은 시간만큼 추가(임의 `duration_ms`) ③ 작동 중 예약 중지 ④ 온열 매트 ⑤ 한 대 전원을 뺀 채 실행 ⑥ S1~S3 배포 뒤 겹침 건너뛰기.
- 실기용 빌드: `flutter run --release --dart-define=INTEGRATED_CONTROL=true`(폰을 Mac에 연결). `tools/testflight.sh`는 dart-define을 받지 않으므로 출시 전 TestFlight로는 새 화면을 볼 수 없다.
- 코드 리뷰: 병합 묶음마다 `/code-review` 실행을 사용자에게 요청한다.

## 사용자가 정할 것

> **승인: 2026-12-22 사용자 "추천대로 승인".** 1(선택지 1~7 모두 A)과 2가 확정됐다. 3(실기 시험)은 2026-12-23 사용자가 기기를 지정해 끝냈고, 4(문서 전달)는 아직 답이 없다. Task 1~3은 Task 0 결과에 기대지 않으므로 먼저 구현한다. **Task 0 결과가 추론과 같아 Task 5·6을 시작할 수 있다**(`docs/design-audits/2026-12-22-integrated-control/RESULTS.md`).

1. 선택지 1~7. 추천은 모두 (A).
2. 사육장 1대 사용자에게도 바뀌는 것 두 가지("근본 원인·전후 동작")를 받아들일지. Figma 그대로다.
3. Task 0에서 내 기기 2대에 환기팬 시험 명령을 보내고 시험 예약 1개를 만들었다 지워도 되는지(어느 기기인지 지정).
4. 서버 요청서와 디자이너 확인 목록을 보내도 되는지. 내용은 두 초안 그대로다.

## Global Constraints

- 모든 제어 명령은 `lib/features/home/presentation/cage_control_actions.dart`를 거친다. 절대 명령만 쓴다(`*_toggle` 금지). 분무는 `duration_ms`만 보내고 OFF를 보내지 않는다.
- 릴레이 히터 켜기(`heater_on`) 진입점을 만들지 않는다. '온열 매트'는 fan2(`ScheduleDevice.cool`)다.
- LED 명령의 `duration_ms`는 `capabilities.led_timer_max_ms`가 있는 기기에만 싣는다. 없는 기기는 `ok`만 주고 꺼지지 않는다. 앱이 지연 OFF를 흉내 내지 않는다.
- 예약 쓰기는 REST(`ScheduleRepository`)만.
- 결과 안내는 `ControlFeedback`, 확인 모달은 `showVivaModal`, 로딩은 shimmer. 스낵바·`CircularProgressIndicator` 금지.
- 하드코딩 색·문자열 금지. 새 문구는 `assets/l10n/ko.json`. 글자 크기는 Figma 값 그대로.
- 시간 선택지(verbatim): 환기 10분·30분·1시간·2시간·계속 / 온열 매트 6시간·8시간·12시간·계속 / 분무 3초·5초·9초. 짧은 시간 → 긴 시간 → 계속 순서로 돈다. 기본값: 환기 계속, 온열 매트 계속, 분무 3초. 개별 시트는 저장된 직전 값이 있으면 그 값.
- 문구(verbatim): "예약 일정이 작동 중입니다" / "예약 일정을 중지하면\n즉시 작동 기능을 다시 사용할 수 있습니다" / "일괄 제어를 실행할까요?" / "일부 사육장의 기존 예약과 실행 시간이 겹칩니다. 기존 예약은 실행되지 않고 일괄 제어만 실행됩니다" / "실행 기기 선택" / "예약 기기 선택" / "기기 전원 꺼짐" / "전체 선택" / "전체 취소" / "자세히" / "숨기기".
- 계정 의존 provider는 `currentUserProvider.select((u) => u?.id)`만 watch한다. watch는 await 앞에서 한다.
- `lib/`를 바꾼 커밋은 `pubspec.yaml` build를 올린다. 명령 이력(`commands` 조회)은 제어 시트가 열려 있거나 예약을 쓰는 동안만 읽는다. 카드와 도크는 텔레메트리만으로 그린다.
- CHANGELOG는 병합 묶음마다 쓰되 스위치가 꺼진 기능을 "추가"로 적지 않는다("준비, 아직 보이지 않음").
- 구현하면서 화면·문구·동작을 새로 정하면 `docs/handoffs/2026-12-22-integrated-control-designer-questions.md`의 "구현하면서 앱이 먼저 정한 것" 표에 같은 커밋으로 덧붙인다(사용자가 나중에 기획자에게 묻는다).
- 건드리지 않는 것: `device_control_sheet.dart`·`cage_control_grid.dart`·`routine_settings_screen.dart`의 동작과 키(스위치 꺼짐 경로), 온습도 상세·모듈 화면 설정·LCD 이름 맞추기, 자동 환기·분무의 서버 계약, 운영 DB.

## Review Focus

1. 일괄 실행 중 한 사육장을 개별 시트에서 껐다가 일괄 시트를 연다: 그 사육장은 구성원에서 빠져 있고, 일괄 끄기가 다시 가지 않는다. (Task 5)
2. 시트를 연 채 기기가 오프라인이 됨: 대상에서 빠지고 "전체 기기"는 남은 기기를 뜻한다. 대상이 0대면 스위치가 잠긴다. (Task 5)
3. 자정을 넘는 주간 예약(토 22:00~일 06:00)과 일요일 05:00 예약의 겹침. (Task 2)
4. 지금 선택이 A인데 B 카드의 "이름 >"이나 아이콘을 누름: 기존 홈과 제어 대상이 항상 누른 카드의 사육장이다. 계정을 바꾸면 카드 순서와 칩 선택이 남지 않는다. (Task 8)
5. 글자 2.0배·폭 320에서 스테퍼 줄과 "켜짐 · 11h 50m 뒤 종료"가 넘치지 않는다. (Task 4·9)

---

## 파일 구조

| 파일 | 책임 |
|---|---|
| `home/domain/actuator_activity.dart` | 명령 이력 → 지금 누가 켰는지(개별·일괄·예약·자동)와 끝나는 시각 |
| `home/domain/schedule_window.dart` | 예약 구간 계산: 겹침, 지금 포함 여부, 창 안에 실행되는 예약 |
| `home/domain/schedule_batch.dart` | 기기별 예약 → 일괄 예약 묶음 |
| `home/domain/bulk_targets.dart` | 실행 기기 묶음·라벨·현재 일괄 실행 판정 |
| `home/domain/cage_labels.dart` | 6글자 이름, 요일 라벨 |
| `home/domain/home_card.dart`, `home/data/home_card_order_store.dart` | 카드 종류·순서 |
| `home/presentation/schedule_writer.dart` | 기기별 예약 쓰기와 되돌리기(notifier에서 분리), 묶음 쓰기. `ScheduleDraft`가 presentation에 있어 data가 아니라 여기 둔다 |
| `home/presentation/device_run_providers.dart` | 기기별 실행 상태 provider |
| `home/presentation/bulk_control.dart` | 여러 기기에 보내고 결과 모으기 |
| `home/presentation/all_schedules_provider.dart` | 모든 사육장의 예약 |
| `home/presentation/widgets/control/*.dart` | 새 시트. `control_parts.dart`·`control_stepper.dart`는 provider를 import하지 않는다(데모 공유) |
| `home/presentation/integrated_schedule_screen.dart`, `schedule_target_screen.dart` | 전체 화면 예약 설정·예약 기기 선택 |
| `home/presentation/integrated_home_view.dart`, `home_order_screen.dart`, `widgets/home_card_view.dart`, `widgets/bulk_dock_sheet.dart` | 카드 홈 |

병합 묶음: Task 0은 코드 없음, **M-A** = Task 1~3, **M-B** = Task 4~7, **M-C** = Task 8~9, **출시** = Task 10.

---

### Task 0: 전제 확인 (실기, 코드 없음)

**Files:**
- Create: `docs/design-audits/2026-12-22-integrated-control/RESULTS.md`(확인표)

**Context:**
- Depends on: 사용자가 기기를 지정하고 시험을 승인함
- Must know: 운영 `commands`에 쓰는 일이라 **승인 전에는 보내지 않는다.** 환기팬으로만 시험하고 온열 매트는 쓰지 않는다. 보내는 행은 앱이 보내는 것과 같은 모양이고 `source_id`만 더한다.
- Acceptance: 아래 네 줄의 결과가 RESULTS.md에 있다. 1이 실패하면 "남은 시간만큼 더하기"를 10분 단위 올림으로 바꾸고 계획을 고쳐 다시 승인받는다. 2가 추론과 다르면 Task 6의 중지 규칙을 고친다.

- [x] **Step 1:** `fan_on` `duration_ms: 97000` + `source_id` → acked/ok이고 97초 뒤(±10초) 꺼짐.
- [x] **Step 1-2:** 타이머가 도는 환기팬에 `duration_ms`가 다른 `fan_on` → `busy`인지, `fan_off`(`ok`) 직후 `fan_on` → `ok`인지와 걸린 시간.
- [x] **Step 2:** 2분 뒤 켜지고 10분 뒤 꺼지는 구간 예약을 만들고, 켜진 뒤 두 행을 비활성화 → 기기가 켜진 채인지 본다. 끝나면 끄고 예약을 지운다.
- [x] **Step 3:** 2대에 같은 `source_id`로 동시에 켜기 → 둘 다 acked/ok, 걸린 시간 기록.
- [x] **Step 4:** 읽기 조회 — 최근 30일 `auto` `fan_on` 직전의 유효 명령이 사용자 켜기였던 건수.

### Task 1: 출시 스위치와 기기별 실행 상태

**Files:**
- Modify: `lib/core/config/feature_flags.dart`, `lib/features/home/domain/running_timer.dart`(`kFanTimerColumns`에 `source_id` 추가), `lib/features/home/presentation/home_control_providers.dart`, `lib/features/home/presentation/cage_control_actions.dart`(`_afterConfirm`만)
- Create: `lib/features/home/domain/actuator_activity.dart`, `lib/features/home/presentation/device_run_providers.dart`
- Test: `test/features/home/actuator_activity_test.dart`, `test/features/home/device_run_providers_test.dart`

**Context:**
- Depends on: 없음
- Produces:
  - `FeatureFlags.integratedControl = bool.fromEnvironment('INTEGRATED_CONTROL')`, `final integratedControlProvider = Provider<bool>`
  - `enum ActivityOrigin { manual, bulk, schedule, auto }`
  - `class ActuatorActivity { final bool turnedOn; final ActivityOrigin origin; final String? originId; final DateTime issuedAt; final Duration? duration; DateTime? get endsAt; }`
  - `static ActuatorActivity? ActuatorActivity.latestFrom(List<Map<String, dynamic>> rows, DateTime now, {required String onAction, required String offAction})` — rows는 최신순
  - `class DeviceRunState { final bool linked; final ActuatorState? state; final ActuatorActivity? activity; final bool activityKnown; bool get isOn; bool isScheduleRunning(DateTime now); Duration? remaining(DateTime now); String? bulkRunId(DateTime now); bool timeLocked(DateTime now); }`
  - `deviceActivitiesProvider` = `FutureProvider.autoDispose.family<Map<ScheduleDevice, ActuatorActivity>, String>`
  - `typedef RunKey = ({String deviceId, ScheduleDevice device});` `deviceRunStateProvider` = `Provider.autoDispose.family<DeviceRunState, RunKey>`
  - `heaterAvailableForProvider(String deviceId)`(bool), `fan2TimerMaxMsForProvider(String deviceId)`(int?). 기존 `heaterAvailableProvider`·`fan2TimerMaxMsProvider`는 현재 기기 id로 이것을 부르는 껍데기로 남긴다.
- Must know:
  - 유효한 명령을 거르는 규칙(상태, `result=='ok'`, 미ACK 15초)은 `RunningTimer.fanTimerFrom`과 **같아야 한다.** 그 부분을 `static Map<String, dynamic>? RunningTimer.latestEffective(rows, now, {required List<String> actions})`로 떼어 둘이 함께 쓴다. `fanTimerFrom`의 결과는 바뀌지 않는다.
  - 출처: `source`가 `auto`→auto. `schedule`/`restore`+`source_id`→schedule. `bulk`, 또는 `manual`+`source_id` 있음→bulk. 나머지→manual. 최신 유효 명령이 `*_toggle`이면 방향을 모르므로 null.
  - `isScheduleRunning` = 켜짐 && 예약이 낸 켜기 && (`endsAt`이 없거나 미래). `timeLocked` = 켜짐 && (!activityKnown || 예약 작동 중 || (origin이 auto가 아니고 `endsAt`이 미래)). 서버 자동 환기는 사용자 타이머가 아니라 잠그지 않는다.
  - 조회는 기기 하나에 fan·fan2·led 각각 `order issued_at desc limit 10`. 자동 환기 명령이 하루 수십 건이라 한 쿼리로 합치면 LED 이력이 밀려난다. 실패는 빈 값으로 삼키지 말고 AsyncError로 두고 `activityKnown=false`.
  - 끝나는 시각이 있으면 30초마다, 만료 1초 뒤 한 번 스스로 다시 읽는다(`runningTimersProvider`와 같은 방식). **텔레메트리의 켜짐/꺼짐이 바뀔 때도 다시 읽는다.** 켜져 있는데 최신 이력이 끄기이거나 없으면 어긋난 것이므로 `activityKnown=false`로 본다. `_afterConfirm`에서 `deviceActivitiesProvider(command.deviceId)`도 invalidate한다.
- Acceptance: 아래 테스트 + 기존 `running_timer_test`·`heater_available_test`·`cage_control_grid_test` 무수정 통과.

- [x] **Step 1: 실패하는 테스트** — `row(action, {source='manual', sourceId, status='acked', result='ok', ms, required ago})` 도우미로:

```dart
test('예약이 켠 팬은 schedule이고 예약 id를 안다', () {
  final a = latest([row('fan_on', source: 'schedule', sourceId: 's1', ago: 5.minutes)]);
  expect((a!.turnedOn, a.origin, a.originId), (true, ActivityOrigin.schedule, 's1'));
});
test('재부팅 복원도 예약', () => expect(
    latest([row('fan_on', source: 'restore', sourceId: 's1', ago: 5.minutes)])!.origin,
    ActivityOrigin.schedule));
test('manual + source_id = 일괄, 없으면 개별', () {
  expect(latest([row('fan_on', sourceId: 'r1', ago: 1.minutes)])!.origin, ActivityOrigin.bulk);
  expect(latest([row('fan_on', ago: 1.minutes)])!.origin, ActivityOrigin.manual);
});
test('busy로 거절된 최신 명령은 건너뛴다', () => expect(
    latest([row('fan_off', result: 'busy', ago: 1.minutes), row('fan_on', sourceId: 'r1', ago: 9.minutes)])!.originId, 'r1'));
test('미ACK 15초 초과는 없는 명령', () => expect(
    latest([row('fan_on', status: 'sent', result: null, ago: 16.seconds)]), isNull));
test('toggle이 최신이면 모름', () => expect(latest([row('fan_toggle', ago: 1.minutes)]), isNull));
```
  provider 테스트(가짜 텔레메트리·이력): 켜짐 + 2시간 타이머 30분 경과 → `remaining` 1시간 30분, `timeLocked` true / 켜짐 + 시간 없음 → false / 켜짐 + 이력 조회 실패 → true / 꺼짐 + 예약이 낸 켜기 이력 → `isScheduleRunning` false / 켜짐 + auto 1시간 → `timeLocked` false / 켜짐 + 최신 이력이 끄기 → `activityKnown` false·`timeLocked` true / 구독 중 텔레메트리가 꺼짐→켜짐 → 이력 조회 횟수 +1.
- [x] **Step 2:** `flutter test test/features/home/actuator_activity_test.dart test/features/home/device_run_providers_test.dart` → 컴파일 실패.
- [x] **Step 3:** 위 시그니처대로 구현.
- [x] **Step 4:** 같은 명령 + `flutter test test/features/home` PASS, `flutter analyze` 에러 0.
- [x] **Step 5:** 커밋 `feat(home): 통합제어 스위치와 기기별 실행 상태 판정`.

> **구현 메모(뒤 task가 알 것):** `linked`는 '확인 중'도 false다. `checking` 판정은 `moduleLinkProvider`를 따로 본다. `remaining`은 끝났는데 아직 켜짐이면 null이 아니라 0이다(null이면 '계속'으로 읽힌다). 자동 환기가 켠 것도 `remaining`을 주므로 표시는 `activity.origin`으로 가른다. 조회 실패 뒤에도 30초마다 다시 읽고, 켜짐/꺼짐이 바뀌어 다시 읽는 동안은 `activityKnown=false`다.

### Task 2: 예약 구간·묶음·라벨 (순수 domain)

**Files:**
- Create: `lib/features/home/domain/schedule_window.dart`, `schedule_batch.dart`, `cage_labels.dart`
- Modify: `lib/features/home/domain/schedule.dart`(`batchId` 필드·`fromJson`·`copyWith`·`createBody`)
- Test: `test/features/home/schedule_window_test.dart`, `schedule_batch_test.dart`, `cage_labels_test.dart`

**Context:**
- Depends on: 없음
- Produces:
  - `class ScheduleWindow { ScheduleWindow({required ScheduleDevice device, required ScheduleKind kind, required List<int> daysOfWeek, required int startMinute, required int? lengthMinutes}); static ScheduleWindow? of(Object row); bool overlaps(ScheduleWindow other); bool contains(DateTime local); }` — `row`는 `Schedule` 또는 `SchedulePair`. 분무 등 시점 예약은 `lengthMinutes` null
  - `List<Schedule> schedulesFiringWithin(Iterable<Schedule> list, ScheduleDevice device, DateTime from, DateTime to)` — 켜진 예약 중 `nextRunAt`이 `[from, to)`
  - `class ScheduleGroupRow { final String? batchId; final Map<String, Object> byDevice; Object get representative; bool get isBatch; bool get enabled; bool get isMixed; }` — `byDevice` 키는 기기 id
  - `List<ScheduleGroupRow> groupSchedules(Map<String, List<Schedule>> byDevice)` — 시작 시각순. 묶는 키는 `batch_id` + 기능 + 시작·종료(또는 길이) + 요일이다. `batch_id`가 같아도 시각이나 요일이 다르면 다른 줄이다
  - `String shortCageName(String name)`, `String targetNames(Iterable<String> names)`, `String repeatLabel(ScheduleKind kind, List<int> days)`
- Must know:
  - 겹침은 **같은 기능끼리만**, 주 10080분 원 위의 반열린 구간으로 본다. 끝과 시작이 맞닿은 것은 겹침이 아니다. 시점 예약끼리는 같은 분이면 겹침. 시점(짝 없는 옛 `fan_on`/`fan_off`·`led_on`/`led_off` 낱개 포함)과 구간은 그 시각이 구간 안이면 겹침이다. 새 구간 한가운데의 옛 `fan_off`가 기기를 일찍 끄는 것을 잡는다. 자정을 넘는 구간의 요일은 **시작 요일** 기준이고, 일요일을 넘으면 월요일로 이어진다. 온열 매트는 환기팬처럼 구간 한 쌍이고(R24), 옛 단건(`fan2_on` + `duration_ms`)의 길이만 `duration_ms`로 본다.
  - `isBatch` = 기기 2대 이상. 같은 `batch_id`라도 1대만 남으면 일괄이 아니다. `enabled` = 하나라도 켜짐, `isMixed` = 켜짐 여부가 기기마다 다름(짝의 on/off가 어긋난 `isSkewed`도 포함).
  - `createBody`는 `batchId`가 null이면 키째 뺀다.
  - 이름: 띄어쓰기를 세지 않고 6글자까지, 넘으면 앞 6글자(사이 띄어쓰기는 그대로) 뒤에 ` ···`(R23, 2026-12-23에 바뀜).
- Acceptance: 아래 테스트.

- [x] **Step 1: 실패하는 테스트**

```dart
expect(weekly([6], '22:00', '06:00').overlaps(weekly([7], '05:00', '05:30')), isTrue);  // 토 밤 → 일 새벽
expect(weekly([7], '22:00', '06:00').overlaps(weekly([1], '05:00', '05:30')), isTrue);  // 주 경계
expect(daily('10:00', '12:00').overlaps(daily('12:00', '14:00')), isFalse);
expect(weekly([1], '10:00', '12:00').overlaps(weekly([2], '10:00', '12:00')), isFalse);
expect(fan('10:00', '12:00').overlaps(led('10:00', '12:00')), isFalse);
expect(mist('10:00').overlaps(mist('10:00')), isTrue);
expect(mist('10:00').overlaps(mist('10:10')), isFalse);
expect(daily('10:00', '14:00').overlaps(point('fan_off', '12:00')), isTrue);
expect(daily('10:00', '14:00').overlaps(point('fan_off', '14:00')), isFalse);
expect(mat('20:00', hours: 6).overlaps(mat('01:00', hours: 6)), isTrue);
expect(daily('22:00', '06:00').contains(DateTime(2026, 12, 22, 3)), isTrue);
expect(shortCageName('크랑이 사육장'), '크랑이 사육장');
expect(shortCageName('레오파드 사육장'), '레오파드 사육 ···');
expect(shortCageName('4번 사육장'), '4번 사육장');
expect(repeatLabel(ScheduleKind.weekly, [1,2,3,4,5,6,7]), '매일');
expect(repeatLabel(ScheduleKind.weekly, [1,2,3,4,5]), '평일');
expect(repeatLabel(ScheduleKind.weekly, [2,3,4]), '화 수 목');
```
  묶음: 같은 `batch_id`를 가진 A·B·C 구간 → 한 줄, `byDevice.length` 3, `isBatch` true / 같은 `batch_id`가 1대뿐 → `isBatch` false / B만 꺼짐 → `enabled` true·`isMixed` true / `batch_id` 없는 두 기기의 같은 시각 예약 → 두 줄 / 같은 `batch_id`인데 C만 종료 시각이 다름 → 두 줄(A·B 일괄, C 낱개).
- [x] **Step 2:** 세 테스트 파일 실행 → 실패 확인.
- [x] **Step 3:** 구현.
- [x] **Step 4:** 세 테스트 + `schedule_test.dart` PASS.
- [x] **Step 5:** 커밋 `feat(home): 예약 겹침·일괄 묶음·표시 이름 규칙`.

> **바뀜(R20, 2026-12-23):** 위의 `batch_id` 규칙은 Task 6에서 걷어 낸다. 아래 메모의 `batchId` 이야기도 그때 없어진다.
>
> **구현 메모(뒤 task가 알 것):** 묶는 키에 LED 밝기와 스마트 조건도 넣었다(값이 다르면 다른 줄). 일괄 저장은 모든 기기에 같은 payload를 싣는다. 시점 예약의 `contains`는 항상 false라, 짝 없는 옛 `fan_on` 낱개는 이력을 모를 때 '작동 중'으로 잡히지 않는다. `copyWith(batchId: null)`은 묶음을 지우지 않으므로 `setBatch(row, null)`은 PATCH 응답 값을 쓴다. 시작=종료 짝은 24시간이다.

### Task 3: 여러 기기에 보내고 결과 모으기

**Files:**
- Modify: `lib/features/my_cage/data/supabase_module_control_repository.dart`(`sendCommand`), `lib/features/my_cage/presentation/supabase_module_providers.dart`(`ModuleCommandSender.send`), `lib/features/home/presentation/cage_control_actions.dart`, `lib/features/home/presentation/control_pending.dart`
- Create: `lib/features/home/presentation/bulk_control.dart`
- Test: `test/features/home/bulk_control_test.dart`

**Context:**
- Depends on: Task 1
- Produces:
  - `sendCommand`·`send`에 `String? source, String? sourceId`(null이면 본문에 키를 넣지 않는다)
  - `ControlOutcome`에 `notSent`(전송 실패, 문구 `module_command_failed`)·`locked`(이미 대기 중, 단일 경로에서는 문구 없음)·`stateUnknown`(일괄 전용)
  - `Future<ControlOutcome> sendCageCommandQuiet(ProviderContainer container, String deviceId, CommandAction action, {required ScheduleDevice device, bool? expectOn, Map<String, dynamic>? payload, String? sourceId})` — 안내 없이 결과만. 기존 `sendCageCommandWith`는 이것을 부르고 안내를 띄우는 껍데기가 되며 반환·안내가 지금과 같다.
  - `const kBulkCommandSource = String.fromEnvironment('BULK_SOURCE', defaultValue: 'manual');` — 출시 전 시험은 `--dart-define=BULK_SOURCE=bulk`, 기본값은 Task 10에서 `'bulk'`
  - `Future<ControlOutcome> sendMistQuiet(ProviderContainer container, String deviceId, MistDuration duration)` — 지금 `sendMistWith`의 잠금·전송·확인만 하고 안내는 띄우지 않는다. `sendMistWith`는 이것을 부르고 안내를 띄우며 지금과 같은 문구를 낸다
  - `class BulkResult { final List<String> ok; final Map<String, ControlOutcome> failed; final List<String> skipped; final List<String> offline; }`(`offline` = 끄려 했지만 연결이 끊겨 보내지 못한 기기)
  - `final bulkControlProvider = Provider<BulkControl>`; `class BulkControl` — `Future<BulkResult> turnOn(ScheduleDevice d, List<String> ids, {required String runId, Duration? duration, int? brightness})`, `Future<BulkResult> turnOff(ScheduleDevice d, List<String> ids)`, `Future<BulkResult?> mist(ControlFeedback feedback, List<String> ids, MistDuration d)`(null = 실행 취소)
  - `String bulkResultMessage(BulkResult r, {required bool on, required String Function(String id) nameOf})`
- Must know:
  - `sourceId`가 있을 때만 `source: kBulkCommandSource`를 싣는다. 끄기에는 `sourceId`를 싣지 않는다.
  - 대상에 동시에 보낸다(`Future.wait`). 하나가 던져도 나머지는 끝까지 기다린다.
  - 켜진 환기팬에는 `expectOn: null`로 보낸다. **켜진 온열 매트에는 보내지 않고 `skipped`**(B5). LED는 `ledCommandPayload`를 쓰고 기기별 `ledDimmable`을 본다.
  - 타이머 완료 알림은 일괄 실행 하나에 한 번만 울린다: `source_id`가 있는 타이머는 알림 id를 `run:<source_id>`로 만들어 기기들이 같은 알림을 덮어쓴다. 한 대만 빠지면 그대로 두고 구성원이 0이 되면 내린다. `FanTimerNotificationResync`도 같은 규칙을 쓴다(수정 파일에 `fan_timer_notification_resync.dart`·`fan_timer_notification_service.dart` 추가).
  - 안내 문구는 조사가 붙지 않는 꼴로 통일한다: `'{n}대 켜짐 · 확인 필요: {이름}({이유}), …'`. 이유는 응답 늦음(`unconfirmed`·`noResponse`)·거절됨(`busy`·`rejected`)·전송 실패(`notSent`)·연결 끊김(`offline`).
  - 분무는 실행 취소 창을 한 번만 띄우고, 창이 떠 있는 동안 대상 전부의 `mistPendingProvider`를 true로 둔다. 전송은 `sendMistQuiet`로 하고 안내는 모아서 한 번만 띄운다. 잠금 규칙(분사 시간+3초, 무응답 30초)은 그대로다. 잠긴 기기는 `skipped`.
  - **계획 보정(2026-12-22 사용자 "추천대로 진행"):**
    - `test/features/home/control_sheet_fixtures.dart`의 `FakeSender.send`는 받는 인자에 `source`·`sourceId`만 더한다. 기록 형식과 단언은 바꾸지 않는다. 기존 테스트를 고치는 예외는 이것 하나다.
    - `mist`에 `String Function(String id)? nameOf`를 더하고 결과 안내까지 `mist`가 한 번 띄운다. 모두 성공이면 기존 "분무가 실행되었습니다", 일부 실패면 `'4대 분무 · 확인 필요: 거실(응답 늦음)'`.
    - 켜기 대상이 오프라인이거나 연결 확인 중이면 보내지 않고 `offline`. 켜짐 여부를 모르는 온열 매트는 보내지 않고 `failed[id] = ControlOutcome.stateUnknown`(이유 "상태 모름"). 확인 대기 중인 기기는 `failed[id] = locked`(이유 "다른 제어 처리 중"). 분무에서 분무 잠금 중인 기기는 `skipped`.
    - 문구: 모두 성공 `5대 켜짐`/`5대 꺼짐`, 모두 실패 `확인 필요: A(거절됨), B(응답 늦음)`("0대 켜짐"은 쓰지 않음), `skipped`가 있으면 뒤에 ` · 그대로 둠: C`, `skipped`만이면 `그대로 둠: C`.
    - 안내는 지금처럼 이력 재조회보다 먼저 뜬다(quiet 분리 때문에 늦어지지 않게).
    - `run:` 알림 id는 출처가 일괄(`ActivityOrigin.bulk`)인 타이머만 쓴다. 예약이 켠 타이머도 `source_id`가 있으므로 구별한다. 한 대가 빠지면 같은 `source_id`의 남은 구성원을 보고 0대일 때만 내린다. 조회에 실패하면 그대로 둔다. 시각은 남은 구성원의 가장 늦은 끝 시각. 개별 타이머에서 일괄로 바뀐 기기는 옛 기기 id 알림을 내린다.
- Acceptance: 아래 테스트 + 기존 `control_pending_test`·`device_control_sheet_test`·`fan2_contract_test` 무수정 통과.

- [x] **Step 1: 실패하는 테스트** (전송 기록 가짜 + `commandStatusFetcherProvider` 덮기)
  - `turnOn(fan, ['a','b','c'], runId: 'r1', duration: 2시간)` → 3건 모두 `action == 'fan_on'`, `payload == {'duration_ms': 7200000}`, `source_id == 'r1'`, `source == 'manual'`.
  - b만 `busy` → `ok == ['a','c']`, `failed == {'b': ControlOutcome.busy}`.
  - b 전송이 예외 → `failed['b'] == ControlOutcome.notSent`이고 a·c는 성공.
  - `turnOn(cool, ['a','b'])`에서 b가 이미 켜짐 → 전송 1건, `skipped == ['b']`.
  - `turnOff(fan, ['a'])` → 본문에 `source_id` 키 없음.
  - `turnOn(led, ['a'])` → payload에 `duration_ms` 없음.
  - `mist` 2대, 2초 안에 취소 → 전송 0건, 결과 null. 취소하지 않음 → `mist` 2건이고 OFF 명령 0건.
  - 문구: 5대 중 4대 성공·1대 `unconfirmed`(레오파드 사육장) → `'4대 켜짐 · 확인 필요: 레오파드 사육장(응답 늦음)'`. 끄기에서 거실이 오프라인 → `'3대 꺼짐 · 확인 필요: 거실(연결 끊김)'`.
  - 분무 5대 → 안내 1번. 기존 `sendMistWith`의 문구는 그대로.
  - 같은 `source_id`의 2시간 타이머 3대 → 예약된 완료 알림 1건.
- [x] **Step 2:** `flutter test test/features/home/bulk_control_test.dart` → 실패.
- [x] **Step 3:** 구현.
- [x] **Step 4:** PASS + `flutter test test/features/home` PASS.
- [x] **Step 5:** 커밋 `feat(home): 여러 사육장에 명령을 보내고 결과를 모으는 경로`. **M-A 병합**(버전·CHANGELOG는 내부 준비로 기록, `tools/worktree.sh finish`; 다음 묶음은 새 작업 공간에서 시작).

> **구현 메모(뒤 task가 알 것):**
> - `BulkControl`은 `moduleOnlineProvider`·`telemetryStreamProvider`를 읽기만 한다. 시트가 대상 기기의 두 provider를 **watch하고 있어야** 하고, 아니면 모두 `offline`이 된다. LED 밝기는 `deviceListProvider`가 로드돼 있어야 실린다.
> - `mist`는 결과 안내까지 띄운다. `turnOn`·`turnOff`는 결과만 주므로 호출부가 `bulkResultMessage`로 띄운다.
> - 연결 '확인 중'인 기기는 끄기도 보내지 않는다(단일 제어의 `moduleOnlineProvider` 규칙과 같다). 켜짐 여부를 모르는 매트도 끄기는 보낸다.
> - 단일·일괄이 함께 쓰는 전송 규칙은 `dispatchCageCommand` 한 벌이다. 일괄은 이력 재조회를 끝에 한 번만 한다.
> - Task 10: `BULK_SOURCE=bulk`로 바꿀 때 `'manual'`을 고정한 `bulk_control_test`도 함께 바꾼다.
> - 남는 한계: 재부팅으로 꺼진 매트의 알림을 내리는 `cage_control_grid.dart` 처리는 기기 id만 내려, 일괄 알림(`run:`)에는 효과가 없다. Task 5·7에서 일괄 실행 표시를 만들 때 함께 정한다.

### Task 4: 새 개별 시트 — 일반 탭

**Files:**
- Create: `lib/features/home/presentation/widgets/control/control_stepper.dart`, `control_parts.dart`, `control_sheet.dart`, `control_general_tab.dart`
- Modify: `lib/features/home/presentation/widgets/cage_control_grid.dart`(여는 함수 한 줄), `lib/features/home/data/fan_choice_store.dart`(`bool hasSaved(String deviceId)` 추가, `load`는 그대로), `assets/l10n/ko.json`
- Test: `test/features/home/control/control_stepper_test.dart`, `control_general_tab_test.dart`

**Context:**
- Depends on: Task 1, 3
- Consumes: `deviceRunStateProvider`, `sendCageCommand`, `startFan`, `stopFan`, `mistWithUndo`, `ledCommandPayload`, `AutoEnvToggle`, `DeviceSheetSegment`, `LedBrightnessRow`, 저장소 `fanChoiceStoreProvider`·`mistChoiceStoreProvider`
- Produces:
  - `ControlStepper({required String label, required String value, required VoidCallback? onPrev, required VoidCallback? onNext})` — null이면 잠김 모양
  - `T cycleChoice<T>(List<T> choices, T current, int delta)`
  - `control_parts.dart`: `ControlSheetHeader({String? title, VoidCallback? onBack})`, `ControlListCard({required List<Widget> children})`, `ControlNavRow({label, value, onTap})`, `ControlPowerRow({label, on, accent, enabled, loading, onChanged})`, `ScheduleRunningCard()`
  - `sealed class ControlScope { const factory ControlScope.single(String deviceId, {String? title}) = SingleScope; const factory ControlScope.bulk() = BulkScope; }`
  - `Future<void> openControlSheet(BuildContext context, WidgetRef ref, {required ControlScope scope, required ScheduleDevice device, DeviceControlTab initialTab})` — 스위치가 꺼져 있으면 기존 `openDeviceControlSheet`를 부른다
- Must know:
  - 수치: 줄 345×52 r16(첫 줄 아래 1px `#E3E3E3`), 스테퍼 140×32·버튼 32×32 r12 `#3C3C3C`(잠김 `#949090`), 값 18/500, 전원 줄 345×48 r16, 카드 사이 16. 노드 `2481:16467`·`2481:16219`·`2481:16343`·`2481:16420`, 카드에서 연 제목은 `2481:17657`.
  - 전원 줄 글자: 꺼짐 / 켜짐 / `켜짐 · {formatCountdownShort} 뒤 종료`. "전원 ·"을 붙이지 않는다.
  - 상태별 조작:

| 상태 | 시간 | 스위치 | 자동 환기 | 밝기 |
|---|---|---|---|---|
| 꺼짐 | 값만 바뀜 | 켜기 | 가능 | 값만 |
| 타이머 중 | 잠김 | 끄기 | 가능 | 보냄 |
| '계속'(환기) | 마지막 조작 1.5초 뒤 `startFan(wasOn: true)` | 끄기 | 가능 | — |
| '계속'(LED) | 마지막 조작 1.5초 뒤 `led_on` + 밝기 + `duration_ms` | 끄기 | — | 보냄 |
| 온열 매트 켜짐 | 항상 잠김 + 지금의 잠금 안내 | 끄기 | — | — |
| 예약 작동 중 | 잠김 + 카드 | **끄기만** | 잠김 | 잠김 |
| 이력 모름 + 켜짐 | 잠김 | 끄기 | 가능 | 잠김 |
| 자동 환기가 켬 | 값이 "자동". 화살표를 누르면 가장 짧은/긴 시간부터 1.5초 규칙 | 끄기 | 가능 | — |
| 온열 매트를 못 쓰는 기기인데 켜짐 | 줄 없음 | **끄기만**, 예약 탭 없음(지금 `_coolOffOnly`) | — | — |
| 연결 확인 중 | 잠김 | 잠김, "확인 중" | 잠김 | 잠김 |
| 확인 대기 중 | 잠김 | 잠김 + shimmer | 가능 | 잠김 |

  - **LED 실행 시간(R1, 서버 S3).** 이 task에서 만든다.
    - `Device.ledTimerMaxMs`(`capabilities.led_timer_max_ms`)와 `ledTimerMaxMsForProvider(id)`를 `fan2TimerMaxMs`와 같은 모양으로 더한다. `FanTimerDuration`에 `h3(180)`과 `static List<FanTimerDuration> ledChoices(int? ledTimerMaxMs)`를 더한다: null이면 빈 목록, 있으면 30분·1·2·3시간 중 상한 이하. 빈 목록이면 '실행 시간' 줄을 그리지 않는다.
    - `ledCommandPayload`에 `Duration? duration`을 더한다. 밝기를 못 바꾸는 LED도 시간은 싣는다.
    - 타이머 중 밝기 변경은 **남은 시간**을 `duration_ms`로 함께 싣는다. 안 실으면 서버가 '계속'으로 읽어 안 꺼진다. 남은 시간이 10초 미만이면 밝기를 보내지 않고 값을 되돌린다.
    - 저장값이 없으면 기본은 '계속'이다. 끝 시각이 지났는데 켜져 있다고 보고되면 남은 시간 없이 '켜짐'으로 보이고 '계속'과 같게 다룬다(서버의 끄기가 늦거나 못 간 경우).
    - '꺼졌어요' 폰 알림은 만들지 않는다. 서버의 끄기가 실패하면 틀린 알림이 된다.
    - 이미 배포된 앱에서 밝기를 바꾸면 시간이 실리지 않아 '계속'이 된다. 받아들인 한계다.
  - 구 펌웨어(상태 모름)는 켜기/끄기 버튼 둘(지금 규칙). 분무는 시간 줄 + [1회 분사 시작], 예약 작동 중 잠금은 없다(순간 동작이라 도는 상태가 없다).
  - 1.5초를 기다리는 동안 시트가 닫히면 보내지 않는다. 실패하면 값을 되돌린다.
  - 시트의 기기는 `scope.deviceId`로 고정이다. `currentDeviceIdProvider`를 읽지 않는다. 연결이 끊기면 스위치를 잠근다.
  - 자동 환기 문구는 지금 키(2시간)를 그대로 쓴다.
  - 저장된 값이 없을 때만(`hasSaved == false`) 기본값(환기·LED·온열 매트 모두 계속). `load`의 미저장 30분은 옛 시트가 쓰므로 바꾸지 않는다.
- Acceptance: 아래 테스트, 스위치 꺼짐에서 기존 시트가 열리는 테스트.

- [x] **Step 1: 실패하는 테스트**
  - 순환: `cycleChoice([m10, m30, h1, h2, null], null, 1) == m10`, `(…, null, -1) == h2`, `(…, h2, 1) == null`.
  - 꺼진 팬, 값 1시간, 스위치 켬 → `fan_on` `{'duration_ms': 3600000}` 1건.
  - 타이머 중(남은 8분 56초) → `'켜짐 · 8m 56s 뒤 종료'`, 화살표를 눌러도 전송 0건.
  - '계속' 중 화살표 2번(30분) → 1.4초까지 전송 0건, 1.5초 뒤 `duration_ms: 1800000` 1건.
  - 예약 작동 중 → `'예약 일정이 작동 중입니다'` 보임, 스위치 켜짐, 끄면 `fan_off` 1건, 화살표 전송 0건.
  - LED: 상한 미보고 → `'실행 시간'` 없음, 켜면 payload에 `duration_ms` 없음. 상한 10800000 → 30분·1·2·3시간·계속. 상한 7200000 → 3시간 없음.
  - LED 1시간·밝기 80 켜기 → `led_on` `{'brightness': 80, 'duration_ms': 3600000}` 1건. 밝기를 못 바꾸는 LED → `{'duration_ms': 3600000}`.
  - LED 타이머 30분 남음, 밝기 40으로 변경 → `brightness: 40`, `duration_ms` 1795000~1800000. '계속' 중 밝기 변경 → `duration_ms` 없음.
  - LED 끝 시각이 지났는데 켜짐 보고 → `'켜짐'`, 남은 시간 없음.
  - 온열 매트 저장값 없음 → `'계속'`, 6시간 저장됨 → `'6시간'`. 환기 저장값 없음 → `'계속'`, 30분 저장됨 → `'30분'`.
  - 자동 환기가 켠 팬 → `'자동'`. 못 쓰는 온열 매트가 켜짐 → 끄기 1건 가능, 켜기 불가.
  - 폭 320·글자 2.0배에서 `'켜짐 · 11h 50m 뒤 종료'` overflow 없음.
- [x] **Step 2:** `flutter test test/features/home/control` → 실패.
- [x] **Step 3:** 구현.
- [x] **Step 4:** PASS, 기존 `device_control_sheet_test`·`cage_control_grid_test` 무수정 PASS.
- [x] **Step 5:** 커밋 `feat(home): 새 개별 제어 시트 일반 탭(스위치 뒤)`. 예약 탭 본문은 "준비 중입니다"로 두었다. **Task 6이 `control_sheet.dart`의 그 자리를 채운다.**

### Task 5: 일괄 시트 — 일반 탭과 실행 기기 선택

**Files:**
- Create: `lib/features/home/domain/bulk_targets.dart`, `lib/features/home/presentation/widgets/control/bulk_general_tab.dart`, `device_picker_page.dart`, `lib/features/home/presentation/all_schedules_provider.dart`
- Modify: `control_sheet.dart`, `lib/features/home/presentation/bulk_control.dart`(다시 보내기), `assets/l10n/ko.json`
- Test: `test/features/home/bulk_targets_test.dart`, `test/features/home/control/bulk_general_tab_test.dart`, `test/features/home/bulk_control_test.dart`(추가)

**Context:**
- Depends on: Task 1~4
- Produces:
  - `enum TargetGroup { off, on, scheduled, offline, checking }`(`checking` = `ModuleLink.unknown`, "확인 중"으로 그리고 고를 수 없음); `class BulkTarget { final String deviceId; final String name; final TargetGroup group; final DateTime? endsAt; final String? runId; final DateTime? startedAt; final bool auto; bool get selectable; }`(`auto` = 자동 환기·분무가 켬)(`selectable` = off 또는 on)
  - `class BulkRun { final String runId; final List<String> memberIds; final List<String> offlineIds; final DateTime? endsAt; final bool uniform; }`(`offlineIds` = 연결이 끊기기 전 마지막 상태가 이 실행의 구성원이던 기기); `BulkRun? currentBulkRun(List<BulkTarget> targets)`
  - `({String key, List<String> args}) targetSummary(List<BulkTarget> targets, Set<String> selected, String deviceName)`
  - `allSchedulesProvider` = `FutureProvider.autoDispose<AllSchedules>`; `class AllSchedules { final Map<String, List<Schedule>> byDevice; final Set<String> failed; }` — 한 대가 실패해도 나머지는 보인다. 목록 위에 "{이름} 예약을 불러오지 못했어요" + 다시 시도
  - `bulkTargetsProvider` = `Provider.autoDispose.family<List<BulkTarget>, ScheduleDevice>` — 홈 순서
- Must know:
  - 노드: 시트 `2481:5982`·`6022`·`6060`·`5952`, 타이머 `2481:7650`, 선택 `2481:6181`·`2481:7308`. 시트 안에서 화면이 바뀌고 뒤로가기 버튼이 생긴다. 바깥을 누르면 닫히지 않고 이전 화면으로 간다. 위쪽 바가 있는 화면만 끌어서 닫는다.
  - 그 기능이 없는 기기는 목록에 없다: 온열 매트는 `bulkMatCapableProvider(id)` = `heaterAvailableForProvider` && 상한 보고 허브만. **도크 분모·일괄 시트·일괄 예약의 '전체'가 모두 이 정의 하나를 쓴다.** 옛 허브가 있으면 시트에 "시간 선택이 다른 이전 허브는 개별 사육장에서 제어해요" + 이름, 환기·분무·LED는 텔레메트리 `unavailable` 제외.
  - 현재 일괄 실행: 켜져 있고 출처가 bulk인 기기를 `originId`로 묶은 것 중 **구성원이 2대 이상**(연결 끊긴 구성원 포함)인 가장 최근 것. 1대만 남으면 일괄 실행이 아니라 그냥 켜진 기기다(옛 '계속' 실행이 1대 남아 시트를 붙잡지 않게). `uniform` = 구성원의 끝 시각 차이가 60초 이내(또는 모두 '계속'). 남은 시간은 가장 늦은 끝 시각.
  - **일괄 실행이 있으면**: 선택 = 구성원. 스위치 켜짐, 끄면 구성원에게 `turnOff`하고 `offlineIds`는 결과의 `offline`으로 알린다. 끈 뒤 따로 켜진 기기가 남으면 섞인 상태라 "꺼짐"이다. 단 **끄기가 실패한 기기가 있으면 선택을 그 기기들로 바꿔** "켜짐"으로 두고, 다시 누르면 그 기기만 끈다. 시간은 타이머면 잠김, '계속'이면 개별과 같은 1.5초 규칙(환기·LED). LED 밝기 변경은 구성원마다 자기 남은 시간을 함께 싣는다(Task 4). 시간 변경과 LED 밝기 변경은 **같은 `runId`**를 싣는다(안 실으면 전원이 묶음에서 빠진다). 선택 화면에서 뒤로 갈 때 차이를 적용한다. 빠진 기기는 끄기, 더한 기기는 같은 `runId`로 남은 시간만큼 켜기('계속'이면 시간 없음). 남은 시간이 10초 미만이면 더하지 않고 알린다. 켜진 온열 매트는 더할 수 없다. 더할 기기가 있으면 켜기 전 모달 규칙(아래)을 똑같이 거치고, 취소하면 체크를 되돌린다.
  - **일괄 실행이 없으면**: 선택 기본값 = 고를 수 있는 기기 전부. 선택한 기기가 전부 켜져 있으면 "켜짐"이고 누르면 끈다(처음엔 시간 잠김이었으나 2026-12-28 정정: 모두 '계속'이면 시간을 바꿀 수 있고 새 `runId`로 묶는다. Figma `2481:6022`). 전부 꺼져 있으면 "꺼짐"이고 누르면 새 `runId`(uuid v4)로 켠다. **일부만 켜져 있으면** 스위치와 글자는 꺼짐, 시간은 고를 수 있고, 누르면 묻지 않고 새 `runId`로 꺼진 기기 + 켜진 기기 중 R6에 걸리는 기기에 켜기를 보낸다(아래에서 "모두 켜기"). R6 판정은 순수 함수 `Set<String> turnAllOnTargets(List<BulkTarget> targets, Set<String> selected, Duration? duration, DateTime now, {required bool canExtend})`로 둔다: 꺼짐 → 포함, 켜짐·끝 시각 없음('계속'·모름) → 제외, 남은 시간 ≥ 고른 시간 → 제외, 그 밖(고른 값이 '계속'인데 타이머가 도는 경우 포함) → `canExtend`일 때만 포함. 온열 매트는 `canExtend: false`(끄고 켜야 하는데 도중 실패하면 꺼진 채 남는다). **켜진 환기팬의 시간 맞추기는 `fan_off` → `ok` 확인 → `fan_on`+`duration_ms`(같은 새 `runId`) 순서다.** 타이머 중 시간 있는 `fan_on`은 펌웨어가 거절한다(2026-12-23 운영 조회: 최근 90일 그런 명령 16건 중 `busy` 11건·7대, `ok` 5건은 모두 앞 명령에서 5분 넘게 지난 것). `fan_off`가 실패하면 켜기를 보내지 않고 이유를 알리고, 켜기만 실패하면 다시 보낸 뒤 '꺼짐'으로 이름을 밝힌다. 고른 값이 '계속'이면 시간 없는 `fan_on` 한 번으로 된다, LED는 끄지 않고 `led_on` + 밝기 + `duration_ms` 한 번으로 새 시간이 된다(`canExtend: true`, 서버가 앞의 끄기를 버림). 일괄 LED의 '실행 시간' 줄은 LED를 고를 수 있는 기기 **전부**가 상한을 보고할 때만 보이고, 선택지는 가장 작은 상한에 맞춘다. `BulkControl.turnOn`이 LED의 `duration`을 무시하던 것을 고쳐 상한을 보고한 기기에 싣는다. 예외로 `auto`인 기기는 끝 시각이 없어도 곧 꺼질 수 있으므로 `canExtend`일 때 포함한다. 모두 켜기에도 아래 '켜기 전 모달' 규칙은 그대로 거친다. {실행 기기 선택}은 저장하지 않는다(R11). 선택 화면은 선택만 바꾸고 명령을 보내지 않는다.
  - 선택 라벨: 전부 → "전체 기기" / 켜진 기기가 있고 선택이 꺼진 기기 전부와 같음 → "{기능} 꺼진 기기만"(1대여도) / 1대 → 이름 / 나머지 → "선택된 기기(n)".
  - 최소 1대: 마지막 체크는 눌러도 그대로. "전체 취소"는 그 묶음을 풀되 전체 선택이 0이 되면 첫 기기를 남긴다.
  - 켜기 전 모달: 온열 매트 전용 확인은 없다(R2, 2026-12-23). 시간이 있고 `schedulesFiringWithin`이 비지 않으면 기능과 상관없이 M1. 예약 목록은 `allSchedulesProvider`에서 읽는다.
  - **다시 보내기(R15)**: 실패한 사육장에만, 처음 전송 뒤 최대 2번(2초 간격), 무응답(`unconfirmed`·`noResponse`)은 1번만. 성공한 사육장은 바로 끝난 것으로 보이고 실패한 곳만 "다시 시도 중"이다. 다시 보내기 **직전마다** 확인해 하나라도 걸리면 보내지 않는다: ① 이미 원하는 상태면 성공으로 친다 ② 연결이 끊겼으면 "연결 끊김" ③ 그 기능의 최신 명령이 내 것이 아니면(다른 폰·예약·개별 조작) 그만둔다. 뒤늦게 다시 켜는 일을 막기 위해서다. `locked`·`stateUnknown`은 다시 보내지 않는다. **분무는 `busy`(기기가 안 했다고 답함)일 때만** 다시 보낸다. 무응답·전송 실패는 이미 뿌렸을 수 있어 두 번 분무된다. 켜기를 다시 보낼 때 남은 시간은 처음 정한 끝 시각에 맞춘다.
  - **결과 문구(R15)**: Task 3의 `bulkResultMessage`·`mist` 안내에서 `bulk_needs_check` 꼴을 바꾼다. 실패(`failed`)가 있으면 `'거실' 기기 오류가 발생하여 4대만 실행합니다`(분무도 같다), 끄기는 `… 4대만 껐습니다`. 여러 대는 `'거실', '안방' 기기 오류가 …`. 오프라인만이면 `'거실' 연결 끊김으로 4대만 실행합니다`, 둘 다면 `'거실' 기기 오류, '안방' 연결 끊김으로 3대만 실행합니다`. 성공 0대면 `'거실' 기기 오류가 발생하여 실행하지 못했습니다`/`끄지 못했습니다`. 이유(응답 늦음 등)는 보이지 않는다. `그대로 둠`은 유지한다. Task 3 테스트의 옛 문구도 함께 고친다.
  - 자동 환기·분무: 대상은 그 기능을 보고하는 모든 기기. 전부 켜져야 켜짐이다. 섞였으면 꺼짐으로 보이고 누르면 묻지 않고 꺼진 기기만 켠다(R16). 기기별 `deviceSettingsProvider(id).notifier.saveAuto`를 부르고 실패한 이름을 알린다.
  - 고를 수 있는 기기가 0대이고 예약 작동 중 기기만 있으면 `ScheduleRunningCard` + 스위치 켜짐(끄기만, 그 기기들 전부). 모두 오프라인이면 스위치 잠금 + 이유.
- Acceptance: 아래 테스트 + 일괄 시트 4종 수치 대조표.

- [x] **Step 1: 실패하는 테스트**

```dart
expect(summary(all: ['a','b','c'], selected: {'a','b','c'}), '전체 기기');
expect(summary(off: ['a','b'], on: ['c'], selected: {'a','b'}), '환기팬 꺼진 기기만');
expect(summary(off: ['a'], on: ['c'], selected: {'c'}), 'C 사육장');
expect(summary(off: ['a','b','c'], selected: {'a','b'}), '선택된 기기(2)');
```
  - 같은 `runId`의 A·B·C 중 B의 최신 명령이 개별 켜기로 바뀜 → 구성원 `['A','C']`. 일괄 끄기 전송은 A·C 2건이고 이어서 `'꺼짐'`(B만 켜진 섞인 상태, Review Focus 1). B를 개별로 끈 경우에도 B에는 끄기가 다시 가지 않는다.
  - 개별로 켜진 2대('계속') + 꺼진 2대, 전체 선택 → `'꺼짐'`, 누르면 모달 0회·`fan_on` 2건(꺼진 기기만)·`fan_off` 0건. 켜진 2대만 선택 → `'켜짐'`, 누르면 `fan_off` 2건.
  - 5대 끄기에서 거실만 실패 → 안내 `'\'거실\' 기기 오류가 발생하여 4대만 껐습니다'`, 실행 기기 "거실", 스위치 켜짐. 다시 누르면 거실에 `fan_off` 1건, `fan_on` 0건.
  - 꺼짐 A·B, 30분 남은 C, 3시간 남은 D, '계속' E, 고른 시간 2시간 → 스위치를 눌렀을 때 `fan_on`은 A·B·C(같은 `source_id`, `duration_ms` 7200000), C는 `fan_off`가 `ok`인 뒤에만, D·E 전송 0건. C의 `fan_off`가 실패하면 C의 `fan_on` 0건. 고른 시간이 '계속'이면 A·B·C·D이고 E 0건. 온열 매트 6시간, 30분 남은 C → A·B만.
  - 전부 켜짐·전부 꺼짐 → 모달 없음.
  - 다시 보내기: B가 `busy`, `busy`, `ok` → 전송 3건이고 결과 성공, A(처음부터 `ok`)는 1건. `busy` 3번 → 3건 뒤 "거절됨". 무응답 → 2건 뒤 "응답 늦음". 다시 보내기 전에 켜짐이 보고됨 → 추가 전송 0건, 성공. 그 사이 다른 폰이 끔 → 추가 전송 0건. 분무 무응답·전송 실패 → 1건뿐.
  - 자동 환기 2/5 → `'꺼짐'` 상태의 스위치, 누르면 모달 0회·꺼진 3대만 저장. 5/5에서 누르면 5대 끄기.
  - '꺼짐' 묶음만 고르면 스위치 꺼짐, 켜면 꺼진 2대에만 `fan_on`.
  - 같은 `runId`가 1대만 남음 → 일괄 실행 아님.
  - 구성원 B가 오프라인인 채 일괄 끄기 → A 끄기 1건, 안내에 `'B 사육장(연결 끊김)'`.
  - 도는 온열 매트 묶음에 꺼진 매트를 더하고 뒤로 → 모달 0회, 더한 기기에 `fan2_on` 1건. 남은 시간 안에 예약이 있으면 M1, 취소면 전송 0건이고 체크가 풀림.
  - 일괄 LED 밝기 변경 → 구성원 전부에 같은 `source_id`, 타이머 중이면 각자 남은 `duration_ms`.
  - LED 꺼짐 A, 30분 남은 B, 2시간 고르고 스위치 켬 → `led_on` 2건(`duration_ms` 7200000), `led_off` 0건. 한 대가 상한 미보고 → '실행 시간' 줄 없음.
  - 앱을 막 켠 상태(연결 모름) → `'확인 중'`, '기기 전원 꺼짐' 없음.
  - 끝 시각 차이 30초 → `uniform` true, 5분 → false이고 전원 줄이 `'켜짐'`.
  - 남은 1시간에서 C 추가 후 뒤로 → C에 `fan_on` `duration_ms` 3595000~3600000, `source_id` 같은 값, A·B 전송 0건.
  - 남은 1시간에서 C 제외 후 뒤로 → `fan_off` C 1건.
  - 일괄 실행이 없을 때 선택만 바꾸고 뒤로 → 전송 0건.
  - 시트를 연 뒤 B 오프라인 → 라벨 "전체 기기", 켜면 A·C만. 모두 오프라인 → 스위치 잠김(Review Focus 2).
  - 온열 매트 켜기 → 시간이 `'계속'`으로 시작하고 스위치를 누르면 모달 0회, 두 기기에 `duration_ms` 없는 `fan2_on`.
  - 1시간 뒤 실행될 환기 예약이 있는 기기 + 2시간 → M1, 30분 → 모달 없음, 계속 → 모달 없음.
  - 마지막 1대 체크 해제 → 그대로.
- [x] **Step 2:** 두 테스트 파일 실행 → 실패.
- [x] **Step 3:** 구현.
- [x] **Step 4:** PASS, `flutter analyze` 에러 0.
- [x] **Step 5:** 커밋 `feat(home): 일괄 제어 시트와 실행 기기 선택(스위치 뒤)`.

> **구현 메모(2026-12-23, 0.197.7+603)**
> - 실기기로는 확인하지 않았다. 여는 버튼은 Task 8의 새 홈에서 붙는다. 스위치가 꺼져 있으면 `openControlSheet`가 일괄 시트를 열지 않는다.
> - `device_picker_page.dart`는 provider가 없는 표시 위젯이라 Task 6의 예약 기기 선택에 그대로 쓴다. 테스트의 가짜 세계는 `test/features/home/control/bulk_sheet_fixtures.dart`.
> - 첫 전송이 실패하면 비교할 내 명령이 없다. 서버의 최신 명령이 보내기 전에 알던 이력과 같을 때만 다시 보낸다. 그래서 시트가 대상의 `deviceActivitiesProvider`를 구독하고, 닫혀도 전송이 끝날 때까지 붙든다(`_sendBulk`).
> - 같은 폰에서 같은 기능에 새 지시가 오면 앞의 다시 보내기를 멈춘다. 껐다 켜는 1~2초 사이에 다른 폰이 끄는 것은 막지 못한다.
> - 예약을 읽지 못하면 겹침을 묻지 않고 켠다. 첫 이력을 읽는 동안에는 모든 조작을 잠근다. 고른 기기가 모두 끊기면 전체로 넓히지 않고 잠근다.
> - Figma와 다른 곳: 매트의 과열 주의·권장사양 글(개별 시트와 같음), 자동 환기 "2시간"(실제 규칙), 겹침 모달 글자(공용 모달), 스위치 손잡이 색(공용 `ScheduleSwitch`, 라이트 #F4F4F4, Figma는 흰색).
> - 결과 안내가 4초 동안 시트 맨 아래를 덮는다. LED 시트에서는 전원 스위치가 가려져 그동안 끌 수 없다. **알고 두는 것이다**(C34, 2026-12-23 사용자 결정). 기획자가 지적하면 시트 바로 위로 옮긴다.

### Task 6: 예약 쓰기와 시트의 예약 탭

**Files:**
- Create: `lib/features/home/presentation/schedule_writer.dart`, `lib/features/home/presentation/schedule_actions.dart`, `widgets/control/control_schedule_tab.dart`, `widgets/control/schedule_group_card.dart`, `lib/features/home/presentation/schedule_target_screen.dart`
- Modify: `lib/features/home/domain/schedule_window.dart`(`overlappingDays`), `lib/features/home/domain/schedule_batch.dart`·`schedule.dart`(`batchId` 제거), `lib/features/home/presentation/schedule_providers.dart`(쓰기 로직을 writer로 옮기고 위임), `control_sheet.dart`, `assets/l10n/ko.json`
- Test: `test/features/home/schedule_window_test.dart`(추가), `schedule_batch_test.dart`(R20에 맞게 고침), `schedule_writer_test.dart`, `schedule_actions_test.dart`, `test/features/home/control/control_schedule_tab_test.dart`

**Context:**
- Depends on: Task 2, 3, 5
- Produces:
  - `class ScheduleWriter { ScheduleWriter(ScheduleRepository repo); Future<List<Schedule>> create(String deviceId, ScheduleDraft draft); Future<void> updateRow(Object row, ScheduleDraft draft); Future<void> setEnabled(Object row, bool enabled); Future<void> remove(Object row); }` — 구간은 지금의 되돌리기 규칙 그대로
  - `ScheduleWindow.overlappingDays(ScheduleWindow other) → List<int>`: 이 구간의 **시작 요일** 중 `other`와 겹치는 것(1=월). 자정을 넘기는 구간도 시작 요일로 센다. 기능이 다르거나 안 겹치면 빈 목록
  - `class ScheduleSaveResult { final List<String> saved; final Map<String, Object> failed; final List<String> overlapNotRemoved; }`
  - `final scheduleActionsProvider = Provider<ScheduleActions>`; `class ScheduleActions` — `Map<String, List<Object>> overlaps(ScheduleDraft draft, Iterable<String> deviceIds, {ScheduleGroupRow? editing})`, `Future<ScheduleSaveResult> save(ScheduleDraft draft, List<String> deviceIds, {ScheduleGroupRow? editing})`, `Future<ScheduleSaveResult> setEnabled(ScheduleGroupRow row, bool enabled)`, `Future<ScheduleSaveResult> remove(ScheduleGroupRow row)`
  - `Future<Set<String>?> openScheduleTargets(BuildContext context, {required ScheduleDevice device, required Set<String> selected})`
- Must know:
  - 노드: 목록 `2379:11880`·`2481:16893`, 편집 `2481:14933`·`2481:16790`, 기기 선택 `2379:11931`, 겹치는 기기가 있을 때 `2481:15530`(2026-12-23 수정본). '선택 가능 기기 (n)' 아래에 '예약 겹치는 기기' 묶음을 두고 **둘 다 고를 수 있다.** 겹치는 기기의 줄은 높이 64이고 이름 16/600 아래에 겹치는 기존 예약 "16:35~17:30 · 화 수 목"(14/500 `#949090`)을 보인다. 겹치는 예약이 여럿이면 한 줄씩 더한다(C32). '전체 선택'은 위 묶음에만 있다. 뒤로가기와 [확인]은 둘 다 저장하고 돌아가며 [확인]은 항상 켜져 있다(메모 `2481:15597`). 저장 창은 `2531:19709` 문구(R19)를 그대로 쓰고, 예외 문구는 C33.
  - **겹침 처리(R19):** 옛 예약에서 `overlappingDays`만 뺀다. '매일'은 남은 요일의 요일 지정으로 바꾸고, 남는 요일이 없으면 지운다. `ScheduleWriter.updateRow`로 쓴다. 요일은 **켜기 기준**이고, 자정을 넘기는 구간의 끄기 행은 지금 규칙(`offDays`)대로 하루 밀린다. 시각·밝기·스마트 조건은 그대로 둔다. 요일이 달라진 기기는 `groupSchedules`가 알아서 다른 줄로 나눈다. 아래의 "지운다"는 모두 이 규칙을 뜻한다.
  - 저장 순서: 새 예약을 모든 대상에 만든다 → **만들기에 성공한 기기만** 겹친 옛 예약을 지운다. 대상 중 `AllSchedules.failed`에 든 기기가 있으면 저장하지 않고 이름을 밝힌다. 만들기에 실패한 기기의 옛 예약은 그대로 둔다. 겹침은 **켜진** 옛 예약만 본다.
  - **예약은 사육장마다 따로다(R20).** `Schedule.batchId`와 `batch_id` 전송을 없앤다. `groupSchedules`는 `batch_id` 대신 **내용이 같은 것**(동작·시작·길이·요일·분사 시간·LED 밝기·스마트 조건 + 켜기·끄기 행의 켜짐 여부)을 한 줄로 모은다. 켜짐이 키에 들어가므로 `isMixed`는 짝의 켜기·끄기가 어긋난 경우만 남는다. 따로 만들었어도 내용이 같으면 한 줄이다.
  - 일괄 목록에서 고치면 그 줄의 기기에 모두 적용한다. 기기를 더하면 그 기기에 새로 만들고, 빼면 그 기기 것만 지운다. 저장하려는 기기에 내용이 똑같은 **켜진** 예약이 이미 있으면 만들지 않고 저장된 것으로 친다(겹침 창에도 넣지 않는다).
  - 겹쳐서 빼거나 지우는 것은 그 기기의 행뿐이다.
  - 작동 중 판정 `isRowRunning(row, state, now)`: 예약 작동 중이고 (`originId`가 그 on 행 id, 또는 `originId`가 목록에 없고 그 구간이 지금을 포함). 이력을 모르면(`activityKnown=false`) 한 번 다시 읽고, 그래도 모르면 켜져 있고 구간이 지금을 포함할 때 작동 중으로 본다.
  - 작동 중인 예약을 **끄거나 지울 때**: 끄기 명령 → 성공 → 예약 쓰기. 끄기 실패면 그 기기의 예약은 바꾸지 않는다.
  - 작동 중인 예약을 **덮어쓰거나 시각을 바꿀 때**: 새 예약 저장(실패면 여기서 끝, 기기·옛 예약 그대로) → 새 구간이 지금을 포함하면 **기기를 끄지 않는다**(켜진 채 이어지고 새 끄기 예약이 끈다). 포함하지 않으면 끄기 명령 → 성공 → 옛 예약 삭제. 끄기 실패면 옛 예약을 남기고 알린다. 온열 매트의 **옛 단건 예약**이 도는 중이면 기기 타이머가 늘어나지 않으므로 "오늘은 {시각}에 꺼지고 다음부터 새 시간으로 켜져요"를 알린다. 기기가 오프라인이면 "연결돼 있지 않아 지금은 기기를 끌 수 없어요. 예약만 중지할까요?" 모달.
  - 겹침 창(문구 A5)은 [취소]/[예약 저장]이고 취소·창 밖 누르기는 전송 0건으로 편집기에 돌아온다. 꺼 둔 예약을 켤 때도 같은 창(B9). 분무는 끄기 명령이 없다.
  - 개별 시트의 목록은 그 사육장에 걸린 모든 예약이고 `groupSchedules({deviceId: list})`로 만든다. 켜고 끄기·수정·삭제는 **그 사육장 행에만** 쓴다. 추가 안내도 삭제 확인 창의 추가 문구도 없고, 카드에 기기 수·이름·[자세히]를 그리지 않는다(R20, `2481:16893`과 다름). 일괄 시트에서 1대만 골라 저장하면 `'{이름} 예약으로 저장했어요'`(R21). 일괄 시트의 목록은 `isBatch`만.
  - 예약 기기 기본값: 개별 = 그 사육장, 일괄 = 전체(오프라인 포함. 예약은 서버가 가진다). 예약 기기 줄은 사육 모듈이 2대 이상일 때만 보인다.
  - **온열 매트 예약(R24):** 새 편집기는 환기팬과 같은 시작·종료 시각 휠을 쓰고 `fan2_on`(payload 없음) + `fan2_off` 한 쌍을 저장한다. 종료 선택지(6·8·12시간)와 허브 상한을 보지 않는다. 옛 단건은 목록에 그대로 보이고, 고쳐서 저장하면 한 쌍을 만든 뒤 옛 단건을 지운다. `ScheduleEditorBody`는 옛 화면과 둘러보기도 쓰므로 매개변수로 나누고, 스위치가 꺼진 앱의 온열 매트 예약은 바꾸지 않는다.
  - 분무 9초는 `kMistSchedulesSupportLong`을 따른다.
  - 카드에는 지금 목록이 보이는 것을 유지한다: 마지막 실행 결과(`scheduleLastRunsForProvider(deviceId)`를 새로 만들고 기존 것은 껍데기. 일괄은 실패한 사육장 이름만)와 어긋난 켜짐 경고(`isMixed`).
  - 일괄 카드의 기기 수: 그 기능을 쓸 수 있는 사육 모듈이 모두 들어 있으면 "전체", 아니면 "{n}개". 저장하는 것은 기기 목록이라 나중에 사육장을 더하면 "{n}개"로 바뀐다.
  - 폰 알림: 같은 동작·시각·요일이면 여러 사육장이어도 한 번만 울린다. 알림 id를 `same:<동작>:<시:분>:<요일>`로 만들고, 기기별이 아니라 전체 예약 목록으로 한 번에 다시 맞춘다(한 기기만 맞추면 다른 기기 몫의 알림까지 내려간다).
  - 쓰기 뒤 성공한 기기마다 `ScheduleNotificationSync.sync`, 그리고 `allSchedulesProvider`·`schedulesProvider` invalidate.
- Acceptance: 아래 테스트 + 기존 `routine_settings_screen_test`·`schedule_test` 무수정 통과.

- [x] **Step 1: 실패하는 테스트** (REST 가짜 + 호출 순서 기록)
  - 구간을 A·B·C에 저장 → POST 6건, `pair_id`는 기기마다 다르고 `batch_id` 키는 없음.
  - 묶기: `batch_id` 없이 내용이 같은 A·B·C → 한 줄 3대. C만 종료 시각이 다르거나 꺼짐 → A·B 한 줄, C 한 줄(`isBatch` false).
  - B의 off 생성 실패 → B의 on 삭제, `saved == ['A','C']`, `failed.keys == ['B']`.
  - `overlappingDays`: 매일 10:00~14:00 vs 월 12:00~13:00 → `[1]`. 매일 22:00~04:00 vs 월 02:00~03:00 → `[7]`(일요일 밤에 시작한 것). 월·화 10:00~14:00 vs 매일 12:00~13:00 → `[1,2]`. 끝과 시작이 맞닿음 → `[]`.
  - C의 옛 예약이 매일 10:00~14:00, 새 예약이 월 12:00~13:00 → C의 켜기·끄기 행 PATCH `days_of_week: [2..7]`, DELETE 0건. 새 예약이 매일이면 PATCH 0건, DELETE. 옛 예약이 매일 22:00~04:00이고 새 예약이 월 02:00~03:00 → 켜기 행 `[1..6]`, 끄기 행 `[2..7]`.
  - 겹침 창에서 취소 → POST·PATCH·DELETE 0건, 편집기 값 그대로.
  - 같은 예약이 A·거실·C에 있을 때 거실 시트에서 끄기·시각 변경·삭제 → 쓰기는 거실 행뿐이고 `'함께'`가 든 문구 없음. 그 뒤 일괄 목록의 줄은 A·C 2대. 일괄 시트에서 거실만 골라 저장 → 안내 `'거실 예약으로 저장했어요'`.
  - C에 모든 요일이 겹치는 옛 예약 → C에 대한 POST가 DELETE보다 먼저. C 생성 실패 → DELETE 0건.
  - 겹친 옛 예약이 A·B·C에 똑같이 있고 새 예약 대상이 C → 지운 행은 C 것뿐.
  - 작동 중 예약 끄기 → `fan_off` 다음 PATCH 순서. `fan_off`가 `busy` → PATCH 0건.
  - 작동 중이 아닌 예약 끄기 → 명령 0건.
  - 12:00에 도는 10:00~14:00을 10:00~18:00으로 덮기 → POST, DELETE만 있고 `fan_off` 0건. 15:00~18:00으로 덮기 → POST → `fan_off` → DELETE 순서. POST 실패 → `fan_off` 0건·DELETE 0건.
  - 옛 on 행을 덮어쓴 뒤(`originId`가 목록에 없음) 새 예약 끄기 → `fan_off` 먼저.
  - 1대짜리를 A·B로 수정 → A 행 PATCH, B 행 POST. B에 똑같은 켜진 예약이 이미 있음 → B에 POST 0건, 겹침 창 없음.
  - 온열 매트 16:35~17:30 저장 → `fan2_on`·`fan2_off` 2건, 같은 `pair_id`, `duration_ms` 없음. 상한이 다른 두 허브도 저장됨. 옛 단건을 고쳐 저장 → POST 2건 다음 DELETE 1건, POST 실패면 DELETE 0건. 스위치 꺼짐 → 옛 편집기는 지금처럼 단건.
  - B 목록 조회 실패 + 대상 A·B → 저장 0건, 안내에 B 이름.
  - 3대 일괄 예약 → 등록된 폰 알림이 켜기·끄기 1개씩.
  - 일괄 목록의 A·B·C 줄에서 B·C를 빼고 저장 → B·C 행만 삭제.
  - 화면: 개별에서 새 예약 → 예약 기기 줄이 그 사육장 이름, 일괄에서 → `'전체'`. 개별 카드에는 `'자세히'`·`'전체'` 없음. 일괄 카드는 접힌 채 시작, [자세히] → `'크랑이 사육장, 레오파드 사육 ···, 거실'`, 버튼은 `'숨기기'`.
  - 모든 기기 조회 실패 → `'예약 없음'` 계열 문구가 없고 다시 시도 버튼.
- [x] **Step 2:** 세 파일 실행 → 실패.
- [x] **Step 3:** 구현.
- [x] **Step 4:** PASS + `flutter test test/features/home`.
- [x] **Step 5:** 커밋 `feat(home): 여러 사육장 예약 저장·겹침 덮어쓰기·예약 탭(스위치 뒤)`.

> **구현 메모(2026-12-23, 0.197.8+604)**
> - 실제 서버와 실기기로는 확인하지 않았다.
> - 묻고 보내고 알리는 흐름은 `schedule_flow.dart` 한 벌이다. **Task 7은 `saveScheduleFlow`·`toggleScheduleFlow`·`removeScheduleFlow`를 그대로 부른다.** 부르는 화면은 `allSchedulesProvider`를 구독하고 있어야 하고, `names`는 홈 순서여야 한다. 휴지통 다중 삭제는 고른 줄을 `rows`로 한 번에 넘기고, [일괄 예약] 칩에서는 `announceSingle: true`다.
> - 흐름은 앱 전체에서 한 번에 하나씩 돈다(`_queueProvider`). 겹치는 꺼진 예약 둘을 연달아 켜면 앞의 것이 끝난 뒤 겹침을 다시 본다. 카드의 `busy`는 `scheduleWritingProvider`로 보되 `scheduleAskingProvider`가 true면(확인 창에서 기다리는 중) 진행 표시를 하지 않는다.
> - 후보·기본 기기·겹침 글 계산은 `control_schedule_tab.dart` 안에 private으로 있다. Task 7에서 공용으로 뺀다. 전체 화면 편집은 `ScheduleEditorLayout.screen`.
> - `openScheduleTargets`는 Produces와 다르다: `device` 대신 후보 목록(`ScheduleTargetOption`)을 받고 null을 돌려주지 않는다.
> - 겹친 옛 예약이 도는 중이어도 **지금 도는 회차의 시작 요일이 빠질 때만** 기기를 끈다.
> - 편집기는 스마트 조건을 비워 보낸다. 고친 예약을 새로 만들 때는 `ScheduleActions`가 원래 조건을 옮긴다.
> - 폰 알림은 스위치가 켜진 앱에서만 `allSchedulesProvider`를 읽을 때 전체로 맞춘다(`syncAll`). 못 읽은 기기가 있으면 지운 예약의 알림이 다음에 모두 읽을 때까지 남을 수 있다.
> - 알고 두는 것: 안내가 떠 있는 4초 동안 시트 맨 아래 버튼을 가린다(C34). 매트 타이머가 자정을 넘겨도 문구는 "오늘은 {시각}에"다. 밝기가 없던 LED 예약에 밝기를 넣다 실패하면 되돌릴 때 밝기를 비우지 못한다.

### Task 7: 전체 화면 '기기 예약 설정'

**Files:**
- Create: `lib/features/home/presentation/integrated_schedule_screen.dart`
- Modify: `lib/core/router/app_router.dart`(`/home/routines`가 스위치에 따라 화면을 고른다. 쿼리 `scope=bulk`, `device=<id>`), `assets/l10n/ko.json`
- Test: `test/features/home/integrated_schedule_screen_test.dart`, `test/design/text_scale_overflow_test.dart`(추가)

**Context:**
- Depends on: Task 6
- Consumes: `ScheduleActions`, `ScheduleGroupCard`, `openScheduleTargets`, `ScheduleEditorBody`, `ScheduleDevicePickerScreen`
- Must know: 노드 `2481:8733`(목록)·`2379:11597`·`2379:12090`(편집)·`2379:11931`(기기 선택). 칩은 [일괄 예약] + 사육장별, 홈 순서, 하나만 선택. 사육 모듈 1대면 칩 줄이 없다. 목록에는 네 기능이 섞여 나오고 기능 아이콘이 붙는다. 삭제는 지금의 휴지통 다중 선택 방식(새 Figma에 없지만 없애면 지울 길이 편집 화면뿐이다). 이 화면의 칩 선택은 홈의 현재 사육장을 바꾸지 않는다. 쿼리 없이 들어오면(예약 알림·서버 푸시·개별 사육장 화면) 지금처럼 현재 사육장 칩, 도크의 "예약 설정 >"은 `scope=bulk`. [예약 추가]의 기본 기기는 칩을 따른다(일괄 → 전체).
- Acceptance: 아래 테스트.

- [x] **Step 1: 실패하는 테스트** — `scope=bulk`로 열면 [일괄 예약] 선택이고 1대짜리 예약은 안 보임 / 사육장 칩 → 그 사육장의 예약 모두, 삭제하면 그 사육장 것만 지워짐 / 1대 계정 → 칩 없음 / 쿼리 없이 열면 현재 사육장 칩이고 `selectedHomeDeviceIdProvider` 값 불변 / 삭제 모드에서 작동 중 예약 삭제 → `fan_off` 먼저 / 글자 2.0배 overflow 없음 / 스위치 꺼짐 → `RoutineSettingsScreen`.
- [x] **Step 2:** 실행 → 실패. **Step 3:** 구현. **Step 4:** PASS + 전체 `flutter test`.
- [x] **Step 5:** 커밋 `feat(home): 일괄 예약을 보는 기기 예약 설정 화면(스위치 뒤)`. **M-B 병합**, `/code-review` 요청.

> **구현 메모(2026-12-23, 0.197.9+605)**
> - 실제 서버·실기기·실제 폰 알림으로는 확인하지 않았다. `/code-review`도 아직이다.
> - 편집은 `widgets/control/schedule_edit_form.dart`(`ScheduleEditForm`) 한 벌을 제어 시트와 전체 화면이 함께 쓴다. 목록 조각(이름·쓸 수 있는 사육장·못 읽음 글·카드·다시 시도)은 `schedule_list_parts.dart`다.
> - 칩을 눌러도 홈의 사육장은 바뀌지 않는다. 반대로 화면이 떠 있는 동안 홈의 선택이 바뀌면(예약 알림을 누름) 그 사육장 칩으로 옮긴다. 편집 중이면 편집기는 남고, 저장은 처음 연 사육장으로 간다.
> - **알림을 다시 누를 때 칩이 옮겨지는 것은 `selectedHomeDeviceIdProvider`에 매번 새 문자열이 들어오는 데 기댄다.** 이 provider를 값 비교로 바꾸면 이미 그 사육장이 선택된 상태에서 옮겨지지 않는다(`integrated_schedule_route_test`가 지킨다).
> - 삭제 선택은 줄이 아니라 예약 행 id로 기억한다. 그 사이 줄이 합쳐지거나 갈라져도 고르지 않은 예약은 지우지 않는다.
> - 온열 매트를 못 쓰는 사육장이 하나라도 낀 줄은 켜기·수정을 막는다(끄기·삭제는 된다). 시트의 예약 탭도 같다.
> - Task 8: 도크의 "예약 설정 >"은 `context.push('/home/routines?scope=bulk')`. 칩 순서를 카드 순서에 맞추려면 `watchCageNames` 한 곳을 바꾸면 시트와 화면에 함께 적용된다.

### Task 8: 카드 홈

**Files:**
- Create: `lib/features/home/domain/home_card.dart`, `lib/features/home/data/home_card_order_store.dart`, `lib/features/home/presentation/home_card_providers.dart`, `integrated_home_view.dart`, `home_order_screen.dart`, `widgets/home_card_view.dart`, `widgets/home_filter_chips.dart`, `widgets/bulk_dock_sheet.dart`
- Modify: `home_screen.dart`(카드 홈 분기), `app_router.dart`(최상위 `/home/order`), `lib/features/notification/presentation/push_providers.dart`(로그아웃 정리만), `assets/l10n/ko.json`
- Test: `test/features/home/home_card_providers_test.dart`, `integrated_home_view_test.dart`, `home_order_screen_test.dart`, `test/design/text_scale_overflow_test.dart`(추가)

**Context:**
- Depends on: Task 4~7
- Produces:
  - `enum HomeCardKind { integrated, cageOnly, camOnly }`; `class HomeCard { final String id; final HomeCardKind kind; final String name; final Device? device; final TerraCamera? camera; }` — `id`는 기기 id, 크레캠만 있으면 카메라 id
  - `homeCardsProvider`(`FutureProvider<List<HomeCard>>`), `showsCardHomeProvider`(`Provider<bool>` = 스위치 && 사육 모듈 2대 이상 `kIntegratedHomeMaxModules` 이하), `homeFilterProvider`(`StateProvider<Set<String>>`, 빈 집합 = 전체)
  - `abstract class HomeCardOrderStore { List<String> load(String userId); Future<void> save(String userId, List<String> ids); Future<void> clearAll(); }` — Hive `app_settings`, 키 `home_card_order_<uid>`, `HiveHomeSelectionStore`와 같은 방식
  - `List<HomeCard> applyCardOrder(List<HomeCard> cards, List<String> saved)`
  - `void openCageHome(WidgetRef ref, GoRouter router, String deviceId)` — `selectedHomeDeviceIdProvider`를 그 기기로 바꾸고 홈 탭 안의 하위 경로 `/home/cage`를 연다(기존 홈 본문 + 하단 탭바 + 왼쪽 위 뒤로가기, 노드 `2526:19221`). 사육장 이름 목록에서 다른 사육장을 골라도 뒤로가기는 새 홈으로 간다. 크레캠만 있는 카드는 카메라 상세로 간다(기존 홈은 `homeDeviceSetsProvider` = 사육 모듈 기준이라 그릴 수 없다)
  - `LcdNameSyncListener({required String deviceId, required Widget child})` — `HomeLcdRow` 안의 연결 복귀 listen을 옮긴 것. `HomeLcdRow`와 카드가 함께 쓴다(카드 홈에서도 대기 중인 이름 전송이 돌게)
- Must know:
  - 노드: 홈 `2303:19441`(펼침)·`2303:19829`(접힘, 높이 69)·`2377:9021`(필터), 카드 `2305:5642`·`5610`·`5674`, 순서 `2303:18329`.
  - 기본 순서는 `homeDeviceSetsProvider` 순서 뒤에 크레캠만 있는 카드(등록순). `homeDeviceSetsProvider`는 사육 모듈 기준이라 크레캠만 있는 카드는 `enclosureSetsProvider`의 `camOnly`와 `camerasProvider`의 그룹 없는 카메라에서 더한다. 저장된 순서에 없는 새 카드는 맨 뒤, 사라진 id는 무시. `bulkTargetsProvider`·예약 화면 칩도 이 순서를 쓴다.
  - '전체' 칩은 왼쪽에 고정되고 나머지가 그 뒤로 스크롤된다. '전체'가 아닌 상태에서 '전체' → 전체, '전체'인 상태에서 '전체' → `/home/order`. 고른 칩을 모두 풀면 전체. 고른 카드가 사라지면 필터에서 뺀다.
  - 순서 화면은 `ReorderableListView`, [확인]과 뒤로가기 모두 저장.
  - 영상(R8·R9): 카드는 최근 영상 사진(`ClipThumbnail`, 없으면 빈 영상 면)을 그리고, **가운데 카드 하나만** `WebRtcLiveView`를 그린다(`liveCardIdProvider`, `StateProvider.autoDispose<String?>`). 가운데 = 일괄 시트에 가리지 않은 영역의 중심에 가장 가까운, 카메라가 있는 카드. 스크롤이 끝나고(`ScrollEndNotification`) 1초 머문 뒤에 정한다. 다른 카드로 바뀌거나 화면을 떠나면 앞의 위젯을 트리에서 빼 연결을 바로 내린다(여러 개가 겹치지 않게). 첫 프레임 전에는 사진을 유지한다. `failed`·오프라인이면 사진으로 두고 사유를 작게 보인다. 저절로 재시도하거나 모달을 띄우지 않는다(`WebRtcLiveView`에 모달을 막는 인자를 더한다). **다른 기기 시청 중(`limited`)이면 흐린 사진(`ImageFiltered`, 사진이 없으면 빈 영상 면) + "다른 기기에서 시청 중" + [여기서 시청하기]를 카드가 직접 그린다.** 버튼은 모달 없이 `takeover()`를 부른다(지금 `_LimitedView`의 버튼과 같은 길). 시청 중인지는 연결을 시도해야 알 수 있어 가운데에 온 카드에만 나타난다. 15분 뒤 쉬는 시간의 제한은 버튼 없이 지금 문구를 쓴다. `failed`는 카드를 누르면 다시 시도한다. 확대 버튼은 지금처럼 확대 라이브. `KeepScreenOn`을 홈에 걸지 않는다.
  - 아이콘 4개: 켜짐/꺼짐 색은 지금 타일과 같은 역할색. 누르면 `openControlSheet(scope: ControlScope.single(id, title: name))`. 확인 대기 중·미연결·미지원은 눌리지 않는다. 릴레이 히터는 표시하지 않고 `handleHeaterTap`도 부르지 않는다(R25). 새 화면에 "히터"·"히터팬" 글자가 나오지 않는다. 옛 홈의 히터 타일과 그 문구는 옛 화면을 지울 때 함께 지운다(Task 10 Step 5).
  - **새 홈에는 하단 탭바가 없고 일괄 도크 시트만 오르내린다(R26, 사용자 결정).** 카드 홈일 때 `/home`에서만 독을 숨기고, `/home/cage`와 다른 탭에서는 지금처럼 보인다. 독을 숨기면 `glassDockListPadding`의 여백도 쓰지 않는다. 카메라 탭에 있다가 Home 탭을 누르면 보고 있던 기존 홈으로, 한 번 더 누르면 새 홈으로 간다(지금 `goBranch` 규칙). 사육장이 1대로 줄면 `/home/cage`에 있어도 뒤로가기 없는 기존 홈이 된다. **칩 필터와 상관없이 항상 보이고(R7)**, 숫자와 실행 기기 기본값은 필터를 읽지 않는다. 타일 글자는 전부 꺼짐 "전체 꺼짐", 전부 켜짐 "전체 켜짐", 나머지 "n/m 켜짐"(m = 그 기능이 있는 사육장, 온열 매트는 `bulkMatCapableProvider`. 연결이 끊긴 사육장도 m에 들고 켜짐으로 세지 않는다). m이 0이면 "비활성화" + 지금의 준비 중 안내. 목록 아래 여백에 시트 높이를 더한다.
  - 온습도는 `envLiveViewProvider`의 규칙(연결이 끊겨도 값을 지우지 않는 등)을 따른다. 임의 값 금지.
  - 카드의 이름·온습도 박스 전체가 하나의 터치 영역이다. 1대 사용자의 홈은 지금 그대로다.
  - 선택만 바꾸는 기존 4곳(`camera_live_area.dart`·`push_providers.dart`·`push_lifecycle_observer.dart`·`notification_center_screen.dart`)은 선택과 함께 `/home`으로 보내는지 Task 8에서 하나씩 확인한다. 홈으로 보내는 곳은 카드 홈일 때 `/home/cage`로 보내고(아니면 고른 사육장이 아니라 카드 목록이 나온다), 선택만 바꾸는 곳은 건드리지 않는다.
- Acceptance: 아래 테스트 + 카드 3종·칩·시트 수치 대조표.

- [x] **Step 1: 실패하는 테스트**
  - 모듈 1대 + 카메라 3대 → 카드 홈 아님. 모듈 2대 → 카드 홈. 스위치 꺼짐 → 아님.
  - `applyCardOrder([a,b,c,d], ['c','x','a'])` → `c, a, b, d`.
  - 계정 A의 순서 저장 → 계정 B에서 기본 순서, 로그아웃 정리 뒤 A도 기본 순서. 계정이 바뀌면 `homeFilterProvider`가 빈 집합(Review Focus 4).
  - 칩: 거실 → 카드 1장, 레오파드 추가 → 2장, 둘 다 해제 → 전체. 그동안 일괄 시트는 계속 있고 `'2/5 켜짐'`과 실행 기기 "전체 기기"가 그대로, '전체' 다시 → `/home/order`.
  - 5대 중 2대 켜짐 → `'2/5 켜짐'`, 0대 → `'전체 꺼짐'`, 허브 1대만 온열 매트 켜짐 → `'전체 켜짐'`.
  - 열고 1초 뒤 `WebRtcLiveView` 1개(가운데 카드 A), 스크롤 중 추가 연결 0건, B에서 멈추고 1초 뒤 → 1개(B)뿐. 1초 안에 지나친 카드는 offer 0건.
  - A가 `limited`(다른 기기) → 흐린 사진 + "다른 기기에서 시청 중" + [여기서 시청하기], 모달 0회, `takeover` 자동 전송 0건. 사진을 누르면 전송 0건, 버튼을 누르면 모달 없이 `takeover` 1건. 쉬는 시간 제한이면 버튼 없음.
  - 카메라 탭에서 카메라를 넘겨도 경로가 바뀌지 않음.
  - 카드 홈에서 기기가 오프라인→온라인 → 대기 중인 LCD 이름 전송 1회.
  - 모듈 31대 → 카드 홈 아님. 카드·도크만 떠 있을 때 `commands` 조회 0회.
  - 카드 환기팬 아이콘 → 시트 제목이 사육장 이름이고 명령의 `device_id`가 그 카드.
  - 릴레이 히터가 켜짐·잠금으로 보고돼도 카드에 `'히터'`가 든 글자가 없고 `heater_on`·`heater_off` 0건.
  - B 카드의 온도 글자를 누름 → 기존 홈이 B로 열리고 `selectedHomeDeviceIdProvider`가 B. 모듈 화면 설정 줄이 보인다.
  - 카드 홈 → 독 없음. `/home/cage` → 독과 뒤로가기 있음, 뒤로가기(Android 포함) → 카드 홈. 모듈 1대 → 독 있음·뒤로가기 없음.
  - 팬 타이머 알림 탭 → 카드 홈이면 그 사육장의 `/home/cage`, 아니면 지금처럼 `/home`. 카메라 화면에서 "그 사육장 홈"으로 가는 길도 같다. 온습도 이탈 푸시 → 지금처럼 `/env-detail`.
  - 순서 화면에서 끌어 옮긴 뒤 뒤로가기 → 저장됨.
- [x] **Step 2:** 실행 → 실패. **Step 3:** 구현.
- [x] **Step 4:** PASS + 기존 `home_layout_test`·`home_header_bar_test`·`redesign_home_selection_test`·`router_tabs_test` 무수정 PASS.
- [x] **Step 5:** 커밋 `feat(home): 여러 사육장 카드 홈과 일괄 제어 시트(스위치 뒤)`.

> **구현 메모(2026-12-23, 0.197.10+606)**
> - 실기기·실제 카메라·실제 서버로는 확인하지 않았다. `/code-review`도 아직이다.
> - 위 Produces와 다른 점: `homeCardsProvider`는 `Provider<AsyncValue<List<HomeCard>>>`(재조회 깜빡임과 계정 전환 직후 앞 계정 카드를 막는다), `homeFilterProvider`는 Notifier(`toggle`·`showAll`). `orderedHomeSetsProvider`가 카드 순서를 적용한 사육장 목록이고 `bulkTargetsProvider`·`watchCageNames`가 쓴다. `homeDeviceSetsProvider`의 순서는 그대로다(기본 사육장·이름 목록).
> - 크레캠만 있는 카드는 옛 카메라 상세(앱 어디서도 열지 않는다)가 아니라 확대 라이브 `/crecam/cameras/<id>/live`로 간다(`openHomeCard`).
> - 사진은 `ClipThumbnail`(옛 `camera_clips` 전용)이 아니라 `MotionClipThumb` + `latestMotionClipProvider`다.
> - 라이브: 뷰를 빼고 → `releaseIfHidden()`으로 30초 유예 없이 내리고 → 새 카드를 켠다. `WebRtcLiveView(quiet: true)`는 모달을 띄우지 않고 실패해도 저절로 다시 붙지 않는다. 카드 홈에서 `takeover()`를 부르는 곳은 [여기서 시청하기]뿐이다.
> - **남은 틈:** 카드 홈을 보다가 알림을 눌러 다른 사육장의 기존 홈으로 가면 화면 전환이 끝날 때까지 라이브 둘이 잠깐 겹칠 수 있다(코드로만 판단, 테스트 없음).
> - `/home/cage`에 있는 동안 `/home`은 아래에 살아 있다. 기존 홈에 들어가는 순간 앞 사육장의 라이브가 켜지지 않게 `_FreshCage`가 새 사육장을 읽을 때까지 뼈대를 보인다.
> - 일괄 시트의 개수(`bulkDockCountProvider`)는 텔레메트리와 연결 상태만 쓴다. 켜진 것이 없고 아직 모르는 사육장이 있으면 "확인 중"이다.
> - Task 9에서 볼 것: 실기기에서 첫 프레임이 사진을 덮는 모습, 카드가 많을 때 스크롤, 다른 폰이 보는 카메라, 순서 끌기 감각, 낭독기.

### Task 9: 화면 대조와 데모

**Files:**
- Modify: `lib/features/demo/presentation/widgets/demo_device_sheet.dart`, `test/features/demo/demo_device_sheet_test.dart`, `test/design/text_scale_overflow_test.dart`
- Modify: `docs/design-audits/2026-12-22-integrated-control/RESULTS.md`(Task 0에서 만듦)

**Context:**
- Depends on: Task 4~8
- Must know: 데모는 `control_parts.dart`·`control_stepper.dart`만 가져온다(`demo_isolation_test`가 감시, 가드를 고치지 않는다). 데모 시트도 출시 스위치로 바꾸되 `FeatureFlags.integratedControl` 상수를 읽는다. 데모 홈은 사육장 1대라 카드 홈이 없다. 데모도 타이머 중 시간 잠금을 따른다.
- Acceptance: `flutter test` 전체 통과(스위치 끔), `flutter test --dart-define=INTEGRATED_CONTROL=true test/features/demo test/features/home/control test/features/home/integrated_home_view_test.dart` 통과, RESULTS.md에 화면별 측정표와 남은 차이.

- [x] **Step 1:** 데모 시트 테스트를 스위치 켬/끔 두 경우로 쓴다: 켬이면 스테퍼, 켠 뒤 화살표를 눌러도 시간 불변, HTTP 0. 실행 → 실패.
- [x] **Step 2:** 데모 시트 구현 → PASS.
- [x] **Step 3:** 새 화면 전부를 폭 320·글자 2.0배 테스트에 넣고 통과시킨다(Review Focus 5).
- [x] **Step 4:** 시뮬레이터 393 폭 캡처와 `figma/*.png`를 대조해 RESULTS.md를 쓴다. 차이는 고치거나 기록한다.
- [x] **Step 5:** 커밋 `feat(demo): 둘러보기 시트를 새 제어 디자인으로(스위치 뒤)`. **M-C 병합**, `/code-review` 요청.

> **구현 메모(2026-12-23)**
> - 둘러보기는 상수가 아니라 `integratedControlProvider`를 읽는다. 테스트가 두 경우를 모두 볼 수 있고, 같은 파일이라 격리 가드에 걸리지 않는다.
> - 새 시트는 `demo_control_sheet.dart`로 따로 만들었다. 옛 `demo_device_sheet.dart`는 스위치가 꺼진 앱이 쓴다.
> - Step 4는 시뮬레이터가 아니라 위젯 테스트로 393×852를 그려 비교했다(393 폭 시뮬레이터가 없다). 결과와 남은 차이는 RESULTS.md.
> - `/code-review`는 사용자가 실행한다.

### Task 10: 출시

**Files:**
- Modify: `feature_flags.dart`, `bulk_control.dart`(`kBulkCommandSource` 기본값), 필요하면 `mist_duration.dart`(`kMistSchedulesSupportLong`), `pubspec.yaml`(**`1.0.1`** + 직전 빌드+1, 2026-12-23 사용자 결정), `CHANGELOG.md`, `.claude/rules/cage-control.md`, `docs/contracts/cage-control.md`, `CLAUDE.md`(제어 진입점 문장), `test/regression/redesign_baseline_guard_test.dart`(새 핵심 파일 추가), `docs/handoffs/README.md`

**Context:**
- Depends on: Task 1~9, 서버 S1·S2·S3 운영 배포, 디자이너 회신 반영, 사용자 실기 확인
- Must know: **서버 확인은 말이 아니라 결과로 한다.** 아래 표가 모두 '확인'이어야 스위치를 켠다. 운영 쓰기가 필요한 확인은 사용자의 기기와 승인으로 한다. S3(LED 자동 끄기)도 출시 조건이다(R1, 2026-12-23).

| 확인 | 방법 |
|---|---|
| S1 | 시험 기기에 일괄 타이머 30분 + 10분 뒤 예약 → 예약이 실행되지 않음. 중간에 끄면 실행됨 |
| S2 | CHECK에 `bulk` 있음(읽기 조회), 앱에서 `source='bulk'` 명령 acked/ok |
| S3 | 시험 기기의 LED를 30분으로 켬 → 30분 뒤 1분 안에 꺼지고 `source='timer'` 행이 있음. 도중에 껐다가 '계속'으로 다시 켬 → 처음 시각에 꺼지지 않음. 도중에 밝기 변경 → 원래 시각에 꺼짐 |
| 임의 시간 | 실기에서 남은 시간만큼 추가한 기기가 같은 때에 꺼짐 |

- Acceptance: 위 표와 "사용자만 가능" 6항목이 RESULTS.md에 결과와 함께 있다. 스위치 켠 상태로 `flutter test` 전체 통과.

- [ ] **Step 1:** `--dart-define=INTEGRATED_CONTROL=true --dart-define=BULK_SOURCE=bulk`로 만든 시험 빌드로 확인 표를 채운다. 하나라도 실패하면 멈추고 보고한다.
- [ ] **Step 2:** `kBulkCommandSource` 기본값 `'bulk'`, `integratedControl` 기본값 true. 옛 화면을 전제로 한 테스트는 `integratedControlProvider`를 false로 덮어 남긴다.
- [ ] **Step 3:** `flutter analyze` 에러 0, `flutter test` 전체, 규칙·계약 문서·CHANGELOG 갱신.
- [ ] **Step 4:** 커밋 `feat(home): 통합제어 출시`, 병합. 스토어 배포는 별도 요청이 있을 때만.
- [ ] **Step 5:** 한 번 배포된 뒤 옛 시트·예약 화면과 스위치를 지우는 정리는 별도 작업으로 제안한다.

> **미리 해 둔 것(2026-12-23, 스위치는 꺼짐):** 스위치를 켠 상태의 `flutter test` 전체 통과(옛 화면 테스트는 `integratedControlProvider`를 false로 덮음), 규칙·계약 문서와 기준선 가드에 새 파일 추가, RESULTS.md에 확인표 틀.
> **막힌 것:** 서버 S1~S3이 아직 없고(2026-12-24 서버 검토 완료, 요청서 확정), 겹침 안내(D9, 2026-12-28 R28로 결정)의 서버 답·문구 확인·코드 반영과 실기 확인이 남았다. 그래서 Step 1·2·4는 하지 않았다.
