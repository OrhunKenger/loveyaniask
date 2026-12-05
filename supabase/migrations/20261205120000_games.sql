-- Oyun altyapısı (bütün oyunlar için ortak)
--
-- Akış: davet (5 dk geçerli) → kabul → 4 sn sonra ortak başlangıç → oyun →
-- bitiş / pes / kopma (20 sn sinyal gelmezse rakip kazanır).
-- İstemci tabloya doğrudan yazamaz; bütün durum değişiklikleri aşağıdaki
-- fonksiyonlarla yapılır, böylece iki telefon farklı şey yazamaz.
-- Aynı anda tek açık maç olur (davet bekleyen ya da süren).
-- Oyun sırasındaki hamleler veritabanına değil, "game:<maç id>" adlı özel
-- canlı kanala gider; o kanala da sadece iki üye girebilir.

-- =========================================================================
-- Maçlar
-- =========================================================================

create table public.game_matches (
  id           uuid primary key default gen_random_uuid(),
  game_key     text not null check (game_key ~ '^[a-z0-9-]{1,40}$'),
  inviter_key  text not null references public.members (key),
  invitee_key  text not null references public.members (key),
  status       text not null default 'invited'
               check (status in ('invited', 'declined', 'cancelled', 'expired',
                                 'active', 'finished', 'abandoned')),
  prize        text check (prize is null or length(prize) <= 140),
  -- İki telefonda aynı soruların aynı sırayla çıkması için ortak tohum.
  seed         bigint not null default floor(random() * 2147483647)::bigint,
  rematch_of   uuid references public.game_matches (id) on delete set null,
  created_at   timestamptz not null default now(),
  expires_at   timestamptz not null default now() + interval '5 minutes',
  accepted_at  timestamptz,
  starts_at    timestamptz,
  finished_at  timestamptz,
  -- finished + winner_key null = berabere (ya da ortak oyun).
  winner_key   text references public.members (key),
  -- {"orhun": 7, "sevval": 5}
  scores       jsonb not null default '{}'::jsonb check (jsonb_typeof(scores) = 'object'),
  -- Oyuna özel istatistik (doğru sayısı, süre vb.).
  details      jsonb not null default '{}'::jsonb check (jsonb_typeof(details) = 'object'),
  end_reason   text check (end_reason in ('completed', 'forfeit', 'resign')),
  updated_at   timestamptz not null default now(),
  check (inviter_key <> invitee_key)
);

create index game_matches_created_at_idx on public.game_matches (created_at desc);
create index game_matches_game_key_idx on public.game_matches (game_key);
-- Aynı anda en fazla bir açık maç.
create unique index game_matches_one_open_idx on public.game_matches ((true))
  where status in ('invited', 'active');

create trigger game_matches_updated_at before update on public.game_matches
  for each row execute function public.set_updated_at();

-- =========================================================================
-- Oyun içi sinyal (kopma tespiti). Canlı yayına eklenmez: sık güncellenir.
-- =========================================================================

create table public.game_presence (
  match_id   uuid not null references public.game_matches (id) on delete cascade,
  member_key text not null references public.members (key),
  last_seen  timestamptz not null default now(),
  primary key (match_id, member_key)
);

-- =========================================================================
-- RLS: maçları iki üye okur; yazma sadece fonksiyonlarla. Sinyal tablosu kapalı.
-- =========================================================================

alter table public.game_matches  enable row level security;
alter table public.game_presence enable row level security;

create policy game_matches_select on public.game_matches
  for select to authenticated using ((select public.is_member()));

revoke all on public.game_matches, public.game_presence from anon;
revoke insert, update, delete on public.game_matches from authenticated;
revoke all on public.game_presence from authenticated;

-- =========================================================================
-- İç yardımcı: süresi dolan davetleri düşürür, iki taraf da kaybolmuş
-- maçları "terk edildi" yapar (sayılmaz). Her fonksiyonun başında çalışır.
-- =========================================================================

create or replace function public.game_sweep()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.game_matches
     set status = 'expired'
   where status = 'invited' and expires_at <= now();

  update public.game_matches m
     set status = 'abandoned', finished_at = now()
   where m.status = 'active'
     and (
       (m.starts_at < now() - interval '2 minutes'
        and not exists (
          select 1 from public.game_presence p
           where p.match_id = m.id and p.last_seen > now() - interval '2 minutes'
        ))
       or m.accepted_at < now() - interval '3 hours'
     );
end;
$$;

-- =========================================================================
-- İstemci fonksiyonları
-- Hata mesajları makine okunur: not_member, open_match_exists, not_found,
-- not_allowed, expired, bad_state, too_early, opponent_present, bad_input
-- =========================================================================

-- Sunucu saati (geri sayımı iki telefonda eşitlemek için).
create or replace function public.game_server_time()
returns timestamptz
language sql
stable
as $$
  select now();
