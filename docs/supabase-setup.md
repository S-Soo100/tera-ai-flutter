# Supabase 연동 현황

> 최종 업데이트: 2026-06-09
> 작업자: Claude Code (Opus)
> 2026-06-09: terra-server 사육장 IoT(`devices`/`telemetry`/`commands`) 연동 + `camera_clips` 반영.

## 접속 정보

| 항목 | 값 |
|------|-----|
| Project Ref | `slxjvzzfisxqwnghvrit` |
| API URL | `https://slxjvzzfisxqwnghvrit.supabase.co` |
| Anon Key (legacy) | `eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InNseGp2enpmaXN4cXduZ2h2cml0Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzYwNjU5NTksImV4cCI6MjA5MTY0MTk1OX0.-O9QF1V3mqAmNnlkgYhMVP8m8hPYEy20C9gWO0rgtvY` |
| Publishable Key | `sb_publishable_OLm606X-6yn1ypbCsZ2D1g_pXL5ybQY` |

> **주의**: 이 키들은 클라이언트용(anon/publishable)이므로 코드에 포함 가능. `service_role` 키는 절대 클라이언트에 노출하지 않는다.

### 테스트 계정 (2026-08-14 박제)

| 항목 | 값 |
|------|-----|
| ID (email) | `leegawnhun@gmail.com` |
| PW | `123456` |

> 개발·시뮬레이터 검증용 테스트 계정. 이 계정에 실 카메라 클립(`motion_clips`)·사육장 데이터가 물려 있다(메모리 `project_petcam_clip_verify` 참조).
> **테스트 전용** — 실사용자 데이터 계정으로 승격하지 말 것. 저장소에 평문 기록되어 있으므로 이 비밀번호를 다른 서비스에서 재사용하지 않는다.

## 테이블 구조 (메인 앱 15개 + terra-server IoT)

스키마 원본: [`docs/supabase-schema.md`](./supabase-schema.md)

### 레퍼런스 테이블 (8개) — 공개 읽기, 관리자만 수정

| 테이블 | PK 타입 | 행 수 | 설명 |
|--------|---------|-------|------|
| `species_categories` | TEXT | 4 | 도마뱀/뱀/거북/양서류 |
| `species` | TEXT | 17 | 전체 종 목록 (featured 3 + 기타 14) |
| `care_info` | UUID | 3 | 사육 정보 (레오파드/크레스티드/펫테일) |
| `morph_genetics` | UUID | 3 | 모프 유전 데이터 (위 3종) |
| `guide` | UUID | 1 | 자진신고 가이드 (D-day 2026-06-13) |
| `citations` | TEXT | 25 | 출처/참고문헌 |
| `graph_entities` | TEXT | 69 | 지식 그래프 노드 (종/환경/질병/먹이/장비) |
| `graph_relations` | TEXT | 135 | 지식 그래프 엣지 |

### 유저 테이블 (6개) — 본인만 CRUD (P2 활성화)

| 테이블 | PK | FK 기준 | 설명 |
|--------|-----|---------|------|
| `user_profiles` | UUID (= auth.users.id) | 직접 | 사용자 프로필 |
| `pets` | UUID | user_id → auth.users | 내 반려동물 |
| `pet_events` | UUID | pet_id → pets | 급이/체중/탈피 이벤트 |
| `media` | UUID | pet_id → pets | 사진/영상 |
| `conversations` | UUID | user_id → auth.users | AI 대화 세션 |
| `chat_messages` | UUID | conversation_id → conversations | 대화 메시지 |

### 펫캠 테이블 (1개) — petcam-lab 소유

| 테이블 | PK | FK 기준 | 설명 |
|--------|-----|---------|------|
| `camera_clips` | UUID | user_id → auth.users | 게코캠 영상 세그먼트 메타. mp4 바이트는 petcam-lab 서버가 스트리밍 |

### terra-server IoT 테이블 — 동일 프로젝트 공유 (사육장 제어)

> terra-server 소유. 메인 앱과 **같은 Supabase 프로젝트**를 공유. Flutter는 아래 3개만 연동(캠은 전환 범위 밖). 상세 DDL/프로토콜: [`docs/supabase-schema.md` § terra-server IoT 테이블](./supabase-schema.md) + `~/Downloads/APP_INTEGRATION.md`.

