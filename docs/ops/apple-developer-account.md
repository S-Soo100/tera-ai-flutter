# Apple 개발자 계정·iOS 배포 현황 (SOT)

> iOS 배포 계정·번들 ID·법인 정보의 단일 기준. 바뀌면 이 문서를 먼저 고친다.
> 최종 갱신: 2026-11-27

## 법인 (D-U-N-S)

| 항목 | 값 |
|---|---|
| D-U-N-S 번호 | **`697129769`** (2026-11-16 발급 확인, Apple 메일) |
| 영문 법인명 (D&B 등재) | `terraai Co.,Ltd.` |
| 현지 사업자명 | (주)테라에이아이 |
| 본사 주소 (D&B 등재) | Room 310, 104-14 Yeonsuwon-ro, Danwon-gu, Ansan-si, Gyeonggi-do, KR 15432 |
| 신청 | 2026-11-05~06쯤 Apple 경유 D&B 신청 |

- 영문 법인명이 소문자·붙여 쓰기로 등재돼 있다. 법인 전환 후 App Store 판매자 이름이 이 표기를 따를 수 있으니, 바꾸려면 **전환 요청 전에** D&B(한국은 NICE D&B)에 수정을 요청한다.

## Apple 개발자 팀

| 항목 | 값 |
|---|---|
| 팀 ID | `XYNNB47RN3` |
| 형태 | **조직** (2026-11-10 개인 멤버십 활성화 → 2026-11-24 조직 전환 완료, 법인 terraai Co.,Ltd.) |
| 계정 소유자 | 백승수 (등기이사·CTO), Apple 계정 bss.rol20 |
| 알림 메일 | `bss.rol20@vivanaut.co.kr` (Cloudflare 라우팅) |

- **법인 전환 계획:** 승수님이 공동창업자·등기이사라 개인→조직 전환 자격이 있다. D-U-N-S가 Apple에 반영되면(발급 후 1~2일) developer.apple.com/contact → 멤버십 및 계정에서 `XYNNB47RN3`의 조직 전환을 요청한다. 별도 법인 계정·앱 이전이 필요 없다. 앱이 그대로 유지되는지는 요청할 때 Apple에 확인한다.
- Apple이 회사 연락처로 권한 확인 전화를 할 수 있다. 대표님께 미리 알린다.

### 법인 전환 요청 준비 (2026-11-17)

| 준비물 | 상태 |
|---|---|
| D-U-N-S `697129769` (Apple 조회에서 검색됨) | ✅ |
| 회사 웹사이트 https://www.vivanaut.co.kr (응답 200, 개인정보처리방침 `/privacy`에 회사 표기) | ✅ |
| 회사 도메인 메일 `bss.rol20@vivanaut.co.kr` | ✅ |
| 요청자 권한: 등기이사·CTO (공동창업자) | ✅ — 증빙 요청 시 법인 등기부등본 |
| 대표님께 Apple 확인 연락 사전 공유 | ✅ 2026-11-23 공유(Apple 확인 전화가 오면 "백승수 이사 진행 맞다"고 확인) |
| 진행 중인 TestFlight 업로드 완료 후 요청 | ✅ — 0.178.10(525) 업로드 뒤 제출 |

**제출 (2026-11-17): 케이스 ID `30000017939787`**. 6일째 이메일 회신이 없어 2026-11-23(월) 전화(developer.apple.com/contact → 전화, 회신 전화 방식) → 같은 날 `koreadev@apple.com`(한국 개발자 지원)에서 절차 안내 메일 수신.

