-- 예약·하이라이트 푸시를 온습도 푸시와 같은 형식으로 (2026-12-27 사용자 결정)
--
-- 제목 = `[용건] 사육장`, 본문 = 상세. 온습도 푸시(2026-12-10)와 같은 모양이다.
--   [분무 시작] 가고일 / 예약한 분무가 시작됐어요.
--   [온열매트 끄기 실패] 크레 / 기기가 꺼져 있거나 연결이 끊겼어요. …
--   [하이라이트] 가고일 / 12월 24일 활동 영상이 준비됐어요. (카메라 4)
-- 이름을 모르면 용건만 쓴다(온습도 푸시와 같다). 온습도 분기는 그대로다.
--
-- 바탕: 운영 `notification_event_after_insert`(prosrc md5
-- b658bdfc1c2c432f5be0deeda2f44282 = 20261227000000 파일과 동일, 2026-12-27 확인).
-- 되돌리기: 20261227000000 파일의 함수를 다시 적용한다.

CREATE OR REPLACE FUNCTION public.notification_event_after_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_notification_id UUID;
  v_category TEXT;
  v_title TEXT;
  v_body TEXT;
  v_route TEXT;
  v_post_id TEXT;
  v_raw_device_name TEXT;
  v_group_name TEXT;
  v_camera_name TEXT;
  v_action_label TEXT;
  v_action_noun TEXT;
  v_action_done TEXT;
  v_result TEXT;
  v_push_enabled BOOLEAN := true;