| 테이블 | 앱 동작 | 설명 |
|--------|---------|------|
| `devices` | SELECT | 본인 디바이스 목록 (`is_online`, `last_seen_at`). 페어링은 ESP32가 `POST /devices/pair` |
| `telemetry` | SELECT + Realtime INSERT | DHT22 온/습도 + 액추에이터 상태. 3초 주기, 7일 보관 |
| `commands` | INSERT + Realtime UPDATE | 제어 명령 발행(팬/히터/LED/릴레이) + ack 추적 |

## 인덱스 (9개)

```
idx_species_category         → species(category_id)
idx_pets_user                → pets(user_id)
idx_pet_events_pet_date      → pet_events(pet_id, event_date)
idx_media_pet                → media(pet_id)
idx_media_event              → media(event_id)
idx_conversations_user       → conversations(user_id)
idx_chat_messages_conversation → chat_messages(conversation_id)
idx_graph_relations_from     → graph_relations(from_entity)
idx_graph_relations_to       → graph_relations(to_entity)
```

## RLS 정책

### 레퍼런스 테이블 (8개)

| 정책 | 대상 | 조건 |
|------|------|------|
| `Public read {table}` | SELECT | `USING (true)` — 누구나 읽기 가능 |
| INSERT/UPDATE/DELETE | 없음 | service_role만 가능 (RLS 바이패스) |

### 유저 테이블 — 직접 소유 (user_profiles, pets, conversations)

| 정책 | 조건 |
|------|------|
| SELECT / UPDATE / DELETE | `USING (auth.uid() = user_id)` |
| INSERT | `WITH CHECK (auth.uid() = user_id)` |

> `user_profiles`는 `auth.uid() = id` (PK가 곧 user ID)

### 유저 테이블 — 간접 소유 (pet_events, media, chat_messages)

| 정책 | 조건 |
|------|------|
| SELECT / UPDATE / DELETE | `USING (EXISTS (SELECT 1 FROM {parent} WHERE {parent}.id = {child}.{fk} AND {parent}.user_id = auth.uid()))` |
| INSERT | `WITH CHECK (동일 서브쿼리)` |

부모 테이블 매핑:
- `pet_events`, `media` → `pets.user_id`
- `chat_messages` → `conversations.user_id`

### 펫캠 / terra-server IoT 테이블 (terra-server·petcam-lab 정의)

| 테이블 | 정책 | 조건 |
|--------|------|------|
| `camera_clips` | SELECT | `auth.uid() = user_id` (INSERT 은 petcam-lab service_role) |
| `devices` | SELECT | `auth.uid() = owner_id` |
| `telemetry` | SELECT | 본인 `devices` 의 telemetry 만 (`device_id` 가 본인 소유) |
| `commands` | INSERT | `issued_by = auth.uid()` AND `device_id` 가 본인 소유 |

> 잘못된 쿼리는 Supabase 가 자동으로 빈 결과/403 반환 — 클라이언트가 owner 검증을 직접 할 필요 없음.

## 시드 데이터 소스 매핑

| DB 테이블 | 로컬 파일 |
|-----------|-----------|
| species_categories | `species_repository.dart`에서 추출 (4개 카테고리) — 파일은 2026-11-21 삭제, 원본은 git `9de681d7` |
| species | `lib/features/home/data/species_repository.dart` (17종) — 2026-11-21 삭제, 원본은 git `9de681d7` |
| care_info | `assets/data/care_info/*.json` (3파일) |
| morph_genetics | `assets/data/morphs/*.json` (3파일) |
| guide | `assets/data/guide_steps.json` |
| citations | `assets/data/citations.json` (25개) |
| graph_entities | `assets/data/graph.json` → entities (69개) |
| graph_relations | `assets/data/graph.json` → relations (135개) |

## Flutter 연동 방법 (P2)

### 1. 패키지 설치

```yaml
# pubspec.yaml
dependencies:
  supabase_flutter: ^2.0.0
```

### 2. 초기화 (main.dart)

```dart
import 'package:supabase_flutter/supabase_flutter.dart';

await Supabase.initialize(
  url: 'https://slxjvzzfisxqwnghvrit.supabase.co',
  anonKey: 'eyJhbGciOiJIUzI1NiIs...', // .env로 분리 권장
);
final supabase = Supabase.instance.client;
```

### 3. 레퍼런스 데이터 읽기 (로그인 불필요)

```dart
// species 목록
final species = await supabase.from('species').select();

// care_info (species_id로 조회)
final care = await supabase
    .from('care_info')
    .select()
    .eq('species_id', 'leopard-gecko')
    .single();

// 지식 그래프 (특정 종의 관계)
final relations = await supabase
    .from('graph_relations')
    .select()
    .eq('from_entity', 'ent-species-leogecko');
```

