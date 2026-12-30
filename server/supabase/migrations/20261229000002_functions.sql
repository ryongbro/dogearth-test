create extension if not exists pg_cron;

-- 안에서만 쓰는 함수 ---------------------------------------------------------

create function app.fail(status text, message text, hint text) returns void
language plpgsql set search_path = '' as $$
begin
  raise exception using errcode = 'PT' || status, message = message, hint = hint;
end $$;

create function app.iso(t timestamptz) returns text
language sql stable set search_path = '' as $$
  select to_char(t at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
$$;

create function app.require_member() returns uuid
language plpgsql stable set search_path = '' as $$
declare uid uuid := auth.uid();
begin
  if not exists (select from app.members where id = uid) then
    perform app.fail('403', 'not_registered', '먼저 가입을 마쳐 주세요.');
  end if;
  return uid;
end $$;

create function app.limit_rate(uid uuid, act text, most int, per interval) returns void
language plpgsql set search_path = '' as $$
declare used int;
begin
  insert into app.rates as r (member_id, action) values (uid, act)
  on conflict (member_id, action) do update set
    count = case when r.window_start <= now() - per then 1 else r.count + 1 end,
    window_start = case when r.window_start <= now() - per then now() else r.window_start end
  returning count into used;
  if used > most then
    perform app.fail('429', 'too_many_requests', '요청이 너무 많아요. 잠시 뒤 다시 시도해 주세요.');
  end if;
end $$;

create function app.clean_nickname(nickname text) returns text
language plpgsql set search_path = '' as $$
declare cleaned text := btrim(regexp_replace(coalesce(nickname, ''),
  -- 제어 문자, 보이지 않는 문자, 글자 방향을 뒤집는 문자를 뺀다. 이모지를 잇는 U+200D는 둔다.
  U&'[\0001-\001F\007F-\009F\200B\200C\200E\200F\202A-\202E\2060-\2069\FEFF]', '', 'g'));
begin
  if char_length(cleaned) not between 1 and 20 then
    perform app.fail('400', 'nickname_invalid', '닉네임은 1~20자로 적어 주세요.');
  end if;
  return cleaned;
end $$;

create function app.check_policy(kind text, version text) returns void
language plpgsql set search_path = '' as $$
begin
  if version is null then
    perform app.fail('400', 'consent_required', '필수 항목에 동의해 주세요.');
  elsif not exists (select from app.policies p where p.kind = check_policy.kind and p.version = check_policy.version) then
    perform app.fail('409', 'policy_outdated', '약관이 바뀌었어요. 새 내용을 확인해 주세요.');
  end if;
end $$;

create function app.has_location_consent(uid uuid) returns boolean
language sql stable set search_path = '' as $$
  select count(distinct c.kind) = 2
  from app.consents c join app.policies p on p.kind = c.kind and p.version = c.version
  where c.member_id = uid and c.withdrawn_at is null and c.kind in ('location', 'location_notice')
$$;

create function app.dog_json(d app.dogs) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', d.id, 'name', d.name, 'breed', d.breed, 'coat', d.coat, 'outfit', d.outfit,
    'age_months', d.age_months + extract(year from age(now(), d.saved_at))::int * 12 + extract(month from age(now(), d.saved_at))::int)
$$;

create function app.dogs_json(uid uuid) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(app.dog_json(d) order by d.created_at, d.id), '[]') from app.dogs d where d.member_id = uid
$$;

-- 같은 두 사람에 대한 친구·차단 변경을 한 줄로 세운다.
create function app.lock_pair(x uuid, y uuid) returns void
language sql set search_path = '' as $$
  select pg_advisory_xact_lock(hashtextextended(least(x, y)::text || greatest(x, y)::text, 0))
$$;

create function app.is_blocked(x uuid, y uuid) returns boolean
language sql stable set search_path = '' as $$
  select exists (select from app.blocks where (blocker, blocked) in ((x, y), (y, x)))
$$;

-- 지금 살아 있는 공유. 정리 작업이 늦어도 이 조건 때문에 끝난 공유는 보이지 않는다.
create view app.live_shares as
  select * from app.shares
  where ended_at is null and expires_at > now() and last_signal_at > now() - interval '10 minutes';

