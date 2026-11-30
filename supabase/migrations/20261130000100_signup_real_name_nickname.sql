-- 가입 때 이름(실명)·닉네임 받기 + 닉네임 중복 가드 (2026-11-30 사용자 결정)
-- 계획서: docs/superpowers/plans/2026-11-30-signup-name-nickname.md
--
-- 1. user_profiles.full_name — 운영·고객지원용 실명. 본인 행 RLS로만 읽히고
--    public_profiles 뷰(id, display_name, avatar_url 고정)에는 나가지 않는다.
-- 2. handle_new_user — 가입 metadata `real_name` → full_name, 복사 뒤 metadata에서
--    `real_name`을 지워 JWT·user_metadata에 실명이 남지 않게 한다. search_path 고정.
--    키를 `full_name`으로 두지 않는 건 소셜 로그인 OAuth가 같은 키를 채우기 때문이다.
-- 3. 미인증 재가입 동기화 — 같은 이메일로 인증 전에 다시 가입하면 GoTrue가 기존
--    auth.users 행의 metadata를 UPDATE한다. 그 값을 프로필에 반영하고 `real_name`을 지운다.
-- 4. 닉네임 중복 가드 — 활성 계정(인증 완료·탈퇴 안 함)끼리 lower(btrim) 기준 중복이면
--    23505. 가입·커뮤니티 프로필·글쓰기 유도 세 경로를 DB가 보장한다.
--    한계: 인증 전 계정 둘이 같은 닉네임으로 각각 인증을 마치면 둘 다 남는다(드묾).
-- 5. RPC is_display_name_available — 가입 화면(anon)이 가입 전에 부른다.
--
-- 앱보다 먼저 적용한다(앱 0.189.0+가 RPC를 부른다).
--
-- 되돌리기(이전 handle_new_user 복원 포함):
--   drop trigger if exists on_auth_user_meta_updated on auth.users;
--   drop function if exists public.handle_user_meta_updated();
--   drop trigger if exists user_profiles_guard_display_name on public.user_profiles;
--   drop function if exists public.user_profiles_guard_display_name();
--   drop function if exists public.is_display_name_available(text);
--   drop function if exists public.is_active_account(uuid);
--   CREATE OR REPLACE FUNCTION public.handle_new_user() RETURNS trigger
--     LANGUAGE plpgsql SECURITY DEFINER AS $f$
--   BEGIN
--     INSERT INTO public.user_profiles (id, display_name)
--     VALUES (NEW.id, COALESCE(NEW.raw_user_meta_data->>'display_name', ''));
--     RETURN NEW;
--   END; $f$;
--   -- full_name 컬럼은 데이터가 있으면 지우지 않는다(필요 시 alter table ... drop column full_name).

-- 1 ─────────────────────────────────────────────
alter table public.user_profiles add column if not exists full_name text;

-- 4(먼저: 2·3이 쓰는 판정) ──────────────────────
create or replace function public.is_active_account(p_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from auth.users u
    where u.id = p_id
      and u.deleted_at is null
      and u.email_confirmed_at is not null
  );
$$;

revoke execute on function public.is_active_account(uuid) from public, anon, authenticated;

create or replace function public.user_profiles_guard_display_name()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_norm text := lower(btrim(coalesce(new.display_name, '')));
begin
  if v_norm = '' then
    return new;
  end if;
  if tg_op = 'UPDATE'
     and lower(btrim(coalesce(old.display_name, ''))) = v_norm then
    return new; -- 닉네임이 그대로면(대소문자·공백만 바뀐 경우 포함) 다시 보지 않는다
  end if;
  perform pg_advisory_xact_lock(hashtext('user_profiles.display_name:' || v_norm));
  if exists (
    select 1 from public.user_profiles p
    where p.id <> new.id
      and lower(btrim(p.display_name)) = v_norm
      and public.is_active_account(p.id)
  ) then
    raise exception '이미 쓰는 닉네임입니다'
      using errcode = '23505';
  end if;
  return new;
end;
$$;

revoke execute on function public.user_profiles_guard_display_name() from public, anon, authenticated;

drop trigger if exists user_profiles_guard_display_name on public.user_profiles;
create trigger user_profiles_guard_display_name
  before insert or update of display_name on public.user_profiles
  for each row execute function public.user_profiles_guard_display_name();

-- 5 ─────────────────────────────────────────────
create or replace function public.is_display_name_available(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select lower(btrim(coalesce(p_name, ''))) <> ''
    and not exists (
      select 1 from public.user_profiles p
      where lower(btrim(p.display_name)) = lower(btrim(p_name))
        and p.id is distinct from auth.uid()
        and public.is_active_account(p.id)
    );
$$;

revoke execute on function public.is_display_name_available(text) from public;
grant execute on function public.is_display_name_available(text) to anon, authenticated;

-- 2 ─────────────────────────────────────────────
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.user_profiles (id, display_name, full_name)
  values (
    new.id,
    coalesce(btrim(new.raw_user_meta_data->>'display_name'), ''),
    nullif(btrim(new.raw_user_meta_data->>'real_name'), '')
  );
  if new.raw_user_meta_data ? 'real_name' then
    update auth.users
      set raw_user_meta_data = raw_user_meta_data - 'real_name'
      where id = new.id;
  end if;
  return new;
end;
$$;

-- 3 ─────────────────────────────────────────────
create or replace function public.handle_user_meta_updated()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.user_profiles p
    set full_name = coalesce(nullif(btrim(new.raw_user_meta_data->>'real_name'), ''), p.full_name),
        display_name = case
          when new.email_confirmed_at is null
               and nullif(btrim(new.raw_user_meta_data->>'display_name'), '') is not null
            then btrim(new.raw_user_meta_data->>'display_name')
          else p.display_name
        end
    where p.id = new.id;
  update auth.users
    set raw_user_meta_data = raw_user_meta_data - 'real_name'
    where id = new.id;
  return new;
end;
$$;

revoke execute on function public.handle_user_meta_updated() from public, anon, authenticated;

drop trigger if exists on_auth_user_meta_updated on auth.users;
create trigger on_auth_user_meta_updated
  after update of raw_user_meta_data on auth.users
  for each row
  when (new.raw_user_meta_data ? 'real_name')
  execute function public.handle_user_meta_updated();