$$;

-- Davet at. Rövanşta p_rematch_of biten maçın id'si.
create or replace function public.game_invite(
  p_game_key   text,
  p_prize      text default null,
  p_rematch_of uuid default null
)
returns public.game_matches
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me    text := public.current_member_key();
  v_other text;
  v_prev  public.game_matches;
  v_row   public.game_matches;
begin
  if v_me is null then raise exception 'not_member'; end if;
  perform public.game_sweep();

  if p_rematch_of is not null then
    select * into v_prev from public.game_matches where id = p_rematch_of;
    if not found then raise exception 'not_found'; end if;
    if v_prev.status <> 'finished' or v_prev.game_key <> p_game_key then
      raise exception 'bad_state';
    end if;
  end if;

  select key into v_other from public.members where key <> v_me limit 1;
  if v_other is null then raise exception 'not_found'; end if;

  begin
    insert into public.game_matches (game_key, inviter_key, invitee_key, prize, rematch_of)
    values (p_game_key, v_me, v_other, nullif(btrim(coalesce(p_prize, '')), ''), p_rematch_of)
    returning * into v_row;
  exception
    when unique_violation then raise exception 'open_match_exists';
    when check_violation then raise exception 'bad_input';
  end;
  return v_row;
end;
$$;

-- Daveti kabul et (sadece davet edilen). 4 sn sonra ikisi aynı anda başlar.
create or replace function public.game_accept(p_match uuid)
returns public.game_matches
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me  text := public.current_member_key();
  v_row public.game_matches;
begin
  if v_me is null then raise exception 'not_member'; end if;
  perform public.game_sweep();

  select * into v_row from public.game_matches where id = p_match for update;
  if not found then raise exception 'not_found'; end if;
  if v_row.invitee_key <> v_me then raise exception 'not_allowed'; end if;
  if v_row.status = 'expired' then raise exception 'expired'; end if;
  if v_row.status <> 'invited' then raise exception 'bad_state'; end if;

  update public.game_matches
     set status = 'active', accepted_at = now(), starts_at = now() + interval '4 seconds'
   where id = p_match
  returning * into v_row;

  insert into public.game_presence (match_id, member_key)
  values (p_match, v_row.inviter_key), (p_match, v_row.invitee_key)
  on conflict (match_id, member_key) do update set last_seen = now();

  return v_row;
end;
$$;

-- Daveti reddet (davet edilen) ya da geri çek (davet eden).
create or replace function public.game_dismiss(p_match uuid)
returns public.game_matches
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me  text := public.current_member_key();
  v_row public.game_matches;
begin
  if v_me is null then raise exception 'not_member'; end if;
  perform public.game_sweep();

  select * into v_row from public.game_matches where id = p_match for update;
  if not found then raise exception 'not_found'; end if;
  if v_row.status <> 'invited' then return v_row; end if;

  update public.game_matches
     set status = case when v_me = v_row.invitee_key then 'declined' else 'cancelled' end
   where id = p_match
  returning * into v_row;
  return v_row;
end;
$$;

-- Oyun sırasında ~5 sn'de bir: "buradayım". Sunucu saatini döner.
create or replace function public.game_heartbeat(p_match uuid)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me text := public.current_member_key();
begin
  if v_me is null then raise exception 'not_member'; end if;
  update public.game_presence p
     set last_seen = now()
    from public.game_matches m
   where p.match_id = p_match and p.member_key = v_me
     and m.id = p.match_id and m.status = 'active';
  return now();
end;
$$;

-- Maç bitti. İki telefon da çağırabilir; ilk gelen yazar, sonraki değişmez.
create or replace function public.game_finish(
  p_match   uuid,
  p_scores  jsonb,
  p_winner  text,
  p_details jsonb default '{}'::jsonb
)
returns public.game_matches
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me  text := public.current_member_key();
  v_row public.game_matches;
begin
  if v_me is null then raise exception 'not_member'; end if;

  select * into v_row from public.game_matches where id = p_match for update;
  if not found then raise exception 'not_found'; end if;
  if v_row.status = 'finished' then return v_row; end if;
  if v_row.status <> 'active' then raise exception 'bad_state'; end if;
  if now() < v_row.starts_at then raise exception 'too_early'; end if;
  if p_winner is not null and p_winner not in (v_row.inviter_key, v_row.invitee_key) then
    raise exception 'bad_input';
  end if;
  if p_scores is null or jsonb_typeof(p_scores) <> 'object'
     or jsonb_typeof(coalesce(p_details, '{}'::jsonb)) <> 'object' then
    raise exception 'bad_input';
  end if;

  update public.game_matches
     set status = 'finished', finished_at = now(), winner_key = p_winner,
         scores = p_scores, details = coalesce(p_details, '{}'::jsonb),
         end_reason = 'completed'
   where id = p_match
  returning * into v_row;
  return v_row;