### 4. 인증 (P2 1차: Email/Password)

```dart
// 회원가입
await supabase.auth.signUp(email: email, password: password);

// 로그인
await supabase.auth.signInWithPassword(email: email, password: password);

// 로그아웃
await supabase.auth.signOut();

// 현재 유저
final user = supabase.auth.currentUser;
```

### 5. 유저 데이터 CRUD (로그인 필수)

```dart
// 내 펫 등록
await supabase.from('pets').insert({
  'user_id': supabase.auth.currentUser!.id,
  'species_id': 'leopard-gecko',
  'name': '하루',
  'species_name': '레오파드 게코',
});

// 내 펫 목록 (RLS가 자동으로 본인 것만 반환)
final myPets = await supabase.from('pets').select();
```

## terra-server IoT 연동 (사육장 제어)

> 단일 진실 소스: `~/Downloads/APP_INTEGRATION.md` (terra-server v0.1.0). 사육장 탭(`/smart-cage`)이 사용.

### 아키텍처 — 데이터 변경 2경로

| 경로 | 사용처 | 비고 |
|------|--------|------|
| **REST (terra-api)** `https://api.terra-server.uk` | 페어링(`POST /devices/pair`), R2 presigned URL | 토큰/외부 API 필요한 서버 로직. `Authorization: Bearer <jwt>` |
| **Supabase 직접** (Postgres + RLS) | 디바이스 목록, 명령 발행, 센서 SELECT | 단순 CRUD — REST 거치면 중복 |

- 인증: **Supabase Auth 직접** (terra-api 가 처리 X). 로그인 후 `access_token` 을 Bearer 로.
- 환경변수: `TERRA_SERVER_URL` (`lib/core/config/env_config.dart`, 기본 `https://api.terra-server.uk`). Supabase URL/키는 메인 앱과 공유.

### 명령 발행 (commands INSERT)

```dart
// lib/features/my_cage/data/supabase_module_control_repository.dart
final cmd = await supabase.from('commands').insert({
  'device_id': deviceUuid,                    // 본인 소유여야 RLS 통과
  'issued_by': supabase.auth.currentUser!.id,
  'action': 'heater_toggle',                  // relay_toggle | fan_toggle | heater_toggle |
                                              // heater_clear | led_on | led_up | led_down | token_rotate
  // 'payload': {...}, 'ttl_sec': 60,         // 옵션 (ttl 기본 10초)
}).select().single();
// 발행 즉시 status='pending'. 이후 commands UPDATE Realtime 로 sent→acked 추적.
```

> ⚠ `heater_toggle`/`heater_clear` 는 확인 dialog 권장(`heater_lock_dialog.dart`). `result='rejected_locked'` 시 safety latch → `heater_clear` 유도.

### 텔레메트리 실시간 (telemetry Realtime)

```dart
// lib/features/my_cage/presentation/supabase_module_providers.dart : telemetryStreamProvider
supabase.channel('telemetry-$deviceId')
  .onPostgresChanges(
    event: PostgresChangeEvent.insert,
    schema: 'public', table: 'telemetry',
    filter: PostgresChangeFilter(
      type: PostgresChangeFilterType.eq, column: 'device_id', value: deviceId),
    callback: (payload) => /* t_a/h_a/relay/fan/heater_state ... UI 갱신 */,
  ).subscribe();
// 진입 시 latestTelemetry() 로 최신 1건 seed 후 Realtime 유지.
```

### BLE 페어링 (디바이스 등록)

`flutter_blue_plus` + `permission_handler`. ESP32-S3 BLE 광고 스캔 → RX char 에 `SSID:`/`PASS:`/`NAME:`/`JWT_BEGIN`/`JWT:`(200자 청크)/`CONNECT` 순차 write → TX char notify(`NAME_OK`/`JWT_OK`/`WIFI_OK`/`PAIR_OK <device_id>`/`ERR:`) listen. ESP32 가 `POST /devices/pair` 호출로 마무리.
- 구현: `lib/features/my_cage/data/ble_pairing_repository.dart`, 화면 `device_pairing_screen.dart`.
- Android 권한: `BLUETOOTH_SCAN`/`BLUETOOTH_CONNECT`(12+) + `ACCESS_FINE_LOCATION`(11-) — `AndroidManifest.xml` 선언 + 런타임 요청.

