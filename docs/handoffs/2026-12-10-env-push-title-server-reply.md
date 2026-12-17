# 온습도 푸시 제목·본문 분리 — 앱 회신 (2026-12-10)

받은 것: terra-server `reports/app-agent-push-title-group-2026-12-10.md`(계약 `docs/APP_ENV_ALERT_PUSH_2026-11-02.md` §2.2 "2026-12-10 추가").
앱 반영: 마이그레이션 `supabase/migrations/20261210000000_notification_env_alert_push_title.sql`(main `795942b2`), 2026-12-10 운영 DB 적용.

---

`push_title`·`push_body` 받는 쪽은 앱에서 반영해 운영 DB에 적용했습니다. 서버가 배포하면 바로 새 형식으로 나갑니다. 앱 업데이트는 필요 없습니다.

**반영한 내용**

| 상황 | 알림 제목 | 알림 본문 |
|---|---|---|
| `push_title`·`push_body` 있음 | `push_title` | `push_body` |
| 없음(서버 배포 전 적재분) | 지금처럼 `title` | 지금처럼 사육장 이름(`device_name`, 비면 "사육장") |

- 두 필드는 서로 따로 판단합니다. 하나만 비어 오면 그 칸만 옛 값으로 채웁니다.
- `title`이 비어 와도 기본 문구로 채워서 적재가 실패하지 않게 한 것은 그대로입니다.
- `notification-ingest`는 모르는 payload 필드를 막지 않고 그대로 적재하므로 Edge Function은 다시 배포하지 않았습니다.

**전달 문서와 실제가 달랐던 점 (참고)**

1. **고친 곳은 Edge Function이 아니라 DB 트리거입니다.** 푸시 제목·본문은 `notification_events` INSERT 트리거(`notification_event_after_insert`)가 `app_notifications.title/body`에 넣고, 발송 함수(`dispatch-push`)는 그 값을 그대로 보냅니다.
2. **본문에 앱 안내 문구는 붙어 있지 않았습니다.** 지금까지 푸시 본문은 사육장 이름뿐이었습니다. "최고 습도를 초과한 상태가 지속되고 있어요…" 같은 문구는 앱 홈의 이탈 카드에서만 씁니다. 그래서 따로 뺄 것은 없었고, 홈 카드도 바꾸지 않았습니다.
3. **알림함도 새 형식으로 보입니다.** 알림함과 푸시가 같은 `app_notifications` 행을 써서 둘을 따로 둘 수 없습니다. 앱에서 푸시와 같은 형식으로 맞추기로 정했습니다. 실시간 칩(`alerts.message`)은 이 행과 관계없어 그대로입니다.

**확인 부탁드릴 것**

- 서버 배포 시각을 알려 주세요. 그 뒤 첫 알림이 새 형식으로 들어왔는지 운영 `app_notifications`에서 확인하겠습니다.
- 그룹 이름도 사육장 이름도 없으면 `push_title`이 `[고온 주의]`처럼 용건만 오는 것이 맞나요? 그렇다면 앱은 그대로 보여 줍니다.
- `push_body`가 빈 문자열로 오는 종류가 있나요? 있으면 본문은 사육장 이름으로 채워집니다.

---

## 서버 답 (2026-12-11, terra-server `reports/app-agent-temp-alert-margin-2026-12-11.md`)

- 용건만 오는 `push_title`(`[고온 주의]`)은 맞음 — 앱은 그대로 표시.
- `push_body`가 빈 값으로 오는 종류는 지금 없음.
- PR #78(푸시 제목 분리)은 서버 main에 머지됨. **배포 시각은 아직 미통보** — 받으면 운영 `app_notifications`에서 새 형식 확인.

### 함께 받은 온도 알림 기준 변경(Stage X, 서버 PR #79 배포 대기)

온도 주의 기록 2분→10분, 주의 푸시는 범위보다 3℃ 넘게 10분일 때만, 고정 경고 기준(15℃ 미만·29℃ 초과) 폐지 → 주의 푸시 약 1시간 뒤에도 3℃ 초과면 경고, 주의 1시간 뒤 추가 푸시 없음, 건조 주의 2분→10분. 계약 `docs/APP_ENV_ALERT_PUSH_2026-11-02.md` §1 "Stage X"·§2.3.

앱 영향 확인(2026-12-11): **앱 변경 없음.**
- payload·`phase`(`started`/`reminder`)·`level`·`kind`가 그대로라 `notification-ingest` 계약 검사와 수신 끄기 분기에 걸리지 않는다.
- 앱 문구(`ko.json`)에 고정 경고 기준·시간 문구가 없다. `EnvRangeRule.temp`(15~29℃)는 경고 기준이 아니라 **적정 범위 설정 가능 범위**(노션 v4 1-1)라 그대로 둔다.
- 알림함 시각은 이벤트 `occurred_at`(푸시 시점)이고, 실시간 칩은 행의 `triggered_at`·`message`(행이 열린 시점 값)를 쓴다. 칩과 푸시의 시각·숫자가 다를 수 있는 것은 서버 설명대로 의도된 차이다.
- 남은 정리: `lib/shared/domain/env_thresholds.dart` 머리 주석의 "15℃ 미만 경고 등"은 옛 서버 기준이라 다음 `lib/` 변경 때 같이 고친다.

### 진행 (2026-12-17)

- 서버 PR #79(Stage X)는 2026-12-17 서버 main에 머지됐다. **운영 배포 시각은 아직 미통보**(서버가 관훈님께 확인 중). 배포 소식을 받으면 운영에서 온도 주의 행이 10분 뒤에 생기는지, 3℃ 초과일 때만 푸시가 가는지 확인한다.
- PR #78(푸시 제목 분리)은 12-10 중에 운영 배포됐고, 12-11부터 온습도 알림 전부에 `push_title`이 실려 나간다(서버 push_outbox 집계 기준. 앱 쪽 운영 `app_notifications` 확인은 아직 안 함).
- 위 "남은 정리"(`env_thresholds.dart` 머리 주석)는 그대로 남아 있다.
