# 온습도 표시·보정·추이·목표값 계약

> 이 문서는 `CLAUDE.md`(커밋 `5675f3b2`)에 있던 문단을 **문장 그대로** 옮긴 것이다(2026-11-21, CLAUDE.md 축소 2단계). 문장을 다듬지 않아 날짜·버전이 섞인 긴 문단 그대로다.
> 이 주제의 경위·수치·날짜 기록은 앞으로 이 문서에 이어서 적는다. 코드와 다르면 코드를 확인한 뒤 이 문서를 고친다.
> 문단 안의 `home/…`·`my_cage/…` 같은 경로는 `lib/features/` 기준, `shared/…`·`core/…`는 `lib/` 기준이다.

## 오늘·과거 온습도 값 (2026-09-14)

오늘 온습도는 유효한 실시간, 과거는 지표별 valid count를 사용한 평균. 서버 count 미지원은 `--`, 마지막 값/단순 평균 대체 금지.

## 현재 온습도 표시 규칙 (2026-09-28)

**현재 온습도 표시 규칙**(2026-09-28, 0.142.1, 백엔드 `docs/references/2026-09-28-telemetry-display.md` §3 — 웹 콘솔과 같은 규칙): 홈 카드·라이브 오버레이·온습도 상세 오늘 값은 `envLiveViewProvider`(`home/presentation/env_live_providers.dart`, 도메인 `env_realtime_values.dart`)만 쓴다. **값은 정상 행(`a_ok` + 값>0)에서만 덮어쓰고 절대 지우지 않는다** — 전엔 행마다 판정해 센서 단발 실패·12초 무소식·**폰 시계가 서버보다 늦어 경과가 음수**인 샘플마다 `--`가 됐다(데이터는 3~4초마다 빠짐없이 왔다). 신선도는 3단계(15초 안 그대로 / 넘으면 흐리게+"N초 전 값" / 서버 `is_online=false`면 "오프라인 · HH:MM 기준"), 경과가 음수면 0. 센서 오류는 연속 10번(약 30초)부터만(사용자 결정 — 단발 배지는 깜빡임). 첫 값은 `latestGoodTelemetry`(`a_ok=true`). `telemetryStaleProvider`(**60초** `moduleLinkGrace`, 2026-11-08 — 12초일 땐 분무 등 펌웨어 ~25초 침묵마다 "기기 연결이 끊겼어요"가 깜빡였다)는 **제어 허용 판정·연결 끊김 배너 전용**으로 남았다 — 표시에 다시 쓰지 말 것. REST 무소식 점검 주기(`telemetryStaleThreshold` 12초)와는 별개다.

## 온도 보정 (2026-11-19)

**온도 보정**(2026-11-19, 0.185.1): 새 계약(`FeatureFlags.tempOffsetUserContract=true`) — 앱은 **사용자 보정값만** 주고받는다(보내기 `user_offset_c`, 읽기 `devices.temp_offset_user_c`). 공장 기본(보드별 `temp_offset_base_c`, 미보고면 서버 env −1.5)은 서버가 더하고 뺀다(terra-server `backend/temp_offset.py`, `docs/APP_TEMP_OFFSET_2026-11-10.md`). **앱에서 기기별 공장 기준을 가정하지 말 것** — 0.184.2에서 "허브 = 0"으로 가정했다가 오판(허브 펌웨어 기본도 −1.5)이라 되돌렸다. 허브 공장 보정은 **지금은 0, 추후 바뀔 수 있음**(2026-11-19 서버 결정 — 허브 세 대 서버 base 0.0 입력, 허브 펌웨어 기본은 다음 릴리스에서 −1.5→0). 바뀌어도 펌웨어 기본·서버 base만 맞추면 앱은 바꿀 것이 없다. 옛 계약 경로(`fromDevice`·`toDeviceValue`·`factoryDeviceValue`)는 스위치를 false로 되돌릴 때를 위해 남겨 두었다. 콘솔의 `set_temp_offset`은 **절대값**이라 `offset_c: 0`은 사용자 +1.5다(2026-11-18 승수홈 +1.5의 원인).

