# 회원가입: 이름 + 닉네임 받기 — 설계서 (검수 반영판)

- 날짜: 2026-11-30
- 트랙: Critical (앱 파일 6개 이상 + 운영 DB 마이그레이션)
- 상태: 사용자 승인 전. 승인 뒤 Task 분해한 계획서(`executing-plans`)로 바꾼다.
- 검수: `reports/2026-11-30-signup-name-nickname-review-final.md` (Claude 독립 2관점)

## 사용자 결정 (2026-11-30)

- 회원가입에서 **이름(실명)과 닉네임을 둘 다 필수로** 받는다.
- 이름 용도는 **운영·고객지원용**(A/S·문의 본인 확인)이다. 다른 사용자에게 보이지 않는다.
- 가입 때도 **닉네임 중복을 확인**한다.
- 이 결정은 Figma 메모(`1142:9349`)의 "닉네임 (자동생성)"과 PRD §314보다 늦어서 우선한다. Figma에는 가입 화면 시안이 없다.

## 현재 상태 (운영 DB SELECT·코드로 확인)

| 항목 | 현재 |
|---|---|
| 가입 입력 | 닉네임·이메일·비밀번호·비밀번호 확인. 닉네임은 빈 값만 검사 |
| 프로필 생성 | `auth.users` AFTER INSERT 트리거 `handle_new_user` → `user_profiles(id, display_name)`. SECURITY DEFINER인데 `search_path` 미설정 |
| `user_profiles` 읽기 | 본인만(RLS). UPDATE 정책은 본인 행 전체 |
| 공개 view | `public_profiles` = `id, display_name, avatar_url`(컬럼 고정 view), anon 읽기 가능 |
| 닉네임 중복 제약 | 없음. 커뮤니티 프로필의 23505 안내는 지금 한 번도 안 뜬다 |
| 닉네임 입력 경로 | ① 가입 화면 ② 커뮤니티 프로필(10자·23505 안내) ③ 글쓰기 유도 다이얼로그(`compose_screen.dart:113`, 제한 없음·실패 무시) |
| 운영 데이터 | 프로필 87행 = 탈퇴(소프트 삭제) 31 + 미인증 3 + 활성 인증 약 53. **활성 인증 계정끼리 중복 0.** 10자 초과 28행 |
| 격리 DB | Supabase 브랜치 0개. 로컬 마이그레이션에 `user_profiles` 기반 DDL 없음 |

## 설계

### 1. DB — 마이그레이션 1개 (운영 적용은 사용자 승인 뒤, 앱보다 먼저)

`supabase/migrations/20261130000100_signup_real_name_nickname.sql` (같은 날 `20261130000000_user_profiles_block_is_admin.sql`이 먼저 적용된다)

1. **`user_profiles.full_name text`** 컬럼 추가(nullable).
2. **`handle_new_user` 교체** (`set search_path = ''`, 스키마 이름 붙임):
   - `display_name` ← `btrim(meta->>'display_name')`(없으면 '').
   - `full_name` ← `nullif(btrim(meta->>'real_name'), '')`.
     - metadata 키를 `real_name`으로 하는 이유: 소셜 로그인 OAuth가 자동으로 채우는 `full_name`과 섞이지 않게 하려는 것이다.
   - 복사한 뒤 `auth.users.raw_user_meta_data`에서 `real_name` 키를 지운다.
     - 그러면 실명이 JWT에 실리지 않는다. 가입 직후에는 인증 전이라 세션이 없어서 첫 토큰부터 빠진다.
3. **미인증 재가입 동기화**: 격리 DB에서 GoTrue가 기존 행을 UPDATE하는지 확인한다.
   - UPDATE하면: `auth.users` AFTER UPDATE 트리거(`email_confirmed_at is null`이고 metadata에 `real_name`·`display_name`이 있을 때)로 프로필을 덮고 `real_name`을 지운다.
   - UPDATE하지 않으면 이 항목은 빼고 시뮬레이션에 결과를 적는다.
4. **활성 계정 판정 함수** `public.is_active_account(uuid)`: `auth.users`에서 `deleted_at is null and email_confirmed_at is not null`인지 본다. 내부용이고 anon에게 실행권을 주지 않는다.
5. **닉네임 중복 가드 트리거** `user_profiles` BEFORE INSERT OR UPDATE OF display_name:
   - `pg_advisory_xact_lock(hashtext(lower(btrim(new.display_name))))`로 같은 닉네임끼리 줄 세운다.
   - 자기 행이 아니고 활성 계정인 다른 행이 같은 `lower(btrim)` 값을 가지면 `raise exception using errcode = '23505'`.
   - 빈 닉네임은 검사하지 않는다.
   - 효과: 세 입력 경로 모두에서 DB가 보장한다. 탈퇴·미인증 계정은 닉네임을 점유하지 않는다. 커뮤니티 프로필의 기존 23505 안내가 동작하기 시작한다.
   - 남는 틈: 미인증 두 명이 같은 닉네임으로 가입한 뒤 둘 다 인증하면 중복이 생긴다. 드물어서 감수한다.