#### Apple 안내 조건 (2026-11-23 메일) — 준비되면 **그 메일에 회신**해 전환을 시작한다
| 조건 | 우리 상태 |
|---|---|
| ① 프로그램 등록 Apple 계정(bss.rol20) 이중 인증 켜짐 | ✅ 켜짐 — 2026-11-23 account.apple.com 로그인 시 문자로 6자리 코드 수신(신뢰할 수 있는 전화번호 방식) |
| ② 공개 확인 가능한 조직 웹사이트, 도메인이 조직과 연관 | ✅ www.vivanaut.co.kr 응답 200, 본문에 "주식회사 테라에이아이(terra ai)" 표기(2026-11-23 확인) |
| ③ 전환 중에는 Certificates, Identifiers & Profiles 포털 사용 불가(App Store Connect 등은 유지) | 자동 서명 프로필 갱신·새 번들 ID 등록이 막힐 수 있다 → **회신 전에 필요한 TestFlight 업로드를 끝내 두고, 전환 중엔 업로드를 미룬다** |
| ④ 완료 후 법인 이름이 모든 앱 판매자명에 적용 | 원하는 결과 |
| ⑤ 완료 후 개인 멤버십 판매·추세 보고서 미제공 | 유료 앱·판매 없음 → 영향 없음 |
| ⑥ 유료 앱·인앱 수입은 전환 시작 시 활성 은행 계좌로 송금 | 유료 앱·인앱 없음 → 영향 없음 |

**전환 진행 회신 발송 (2026-11-23):** 안내 메일에 답장(같은 케이스)으로 조건 확인 결과와 팀 ID·법인명·D-U-N-S·주소·웹사이트·요청자 권한을 적고 전환 진행을 요청했다. 서류는 첨부하지 않았다(요청 시 사업자등록증, 법인 등기사항전부증명서 — 주민번호 뒷자리 비공개로 발급). TestFlight에 당장 올릴 빌드 없음(마지막 552). **이제 Apple 회신(서류 요청 또는 전환 시작 안내) 대기 — 전환 중 Certificates/Profiles 포털이 막히니 TestFlight 업로드는 끝날 때까지 미룬다.**

