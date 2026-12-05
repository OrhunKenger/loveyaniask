-- Soru havuzu (Doğru mu Yanlış mı? ve ileride diğer soru oyunları)
--
-- Sorular istemciye doğrudan açık değil; maç başında iki telefon da
-- trivia_questions_for_match() çağırır, ilk çağrı soruları seçip maça
-- bağlar, ikincisi aynı listeyi alır. Önce hiç çıkmamış sorular gelir,
-- havuz biterse en eski kullanılanlar tekrar döner.
-- Havuz, bilgisayardaki günlük görevle (claude -p) yenilenir.

create table public.trivia_questions (
  id          uuid primary key default gen_random_uuid(),
  game_key    text not null check (game_key ~ '^[a-z0-9-]{1,40}$'),
  statement   text not null check (length(btrim(statement)) between 10 and 300),
  answer      boolean not null,
  explanation text not null check (length(btrim(explanation)) between 5 and 400),
  category    text check (category is null or length(category) <= 40),
  difficulty  smallint not null default 2 check (difficulty between 1 and 3),
  source      text not null default 'seed' check (source in ('seed', 'claude')),
  active      boolean not null default true,
  created_at  timestamptz not null default now()
);

-- Aynı soru iki kez girmesin.
create unique index trivia_questions_statement_uq
  on public.trivia_questions (game_key, lower(btrim(statement)));

-- Hangi maçta hangi sorular, hangi sırayla çıktı (= görülen sorular).
create table public.trivia_match_questions (
  match_id    uuid not null references public.game_matches (id) on delete cascade,
  ord         smallint not null check (ord >= 1),
  question_id uuid not null references public.trivia_questions (id) on delete cascade,
  picked_at   timestamptz not null default now(),
  primary key (match_id, ord),
  unique (match_id, question_id)
);

create index trivia_match_questions_question_idx
  on public.trivia_match_questions (question_id, picked_at desc);

alter table public.trivia_questions       enable row level security;
alter table public.trivia_match_questions enable row level security;

revoke all on public.trivia_questions, public.trivia_match_questions from anon, authenticated;

-- Maçın sorularını döner; ilk çağrıda seçer. Sadece maçın iki oyuncusu.
create or replace function public.trivia_questions_for_match(
  p_match uuid,
  p_count integer default 10
)
returns table (
  ord         smallint,
  question_id uuid,
  statement   text,
  answer      boolean,
  explanation text,
  category    text,
  difficulty  smallint
)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_me    text := public.current_member_key();
  v_match public.game_matches;
  v_count integer := least(greatest(coalesce(p_count, 10), 1), 30);
begin
  if v_me is null then raise exception 'not_member'; end if;

  -- Kilit: iki telefon aynı anda çağırırsa ikincisi birincinin seçimini bekler.
  select * into v_match from public.game_matches m where m.id = p_match for update;
  if not found then raise exception 'not_found'; end if;
  if v_me not in (v_match.inviter_key, v_match.invitee_key) then
    raise exception 'not_allowed';
  end if;

  if not exists (select 1 from public.trivia_match_questions t where t.match_id = p_match) then
    if v_match.status <> 'active' then raise exception 'bad_state'; end if;

    insert into public.trivia_match_questions (match_id, ord, question_id)
    select p_match, s.rn::smallint, s.id
      from (
        select q.id,
               row_number() over (order by u.last_used asc nulls first, random()) as rn
          from public.trivia_questions q
          left join lateral (
            select max(t.picked_at) as last_used
              from public.trivia_match_questions t
             where t.question_id = q.id
          ) u on true
         where q.game_key = v_match.game_key and q.active
      ) s
     where s.rn <= v_count;
  end if;

  return query
    select t.ord, q.id, q.statement, q.answer, q.explanation, q.category, q.difficulty
      from public.trivia_match_questions t
      join public.trivia_questions q on q.id = t.question_id
     where t.match_id = p_match
     order by t.ord;
end;
$$;

revoke all on function public.trivia_questions_for_match(uuid, integer) from public, anon;
grant execute on function public.trivia_questions_for_match(uuid, integer) to authenticated;