6. **RPC `public.is_display_name_available(p_name text) returns boolean`**: security definer, `search_path = ''`. 위 5와 같은 기준(활성 계정만, 로그인 상태면 본인 제외)이다. anon·authenticated 실행 가능하고 기본 권한으로 확인했다.
7. `public_profiles` view는 건드리지 않는다.
8. 되돌리기 SQL(이전 `handle_new_user` 정의·트리거·함수 삭제)을 마이그레이션 머리 주석에 둔다.
9. `docs/supabase-schema.md` 갱신.

### 2. 앱

| 파일 | 변경 |
|---|---|
| `auth/data/auth_repository.dart` | `signUp(email, password, realName, displayName)` → metadata `{'display_name', 'real_name'}`. `isDisplayNameAvailable(name)`(RPC) |
| `auth/presentation/signup_screen.dart` | 맨 위에 **이름** 칸(필수, `characters` 기준 30자 이하). 닉네임은 필수 + `characters` 10자 이하 + 가입 버튼을 누를 때 RPC 확인 |
| `community/presentation/compose_screen.dart` | 유도 다이얼로그에 10자 제한. 23505면 다이얼로그에 중복 안내를 띄우고 게시하지 않음. 다른 실패는 지금처럼 폴백 게시 |
| `assets/l10n/ko.json` | `auth_real_name`("이름"), `auth_real_name_required`, `auth_real_name_too_long`. 닉네임 문구는 `commu_profile_nickname_*`를 재사용. 값이 닉네임인 옛 키 `auth_name_required`·`auth_display_name`은 가입 화면이 쓰지 않게 되면 정리 |
| `CHANGELOG.md`, `pubspec.yaml` | feat → minor, build+1 |
| `test/…` | 가입 화면 위젯 테스트, repository metadata 테스트, compose 다이얼로그 23505 테스트 |

`UserProfile`에는 `fullName`을 넣지 않는다(쓰는 화면이 없다. U5에서 실명 UI를 하기로 하면 그때 넣는다). PGRST202 폴백도 두지 않는다. 배포 순서를 "운영 마이그레이션 → 앱"으로 고정한다.

**가입 흐름**
1. 폼 검증(빈 값·길이·이메일·비밀번호 규칙) → `isDisplayNameAvailable`.
2. false → 닉네임 칸 아래 "중복되지 않는 이름으로 설정해 주세요". 가입하지 않는다.
3. 네트워크 오류 → 기존 가입 오류처럼 알리고 가입하지 않는다.
4. true → `signUp`. 확인과 가입 사이 경합으로 가드가 막으면 Supabase는 일반 가입 오류를 준다. 그 메시지를 중복으로 바꿔 보이지 않는다(다른 트리거 장애와 구분할 수 없어서). 드물다.

**유저 체험 시뮬레이션**
- 칸 순서: 이름 → 닉네임 → 이메일 → 비밀번호 → 비밀번호 확인.
- 이름을 비우면 "이름을 입력해주세요". 닉네임 11자면 "닉네임은 10자까지 쓸 수 있어요".
- 다른 사람이 쓰는 닉네임이면, 다 채우고 가입을 누를 때 잠깐 "가입 중"이 됐다가 닉네임 칸에 중복 안내가 뜬다. 다른 칸 입력은 그대로 남는다.
- 인증 코드 화면에서 나갔다가 같은 이메일·닉네임으로 다시 가입하면 중복으로 막히지 않는다(미인증 계정은 세지 않는다). 프로필 값이 두 번째 입력으로 바뀌는지는 격리 DB 결과로 확정한다.
- 탈퇴한 사람의 옛 닉네임은 새 가입자가 쓸 수 있다.
- 커뮤니티에는 닉네임만 보이고 이름은 어디에도 안 보인다.
- 이미 가입한 사람이 자기 이메일·닉네임으로 다시 가입을 시도하면 "이미 가입된 이메일" 대신 닉네임 중복 안내가 먼저 뜬다. RPC가 이메일 존재 여부를 알려 주면 계정 열거가 되므로 감수한다.

### 3. 범위 밖

- 가입 화면을 `VivaTextField`(Figma 스타일)로 교체: 시안이 없다.
- 기존 10자 초과 28행 정리: 커뮤니티 프로필을 저장할 때 걸린다(지금과 같다).
- **`user_profiles.is_admin` 자기 수정 가능 문제**(검수 중 발견): 별도 작업으로 처리한다.

## 가정