## 온습도 추이 차트 (2026-07-07)

온습도 추이 차트(2026-07-07, v0.12.0+22): `telemetry_history_chart.dart`(chart_sparkline) — 지표별 카드 + 매끈한 스파크라인 + **초록 안심존 밴드** + 최고/최저 마커, 기간 24h/7d/30d. 안심존=종 care_info 자동도출(`SpeciesComfort`; device_settings는 전 디바이스 비어있어 미사용, **임의 수치 금지**). **`telemetry_30m` 0값=센서 오프라인 센티넬 → 로드 시 `v>0` 필터 필수.** 상세: 메모리 `project_telemetry_chart`·`project_telemetry_zero_sentinel`.

## 목표 온습도(setpoint) (2026-08-18)

**목표 온습도(setpoint)는 REST `device_settings`**(2026-08-18) — `my_cage/data/device_settings_repository.dart` + `presentation/device_settings_providers.dart`. 미설정 기기는 404가 아니라 전부 null인 200이고 화면은 "목표 미설정"으로 그린다(**앱이 임의 기본값을 채우지 않는다**). 편집은 환경설정(`/env-settings`) `SetpointSettingTile`(홈 세트의 기기 — title에 기기명 표시, 2026-09-08 사육장 연동에서 이동) **또는 사육장 탭 카드의 목표 줄 탭**(`showSetpointSheet`, 그 카드의 기기) — 두 화면의 기기 축이 달라 어느 쪽에서 고치든 "보고 있는 기기"가 대상이 되게 했다. 서버와 같은 범위 검증(−20~60℃/0~100%). 카드는 로딩·에러면 목표 줄을 비우고 서버가 null일 때만 "미설정". **환경설정의 "현재 세트 기기" 타일은 `DeviceSettingTile`/`DeviceSettingSheet`/`submitAndClose`(`my_cage/presentation/widgets/device_setting_sheet.dart`)를 경유한다**(LCD·setpoint 공용 — 새 기기 설정을 추가하면 이걸 쓰고 타일/시트를 복붙하지 말 것). 숫자 표기·JSON double 파싱은 `shared/domain/num_format.dart`(`formatCompact`·`parseDouble`) — 흩어진 `_fmt`/`_parseDouble` 복제는 2026-08-18에 여기로 통합했다. 정지형 가드(히터 목표온도 정지)가 생기면 이 값이 기준이다.

## 정정 (2026-11-21)

- "온습도 추이 차트" 문단의 `telemetry_history_chart.dart`와 "목표 온습도" 문단의 "사육장 탭 카드의 목표 줄 탭(`showSetpointSheet`)"은 구 사육장 화면과 함께 0.186.4에서 지웠다. 추이는 `/env-detail`(`EnvDayChart`·`WeekRangeChart`)이 맡는다. `telemetry_30m` 0값 센티넬과 "임의 수치 금지"는 그대로 유효하다. `SpeciesComfort`는 provider에서 계속 쓰이고, 판정 함수 `classifyComfort`는 호출하는 곳이 없어졌다.

## 일간 5분 그래프와 분무 직전 실측 (2026-12-28)

> **같은 날 되돌림(0.197.30, 사용자 결정):** 일간 그래프는 분무 자리까지 전부 30분 평균으로 돌아갔다. 아래 "일간 그래프"·"분무 자리" 두 항목은 0.197.29에만 있었고 지금 앱에는 없다. 제어 기록의 순서와 1분 재조회, 물방울 말풍선의 직전 습도는 그대로 쓴다. 그래프가 평균값이라는 안내는 디자인(Figma 2668:27862)을 받아 0.197.31에서 일간·주간 상단 ⓘ 버튼의 팝업으로 넣었다. 주간은 하루 최저~최고 막대이고 제어 기록이 없어 문구가 맞지 않는다고 알렸고, 사용자가 같은 문구로 넣기로 정했다.