create function app.share_json(uid uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', s.id, 'mode', s.mode, 'started_at', app.iso(s.started_at), 'expires_at', app.iso(s.expires_at),
    'viewers', (select coalesce(jsonb_agg(v.viewer order by v.viewer), '[]') from app.share_viewers v where v.share_id = s.id))
  from app.live_shares s where s.owner = uid
$$;

-- viewer가 지금 볼 수 있는 공유. 좌표와 목록 모두 이 함수 하나로 권한을 확인한다.
create function app.visible_shares(viewer_id uuid) returns setof app.live_shares
language sql stable set search_path = '' as $$
  select s.* from app.live_shares s
  join app.share_viewers v on v.share_id = s.id and v.viewer = viewer_id
  where exists (select from app.friendships f where f.a = least(s.owner, viewer_id) and f.b = greatest(s.owner, viewer_id))
    and not app.is_blocked(s.owner, viewer_id)
$$;

create function app.friends_json(uid uuid) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', m.id, 'nickname', m.nickname, 'since', app.iso(f.created_at), 'dogs', app.dogs_json(m.id),
      'share', (select jsonb_build_object('id', s.id, 'started_at', app.iso(s.started_at), 'expires_at', app.iso(s.expires_at))
                from app.visible_shares(uid) s where s.owner = m.id)
    ) order by m.nickname, m.id), '[]')
  from app.friendships f join app.members m on m.id = case when f.a = uid then f.b else f.a end
  where uid in (f.a, f.b)
$$;

create function app.views_json(uid uuid, since timestamptz) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'viewer_id', g.viewer, 'nickname', g.nickname, 'share_id', g.share_id, 'purpose', g.purpose,
      'first_viewed_at', app.iso(g.first_at), 'last_viewed_at', app.iso(g.last_at), 'count', g.n
    ) order by g.last_at desc), '[]')
  from (
    select l.viewer, l.share_id, l.purpose, (array_agg(l.viewer_nickname order by l.last_at desc))[1] nickname,
      min(l.first_at) first_at, max(l.last_at) last_at, sum(l.count) n
    from app.view_log l join app.shares s on s.id = l.share_id
    where s.owner = uid and l.last_at >= since
    group by l.viewer, l.share_id, l.purpose
  ) g
$$;

create function app.me_json(uid uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'member', (select jsonb_build_object('id', m.id, 'nickname', m.nickname, 'created_at', app.iso(m.created_at)) from app.members m where m.id = uid),
    'location_consent', app.has_location_consent(uid),
    'dogs', app.dogs_json(uid),
    'share', app.share_json(uid))
$$;

-- 공유가 끝나면 어떤 이유든 좌표를 함께 지운다.
create function app.on_share_end() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from app.positions where share_id = new.id;
  return null;
end $$;
create trigger share_end after update of ended_at on app.shares
  for each row when (old.ended_at is null and new.ended_at is not null) execute function app.on_share_end();

-- 친구 관계가 끝나면 (끊기, 차단, 탈퇴) 켜져 있던 서로의 공유에서 빠진다.
create function app.on_friendship_end() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from app.share_viewers v using app.shares s
  where s.id = v.share_id and s.ended_at is null and (s.owner, v.viewer) in ((old.a, old.b), (old.b, old.a));
  return null;
end $$;
create trigger friendship_end after delete on app.friendships
  for each row execute function app.on_friendship_end();

create function app.on_viewer_removed() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update app.shares set ended_at = now(), end_reason = 'no_viewers'
  where id = old.share_id and ended_at is null
    and not exists (select from app.share_viewers where share_id = old.share_id);
  return null;
end $$;
create trigger viewer_removed after delete on app.share_viewers
  for each row execute function app.on_viewer_removed();