| 가정 | 상태 |
|---|---|
| 트리거는 signUp(인증 전) 때 돌고 metadata가 들어 있다 | 확인 |
| anon이 public 함수를 실행할 수 있다 | 확인(`pg_default_acl`) |
| AFTER INSERT 트리거 안에서 `auth.users` metadata를 고칠 수 있고, 첫 세션 JWT에 `real_name`이 없다 | 확인(로컬 격리 DB 2026-11-30) |
| 미인증 재가입 때 GoTrue가 기존 행을 UPDATE한다 | **아니다**(로컬 GoTrue v2.186.0) — 첫 가입의 비밀번호·닉네임·이름이 그대로 남는다. 동기화 트리거는 안전망으로 둔다 |
| 가드가 23505를 내면 PostgREST가 앱에 `code: 23505`로 전달한다 | 확인(409, code 23505) |

## 실패 시나리오

- 트리거 교체 오류 → 모든 신규 가입 실패. 격리 DB 4시나리오를 통과한 뒤 운영에 적용하고, 적용 직후 테스트 계정으로 1회 가입한다. 되돌리기 SQL을 준비해 둔다.
- 가드 트리거 오류 → 커뮤니티 프로필 저장·글쓰기 닉네임 저장 실패. 같은 격리 검증 대상이다.
- 누군가 `public_profiles`를 `select *`로 다시 만들면 실명이 공개된다 → view 정의 위에 경고 주석을 단다.

## 검증 방법

1. `flutter analyze` 0, `flutter test`(신규 테스트 + `text_scale_overflow_test`).
2. 격리 DB: 운영 public·auth 함수 정의를 스키마만 덤프해 로컬 supabase 스택에 올리고 마이그레이션을 적용한 뒤 아래를 확인한다.
   ① 정상 가입: 두 컬럼 저장, metadata에 `real_name` 없음, JWT 디코드
   ② 미인증 재가입(다른 값)
   ③ 활성 계정과 같은 닉네임: RPC false, 직결 UPDATE 23505
   ④ 탈퇴·미인증 계정 닉네임 재사용 허용
3. 운영 적용 뒤: 테스트 계정 가입 1회. 실기기 확인은 사용자.

## 사용자가 정할 것

- **U1** 격리 검증 방법: 운영 스키마 덤프(읽기) → 로컬 스택(추천, 무료) / Supabase 브랜치(유료일 수 있음).
- **U2** 운영 DB 마이그레이션 적용 승인(격리 검증 뒤 다시 묻는다).
- **U3** 이름 30자 상한.
- **U4** 개인정보 처리방침에 "이름" 추가, 탈퇴 시 실명 파기(지금은 소프트 삭제라 30일 이상 남는다 — terra-server 탈퇴 경로에서 `full_name` null 처리를 서버팀에 요청할지).
- **U5** 실명을 앱에서 보고 고치는 화면(내 계정)이 필요한지. 없으면 가입 때 오타는 고객지원으로만 고친다. 기존 약 53명은 이름이 비어 있다.

## 격리 검증 결과 (2026-11-30, 로컬 Supabase CLI 2.75.0 · GoTrue v2.186.0 · 포트 563xx)

운영에서 SELECT로 읽은 `user_profiles` 정의(컬럼·RLS 4개·전 컬럼 INSERT/UPDATE 권한·`handle_new_user`·`public_profiles`·`community_is_admin`)를 재현한 뒤 두 마이그레이션을 적용했다.

| 시나리오 | 결과 |
|---|---|
| ① 정상 가입 | display_name·full_name 앞뒤 공백 제거해 저장. DB metadata·인증 뒤 JWT에 `real_name` 없음. 본인 SELECT로 full_name 보임, `public_profiles`엔 3컬럼뿐. 단, signUp **응답 본문**의 user_metadata에는 보낸 값이 그대로 돌아온다(요청한 본인에게만) |
| ② 미인증 재가입 | GoTrue가 행을 바꾸지 않아 첫 값 유지(비밀번호 포함, 기존 동작) |
| ③ 활성 계정과 같은 닉네임 | RPC false(공백·빈 값 포함), 본인은 true. 직결 UPDATE 409/23505. 공백만 바꾼 자기 닉네임·다른 컬럼만 저장은 통과. 확인과 가입 사이 경합은 가입 500(code 23505) |
| ④ 미인증·탈퇴 계정 닉네임 | RPC true, 다른 계정이 UPDATE로 가져갈 수 있음 |
| is_admin | 수정 전: 자기 행 UPDATE와 DELETE 후 INSERT 둘 다로 관리자 승격 재현. 수정 뒤: 둘 다 403/42501, 일반 프로필 저장·SQL 관리자 지정 통과. 운영 is_admin=true 행 0개 |
| 권한 | anon이 `is_active_account` 호출 401, 트리거 함수 RPC 노출 없음 |
| 되돌리기 | 머리 주석 SQL 실행 → 트리거 `on_auth_user_created`만 남고 가입 정상. 다시 적용(멱등) 정상 |
