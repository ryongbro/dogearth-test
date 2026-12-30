-- 앱 권한으로는 닿을 수 없는 곳에 데이터를 두고, public의 함수로만 열어 준다.
create schema app;
revoke all on schema app from public;

create table app.policies (
  kind text primary key check (kind in ('terms', 'privacy', 'location', 'location_notice')),
  version text not null
);
insert into app.policies values
  ('terms', '2027-01-draft'), ('privacy', '2027-01-draft'),
  ('location', '2027-01-draft'), ('location_notice', '2027-01-draft');

create table app.members (
  id uuid primary key references auth.users (id) on delete cascade,
  nickname text not null check (char_length(nickname) between 1 and 20),
  created_at timestamptz not null default now()
);

create table app.consents (
  id bigint generated always as identity primary key,
  member_id uuid not null references app.members (id) on delete cascade,
  kind text not null check (kind in ('terms', 'privacy', 'over_14', 'location', 'location_notice')),
  version text,
  agreed_at timestamptz not null default now(),
  withdrawn_at timestamptz
);
create index on app.consents (member_id, kind);

create table app.dogs (
  id uuid primary key,
  member_id uuid not null references app.members (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 20),
  breed text not null check (char_length(breed) between 1 and 40),
  coat text not null check (char_length(coat) between 1 and 40),
  outfit jsonb not null check (jsonb_typeof(outfit) = 'object' and octet_length(outfit::text) <= 2048),
  -- 생일 대신 저장한 날의 개월 수만 둔다.
  age_months int not null check (age_months between 0 and 360),
  saved_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
create index on app.dogs (member_id);

create table app.friendships (
  a uuid not null references app.members (id) on delete cascade,
  b uuid not null references app.members (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (a, b),
  check (a < b)
);
create index on app.friendships (b);

create table app.blocks (
  blocker uuid not null references app.members (id) on delete cascade,
  blocked uuid not null references app.members (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker, blocked),
  check (blocker <> blocked)
);
create index on app.blocks (blocked);

-- 토큰 원문은 저장하지 않는다. 쓴 초대는 바로 지운다.
create table app.invites (
  token_hash bytea primary key,
  inviter uuid not null references app.members (id) on delete cascade,
  kind text not null check (kind in ('qr', 'link')),
  expires_at timestamptz not null
);
create index on app.invites (inviter);

create table app.reports (
  id bigint generated always as identity primary key,
  reporter uuid references app.members (id) on delete set null,
  reported uuid references app.members (id) on delete set null,
  reported_nickname text not null,
  reason text not null check (reason in ('harassment', 'unwanted_tracking', 'impersonation', 'other')),
  detail text check (char_length(detail) <= 1000),
  created_at timestamptz not null default now()
);
create index on app.reports (reporter);
create index on app.reports (reported);

create table app.shares (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null references app.members (id) on delete cascade,
  mode text not null check (mode in ('walk', 'hour')),
  started_at timestamptz not null default now(),
  expires_at timestamptz not null,
  last_signal_at timestamptz not null default now(),
  ended_at timestamptz,
  end_reason text check (end_reason in ('stopped', 'replaced', 'no_viewers', 'expired', 'no_signal')),
  check ((ended_at is null) = (end_reason is null))
);
create unique index one_open_share on app.shares (owner) where ended_at is null;
create index on app.shares (owner, started_at);

create table app.share_viewers (
  share_id uuid not null references app.shares (id) on delete cascade,
  viewer uuid not null references app.members (id) on delete cascade,
  primary key (share_id, viewer)
);
create index on app.share_viewers (viewer);

-- 공유마다 최근 좌표 하나만 둔다. 숨김 중에는 좌표가 비어 있고 숨긴 시각만 남는다.
-- unlogged라 백업과 변경 기록에 좌표가 남지 않는다. 서버가 멈춰 비워져도 다음 신호에 다시 채워진다.
create unlogged table app.positions (
  share_id uuid primary key references app.shares (id) on delete cascade,
  lat double precision check (lat between -90 and 90),
  lng double precision check (lng between -180 and 180),
  accuracy double precision check (accuracy >= 0),
  recorded_at timestamptz not null,
  check ((lat is null) = (lng is null))
);

-- 좌표는 남기지 않는다. 본 사람이 탈퇴해도 공유한 사람의 기록은 남도록 닉네임을 함께 적는다.
-- 지도를 켜 두면 10초마다 열람이 생기므로, 같은 1분 안의 열람은 한 줄에 횟수로 모은다.
create table app.view_log (
  share_id uuid not null references app.shares (id) on delete cascade,
  viewer uuid not null,
  minute timestamptz not null default date_trunc('minute', now()),
  purpose text not null,
  viewer_nickname text not null,
  first_at timestamptz not null default now(),
  last_at timestamptz not null default now(),
  count int not null default 1,
  primary key (share_id, viewer, minute, purpose)
);

-- 지나친 요청을 막기 위한 횟수. 잃어버려도 되는 값이라 가볍게 저장한다.
create unlogged table app.rates (
  member_id uuid not null references app.members (id) on delete cascade,
  action text not null,
  window_start timestamptz not null default now(),
  count int not null default 1,
  primary key (member_id, action)
);

do $$
declare t regclass;
begin
  for t in select oid::regclass from pg_class where relnamespace = 'app'::regnamespace and relkind = 'r' loop
    execute format('alter table %s enable row level security', t);
  end loop;
end $$;
