-- 둘러보기(데모) 사육장 fixture 추출 — 읽기 전용 SELECT.
--
-- 출처(앱 번들에는 넣지 않는다): 테스트 계정의 '사육장 5'
--   devices.device_id = 'terra-9e3f0f4a' (board mosfet, 허브 아님)
--   기간 KST 2026-10-03 00:00 ~ 2026-10-10 00:00 (7일, 기준일 10-09)
-- 선정 근거·검수: docs/superpowers/plans/2026-12-17-demo-browse.md "가정"
-- 결과 JSON을 assets/demo/cage_week.json으로 저장한다. id류 칸은 넣지 않는다.
with dev as (
  select id from devices where device_id = 'terra-9e3f0f4a'
),
win as (
  select timestamptz '2026-10-02 15:00:00+00' as from_at,
         timestamptz '2026-10-09 15:00:00+00' as to_at
)
select json_build_object(
  'base_day', '2026-10-09',
  'buckets', (
    select coalesce(json_agg(json_build_object(
      'bucket', t.bucket,
      'sample_count', t.sample_count,
      't_a_avg', t.t_a_avg, 't_a_min', t.t_a_min, 't_a_max', t.t_a_max,
      'h_a_avg', t.h_a_avg, 'h_a_min', t.h_a_min, 'h_a_max', t.h_a_max,
      't_a_count', t.t_a_count, 'h_a_count', t.h_a_count
    ) order by t.bucket), '[]'::json)
    from telemetry_30m t, dev, win
    where t.device_id = dev.id and t.bucket >= win.from_at and t.bucket < win.to_at
  ),
  'commands', (
    select coalesce(json_agg(json_build_object(
      'issued_at', c.issued_at,
      'action', c.action,
      'payload', c.payload,
      'status', c.status,
      'result', c.result,
      'source', c.source
    ) order by c.issued_at), '[]'::json)
    from commands c, dev, win
    where c.device_id = dev.id and c.issued_at >= win.from_at and c.issued_at < win.to_at
      and c.action <> 'lcd_bitmap'
  )
) as fixture;