create function app.sweep() returns void
language sql set search_path = '' as $$
  update app.shares set
    ended_at = least(expires_at, last_signal_at + interval '10 minutes'),
    end_reason = case when expires_at <= last_signal_at + interval '10 minutes' then 'expired' else 'no_signal' end
  where ended_at is null and least(expires_at, last_signal_at + interval '10 minutes') <= now();
  delete from app.invites where expires_at <= now();
  delete from app.rates where window_start < now() - interval '1 day';
  delete from app.shares where ended_at < now() - interval '6 months';
  -- 1분마다 한 줄씩 쌓이는 실행 기록
  delete from cron.job_run_details where end_time < now() - interval '7 days';
$$;

-- 가입과 내 정보 --------------------------------------------------------------

create function public.current_policies() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_object_agg(kind, version) from app.policies
$$;

create function public.me() returns jsonb
language sql stable security definer set search_path = '' as $$
  select app.me_json(auth.uid())
$$;

create function public.register(p_nickname text, p_terms text, p_privacy text, p_over_14 boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid(); cleaned text;
begin
  -- 탈퇴한 뒤에도 토큰은 잠시 살아 있다.
  if not exists (select from auth.users where id = uid) then
    perform app.fail('403', 'not_registered', '다시 로그인해 주세요.');
  end if;
  if p_over_14 is not true then
    perform app.fail('400', 'consent_required', '만 14세 이상만 가입할 수 있어요.');
  end if;
  perform app.check_policy('terms', p_terms);
  perform app.check_policy('privacy', p_privacy);
  cleaned := app.clean_nickname(p_nickname);
  insert into app.members (id, nickname) values (uid, cleaned) on conflict do nothing;
  if not found then
    perform app.fail('409', 'already_registered', '이미 가입한 계정이에요.');
  end if;
  insert into app.consents (member_id, kind, version)
    values (uid, 'terms', p_terms), (uid, 'privacy', p_privacy), (uid, 'over_14', null);
  return app.me_json(uid);
end $$;

create function public.update_nickname(p_nickname text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := app.require_member();
begin
  update app.members set nickname = app.clean_nickname(p_nickname) where id = uid;
  return app.me_json(uid);
end $$;

create function public.save_dog(p_dog jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := app.require_member(); saved app.dogs;
begin
  perform from app.members where id = uid for no key update;
  begin
    insert into app.dogs as d (id, member_id, name, breed, coat, outfit, age_months)
    values ((p_dog ->> 'id')::uuid, uid, btrim(p_dog ->> 'name'), p_dog ->> 'breed', p_dog ->> 'coat',
      coalesce(p_dog -> 'outfit', '{}'), (p_dog ->> 'age_months')::int)
    on conflict (id) do update set name = excluded.name, breed = excluded.breed, coat = excluded.coat,
      outfit = excluded.outfit, age_months = excluded.age_months, saved_at = now()
      where d.member_id = uid
    returning * into saved;
  exception when data_exception or integrity_constraint_violation then
    saved := null;
  end;
  if saved.id is null then
    perform app.fail('400', 'dog_invalid', '강아지 정보를 다시 확인해 주세요.');
  end if;
  if (select count(*) from app.dogs where member_id = uid) > 10 then
    perform app.fail('409', 'dog_limit', '강아지는 10마리까지 등록할 수 있어요.');
  end if;
  return app.dog_json(saved);
end $$;

create function public.delete_dog(p_dog uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := app.require_member();
begin
  delete from app.dogs where id = p_dog and member_id = uid;
  if not found then
    perform app.fail('404', 'not_found', '이미 지운 강아지예요.');
  end if;
  return '{"ok": true}';
end $$;

create function public.set_location_consent(p_agreed boolean, p_location text default null, p_location_notice text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := app.require_member();
begin
  perform from app.members where id = uid for no key update;
  if p_agreed then
    perform app.check_policy('location', p_location);
    perform app.check_policy('location_notice', p_location_notice);
  end if;
  update app.consents set withdrawn_at = now()
    where member_id = uid and kind in ('location', 'location_notice') and withdrawn_at is null;
  if p_agreed then
    insert into app.consents (member_id, kind, version)
      values (uid, 'location', p_location), (uid, 'location_notice', p_location_notice);
  else
    -- 철회하면 위치와 제공 기록까지 파기한다(위치정보법 제24조 제4항). 딸린 표도 함께 지워진다.
    delete from app.shares where owner = uid;
  end if;
  return app.me_json(uid);
end $$;

create function public.export_my_data() returns jsonb
language sql stable security definer set search_path = '' as $$
  select app.me_json(auth.uid()) || jsonb_build_object(
    'exported_at', app.iso(now()),
    'consents', (select coalesce(jsonb_agg(jsonb_build_object('kind', kind, 'version', version, 'agreed_at', app.iso(agreed_at),
        'withdrawn_at', app.iso(withdrawn_at)) order by id), '[]') from app.consents where member_id = auth.uid()),
    'friends', (select coalesce(jsonb_agg(f - 'dogs' - 'share'), '[]') from jsonb_array_elements(app.friends_json(auth.uid())) f),
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'nickname', m.nickname, 'blocked_at', app.iso(b.created_at))), '[]')
        from app.blocks b join app.members m on m.id = b.blocked where b.blocker = auth.uid()),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('nickname', reported_nickname, 'reason', reason, 'detail', detail,
        'created_at', app.iso(created_at)) order by id), '[]') from app.reports where reporter = auth.uid()),
    'shares', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'mode', mode, 'started_at', app.iso(started_at),
        'ended_at', app.iso(ended_at), 'end_reason', end_reason) order by started_at), '[]') from app.shares where owner = auth.uid()),
    'current_position', (select jsonb_build_object('lat', p.lat, 'lng', p.lng, 'accuracy', p.accuracy, 'recorded_at', app.iso(p.recorded_at))
        from app.positions p join app.shares s on s.id = p.share_id where s.owner = auth.uid() and p.lat is not null),
    'location_views', app.views_json(auth.uid(), '-infinity'))
