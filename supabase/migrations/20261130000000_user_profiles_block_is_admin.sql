-- user_profiles.is_admin 자기 수정 차단 (2026-11-30)
--
-- 문제: anon·authenticated가 user_profiles 전 컬럼에 INSERT·UPDATE 권한을 갖고,
--   RLS는 "본인 행"만 본다. 그래서 일반 사용자가 ① 자기 행 UPDATE로, 또는
--   ② 자기 행 DELETE 뒤 is_admin=true로 INSERT해 관리자가 될 수 있었다.
--   community_is_admin()이 이 컬럼을 믿어 커뮤니티 숨김·신고 처리 권한이 열린다.
--   로컬 격리 DB(운영 정의 재현)에서 두 경로 모두 재현, 운영에 is_admin=true 행 0개(악용 흔적 없음).
--
-- 해결: BEFORE INSERT/UPDATE 가드 트리거. 컬럼 권한(REVOKE/GRANT) 대신 트리거로 하는 이유 —
--   컬럼 권한은 새 컬럼(full_name, experience_hidden 초안 등)마다 GRANT를 잊으면 앱 저장이
--   조용히 깨진다. 트리거는 is_admin 하나만 본다.
--   SECURITY INVOKER라 current_user가 호출 역할이다. anon·authenticated만 막고,
--   postgres(가입 트리거 handle_new_user·대시보드 SQL)·service_role(서버)은 통과한다.
--   관리자 지정은 대시보드 SQL이나 service_role로 한다.
--
-- 되돌리기:
--   drop trigger if exists user_profiles_guard_is_admin on public.user_profiles;
--   drop function if exists public.user_profiles_guard_is_admin();

create or replace function public.user_profiles_guard_is_admin()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    if tg_op = 'INSERT' and new.is_admin then
      raise exception 'is_admin은 앱에서 바꿀 수 없습니다'
        using errcode = '42501';
    end if;
    if tg_op = 'UPDATE' and new.is_admin is distinct from old.is_admin then
      raise exception 'is_admin은 앱에서 바꿀 수 없습니다'
        using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;

revoke execute on function public.user_profiles_guard_is_admin() from public, anon, authenticated;

drop trigger if exists user_profiles_guard_is_admin on public.user_profiles;
create trigger user_profiles_guard_is_admin
  before insert or update on public.user_profiles
  for each row execute function public.user_profiles_guard_is_admin();