## 마이그레이션 이력

| 순서 | 이름 | 내용 |
|------|------|------|
| 1 | `create_reference_tables` | 레퍼런스 테이블 8개 생성 |
| 2 | `create_user_tables` | 유저 테이블 6개 생성 |
| 3 | `create_indexes` | 인덱스 9개 생성 |
| 4 | `enable_rls_reference_tables` | 레퍼런스 RLS + 공개 읽기 정책 |
| 5 | `enable_rls_user_tables` | 유저 RLS + 본인 CRUD 정책 |
| 6 | `camera_clips` | 게코캠 영상 메타 테이블 + RLS (petcam-lab Stage C) |
| 7 | `clip_favorites` | 즐겨찾기 클라우드 동기화 테이블(owner_id, clip_id, created_at) + owner RLS (2026-07-08) |
| 8 | `behavior_logs_owner_select` | behavior_logs owner SELECT RLS — 앱이 본인 카메라 clip 분류라벨 직접 읽기 (2026-07-08, petcam-lab) |
| 9 | `20260915000000_fcm_notifications` | FCM 설치·알림·이벤트·outbox, RLS/RPC, 커뮤니티·공지·물통 생산자 (2026-09-15) |

> terra-server IoT 테이블(`devices`/`telemetry`/`commands`/`enclosures`/`alerts` 등)은 **terra-server 백엔드가 자체 관리**한다(본 이력에 미포함). 동일 프로젝트 공유.

## Phase별 활용 계획

| Phase | Supabase 활용 범위 |
|-------|-------------------|
| P0 | 로컬 데이터 사용, Supabase 미연동 |
| P1 | 레퍼런스 데이터를 Supabase에서 fetch로 전환 (로그인 불필요) |
| P2 1차 | Email/Password 인증 + 유저 데이터 CRUD |
| P2 2차 | Google + Apple 소셜 로그인 |
| P2 3차 | Kakao 소셜 로그인 (OIDC Custom Provider) |
| **현재** | Supabase 인증 + 유저 CRUD + 게코캠(`camera_clips`) + **terra-server 사육장 IoT 실연동**(디바이스/명령/텔레메트리 Realtime). 캠 라이브/소셜 로그인은 후속 |

### 커뮤니티 테이블 (2026-08-31, 앱 팀 소유)

| 정책 | 조건 |
|------|------|
| `community_posts`/`comments`/`likes`/`notices` SELECT | `TO authenticated USING (true)` — 로그인 유저 전체 열람 |
| posts/comments INSERT·UPDATE | 본인(`author_id = auth.uid()`) |
| posts/comments DELETE | 본인 **또는 운영자**(`community_is_admin()` — `user_profiles.is_admin`, anon 실행권 회수) |
| `community_notices` 쓰기 | 운영자만 (앱은 읽기 전용 배너, 작성은 대시보드) |
| `community_reports` | INSERT 본인 / SELECT 본인 신고건+운영자 / UPDATE 운영자 |
| `community_blocks` | 본인 행만 CRUD — 피드 숨김은 앱 필터 |
| Storage `community-media` | 읽기 authenticated 전체 / 쓰기·삭제 본인 폴더 `{user_id}/` |
| `public_profiles` 뷰 | SECURITY DEFINER(의도적) — `user_profiles`의 id·display_name·avatar_url 3컬럼만 노출 |

DDL 원본: `supabase/migrations/2026-08-31_community_clip_feed.sql`. **커뮤니티 쓰기 API는 uid 없으면 throw** — 비로그인 열람(kPublicPaths)과 구분된다.

## Android FCM 알림 이벤트 저장소 (2026-09-15)

DDL 원본: `supabase/migrations/20260915000000_fcm_notifications.sql`. 이 마이그레이션은
계정별 FCM 설치, 앱 내 알림, 생산 이벤트, 발송 outbox를 한 트랜잭션 흐름으로
연결한다. Firebase 서비스 계정과 ingest bearer secret은 DB·Git에 저장하지 않고
Supabase Edge Function secret으로만 설정한다.

