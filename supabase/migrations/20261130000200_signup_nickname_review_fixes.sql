-- 가입 닉네임 가드 보완 (2026-11-30 /code-review 반영). 20261130000100 위에 덮어쓴다.
--
-- 1. 인증 시점 재확인 — 인증 전 계정은 닉네임을 점유하지 않아, 기다리는 사이 다른 사람이
--    같은 닉네임을 가져갈 수 있다. 인증(email_confirmed_at null → 값)하는 순간 활성 계정과
--    겹치면 그 프로필의 닉네임을 비운다(글쓰기 때 닉네임 유도 다이얼로그가 다시 묻는다).
-- 2. 가입 중 중복 — 옛 앱(가입 전 RPC 확인 없음)이나 확인과 가입 사이 경합에서 가드가 23505를
--    내면 가입 전체가 500으로 실패했다. 가입은 받고 닉네임만 비운다.
-- 3. 정규화 — NFC 정규화 + 보이지 않는 문자(U+00AD, U+200B~U+200F, U+2060, U+FEFF) 제거 +
--    앞뒤 공백 제거 + 소문자. 겉보기에 같은 닉네임을 같은 것으로 센다(가드·RPC·1 공통).
-- 4. 길이 상한 — 앱은 문자소 기준 닉네임 10자·이름 30자다. DB는 문자소를 셀 수 없어(이모지
--    결합은 코드포인트가 여러 개) 남용 방지 상한만 둔다: 닉네임 50·이름 100 코드포인트.
--    가입 트리거는 넘치면 자르고, 프로필 직결 저장은 22001로 막는다.
--
-- 되돌리기: 20261130000100 파일의 같은 이름 함수 4개(handle_new_user,
--   handle_user_meta_updated, user_profiles_guard_display_name, is_display_name_available)를
--   그 파일 내용으로 다시 만들고, 아래를 실행한다.
--   drop trigger if exists on_auth_user_confirmed on auth.users;
--   drop function if exists public.handle_user_confirmed();
--   alter table public.user_profiles drop constraint if exists user_profiles_full_name_len;
--   drop function if exists public.nickname_key(text);

-- 3 ─────────────────────────────────────────────
create or replace function public.nickname_key(p text)
returns text
language sql
immutable
set search_path = ''
as $$
  select lower(btrim(
    regexp_replace(
      normalize(coalesce(p, ''), NFC),
      E'[­​-‏⁠﻿]', '', 'g'),
    E' \t\n\r 　'));
$$;

-- 4 ─────────────────────────────────────────────
alter table public.user_profiles
  drop constraint if exists user_profiles_full_name_len;
alter table public.user_profiles
  add constraint user_profiles_full_name_len
  check (full_name is null or char_length(full_name) <= 100);

-- 가드: 정규화 키 + 길이 상한 ──────────────────────
create or replace function public.user_profiles_guard_display_name()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_key text := public.nickname_key(new.display_name);
begin
  if v_key = '' then
    return new;
  end if;
  if tg_op = 'UPDATE'
     and public.nickname_key(old.display_name) = v_key then
    return new; -- 겉보기 같은 닉네임이면 다시 보지 않는다
  end if;
  if char_length(btrim(new.display_name)) > 50 then
    raise exception '닉네임이 너무 깁니다'
      using errcode = '22001';
  end if;
  perform pg_advisory_xact_lock(hashtext('user_profiles.display_name:' || v_key));
  if exists (
    select 1 from public.user_profiles p
    where p.id <> new.id
      and public.nickname_key(p.display_name) = v_key
      and public.is_active_account(p.id)
  ) then
    raise exception '이미 쓰는 닉네임입니다'
      using errcode = '23505';
  end if;
  return new;
end;
$$;

create or replace function public.is_display_name_available(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.nickname_key(p_name) <> ''
    and not exists (
      select 1 from public.user_profiles p
      where public.nickname_key(p.display_name) = public.nickname_key(p_name)
        and p.id is distinct from auth.uid()
        and public.is_active_account(p.id)
    );
$$;

-- 2 + 4 ─────────────────────────────────────────
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text := left(coalesce(btrim(new.raw_user_meta_data->>'display_name'), ''), 50);
  v_real text := left(nullif(btrim(new.raw_user_meta_data->>'real_name'), ''), 100);
begin
  begin
    insert into public.user_profiles (id, display_name, full_name)
    values (new.id, v_name, v_real);
  exception when unique_violation then
    -- 닉네임 중복(가드 23505): 가입은 받고 닉네임만 비운다.
    insert into public.user_profiles (id, display_name, full_name)
    values (new.id, '', v_real);
  end;
  if new.raw_user_meta_data ? 'real_name' then
    update auth.users
      set raw_user_meta_data = raw_user_meta_data - 'real_name'
      where id = new.id;
  end if;
  return new;
end;
$$;

create or replace function public.handle_user_meta_updated()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_real text := left(nullif(btrim(new.raw_user_meta_data->>'real_name'), ''), 100);
begin
  -- GoTrue는 가입 INSERT 직후 메모리의 metadata(real_name 포함)를 UPDATE로 다시 쓴다
  -- (로컬 v2.186.0 로그 확인). 그래서 이 트리거가 실명 제거를 한 번 더 책임진다.
  begin
    update public.user_profiles p
      set full_name = coalesce(v_real, p.full_name),
          display_name = case
            when new.email_confirmed_at is null
                 and nullif(btrim(new.raw_user_meta_data->>'display_name'), '') is not null
              then left(btrim(new.raw_user_meta_data->>'display_name'), 50)
            else p.display_name
          end
      where p.id = new.id;
  exception when unique_violation then
    -- 가입 때 중복으로 비운 닉네임을 되살리지 않는다(가입이 500으로 깨지지 않게).
    update public.user_profiles p
      set full_name = coalesce(v_real, p.full_name)
      where p.id = new.id;
  end;
  update auth.users
    set raw_user_meta_data = raw_user_meta_data - 'real_name'
    where id = new.id;
  return new;
end;
$$;

-- 1 ─────────────────────────────────────────────
create or replace function public.handle_user_confirmed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_key text;
begin
  select public.nickname_key(p.display_name) into v_key
    from public.user_profiles p where p.id = new.id;
  if coalesce(v_key, '') = '' then
    return new;
  end if;
  perform pg_advisory_xact_lock(hashtext('user_profiles.display_name:' || v_key));
  if exists (
    select 1 from public.user_profiles p
    where p.id <> new.id
      and public.nickname_key(p.display_name) = v_key
      and public.is_active_account(p.id)
  ) then
    update public.user_profiles set display_name = '' where id = new.id;
  end if;
  return new;
end;
$$;

revoke execute on function public.handle_user_confirmed() from public, anon, authenticated;

drop trigger if exists on_auth_user_confirmed on auth.users;
create trigger on_auth_user_confirmed
  after update of email_confirmed_at on auth.users
  for each row
  when (old.email_confirmed_at is null and new.email_confirmed_at is not null)
  execute function public.handle_user_confirmed();