> 서버(terra-server PR 83)의 `telemetry_5m`은 운영에 있고 2026-12-21 12:55 KST 칸부터 채워졌다. `commands.env_*` 컬럼과 트리거는 2026-12-28 13:00 KST 조회에서 확인했다(적용 시각은 12:58:37~12:59:53 사이로 추정, 서버팀 회신 전). 지난 7일 명령은 같은 날 13:13 KST에 사용자 승인으로 PR 83의 백필 문장을 실행해 1,173건을 채웠고 모두 원본과 일치했다. 새 명령도 13:19 KST 자동 분무 1건에서 값이 들어오고 원본과 같음을 확인했다. 하루치 NULL 비율과 적용 시각 회신 전이라 `kCommandEnvSnapshotSince`는 null이고, 그동안 값이 NULL인 기록은 직전 60초 원본 → 30분 평균을 쓴다. 계획서 `docs/superpowers/plans/2026-12-28-env-day-5m-chart.md`, 서버 회신 `docs/references/2026-12-28-telemetry-5m-server-reply.md`.

- **왜:** "습도 40%가 넘는데 자동 분무됐다"는 제보(12-27). 자동 분무는 실측 40% 미만에서 정상 작동했고, 30분 평균에 분무 뒤 상승분이 섞여 직전 최저가 44~51%로 보였다. 5분 평균도 분무가 든 칸은 같은 문제가 있다(02:16 분무, 직전 실측 39.6% / 그 칸 평균 58.4%).
- **일간 그래프:** 5분 평균(`telemetry_5m`, 보관 1년)을 읽고, 30분 구간마다 5분 칸 6개가 다 있거나 측정 수 합이 30분 칸 이상일 때만 5분 칸을 쓴다. 아니면 `telemetry_30m` 칸 하나로 잇는다. 오늘의 마감 전 구간은 원본을 5분으로 묶어 채운다. `telemetry_5m`이 없다는 오류(`PGRST205`·`42P01`)만 30분 자료로 대신한다.
- **분무 자리:** 분무가 든 5분 칸을 선에서 빼고 분무 시각에 직전 실측(온도·습도 따로)을 넣는다. 선과 손가락 상자가 같은 값을 가리킨다. 분무 시각에서 11분(약 4pt) 안을 짚으면 분무 시각에 붙는다. 대가로 그 11분 안의 다른 값은 짚어서 볼 수 없다. 새 표시(점)는 만들지 않았다(Figma를 고치지 않는다는 사용자 결정).
- **하루 최고·최저와 일평균**은 칸 자료로 계산한다. 분무 자리에 넣은 실측은 영향을 주지 않는다.
- **제어 기록의 작동 시점 온습도**를 고르는 순서:

| 조건 | 온도·습도 |
|---|---|
| `env_measured_at`이 있다 | `env_t_a`·`env_h_a`. NULL이거나 0 이하인 쪽만 `--` |
| 행에 `env_measured_at` **키가 있고** 값은 NULL, `issued_at`이 서버 적용 시각(`kCommandEnvSnapshotSince`) 이후 | 둘 다 `--` |
| 그 밖(적용 전 명령, 키 없음, 적용 시각이 아직 null) | 직전 60초 안의 원본 → 없으면 30분 평균 |

  둘째 줄이 있는 이유는 일주일 뒤 원본이 지워져도 숫자가 바뀌지 않게 하기 위해서다. 키를 보는 이유는 서버가 컬럼을 되돌렸을 때 배포된 앱의 기록이 모두 `--`가 되지 않게 하기 위해서다. 앞의 두 경우 평균은 비워 두므로 변화량도 실측끼리만 나온다. `kCommandEnvSnapshotSince`는 운영 적용을 확인한 뒤 채운다(지금 null).
- 오늘의 제어 기록은 그래프와 같은 1분 박자로 다시 읽는다. 지난 날은 다시 읽지 않는다.