| 객체 | 역할 | 클라이언트 권한 |
|---|---|---|
| `push_devices` | 설치 ID와 현재 FCM token 연결 | 자신의 행만 CRUD. 앱은 `register_push_device(...)` RPC로 token을 등록하고 `deactivate_push_device(...)`로 로그아웃 전 비활성화한다. |
| `app_notifications` | 알림 센터의 단일 기록 | 자신의 행 SELECT와 `read_at` UPDATE만 가능하다. INSERT/DELETE는 생산 경로 전용이다. |
| `notification_events` | 외부·DB 생산자의 idempotent 입력 | 클라이언트 직접 접근 불가. `(source, source_event_id)` 중복은 하나의 알림으로 수렴한다. |
| `notification_outbox` | 실제 FCM 발송 대기·시도 이력 | 클라이언트 직접 접근 불가. `pending`, `processing`, `sent`, `failed`, `cancelled` 상태만 허용한다. |
| `notification_deliveries` | outbox별 설치 단위 FCM 결과 | 클라이언트 직접 접근 불가. 성공한 설치는 재시도에서 다시 claim하지 않는다. |

`notification_events` INSERT 트리거는 `(user_id, source || ':' || source_event_id)`를
`dedupe_key`로 사용해 `app_notifications` 한 건과 `notification_outbox` 한 건을 만든다.
알 수 없는 종류는 ingest 단계에서 422로 거절하며, DB가 만드는 route는 승인된 내부
경로만 사용한다.

알림 센터의 목록·읽음 상태는 `app_notifications`만 `supabase_realtime` publication에
포함한다. 마이그레이션은 publication이 존재하고 아직 이 테이블이 포함되지 않은 경우에만
idempotent하게 추가한다. token, 원본 event, outbox, delivery 같은 운영 테이블은 Realtime에
공개하지 않는다.

### FCM outbox 발송 계약

`dispatch-push` Edge Function은 Supabase Dashboard에서 이름을 `dispatch_push`로 발급한
secret API key 호출로만 실행한다. 새 secret key는 legacy JWT가 아니므로 gateway의
`verify_jwt`는 비활성화하고, 함수가 `SUPABASE_SECRET_KEYS` 환경 map의 같은 이름을 읽어
`apikey` 헤더와 정확히 대조한 뒤에만 OAuth 또는 outbox claim을 시작한다. 공개 HTTP 호출이나
클라이언트가 outbox를 직접 처리하는 경로는 없다. 배포 환경에는 아래 secret을 설정한다.

```sh
supabase secrets set FIREBASE_SERVICE_ACCOUNT_JSON='{"client_email":"...","private_key":"..."}'
```

운영 scheduler는 `dispatch_push` key를 Vault의 `dispatch_push_api_key`에 저장하고 `pg_cron`과
`pg_net`으로 1분마다 호출한다. 이 key는 `apikey` 헤더로만 전달하며 Firebase 자격 증명,
service-role key, 외부 생산자용 `PUSH_EVENT_INGEST_SECRET`과 혼용하거나 외부에 공유하지 않는다.

함수는 `claim_notification_outbox(p_limit)` RPC로 예약 시각이 지난 `pending` 행과 10분을
넘긴 `processing` lease를 `FOR UPDATE SKIP LOCKED`로 원자적으로 `processing`으로 가져온다.
각 claim은 새 `lock_token`을 받고, delivery claim·결과 기록·outbox roll-up은 모두 이 token을
요구한다. 늦게 끝난 worker는 새 worker의 상태를 덮어쓸 수 없다. delivery claim은 token을
반환하지 않으며, send 직전에 별도 service-role RPC가 delivery/outbox fence, enabled 상태,
현재 기기 소유자와 outbox 사용자 일치를 다시 확인한 뒤에만 최신 token을 반환한다.

네트워크 요청과 Supabase RPC/update는 모두 15초 abort signal을 사용한다. 한 실행은 100초
wall-clock budget 안에서 한 번에 outbox 한 건씩 최대 100건을 claim하고 실제 FCM 전송은 최대
200건으로 제한한다(설치 10개씩 동시 전송. 2026-12-27 이전에는 10건·순차라 푸시가 밀렸다). 각 FCM 호출 직전에 공유 전송 예산을 차감하므로 이후 delivery/finalize
RPC가 실패해도 이 상한은 유지된다. 아직 claim하지 않은 행은 다음 실행에 남는다. due 정렬은 `safety.*`,
`device.action.*`, 그 밖의 종류 순서이므로 notice fan-out이 긴급 알림을 막지 않는다.

`notification_deliveries`는 설치별 `sent`/`failed`/재시도 상태와 fence를 보존한다. 따라서 한
설치가 성공한 뒤 다른 설치만 429/5xx로 재시도되어도 성공 설치에는 같은 push를 다시 보내지
않는다. Firebase HTTP v1은 `vivanaut-app` 프로젝트로만 전송하며, `safety.*`는 Android
`vivanaut_safety`, 그 외는 `vivanaut_default` 채널을 쓴다. 알림 data는 `notification_id`,
`kind`, `route`의 문자열만 포함한다.