$$;

create function public.delete_my_account() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  -- 나머지는 모두 이 계정에 딸려 함께 지워진다.
  delete from auth.users where id = auth.uid();
  return '{"ok": true}';
end $$;

-- 친구 ------------------------------------------------------------------------

create function public.friends() returns jsonb
language sql security definer set search_path = '' as $$
  select app.friends_json(app.require_member())
$$;

create function public.create_invite(p_kind text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := app.require_member();
  token text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  expires timestamptz := now() + case p_kind when 'qr' then interval '10 minutes' when 'link' then interval '24 hours' end;
begin
  if expires is null then
    perform app.fail('400', 'mode_invalid', '초대 종류를 확인해 주세요.');
  end if;
  perform app.limit_rate(uid, 'create_invite', 60, '1 hour');
  perform from app.members where id = uid for no key update;
  if (select count(*) from app.invites where inviter = uid and expires_at > now()) >= 20 then
    perform app.fail('429', 'invite_limit', '아직 쓰지 않은 초대가 너무 많아요. 지난 초대를 취소해 주세요.');
  end if;
  insert into app.invites values (sha256(token::bytea), uid, p_kind, expires);
  return jsonb_build_object('token', token, 'kind', p_kind, 'expires_at', app.iso(expires));
end $$;

create function app.find_invite(uid uuid, token text) returns app.invites
language plpgsql set search_path = '' as $$
declare i app.invites;
begin
  select * into i from app.invites where token_hash = sha256(convert_to(token, 'UTF8')) and expires_at > now();
  if i.inviter = uid then
    perform app.fail('409', 'invite_own', '내가 만든 초대예요.');
  elsif i.inviter is null or app.is_blocked(i.inviter, uid) then
    perform app.fail('404', 'invite_invalid', '만료됐거나 이미 사용한 초대예요.');
  end if;
  return i;
end $$;

create function public.preview_invite(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare i app.invites := app.find_invite(app.require_member(), p_token);
begin
  return (select jsonb_build_object('nickname', m.nickname, 'dogs', app.dogs_json(m.id), 'expires_at', app.iso(i.expires_at))
          from app.members m where m.id = i.inviter);
end $$;

create function public.accept_invite(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := app.require_member(); i app.invites := app.find_invite(uid, p_token);
begin
  perform app.lock_pair(uid, i.inviter);
  -- 기다리는 사이 차단됐거나 다른 사람이 먼저 썼을 수 있어 다시 확인한다.
  perform app.find_invite(uid, p_token);
  delete from app.invites where token_hash = i.token_hash;
  if not found then
    perform app.fail('404', 'invite_invalid', '만료됐거나 이미 사용한 초대예요.');
  end if;
  insert into app.friendships (a, b) values (least(uid, i.inviter), greatest(uid, i.inviter)) on conflict do nothing;
  return (select f from jsonb_array_elements(app.friends_json(uid)) f where f ->> 'id' = i.inviter::text);
end $$;

create function public.cancel_invites() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  delete from app.invites where inviter = app.require_member();
  return '{"ok": true}';
end $$;

create function public.remove_friend(p_member uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := app.require_member();
begin
  perform app.lock_pair(uid, p_member);
  delete from app.friendships where a = least(uid, p_member) and b = greatest(uid, p_member);
  if not found then
    perform app.fail('404', 'not_found', '친구 목록에 없는 사람이에요.');
  end if;
  return '{"ok": true}';
end $$;

create function app.nickname_of_other(uid uuid, other uuid) returns text
language plpgsql set search_path = '' as $$
declare found_name text;
begin
  select nickname into found_name from app.members where id = other and id <> uid;
  if found_name is null then
    perform app.fail('404', 'not_found', '찾을 수 없는 사람이에요.');
  end if;
  return found_name;
end $$;

create function public.block_member(p_member uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := app.require_member();
begin
  perform app.nickname_of_other(uid, p_member);
  perform app.lock_pair(uid, p_member);
  insert into app.blocks (blocker, blocked) values (uid, p_member) on conflict do nothing;
  delete from app.friendships where a = least(uid, p_member) and b = greatest(uid, p_member);
  return '{"ok": true}';
end $$;

create function public.unblock_member(p_member uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  delete from app.blocks where blocker = app.require_member() and blocked = p_member;
  return '{"ok": true}';
end $$;

create function public.blocked_members() returns jsonb
language sql security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'nickname', m.nickname, 'blocked_at', app.iso(b.created_at))
    order by b.created_at desc), '[]')
  from app.blocks b join app.members m on m.id = b.blocked where b.blocker = app.require_member()
$$;

create function public.report_member(p_member uuid, p_reason text, p_detail text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := app.require_member(); name text := app.nickname_of_other(uid, p_member);
begin
  if p_reason is null or p_reason not in ('harassment', 'unwanted_tracking', 'impersonation', 'other') then
    perform app.fail('400', 'reason_invalid', '신고 이유를 골라 주세요.');
  end if;
  perform app.limit_rate(uid, 'report_member', 20, '1 day');
  insert into app.reports (reporter, reported, reported_nickname, reason, detail)
    values (uid, p_member, name, p_reason, left(p_detail, 1000));
  return '{"ok": true}';
end $$;

-- 위치 공유 --------------------------------------------------------------------

create function public.start_share(p_viewers uuid[], p_mode text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := app.require_member();
  viewers uuid[] := (select array_agg(distinct v) from unnest(p_viewers) v);
  length interval := case p_mode when 'walk' then interval '6 hours' when 'hour' then interval '1 hour' end;
  friends_found int;
  new_id uuid;
begin
  perform from app.members where id = uid for no key update;
  if not app.has_location_consent(uid) then
    perform app.fail('403', 'location_consent_required', '위치 공유에 먼저 동의해 주세요.');
  end if;
  if length is null then
    perform app.fail('400', 'mode_invalid', '공유 시간을 골라 주세요.');
  end if;
  -- 켜는 도중에 친구가 끊기지 않도록 친구 관계를 잡아 둔다.
  perform from app.friendships f join unnest(viewers) v on f.a = least(uid, v) and f.b = greatest(uid, v)
    order by f.a, f.b for share of f;
  get diagnostics friends_found = row_count;
  if viewers is null or cardinality(viewers) > 50 or friends_found <> cardinality(viewers) then
    perform app.fail('400', 'viewers_invalid', '위치를 볼 친구를 다시 골라 주세요.');
  end if;
  update app.shares set ended_at = now(), end_reason = 'replaced' where owner = uid and ended_at is null;
  insert into app.shares (owner, mode, expires_at) values (uid, p_mode, now() + length) returning id into new_id;
  insert into app.share_viewers select new_id, v from unnest(viewers) v;
  return app.share_json(uid);
end $$;

create function public.send_signal(p_share uuid, p_position jsonb default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := app.require_member(); s app.shares; pos app.positions;
begin
  perform app.limit_rate(uid, 'send_signal', 60, '1 minute');
  if p_position is not null and jsonb_typeof(p_position) <> 'null' then
    begin
      pos := (p_share, (p_position -> 'lat')::float8, (p_position -> 'lng')::float8,
              nullif(p_position -> 'accuracy', 'null')::float8, (p_position ->> 'recorded_at')::timestamptz);
    exception when others then
      pos := null;
    end;
    if (pos.lat between -90 and 90 and pos.lng between -180 and 180 and coalesce(pos.accuracy, 0) >= 0
        and pos.recorded_at <= now() + interval '2 minutes') is not true then
      perform app.fail('400', 'position_invalid', '위치를 읽지 못했어요.');
    end if;
  end if;

  update app.shares set last_signal_at = now()
    where id = p_share and owner = uid and ended_at is null
      and expires_at > now() and last_signal_at > now() - interval '10 minutes'
    returning * into s;
  if s.id is null then
    perform app.fail('410', 'share_ended', '위치 공유가 끝났어요.');
  end if;

  if pos.share_id is null then
    -- 숨긴 시각을 남겨, 숨기기 전에 잰 좌표가 늦게 도착해도 보이지 않게 한다.
    pos := (p_share, null, null, null, now());
  elsif pos.recorded_at < s.started_at - interval '1 minute' then
    -- 아이폰이 기억하던 옛 위치. 공유를 켜기 전에 있던 곳은 보여 주지 않는다.
    return jsonb_build_object('expires_at', app.iso(s.expires_at));
  end if;
  insert into app.positions as p values (pos.*)
    on conflict (share_id) do update set lat = excluded.lat, lng = excluded.lng, accuracy = excluded.accuracy, recorded_at = excluded.recorded_at
    where excluded.lat is null or p.recorded_at <= excluded.recorded_at;
  return jsonb_build_object('expires_at', app.iso(s.expires_at));
end $$;

create function public.stop_share() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  update app.shares set ended_at = now(), end_reason = 'stopped' where owner = app.require_member() and ended_at is null;
  return '{"ok": true}';
end $$;

create function public.friend_locations() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := app.require_member(); result jsonb;
begin
  perform app.limit_rate(uid, 'friend_locations', 30, '1 minute');
  with seen as materialized (
    select s.id, s.owner, s.expires_at, p.lat, p.lng, p.accuracy, p.recorded_at
    from app.visible_shares(uid) s left join app.positions p on p.share_id = s.id
  ), logged as (
    insert into app.view_log as l (share_id, viewer, viewer_nickname, purpose)
    select seen.id, m.id, m.nickname, 'friend_map' from seen join app.members m on m.id = uid where seen.lat is not null
    on conflict (share_id, viewer, minute, purpose) do update set count = l.count + 1, last_at = excluded.last_at
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'friend_id', owner, 'share_id', id, 'expires_at', app.iso(expires_at),
    'position', case when lat is not null then
      jsonb_build_object('lat', lat, 'lng', lng, 'accuracy', accuracy, 'recorded_at', app.iso(recorded_at)) end
  ) order by owner), '[]') into result from seen;
  return result;
end $$;

create function public.location_views(p_days int default 30) returns jsonb
language sql security definer set search_path = '' as $$
  select app.views_json(app.require_member(), now() - make_interval(days => least(greatest(p_days, 1), 180)))
$$;

-- 권한과 예약 -------------------------------------------------------------------

do $$
declare f regprocedure;
begin
  for f in select oid::regprocedure from pg_proc where pronamespace = 'app'::regnamespace loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  for f in select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

select cron.schedule('dogearth-sweep', '* * * * *', 'select app.sweep()');
