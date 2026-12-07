-- Aynı Dalga başlangıç kelimeleri.
--
-- Kelimeler istemciye doğrudan açık değil; maç başında iki telefon
-- same_wave_word_for_match() çağırır, ilk çağrı kelimeyi seçip maça bağlar
-- (önce hiç çıkmamışlar, sonra en eski kullanılanlar), ikincisi aynısını alır.
-- Yeni kelime doğrudan tabloya eklenir (uygulama güncellemesi gerekmez).

create table public.same_wave_words (
  id         uuid primary key default gen_random_uuid(),
  word       text not null check (length(btrim(word)) between 2 and 40),
  active     boolean not null default true,
  created_at timestamptz not null default now()
);

create unique index same_wave_words_word_uq
  on public.same_wave_words (lower(btrim(word)));

create table public.same_wave_match_words (
  match_id  uuid primary key references public.game_matches (id) on delete cascade,
  word_id   uuid not null references public.same_wave_words (id) on delete cascade,
  picked_at timestamptz not null default now()
);

create index same_wave_match_words_word_idx
  on public.same_wave_match_words (word_id, picked_at desc);

alter table public.same_wave_words       enable row level security;
alter table public.same_wave_match_words enable row level security;

revoke all on public.same_wave_words, public.same_wave_match_words from anon, authenticated;

create or replace function public.same_wave_word_for_match(p_match uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me    text := public.current_member_key();
  v_match public.game_matches;
  v_word  text;
begin
  if v_me is null then raise exception 'not_member'; end if;

  select * into v_match from public.game_matches m where m.id = p_match for update;
  if not found then raise exception 'not_found'; end if;
  if v_me not in (v_match.inviter_key, v_match.invitee_key) then
    raise exception 'not_allowed';
  end if;
  if v_match.game_key <> 'same-wave' then raise exception 'bad_state'; end if;

  if not exists (select 1 from public.same_wave_match_words t where t.match_id = p_match) then
    if v_match.status <> 'active' then raise exception 'bad_state'; end if;

    insert into public.same_wave_match_words (match_id, word_id)
    select p_match, w.id
      from public.same_wave_words w
      left join lateral (
        select max(t.picked_at) as last_used
          from public.same_wave_match_words t
         where t.word_id = w.id
      ) u on true
     where w.active
     order by u.last_used asc nulls first, random()
     limit 1;
  end if;

  select w.word into v_word
    from public.same_wave_match_words t
    join public.same_wave_words w on w.id = t.word_id
   where t.match_id = p_match;
  return v_word;
end;
$$;

revoke all on function public.same_wave_word_for_match(uuid) from public, anon;
grant execute on function public.same_wave_word_for_match(uuid) to authenticated;