**전환 시작 (2026-11-23):** 같은 날 두 메일 수신 — ① `koreadev@apple.com`(Saedee, 같은 케이스): 전환 시작 확인, 등록 링크가 담긴 자동 메일이 갔다, 전환이 끝날 때까지 Certificates·Identifiers·Profiles 포털 접근 불가, [회사 등록 정보 제출](https://developer.apple.com/enroll/migrate) 뒤 다음 단계 안내. 취소·등록 중 경고 해결은 그 메일에 회신. ② Apple Developer Relations 자동 메일: 사용권 계약 양도 요청 접수, 조직 정보로 등록 내용을 [업데이트](https://developer.apple.com/enroll)하라, 양도 완료까지 멤버십 혜택 일시 중단. **→ 지금 할 일: bss.rol20으로 developer.apple.com/enroll/migrate에서 회사 등록 정보 제출.** 입력값은 위 "법인 (D-U-N-S)" 표 그대로(법인명은 D&B 표기 `terraai Co.,Ltd.`와 글자까지 같게, 업무 메일은 웹사이트와 같은 도메인 `bss.rol20@vivanaut.co.kr`, 직책 CTO, 법적 구속 권한 있음). 회사 전화번호는 사용자가 직접 입력한다(레포에 적지 않음).

**회사 등록 정보 제출 (2026-11-23): 등록 ID `QQ7VH5R7Z8`** — "등록 신청을 처리하는 중입니다." 법인 유형 회사/기관, 법인명·D-U-N-S·주소는 D&B 자동 채움(주소에 Room 310 빠짐, 수정 불가), 서명 권한은 "대표/설립자로서 구속할 권한 있음", 직장 이메일 코드 인증 완료. **다음: Apple이 서명 권한을 확인(회사 연락처로 전화 가능 — 대표님께 공유됨)하면 등록 완료 방법을 메일로 보낸다.** 그 메일이 오면 이 문서를 갱신한다. 전환 완료 전까지 TestFlight 업로드 보류.

**서류 요청 (2026-11-23):** 접수 확인 메일(Apple 계정 메일 bss.rol20@gmail.com, 업무 메일 bss.rol20@vivanaut.co.kr, 법인 terraai Co.,Ltd.) 뒤에 Apple Developer Relations가 "신원과 등록 기관과의 연관성을 확인할 수 없다"며 서류 사본을 요청했다. 업로드: https://developer.apple.com/contact/file-upload/ (등록 ID `QQ7VH5R7Z8`). 언어는 한국어·영어 가능, 그 밖의 언어는 공증 영문 번역 첨부.

| 요청 서류 | 준비 계획 |
|---|---|
| 신청자 정부 발급 사진 신분증 | 여권 권장(영문 이름 `Seungsoo Baek` 표기가 계정과 맞음). 주민등록증·운전면허증이면 주민번호 뒷자리를 가린다 |
| 신청자 고용 상태 확인 | **법인 등기사항전부증명서**(주민번호 뒷자리 비공개 발급) — 임원 란에 사내이사로 올라 있는 것이 공식 증빙. 승수님은 무급 등기이사라 급여 기반 재직증명서가 없다(2026-11-23 확인) — 고용 관계를 꾸며 내지 않는다. 보강이 필요하면 대표이사 명의 영문 확인서(사내이사·CTO이며 회사를 대표해 Apple 등록을 진행함, 법인 직인)를 덧붙인다 |
| 사업자 등록 서류 1종 | **영문 사업자등록증명**(홈택스, 법인 인증서로 발급). 고유번호증은 비영리 단체용이라 해당 없음 |

서류 업로드는 사용자가 직접 한다(신분증 등 개인정보는 레포·슬랙에 올리지 않는다).

**서류 업로드 (2026-11-23):** 사용자가 file-upload 페이지에 신분증·법인 등기사항전부증명서·영문 사업자등록증명 3건을 올렸다(첨부 상한 3개). 대표 확인서는 내지 않았다 — Apple이 소속 증빙을 더 요구하면 그때 낸다. 이제 Apple 검토 → 등록 완료 안내 메일 대기.

**등록 요청 수락 (2026-11-24 수신):** Apple Developer Relations — 조직 등록 요청이 수락됐다. 마무리: 웹사이트로 등록했으므로 https://developer.apple.com/enroll 에 bss.rol20으로 로그인 → **Apple Developer Program 사용권 계약 동의 → 멤버십 구입**. 계약 동의·결제는 사용자가 직접 한다. 개인 멤버십을 2026-11-10에 결제했으므로 구입 화면 금액이 전액이면 중복 결제인지 결제 전에 확인한다.

**✅ 조직 전환 완료 (2026-11-24 확인, 멤버십 세부 사항 화면):** 법인명 terraai Co.,Ltd. / **팀 ID `XYNNB47RN3` 그대로** / 등록 유형 **조직** / 계정 소유자 Seungsoo Baek(계정 소유자 역할) / 갱신일·기기 재설정 날짜 2027-11-11(개인 멤버십 기간 그대로 이어짐) / 연회비 ₩129,000. 인증서·ID·프로파일 포털 다시 열림 → TestFlight 업로드 재개 가능(팀 ID가 같아 `tools/testflight.sh` 수정 불필요).
- 남은 정리: ① App Store Connect 판매자명·계약(무료 앱 계약) 상태 확인 ② "베타=XYNNB47RN3 / `com.vivanaut.app`=법인 팀" 구분이 이제 같은 팀이 됨 — main `project.pbxproj`는 아직 옛 무료 팀 `8NDUMK7C65`. 정식 번들 `com.vivanaut.app` 등록과 main 팀 ID 교체는 사용자 결정 뒤 별도 작업.

실제 경로: developer.apple.com/contact → (bss.rol20 로그인) → 멤버십 및 계정 → 하위 주제 **기타 멤버십 또는 계정 질문** → 이메일. 하위 주제에 '조직 전환' 항목은 없고, 주제를 고르면 바로 이메일/전화 선택이 나온다.
보낸 메일: 제목 `Request to convert individual membership to organization (Team ID XYNNB47RN3)`, 본문에 팀 ID·법인명·D-U-N-S·주소·웹사이트·요청자 권한(공동창업자·등기이사·CTO)을 적고 ① 기존 앱·번들 ID·TestFlight 빌드 유지 여부 ② 필요한 서류·절차를 물었다. 서류 요청이 오면 법인 등기사항전부증명서(영문 번역)를 낸다.

처음 쓴 요청 문구 초안:

> I would like to convert my individual Apple Developer Program membership (Team ID XYNNB47RN3) to an organization membership for terraai Co.,Ltd. (D-U-N-S 697129769, website https://www.vivanaut.co.kr). I am a co-founder, registered director and CTO of the company and have legal authority to bind it to Apple agreements. Please confirm that existing apps and TestFlight builds on this team will remain after the conversion.
- 무료 팀 `8NDUMK7C65`는 조직 팀의 이전 형태가 아니라 **다른 Apple 계정(arthurbaek@icloud.com)에 딸린 무료 개발 팀**이다. TestFlight 불가. arthurbaek 계정은 Apple이 등록 자격을 거절했다(지원 케이스 진행 중).

## 번들 ID·앱

| 번들 ID | App Store Connect 앱 | 용도 |
|---|---|---|
| `com.vivanaut.beta` | 비바나트 베타 (SKU `vivanaut-beta`) | **은퇴(마지막 빌드 552)** — 2026-11-24 사용자 결정으로 TestFlight도 정식 앱으로 올린다. 새 빌드를 올리지 않고 ASC 앱은 지우지 않는다. **스토어 출시 금지**(중복 앱 반려 위험) |
| `com.vivanaut.app` | **비바나트** (SKU `vivanaut-app`, Apple ID `6839900395`, 2026-11-27 생성, 기본 언어 한국어, 전체 액세스) | 정식 출시용·TestFlight 대상. Android와 같은 ID. **main `project.pbxproj`가 이 번들과 팀 `XYNNB47RN3`을 그대로 들고 있다**(iPhone 전용, 출시 계획 Task 1 — `test/build/ios_release_config_test.dart`가 감시). **✅ 2026-11-27 팀 XYNNB47RN3에 App ID 등록 완료**(이름 Vivanaut, Explicit, 기능은 아직 안 켬 — Push·Time Sensitive는 출시 계획 Task 2에서 Xcode로). 경과: **2026-11-24 팀 XYNNB47RN3 등록 거절**("An App ID with Identifier 'com.vivanaut.app' is not available") — 옛 무료 개인 팀 `8NDUMK7C65`(arthurbaek, "승수 백")이 잡고 있다. 근거: 이 Mac의 프로필 `8NDUMK7C65.com.vivanaut.app`(생성 2026-11-19, 만료 2026-11-26, 무료 팀 7일 프로필). 해제 요청·재시도 경과는 아래 |

- **App ID 점유 해제 (2026-11-24~):** 무료 팀은 포털에 접근할 수 없어 직접 지울 수 없다. ① 이 번들로 무료 팀 실기기 실행(`flutter run`, Xcode 실행)을 멈춰 7일 프로필이 갱신되지 않게 한다 ② Apple 지원(케이스 30000017939787 메일)에 8NDUMK7C65에서 해제 요청 ③ 프로필 만료(11-26) 뒤 등록 재시도. **② 발송 (2026-11-24):** 케이스 30000017939787 메일 스레드에 답장 — 개인 팀 8NDUMK7C65(arthurbaek@icloud.com, 본인)의 `com.vivanaut.app` 해제 요청, Android 동일 번들 출시 사유. **Apple 회신(2026-11-24, Saedee): 거절 — 요청은 App ID를 가진 팀에 연동된 Apple 계정(arthurbaek@icloud.com)으로 직접, 새 케이스로 해야 한다**(동일인의 여러 계정이어도 대리 불가). → **새 케이스 제출 (2026-11-24): 케이스 ID `103023304438`** — arthurbaek@icloud.com 계정으로 developer.apple.com/kr/contact 에서 개인 팀 8NDUMK7C65의 `com.vivanaut.app` 삭제 요청(조직 팀 XYNNB47RN3 등록 목적, 앞 케이스 30000017939787 참조). 회신 대기 중. 11-26 프로필 만료 뒤 등록 재시도를 병행하고, 12-01까지 안 풀리면 iOS 번들 변경을 사용자와 재결정. **2026-11-27 결과: 등록 성공** — 무료 프로필 만료(11-26) 뒤 재시도에서 Register가 통과했다. Apple 회신(케이스 103023304438)은 아직 없어, 해제 처리와 프로필 만료 중 무엇 덕분인지는 모른다. 번들 변경 없음.
- **App Store Connect 비즈니스 확인 (2026-11-24, U0-2):** 법인 terraai Co.,Ltd. — **무료 앱 계약 활성(2026-11-09~2027-11-10)** → 새 앱 생성 가능. 유료 앱 계약 "신규"(유료·인앱 없으니 불필요). 옛 개인 법인 "Seungsoo Baek"은 사용 중지됨·계약 없음. 대기 작업 3개: ① EU DSA 거래자 정보(대한민국만 배포라 출시엔 불필요) ② **대한민국 비즈니스 연락처 정보**(국가 번호·연락처 전화·이메일·유효한 사업자등록번호 보유 여부) — 한국 App Store 제품 페이지에 **공개 표시**되므로 값은 사용자가 정해 입력(2026-11-24 사용자 결정: 전화 = 백승수 휴대폰(번호는 레포에 적지 않음), 이메일 bss.rol20@vivanaut.co.kr, 사업자등록번호 보유 "예") → **✅ 2026-11-24 입력·검증 완료**(App Store Connect 메일 "business contact information was verified", 전자상거래법 준수 정보로 한국 App Store에 게시됨) ③ 유료 앱 계약 전 법인 정보 업데이트(불필요). 앱 목록에는 "비바나트 베타"만 — `com.vivanaut.app` 중복 앱 없음.
- 업로드: `tools/testflight.sh` (스킬 `testflight`). main이 정식 값(팀 `XYNNB47RN3`·`com.vivanaut.app`)을 들고 있고 TestFlight도 정식 앱으로 올린다(2026-11-24 사용자 결정). 스크립트는 값을 바꾸지 않고 검사만 한다(출시 계획 Task 3, 2026-11-27): 팀·번들·iPhone 전용 각 3벌을 확인하고, 로컬 export한 앱에서 서명 팀·`aps-environment=production`·time-sensitive·Firebase 번들을 검사한 뒤에만 업로드한다. 업로드는 `origin/main`에서만, 병합 전 브랜치는 `--dry-run --ref origin/<브랜치>`. App Store Connect에 정식 앱 레코드가 생기기 전(U3)에는 업로드가 실패한다. 로컬 실기기 실행은 Xcode에 bss.rol20 로그인 필요.
- 업로드 경고: 배포 대상 iOS 14.0 → 2027년 4월부터 15.0 이상 필요(ITMS-90068).
- 암호화 수출 규정 답변: "OS 암호화를 대체하거나 병행하는 표준 알고리즘"(Flutter BoringSSL·WebRTC DTLS/SRTP), 프랑스 배포 없음.

## TestFlight 업로드 절차 원문 (CLAUDE.md에서 옮김)

`CLAUDE.md`(커밋 `5675f3b2`)의 문단을 문장 그대로 옮겼다(2026-11-21).

> 기록용 원문이다. "베타 값으로만 바꿔 올린다·main에 넣지 말 것"은 2026-11-24 사용자 결정(정식 앱 일원화)으로 바뀌었다 — 현재 규칙은 위 "번들 ID·앱" 절.

**iOS TestFlight 업로드(2026-11-10)**: `tools/testflight.sh`(스킬 `testflight`) — 최신 origin/main을 임시 작업 공간에서 팀 `XYNNB47RN3`(개인 멤버십)·번들 `com.vivanaut.beta`("비바나트 베타")로만 바꿔 빌드·업로드하고 지운다. 이 두 값을 main의 `project.pbxproj`에 넣지 말 것(`com.vivanaut.app`은 법인 팀용). 업로드는 Xcode에 bss.rol20이 로그인된 이 Mac에서만 된다. `--dry-run`은 빌드까지만. 계정·D-U-N-S·번들 ID 현황 SOT는 [`docs/ops/apple-developer-account.md`](../../docs/ops/apple-developer-account.md).

## TestFlight 조직 전환 뒤 점검 (2026-11-27)

- App Store Connect 상단 계정 표시 `terraai Co.,Ltd. · XYNNB47RN3`. 비바나트 베타 앱·내부/외부 그룹·공개 링크가 그대로 유지됐다.
- 최신 0.186.5(552) "테스트 중", 만료까지 86일(2027-02-21쯤). 외부 그룹 6명(공개 링크 익명 5명 포함) 중 4명이 전환일 이후(11-24~25) 552 설치 — 전환 뒤에도 링크 가입·설치 정상.
- 옛 빌드 잔류 2명(512, 537) — 빌드 만료 전 업데이트 안내 필요. 552 충돌 4건은 한 익명 테스터(iPhone 16 Pro, iOS 27.2)에게서만 났다(미분석).

## APNs 인증 키 (2026-11-27)

- 이름 `Vivanaut APNs`, **Key ID `AMKCHP97MT`**, 팀 `XYNNB47RN3`, 환경 **Sandbox & Production**, 범위 **Team Scoped(All Topics)** — 등록 뒤 환경·범위는 바꿀 수 없다. Apple은 환경별 키 분리를 권하지만 키 하나로 운영(출시 계획 결정).
- `.p8` 파일은 한 번만 받을 수 있고, 사용자가 받아 안전한 곳에 보관한다. **저장소·Slack·메일에 올리지 않는다.** Key ID·Team ID는 비밀이 아니다.
- Firebase `vivanaut-app` → 클라우드 메시징 → Apple 앱 "비바나트 iOS"(`com.vivanaut.app`)의 **개발·프로덕션 APNs 인증 키 두 칸에 같은 키 업로드 완료**(2026-11-27, 콘솔에서 두 줄 모두 `AMKCHP97MT`/`XYNNB47RN3` 확인). APN 인증서(옛 방식)는 쓰지 않는다.
- 키를 잃거나 폐기하면 새 키를 만들어 Firebase 두 칸을 교체한다(팀당 APNs 키 최대 2개).

## App Store 등록 정보 — 비바나트 iOS 1.0 (2026-11-27 입력·저장, 미제출)

사용자 승인("이대로 입력")으로 메인이 App Store Connect에 입력했다. 제출 전이라 공개되지 않는다.

| 항목 | 값 |
|---|---|
| 부제 | 파충류 사육장 원격 관리와 카메라 |
| 프로모션 텍스트 | 집 밖에서도 사육장 온도와 습도를 확인하고, 조명·팬·분무를 켜고 끌 수 있어요. 밤사이 활동은 카메라 하이라이트로 모아 봅니다. |
| 설명 | Play 기본 등록정보(ko) 502자 그대로 |
| 키워드 | 파충류,도마뱀,게코,크레스티드게코,레오파드게코,사육장,비바리움,테라리움,온습도,펫캠,반려동물카메라,스마트사육장,IoT |
| 카테고리 | 라이프스타일 |
| 지원·마케팅 URL | https://www.vivanaut.co.kr |
| 개인정보처리방침 | https://www.vivanaut.co.kr/privacy |
| 저작권 | 2026 terraai Co.,Ltd. |
| 가격 | 무료(기준 국가 대한민국) |
| 배포 국가 | 대한민국만 |
| Apple Silicon Mac·Vision Pro | 끔(기본값이 켜짐이라 껐다) |
| 콘텐츠 권한 | 타사 콘텐츠 있음·필요한 권한 보유(커뮤니티 사용자 콘텐츠) |

- **앱 개인정보(게시함):** 이메일·사진 또는 비디오·기타 사용자 콘텐츠·사용자 ID(닉네임 포함)·기기 ID(설치 ID·푸시 토큰) = 앱 기능, 기타 진단 데이터(`webrtc_connect_logs`·`webrtc_view_logs`) = 분석. 모두 "사용자 신원에 연결됨", 추적 없음. 넣지 않은 것: 사육장 온습도, 위치, Clarity(꺼짐). Play 데이터 보안 답과 같은 범위 — 수집 범위가 바뀌면 두 곳을 같이 고친다.
- **연령 등급:** 사용자 생성 콘텐츠 예·**소셜 미디어 예**(커뮤니티 피드, 사용자 결정)·13세 미만 소셜 비활성화 아니요(Declared Age Range API 안 씀), 나머지 기능·콘텐츠 질문은 모두 없음/아니요. 계산 결과 **글로벌 13+ · 대한민국 15+** · 브라질 등 2곳 16+, 재정의 없음.
- **아직:** 스크린샷(디자이너), 심사 정보(연락처·로그인은 사용자 입력, 영어 메모·신고 처리 절차), 하드웨어 영상(팀원), 빌드 연결과 버전 번호(ASC 기본 "1.0" — 연결할 빌드의 버전과 맞춰야 한다), 수출 규정(암호화) 답.

### 스크린샷 업로드 (2026-11-27)

- 원본: 디자이너 `~/Downloads/ios_screenshots/`(사용자 전달). App Store Connect 미디어 관리의 **필수 칸은 "Dynamic Island 지원 iPhone(중형, 6.3형)"이고 1206×2622 등만 받는다** — 6.9형 원본(1260×2736)을 비율 그대로 1206×2622로 줄여(비율 차 0.1% 미만) 올렸다.

| 칸 | 파일 | 장수 |
|---|---|---|
| Dynamic Island 중형(필수, 6.3형) | `iOS_17.4_01*` 축소본 | 4 |
| Dynamic Island 대형(6.9형) | `iOS_17.4_01*` 원본 1260×2736 | 4 |
| Face ID 대형(6.5형) | `iOS_16.4_01*` 1284×2778 | 4 |
| 홈 버튼 대형(5.5형) | `iOS_13.9_01*` 1242×2208(대표 이미지·IoT 제어 포함) | 6 |

- `icon_2.jpg`(512)는 올릴 곳이 없다 — App Store 아이콘은 빌드 안 AppIcon(1024)을 쓴다. 현재 앱 아이콘과 같은 심볼이다.
- ⚠️ 디자이너 확인 필요: ① "고온 주의" 배지 옆 문구가 저온용 "즉시 온도를 올려주세요"(Play 4번과 같은 오류) ② "적정 온습도 기반 알림"·"예약·자동화" 문구는 서버 스위치가 꺼진 기능과 겹칠 수 있다(심사 2.3 — 앱에 없는 기능 표시 금지) ③ "AI 활동량 리포트" 표현 ④ 6.3·6.9·6.5형 세트에는 대표 이미지와 사육장 제어(IoT) 화면이 빠져 있다(5.5형에만 있음).

### 첫 심사 제출 (2026-12-01 09:46 KST)

- **iOS 0.190.4 (563) 심사 제출 — 상태 "심사 대기 중"**(Apple 안내: 최대 48시간). main `0d497bf4` 빌드, 출시 방식 **자동**(승인되면 대한민국 App Store에 바로 공개). 사용자 결정("제출해").
- 553으로 만들었던 미제출 초안은 비우고(초안에서 항목 삭제) 버전 번호를 0.190.4로 바꿔 563을 연결했다.
- 제출 전에 고친 것: ① 심사 메모에 온열매트(기기 USB 단자 전원, 별도 인증·과전류 차단·표면 최고 약 29°C, 켤 때 확인과 실행 시간, 끄기는 즉시) ② 앱 개인정보에 **이름**(가입 실명, 앱 기능·사용자 연결·추적 없음) 추가 — 신고 7종.
- 수출 규정(암호화) 질문은 제출 때 뜨지 않았다.
- 제출 시점에 남은 것: 실기기 iOS 푸시 확인, 하드웨어 영상(메모에 "요청 시 제공"), 5.5형 스크린샷의 옛 이름 "냉각팬"과 디자이너 확인 4건. 반려·질문은 App Store Connect → 앱 심사(Resolution Center)로 온다.

### 반려와 재제출 (2026-12-03)

- **반려(12-03 15:17, 자동 검사):** 가이드라인 **2.5.1** — 바이너리가 비공개 API `RPSystemBroadcastPickerView.buttonPressed:`를 참조. 출처는 레포 사본 `packages/flutter_webrtc`의 `FlutterRTCDesktopCapturer.m`(화면 공유 시작 때 방송 선택 버튼을 코드로 누름, 원본 pub 1.4.1에도 있음, 앱은 화면 공유 미사용). 0.190.6+565(`fa58f29d`)에서 호출을 지우고 재유입 가드 테스트(`test/build/ios_private_api_guard_test.dart`)를 넣었다. 서명 없는 릴리스 빌드에서 앱 번들 전체 `buttonPressed` 0건 확인.
- **재제출(12-03 18:04, "심사 대기 중"):** 사용자 결정으로 허브 그룹(허브모듈) 변경까지 함께 — **0.191.3 (573)**(main `e083b47c`, 사용자가 TestFlight 업로드). 같은 제출 건(ID `8b5fb1b0-…`)에서 버전 번호를 0.191.3으로 바꾸고 563을 573으로 교체해 "앱 심사에 다시 제출".
- 심사 메모 수정: 맨 위에 재제출 설명(비공개 API 참조 제거), 온열매트는 확인 창이 없어진 0.191.2 기준(작동 시간 고르고 전원 스위치로 켬, 제어 시트에 과열 경고·권장사양 5V 2A 10W 상시 표시, 끄기 즉시), 블루투스 등록 대상에 허브모듈(카메라+사육장 한 몸) 추가.
- **하드웨어 동작 영상 첨부(2026-12-04):** 사용자가 찍은 `IMG_5272.MOV`(71초, 4K 385MB — 허브모듈 실물·LCD → iPhone 앱 연결 → 홈 라이브·온습도, 기기 제어 장면은 없음)를 720p·소리 제거 5.6MB(`vivanaut_hardware_demo_720p.mp4`, 1080p 14.6MB본은 `~/Downloads/vivanaut_hardware_demo.mp4`)로 줄여 **앱 심사 정보 → 첨부 파일**에 올렸다(심사 대기 중에도 수정 가능, 저장 뒤 유지 확인). 심사 대기 중에는 "앱 심사에 회신" 버튼이 없어 회신 대신 첨부를 썼다. 심사 메모의 "available on request"를 "attached in App Review Information"으로 바꿨다.

### 🎉 심사 승인 (2026-12-04 무렵 → 사용자 전달 12-07)

- **0.191.3 (573) 승인 — "배포 가능(eligible for distribution)"**. 제출 ID `8b5fb1b0-…`(재제출 건). 출시 방식이 자동이라 승인 즉시 대한민국 App Store 공개 진행(Apple 안내: 공개까지 최대 24시간).
- App Store 주소: https://apps.apple.com/app/id6839900395
- 후속: ① 운영 `app_release_policy`의 iOS 행에 스토어 주소·빌드 기준을 넣어야 앱 업데이트 안내가 iOS에서도 동작한다(운영 DB 변경 — 사용자 승인 필요) ② 실기기 iOS 푸시 확인 ③ 스크린샷 문구 수정(디자이너 4건) ④ TestFlight 베타 앱(`com.vivanaut.beta`) 테스터에게 정식 앱 안내.
