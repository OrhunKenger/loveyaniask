-- Tahmin Ustası soru havuzu.
--
-- Sorular istemciye doğrudan açık değil (uygulamanın içinde de yok); maç
-- başında iki telefon estimate_questions_for_match() çağırır, ilk çağrı
-- soruları seçip maça bağlar, ikincisi aynı listeyi alır.
-- Seçim: %30 kolay, %50 orta, %20 zor; her zorlukta önce hiç çıkmamışlar,
-- havuz biterse en eski kullanılanlar döner. Yeni sorular doğrudan bu
-- tabloya eklenir (uygulama güncellemesi gerekmez).

create table public.estimate_questions (
  id          uuid primary key default gen_random_uuid(),
  category    text not null check (length(btrim(category)) between 1 and 40),
  difficulty  smallint not null check (difficulty between 1 and 3),
  question    text not null check (length(btrim(question)) between 10 and 200),
  answer      double precision not null check (answer not in ('NaN', 'Infinity', '-Infinity')),
  unit        text not null check (length(btrim(unit)) between 1 and 30),
  explanation text not null check (length(btrim(explanation)) between 5 and 300),
  weird       boolean not null default false,
  source_url  text check (source_url is null or source_url ~ '^https?://'),
  source      text not null default 'gemini' check (source in ('gemini', 'claude', 'manual')),
  active      boolean not null default true,
  created_at  timestamptz not null default now()
);

create unique index estimate_questions_question_uq
  on public.estimate_questions (lower(btrim(question)));

create table public.estimate_match_questions (
  match_id    uuid not null references public.game_matches (id) on delete cascade,
  ord         smallint not null check (ord >= 1),
  question_id uuid not null references public.estimate_questions (id) on delete cascade,
  picked_at   timestamptz not null default now(),
  primary key (match_id, ord),
  unique (match_id, question_id)
);

create index estimate_match_questions_question_idx
  on public.estimate_match_questions (question_id, picked_at desc);

alter table public.estimate_questions       enable row level security;
alter table public.estimate_match_questions enable row level security;

revoke all on public.estimate_questions, public.estimate_match_questions from anon, authenticated;

create or replace function public.estimate_questions_for_match(
  p_match uuid,
  p_count integer default 10
)
returns table (
  ord         smallint,
  question_id uuid,
  category    text,
  difficulty  smallint,
  question    text,
  answer      double precision,
  unit        text,
  explanation text,
  weird       boolean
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
  v_easy  integer;
  v_hard  integer;
  v_mid   integer;
begin
  if v_me is null then raise exception 'not_member'; end if;

  -- Kilit: iki telefon aynı anda çağırırsa ikincisi birincinin seçimini bekler.
  select * into v_match from public.game_matches m where m.id = p_match for update;
  if not found then raise exception 'not_found'; end if;
  if v_me not in (v_match.inviter_key, v_match.invitee_key) then
    raise exception 'not_allowed';
  end if;
  if v_match.game_key <> 'estimate' then raise exception 'bad_state'; end if;

  if not exists (select 1 from public.estimate_match_questions t where t.match_id = p_match) then
    if v_match.status <> 'active' then raise exception 'bad_state'; end if;

    v_easy := round(v_count * 0.3);
    v_hard := round(v_count * 0.2);
    v_mid  := v_count - v_easy - v_hard;

    insert into public.estimate_match_questions (match_id, ord, question_id)
    select p_match, (row_number() over (order by random()))::smallint, s.id
      from (
        select q.id, q.difficulty,
               row_number() over (
                 partition by q.difficulty
                 order by u.last_used asc nulls first, random()
               ) as rn
          from public.estimate_questions q
          left join lateral (
            select max(t.picked_at) as last_used
              from public.estimate_match_questions t
             where t.question_id = q.id
          ) u on true
         where q.active
      ) s
     where (s.difficulty = 1 and s.rn <= v_easy)
        or (s.difficulty = 2 and s.rn <= v_mid)
        or (s.difficulty = 3 and s.rn <= v_hard);
  end if;

  return query
    select t.ord, q.id, q.category, q.difficulty, q.question, q.answer, q.unit, q.explanation, q.weird
      from public.estimate_match_questions t
      join public.estimate_questions q on q.id = t.question_id
     where t.match_id = p_match
     order by t.ord;
end;
$$;

revoke all on function public.estimate_questions_for_match(uuid, integer) from public, anon;
grant execute on function public.estimate_questions_for_match(uuid, integer) to authenticated;