end;
$$;

-- Pes et: çağıran kaybeder.
create or replace function public.game_resign(p_match uuid, p_scores jsonb default null)
returns public.game_matches
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me  text := public.current_member_key();
  v_row public.game_matches;
begin
  if v_me is null then raise exception 'not_member'; end if;

  select * into v_row from public.game_matches where id = p_match for update;
  if not found then raise exception 'not_found'; end if;
  if v_row.status = 'finished' then return v_row; end if;
  if v_row.status <> 'active' then raise exception 'bad_state'; end if;
  if v_me not in (v_row.inviter_key, v_row.invitee_key) then raise exception 'not_allowed'; end if;

  update public.game_matches
     set status = 'finished', finished_at = now(),
         winner_key = case when v_me = v_row.inviter_key then v_row.invitee_key else v_row.inviter_key end,
         scores = case when jsonb_typeof(p_scores) = 'object' then p_scores else scores end,
         end_reason = 'resign'
   where id = p_match
  returning * into v_row;
  return v_row;
end;
$$;

-- Rakip 20 sn'dir sinyal vermiyorsa çağıran kazanır. Rakip buradaysa reddedilir.
create or replace function public.game_claim_forfeit(p_match uuid, p_scores jsonb default null)
returns public.game_matches
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me       text := public.current_member_key();
  v_row      public.game_matches;
  v_opponent text;
  v_seen     timestamptz;
begin
  if v_me is null then raise exception 'not_member'; end if;

  select * into v_row from public.game_matches where id = p_match for update;
  if not found then raise exception 'not_found'; end if;
  if v_row.status = 'finished' then return v_row; end if;
  if v_row.status <> 'active' then raise exception 'bad_state'; end if;
  if v_me not in (v_row.inviter_key, v_row.invitee_key) then raise exception 'not_allowed'; end if;

  v_opponent := case when v_me = v_row.inviter_key then v_row.invitee_key else v_row.inviter_key end;
  select last_seen into v_seen from public.game_presence
   where match_id = p_match and member_key = v_opponent;
  if v_seen is not null and v_seen > now() - interval '20 seconds' then
    raise exception 'opponent_present';
  end if;

  update public.game_presence set last_seen = now()
   where match_id = p_match and member_key = v_me;

  update public.game_matches
     set status = 'finished', finished_at = now(), winner_key = v_me,
         scores = case when jsonb_typeof(p_scores) = 'object' then p_scores else scores end,
         end_reason = 'forfeit'
   where id = p_match
  returning * into v_row;
  return v_row;
end;
$$;

-- Yetkiler: sadece girili üyeler; iç yardımcı kimseye açık değil.
revoke all on function public.game_sweep() from public, anon, authenticated;
revoke all on function public.game_server_time() from public, anon;
revoke all on function public.game_invite(text, text, uuid) from public, anon;
revoke all on function public.game_accept(uuid) from public, anon;
revoke all on function public.game_dismiss(uuid) from public, anon;
revoke all on function public.game_heartbeat(uuid) from public, anon;
revoke all on function public.game_finish(uuid, jsonb, text, jsonb) from public, anon;
revoke all on function public.game_resign(uuid, jsonb) from public, anon;
revoke all on function public.game_claim_forfeit(uuid, jsonb) from public, anon;

grant execute on function public.game_server_time() to authenticated;
grant execute on function public.game_invite(text, text, uuid) to authenticated;
grant execute on function public.game_accept(uuid) to authenticated;
grant execute on function public.game_dismiss(uuid) to authenticated;
grant execute on function public.game_heartbeat(uuid) to authenticated;
grant execute on function public.game_finish(uuid, jsonb, text, jsonb) to authenticated;
grant execute on function public.game_resign(uuid, jsonb) to authenticated;
grant execute on function public.game_claim_forfeit(uuid, jsonb) to authenticated;

-- =========================================================================
-- Canlı yayın: maç tablosu değişince iki telefon da anında görür.
-- =========================================================================

alter publication supabase_realtime add table public.game_matches;

-- Oyun içi özel kanallar ("game:<maç id>"): hamle yayını + kim odada.
-- Sadece iki üye dinleyebilir / gönderebilir.
create policy game_channels_receive on realtime.messages
  for select to authenticated
  using (
    (select public.is_member())
    and (select realtime.topic()) like 'game:%'
    and realtime.messages.extension in ('broadcast', 'presence')
  );

create policy game_channels_send on realtime.messages
  for insert to authenticated
  with check (
    (select public.is_member())
    and (select realtime.topic()) like 'game:%'
    and realtime.messages.extension in ('broadcast', 'presence')
  );
