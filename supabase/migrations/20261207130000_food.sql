-- "Ne yiyoruz?" — Tinder gibi eşleşmeli yer seçimi.
--
-- Biri oturum başlatır (yakındaki yerler onun telefonunda Apple Haritalar'dan
-- çekilip places dizisine yazılır, iki telefon aynı sırayı görür). İkisi de
-- kart kart sağa/sola kaydırır; aynı yeri ikisi de beğenince oturum
-- "matched" olur. Aynı anda tek açık oturum; yenisi eskisini kapatır.

create table public.food_sessions (
  id            uuid primary key default gen_random_uuid(),
  starter_key   text not null references public.members (key),
  latitude      double precision not null check (latitude between -90 and 90),
  longitude     double precision not null check (longitude between -180 and 180),
  -- [{"n": "ad", "c": "kategori", "a": "adres", "lat": .., "lon": .., "d": metre}, ...]
  places        jsonb not null check (jsonb_typeof(places) = 'array' and jsonb_array_length(places) between 1 and 200),
  status        text not null default 'active' check (status in ('active', 'matched', 'closed')),
  matched_index smallint,
  created_at    timestamptz not null default now(),
  matched_at    timestamptz
);

create index food_sessions_created_idx on public.food_sessions (created_at desc);

create table public.food_swipes (
  session_id uuid not null references public.food_sessions (id) on delete cascade,
  member_key text not null references public.members (key),
  idx        smallint not null check (idx >= 0),
  liked      boolean not null,
  created_at timestamptz not null default now(),
  primary key (session_id, member_key, idx)
);

alter table public.food_sessions enable row level security;
alter table public.food_swipes   enable row level security;

create policy food_sessions_select on public.food_sessions
  for select to authenticated
  using ((select public.is_member()));

create policy food_swipes_select on public.food_swipes
  for select to authenticated
  using ((select public.is_member()));

-- Yazma sadece aşağıdaki fonksiyonlarla (kendi adına, açık oturumda).
revoke insert, update, delete on public.food_swipes from authenticated;
revoke insert, update, delete on public.food_sessions from authenticated;

-- Oturum başlat: açık oturumları kapatır, yenisini döner.
create or replace function public.food_start(
  p_latitude  double precision,
  p_longitude double precision,
  p_places    jsonb
)
returns public.food_sessions
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me  text := public.current_member_key();
  v_row public.food_sessions;
begin
  if v_me is null then raise exception 'not_member'; end if;
  if p_places is null or jsonb_typeof(p_places) <> 'array'
     or jsonb_array_length(p_places) = 0 or pg_column_size(p_places) > 200000 then
    raise exception 'bad_input';
  end if;

  update public.food_sessions set status = 'closed' where status = 'active';

  insert into public.food_sessions (starter_key, latitude, longitude, places)
  values (v_me, p_latitude, p_longitude, p_places)
  returning * into v_row;
  return v_row;
end;
$$;

-- Kaydır: kaydeder; ikisi de beğendiyse oturumu eşleşmiş yapar.
-- Dönen değer: eşleşme bu kaydırmayla olduysa true.
create or replace function public.food_swipe(
  p_session uuid,
  p_index   integer,
  p_liked   boolean
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me      text := public.current_member_key();
  v_session public.food_sessions;
begin
  if v_me is null then raise exception 'not_member'; end if;

  select * into v_session from public.food_sessions where id = p_session for update;
  if not found then raise exception 'not_found'; end if;
  if v_session.status <> 'active' then return false; end if;
  if p_index < 0 or p_index >= jsonb_array_length(v_session.places) then raise exception 'bad_input'; end if;

  insert into public.food_swipes (session_id, member_key, idx, liked)
  values (p_session, v_me, p_index, coalesce(p_liked, false))
  on conflict (session_id, member_key, idx) do nothing;

  if coalesce(p_liked, false) and exists (
    select 1 from public.food_swipes s
     where s.session_id = p_session and s.idx = p_index and s.liked and s.member_key <> v_me
  ) then
    update public.food_sessions
       set status = 'matched', matched_index = p_index, matched_at = now()
     where id = p_session;
    return true;
  end if;
  return false;
end;
$$;

-- Oturumu kapat (vazgeç / yeniden başla).
create or replace function public.food_close(p_session uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.current_member_key() is null then raise exception 'not_member'; end if;
  update public.food_sessions set status = 'closed' where id = p_session and status = 'active';
end;
$$;

revoke all on function public.food_start(double precision, double precision, jsonb) from public, anon;
revoke all on function public.food_swipe(uuid, integer, boolean) from public, anon;
revoke all on function public.food_close(uuid) from public, anon;
grant execute on function public.food_start(double precision, double precision, jsonb) to authenticated;
grant execute on function public.food_swipe(uuid, integer, boolean) to authenticated;
grant execute on function public.food_close(uuid) to authenticated;

alter publication supabase_realtime add table public.food_sessions, public.food_swipes;