BEGIN
  v_category := split_part(NEW.type, '.', 1);
  v_route := '/notifications';
  v_raw_device_name := NULLIF(NEW.payload ->> 'device_name', '');
  IF NEW.type LIKE 'device.action.%' THEN
    -- 사육장(그룹) 이름이 있으면 기기 이름 대신 쓴다. payload의 enclosure_id는
    -- 서버 캐시라 그룹을 옮긴 직후 옛 값일 수 있어 devices의 현재 그룹을 읽는다.
    -- id는 text로 비교한다: uuid 변환이 실패하면 이벤트 적재 전체가 실패한다.
    SELECT NULLIF(btrim(e.name), '') INTO v_group_name
    FROM public.devices AS d
    JOIN public.enclosures AS e ON e.id = d.enclosure_id AND e.owner_id = d.owner_id
    WHERE d.id::text = NEW.payload ->> 'device_id'
      AND d.owner_id = NEW.user_id;
    v_raw_device_name := COALESCE(v_group_name, v_raw_device_name);
  END IF;
  v_result := NEW.payload ->> 'result';
  -- 시작·종료는 이벤트 종류가 아니라 명령으로 정한다. 끄기만 있는 예약은
  -- started로 온다. 실패·건너뜀은 켜기인지 끄기인지까지 적는다.
  SELECT a.noun, a.label, a.done INTO v_action_noun, v_action_label, v_action_done
  FROM (VALUES
    ('mist',      '분무',     '분무',          '예약한 분무가 시작됐어요.'),
    ('fan_on',    '환기팬',   '환기팬 켜기',   '예약한 환기팬이 켜졌어요.'),
    ('fan_off',   '환기팬',   '환기팬 끄기',   '예약한 환기팬이 꺼졌어요.'),
    ('fan2_on',   '온열매트', '온열매트 켜기', '예약한 온열매트가 켜졌어요.'),
    ('fan2_off',  '온열매트', '온열매트 끄기', '예약한 온열매트가 꺼졌어요.'),
    ('led_on',    'LED',      'LED 켜기',      '예약한 LED가 켜졌어요.'),
    ('led_off',   'LED',      'LED 끄기',      '예약한 LED가 꺼졌어요.'),
    ('heater_on', '히터',     '히터 켜기',     '예약한 히터가 켜졌어요.'),
    ('heater_off','히터',     '히터 끄기',     '예약한 히터가 꺼졌어요.'),
    ('relay_on',  '워터펌프', '워터펌프 켜기', '예약한 워터펌프가 켜졌어요.'),
    ('relay_off', '워터펌프', '워터펌프 끄기', '예약한 워터펌프가 꺼졌어요.')
  ) AS a(action, noun, label, done)
  WHERE a.action = NEW.payload ->> 'action';
  v_action_noun := COALESCE(v_action_noun, '예약');
  v_action_label := COALESCE(v_action_label, '예약');

  CASE NEW.type
    WHEN 'highlight.ready' THEN
      -- 카메라마다 한 건씩 오므로 제목에 그룹, 본문에 카메라 이름을 적는다.
      SELECT NULLIF(btrim(c.name), ''), NULLIF(btrim(e.name), '')
      INTO v_camera_name, v_group_name
      FROM public.cameras AS c
      LEFT JOIN public.enclosures AS e ON e.id = c.enclosure_id AND e.owner_id = c.owner_id
      WHERE c.id::text = NEW.payload ->> 'camera_id'
        AND c.owner_id = NEW.user_id;
      v_title := concat_ws(' ', '[하이라이트]', COALESCE(v_group_name, v_camera_name));
      -- 2026-09-23 앱팀 요청: 어느 밤인지 알 수 있게 날짜 명시. day_key 없거나 형식이 다르면 '어젯밤'.
      v_body := CASE
        WHEN NEW.payload ->> 'day_key' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
          format('%s월 %s일 활동 영상이 준비됐어요.',
                 ltrim(split_part(NEW.payload ->> 'day_key', '-', 2), '0'),
                 ltrim(split_part(NEW.payload ->> 'day_key', '-', 3), '0'))
        ELSE '어젯밤 활동 영상이 준비됐어요.'
      END || CASE WHEN v_group_name <> v_camera_name THEN format(' (%s)', v_camera_name) ELSE '' END;
      v_route := '/crecam/highlights';
    WHEN 'device.action.started', 'device.action.ended' THEN
      v_title := concat_ws(' ', format('[%s %s]', v_action_noun,
        CASE WHEN NEW.type = 'device.action.ended' OR NEW.payload ->> 'action' LIKE '%\_off'
          THEN '종료' ELSE '시작' END), v_raw_device_name);
      v_body := COALESCE(v_action_done, CASE NEW.type
        WHEN 'device.action.ended' THEN '예약한 동작이 끝났어요.'
        ELSE '예약한 동작이 시작됐어요.' END);
      v_route := '/home/routines';
    WHEN 'device.action.failed' THEN
      v_title := concat_ws(' ', format('[%s 실패]', v_action_label), v_raw_device_name);
      v_body := CASE
        WHEN v_result = 'device_offline' THEN
          '기기가 꺼져 있거나 연결이 끊겼어요. 전원과 Wi-Fi를 확인해 주세요.'
        WHEN v_result IN ('no_ack', 'expired', 'lost', 'sent', 'unknown_device') THEN
          '예약 명령이 기기에 닿지 않았어요. 기기 연결 상태를 확인해 주세요.'
        WHEN v_result = 'busy' THEN
          '기기가 다른 동작 중이라 예약을 실행하지 못했어요.'
        ELSE '예약을 실행하지 못했어요. 사육장 상태를 확인해 주세요.'
      END;
      v_route := '/home/routines';
    WHEN 'device.action.skipped' THEN
      v_title := concat_ws(' ', format('[%s 건너뜀]', v_action_label), v_raw_device_name);
      v_body := CASE NEW.payload -> 'guard' ->> 'metric'
        WHEN 'temperature' THEN '설정한 온도 조건에 걸려 실행하지 않았어요.'
          || COALESCE(' (현재 ' || (NEW.payload -> 'guard' ->> 'value') || '℃)', '')
        WHEN 'humidity' THEN '설정한 습도 조건에 걸려 실행하지 않았어요.'
          || COALESCE(' (현재 ' || (NEW.payload -> 'guard' ->> 'value') || '%)', '')
        ELSE '설정한 스마트 가드 조건에 걸려 실행하지 않았어요.'
      END;
      v_route := '/home/routines';
    WHEN 'community.comment' THEN
      v_title := '내 게시물에 새 댓글이 달렸어요';
      v_body := '커뮤니티에서 댓글을 확인해 보세요.';
      v_post_id := NEW.payload ->> 'post_id';
      IF v_post_id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
        v_route := '/community-player/' || v_post_id;
      END IF;
    WHEN 'community.like_digest' THEN
      v_title := format('내 게시물에 좋아요 %s개', COALESCE(NEW.payload ->> 'like_count', '0'));
      v_body := format('좋아요 %s개를 받았어요.', COALESCE(NEW.payload ->> 'like_count', '0'));
      v_post_id := NEW.payload ->> 'post_id';
      IF v_post_id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
        v_route := '/community-player/' || v_post_id;
      END IF;
    WHEN 'notice.published' THEN
      v_title := COALESCE(NULLIF(NEW.payload ->> 'title', ''), '새 공지');
      v_body := COALESCE(NULLIF(NEW.payload ->> 'body', ''), '새 공지를 확인해 보세요.');
      v_route := '/notifications';
    WHEN 'maintenance.water_tank' THEN
      v_title := '물통 세척 예정일이에요';
      v_body := format('%s 물통을 세척해 주세요.', COALESCE(NULLIF(NEW.payload ->> 'enclosure_name', ''), '사육장'));
      v_route := '/home/routines';
    WHEN 'safety.alert' THEN
      v_title := '사육장 안전 경고가 감지됐어요';
      v_body := '온습도와 사육장 상태를 바로 확인해 주세요.';
      v_route := '/env-detail';
    WHEN 'safety.recovered' THEN
      v_title := '사육장 안전 경고가 해제됐어요';
      v_body := '사육장 환경이 정상 범위로 돌아왔습니다.';
      v_route := '/env-detail';
    WHEN 'env.alert.triggered' THEN
      -- v4 온습도 이탈. category는 split_part → 'env'.
      -- 2026-12-10: 서버가 표시용 push_title(`[용건] 그룹 이름`)·push_body(상세)를
      -- 싣는다(terra-server docs/APP_ENV_ALERT_PUSH_2026-11-02.md §2.2). 있으면
      -- 그대로 쓰고, 없는 옛 이벤트는 전처럼 제목 = title, 본문 = 사육장 이름.
      -- 제목이 비면(계약 검사를 거치지 않은 적재 등) title NOT NULL 위반으로
      -- 이벤트 적재 전체가 실패하므로 다른 분기처럼 기본 문구로 채운다.
      v_title := COALESCE(NULLIF(NEW.payload ->> 'push_title', ''),
                          NULLIF(NEW.payload ->> 'title', ''), '사육장 온습도를 확인해 주세요');
      v_body := COALESCE(NULLIF(NEW.payload ->> 'push_body', ''),
                         NULLIF(NEW.payload ->> 'device_name', ''), '사육장');
      v_route := '/env-detail';
  END CASE;

  -- data는 아래 `|| NEW.payload`로 합친다. env.alert.triggered는 payload에도
  -- `kind`(env_temp_high 등)가 있어 data.kind가 그 값으로 덮인다 — 앱은 알림
  -- 종류로 컬럼 kind(= NEW.type)를 쓴다.
  INSERT INTO public.app_notifications (
    user_id, kind, category, title, body, route, data,
    source, source_event_id, dedupe_key, created_at
  ) VALUES (
    NEW.user_id, NEW.type, v_category, v_title, v_body, v_route,
    jsonb_build_object(
      'kind', NEW.type,
      'source', NEW.source,
      'source_event_id', NEW.source_event_id
    ) || NEW.payload,
    NEW.source, NEW.source_event_id,
    NEW.source || ':' || NEW.source_event_id,
    NEW.occurred_at
  ) ON CONFLICT (user_id, dedupe_key) DO NOTHING
  RETURNING id INTO v_notification_id;

  -- v4 온습도 이탈 수신 끔(계정 단위, 2026-11-02 D2): 기록(app_notifications)은
  -- 위에서 이미 쌓았고 푸시(outbox)만 건너뛴다. 설정 행이 없으면 켬. 끈 뒤 새로
  -- 생기는 알림부터 적용된다(이미 outbox에 든 것은 그대로 나간다).
  IF v_notification_id IS NOT NULL AND NEW.type = 'env.alert.triggered' THEN
    v_push_enabled := CASE
      WHEN NEW.payload ->> 'kind' LIKE 'env\_temp\_%' THEN COALESCE((
        SELECT p.env_temp
        FROM public.notification_preferences AS p
        WHERE p.user_id = NEW.user_id
      ), true)
      -- 습도 범위 이탈 + 습기 사이클(환기 지연·분무 공백, 노션 v4 1-4 습도 푸시).
      -- 사이클 kind 이름은 서버 Stage O pre-plan 기준(2026-11-03, 미확정).
      WHEN NEW.payload ->> 'kind' LIKE 'env\_humid\_%'
        OR NEW.payload ->> 'kind' LIKE 'env\_vent\_%'
        OR NEW.payload ->> 'kind' LIKE 'env\_mist\_%' THEN COALESCE((
        SELECT p.env_humid
        FROM public.notification_preferences AS p
        WHERE p.user_id = NEW.user_id
      ), true)
      ELSE true
    END;
  END IF;

  IF v_notification_id IS NOT NULL AND v_push_enabled THEN
    INSERT INTO public.notification_outbox (notification_id, user_id, scheduled_at)
    VALUES (v_notification_id, NEW.user_id, NEW.scheduled_at);
  END IF;
  RETURN NEW;
END;
$$;