FCM 응답의 `error.details[]`에서 typed `google.firebase.fcm.v1.FcmError`의
`UNREGISTERED` 또는 typed `INVALID_ARGUMENT`만 해당 설치를 비활성화한다. top-level
`INVALID_ARGUMENT` 및 형식이 깨진 오류 payload는 token을 건드리지 않는 영구 실패다. 429와 5xx는 `Retry-After`를 우선하고,
첫 quota/503 재시도는 최소 60초이며 이후 지수 backoff로 delivery만 재예약한다. 그 밖의
4xx는 token·credential을 기록하지 않는 안전한 오류 코드와 함께 영구 실패로 처리한다.
delivery attempt는 최대 8회(네트워크 catch 포함)이며, 8번째 claim은 `retry_exhausted`로
영구 실패한다. 모든 활성 설치가 처리되면 outbox는 `sent`가 된다.

모든 notification security-definer 함수는 `PUBLIC`, `anon`, `authenticated`의 EXECUTE를
명시적으로 revoke한 뒤 최소 권한만 grant한다. 기기 등록/해제·물통 일정 RPC만
`authenticated`에 열리고, outbox claim·delivery claim·token eligibility·완료·finalize RPC는
`service_role`만 호출할 수 있다.

### 외부 이벤트 ingest 계약

`notification-ingest` Edge Function은 `POST`와
`Authorization: Bearer {PUSH_EVENT_INGEST_SECRET}`만 수락한다. 모든 요청은 아래 필드를
가져야 한다.

Supabase JWT 검증은 이 함수에 대해 `supabase/config.toml`의
`[functions.notification-ingest].verify_jwt = false`로 비활성화한다. 이는 외부 생산자가
Supabase 사용자 JWT를 갖지 않기 때문이며, 함수 내부의 전용 bearer secret 검증을
대체하지 않는다.

```json
{
  "schema_version": 1,
  "event_id": "command:5ec3b4d1:started",
  "type": "device.action.started",
  "occurred_at": "2026-09-15T21:00:03+09:00",
  "user_id": "supabase-auth-user-uuid",
  "payload": {
    "command_id": "5ec3b4d1",
    "device_id": "terra-device-id",
    "execution_source": "schedule",
    "execution_phase": "started",
    "action": "fan_on",
    "result": "succeeded"
  }
}
```

`user_id`는 UUID, `occurred_at`은 timezone 포함 ISO-8601, `event_id`는 비어 있지 않은
문자열, `payload`는 객체여야 한다. 지원 type은 `highlight.ready`, 세 가지
`device.action.*`, `safety.alert`, `safety.recovered`와 내부 생산용 커뮤니티·공지·물통
type이다. device 이벤트는 source가 `schedule` 또는 `timer`이고
`started/succeeded`, `ended/succeeded`, `failed/failed` 조합과 정확히 일치해야 한다.
`highlight.ready`는 `highlight_batch_id`와 timezone-valid `scheduled_for`를 반드시
포함하며, 이 값이 outbox의 예약 발송 시각이 된다.

| HTTP | 의미 |
|---|---|
| 202 | 신규 이벤트 또는 같은 `event_id`의 idempotent 재전송 |
| 400 | JSON/필드/payload 형식 오류 |
| 401 | bearer secret 불일치 |
| 422 | 승인되지 않은 type |

### 데이터베이스 생산자

- 다른 사용자의 게시물에 달린 댓글은 즉시 `community.comment`를 만든다. 자기 댓글은 제외한다.
- 좋아요는 게시물 소유자와 UTC epoch 10분 bucket으로 묶어 `community.like_digest` 한 건을 만들며, outbox가 `pending`인 동안 count·title·body를 갱신한다. KST 변환을 사용하지 않고 자기 좋아요는 제외한다.
- 새 `community_notices` 행은 모든 `auth.users` 계정에 `notice.published`를 fan-out한다.
- 미래 설정 UI는 `schedule_water_tank_notification(p_due_at, p_enclosure_id, p_enclosure_name)` RPC만 호출한다. RPC는 `auth.uid()`와 `enclosures.owner_id`를 대조하므로 다른 사용자의 사육장에 알림을 예약할 수 없다.
