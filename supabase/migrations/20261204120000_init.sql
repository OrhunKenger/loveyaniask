-- Loveyaniask — ilk şema
-- İki kişilik uygulama: her tabloya SADECE members tablosunda auth_user_id'si
-- kayıtlı iki kullanıcı erişebilir (RLS). anon rolü hiçbir şey göremez.

-- =========================================================================
-- Yardımcılar
-- =========================================================================

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- =========================================================================
-- Üyeler (orhun, sevval) — profil bilgisi de burada
-- =========================================================================

create table public.members (
  key            text primary key check (key in ('orhun', 'sevval')),
  auth_user_id   uuid unique references auth.users (id) on delete set null,
  bio            text not null default '',
  photo_drive_id text,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create trigger members_updated_at before update on public.members
  for each row execute function public.set_updated_at();

-- Giriş yapan kullanıcı iki üyeden biri mi?
create or replace function public.is_member()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.members where auth_user_id = (select auth.uid())
  );
$$;

-- Giriş yapan kullanıcının üye anahtarı ('orhun' / 'sevval'), değilse null.
create or replace function public.current_member_key()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select key from public.members where auth_user_id = (select auth.uid());
$$;

revoke all on function public.is_member() from public, anon;
revoke all on function public.current_member_key() from public, anon;
grant execute on function public.is_member() to authenticated;
grant execute on function public.current_member_key() to authenticated;

-- =========================================================================
-- Push token'ları (bir kişinin birden fazla cihazı olabilir)
-- =========================================================================

create table public.push_tokens (
  apns_token  text primary key,
  member_key  text not null references public.members (key) on delete cascade,
  updated_at  timestamptz not null default now()
);

create index push_tokens_member_key_idx on public.push_tokens (member_key);

create trigger push_tokens_updated_at before update on public.push_tokens
  for each row execute function public.set_updated_at();

-- =========================================================================
-- Planlar
-- =========================================================================

create table public.plans (
  id             uuid primary key default gen_random_uuid(),
  title          text not null check (length(btrim(title)) > 0),
  starts_at      timestamptz not null,
  note           text not null default '',
  remind_enabled boolean not null default true,
  author_key     text not null references public.members (key),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create trigger plans_updated_at before update on public.plans
  for each row execute function public.set_updated_at();

-- =========================================================================
-- Özel günler (sabit 3 gün kodda; burada sadece eklenenler)
-- =========================================================================

create table public.special_days (
  id             uuid primary key default gen_random_uuid(),
  title          text not null check (length(btrim(title)) > 0),
  emoji          text not null,
  date           date not null,
  repeats_yearly boolean not null default true,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create trigger special_days_updated_at before update on public.special_days
  for each row execute function public.set_updated_at();

-- =========================================================================
-- Hızlı notlar
-- =========================================================================

create table public.quick_notes (
  id         uuid primary key default gen_random_uuid(),
  text       text not null check (length(btrim(text)) > 0),
  author_key text not null references public.members (key),
  created_at timestamptz not null default now()
);

-- =========================================================================
-- Kavanoz: döngüler, onaylar, notlar
-- Yeni döngü başlayınca eski notlar silinmez, eski döngüde kalır.
-- =========================================================================

create table public.jar_cycles (
  id         uuid primary key default gen_random_uuid(),
  started_at timestamptz not null default now(),
  opened_at  timestamptz
);

create index jar_cycles_started_at_idx on public.jar_cycles (started_at desc);

create table public.jar_approvals (
  cycle_id   uuid not null references public.jar_cycles (id) on delete cascade,
  member_key text not null references public.members (key),
  approved   boolean not null,
  updated_at timestamptz not null default now(),
  primary key (cycle_id, member_key)
);

create trigger jar_approvals_updated_at before update on public.jar_approvals
  for each row execute function public.set_updated_at();

create table public.jar_notes (
  id         uuid primary key default gen_random_uuid(),
  cycle_id   uuid not null references public.jar_cycles (id) on delete cascade,
  text       text not null check (length(btrim(text)) > 0),
  author_key text not null references public.members (key),
  created_at timestamptz not null default now()
);

create index jar_notes_cycle_id_idx on public.jar_notes (cycle_id);

-- =========================================================================
-- Kütüphane (film / dizi / kitap) + kişi başı puan
-- =========================================================================

create table public.library_items (
  id         uuid primary key default gen_random_uuid(),
  title      text not null check (length(btrim(title)) > 0),
  kind       text not null check (kind in ('film', 'dizi', 'kitap')),
  status     text not null default 'want' check (status in ('want', 'inProgress', 'done')),
  poster_url text,
  overview   text not null default '',
  note       text not null default '',
  added_by   text not null references public.members (key),
  added_at   timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger library_items_updated_at before update on public.library_items
  for each row execute function public.set_updated_at();

create table public.library_ratings (
  item_id    uuid not null references public.library_items (id) on delete cascade,
  member_key text not null references public.members (key),
  rating     smallint not null check (rating between 0 and 10),
  updated_at timestamptz not null default now(),
  primary key (item_id, member_key)
);

create trigger library_ratings_updated_at before update on public.library_ratings
  for each row execute function public.set_updated_at();

-- =========================================================================
-- Mekanlar + kişi başı puan
-- =========================================================================

create table public.places (
  id             uuid primary key default gen_random_uuid(),
  name           text not null check (length(btrim(name)) > 0),
  lat            double precision not null check (lat between -90 and 90),
  lon            double precision not null check (lon between -180 and 180),
  note           text not null default '',
  visited        boolean not null default true,
  visited_at     timestamptz not null default now(),
  photo_drive_id text,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create trigger places_updated_at before update on public.places
  for each row execute function public.set_updated_at();

create table public.place_ratings (
  place_id   uuid not null references public.places (id) on delete cascade,
  member_key text not null references public.members (key),
  rating     smallint not null check (rating between 0 and 10),
  updated_at timestamptz not null default now(),
  primary key (place_id, member_key)
);

create trigger place_ratings_updated_at before update on public.place_ratings
  for each row execute function public.set_updated_at();

-- =========================================================================
-- Ruh hali: gün + kişi başına tek kayıt
-- (mood değerleri uygulamada sık genişlediği için DB'de liste kısıtı yok)
-- =========================================================================

create table public.mood_entries (
  day            date not null,
  member_key     text not null references public.members (key),
  mood           text,
  photo_drive_id text,
  updated_at     timestamptz not null default now(),
  primary key (day, member_key)
);

create trigger mood_entries_updated_at before update on public.mood_entries
  for each row execute function public.set_updated_at();

-- Yapay zekâ analizleri (sunucu tarafı yazar, uygulama sadece okur)
create table public.mood_analyses (
  id           uuid primary key default gen_random_uuid(),
  text         text not null,
  generated_at timestamptz not null default now()
);

create index mood_analyses_generated_at_idx on public.mood_analyses (generated_at desc);

-- =========================================================================
-- Push tekrar engeli (sadece sunucu tarafı / service role kullanır)
-- =========================================================================

create table public.push_log (
  dedupe_key   text primary key,
  last_sent_at timestamptz not null
);

-- =========================================================================
-- RLS
-- =========================================================================

alter table public.members         enable row level security;
alter table public.push_tokens     enable row level security;
alter table public.plans           enable row level security;
alter table public.special_days    enable row level security;
alter table public.quick_notes     enable row level security;
alter table public.jar_cycles      enable row level security;
alter table public.jar_approvals   enable row level security;
alter table public.jar_notes       enable row level security;
alter table public.library_items   enable row level security;
alter table public.library_ratings enable row level security;
alter table public.places          enable row level security;
alter table public.place_ratings   enable row level security;
alter table public.mood_entries    enable row level security;
alter table public.mood_analyses   enable row level security;
alter table public.push_log        enable row level security;  -- politika yok = istemciye kapalı

-- members: ikisi de okur; herkes sadece kendi satırını günceller; ekleme/silme yok.
create policy members_select on public.members
  for select to authenticated using ((select public.is_member()));
create policy members_update_own on public.members
  for update to authenticated
  using (key = (select public.current_member_key()))
  with check (key = (select public.current_member_key()));

-- push_tokens: herkes sadece kendi token'larını görür / yönetir.
create policy push_tokens_own on public.push_tokens
  for all to authenticated
  using (member_key = (select public.current_member_key()))
  with check (member_key = (select public.current_member_key()));

-- Ortak tablolar: iki üye de okur/yazar.
create policy plans_all on public.plans
  for all to authenticated
  using ((select public.is_member()))
  with check ((select public.is_member()));

create policy special_days_all on public.special_days
  for all to authenticated
  using ((select public.is_member()))
  with check ((select public.is_member()));

create policy jar_cycles_all on public.jar_cycles
  for all to authenticated
  using ((select public.is_member()))
  with check ((select public.is_member()));

create policy library_items_all on public.library_items
  for all to authenticated
  using ((select public.is_member()))
  with check ((select public.is_member()));

create policy places_all on public.places
  for all to authenticated
  using ((select public.is_member()))
  with check ((select public.is_member()));

create policy library_ratings_all on public.library_ratings
  for all to authenticated
  using ((select public.is_member()))
  with check ((select public.is_member()));

create policy place_ratings_all on public.place_ratings
  for all to authenticated
  using ((select public.is_member()))
  with check ((select public.is_member()));

create policy mood_entries_all on public.mood_entries
  for all to authenticated
  using ((select public.is_member()))
  with check ((select public.is_member()));

-- Yazar alanlı tablolar: ikisi de okur/siler; ekleyen kendi adıyla ekler.
create policy quick_notes_select on public.quick_notes
  for select to authenticated using ((select public.is_member()));
create policy quick_notes_insert on public.quick_notes
  for insert to authenticated
  with check (author_key = (select public.current_member_key()));
create policy quick_notes_delete on public.quick_notes
  for delete to authenticated using ((select public.is_member()));

create policy jar_notes_select on public.jar_notes
  for select to authenticated using ((select public.is_member()));
create policy jar_notes_insert on public.jar_notes
  for insert to authenticated
  with check (author_key = (select public.current_member_key()));

-- Onay: ikisi de görür; herkes sadece kendi onayını yazar.
create policy jar_approvals_select on public.jar_approvals
  for select to authenticated using ((select public.is_member()));
create policy jar_approvals_write_own on public.jar_approvals
  for insert to authenticated
  with check (member_key = (select public.current_member_key()));
create policy jar_approvals_update_own on public.jar_approvals
  for update to authenticated
  using (member_key = (select public.current_member_key()))
  with check (member_key = (select public.current_member_key()));

-- Analiz: sadece okuma.
create policy mood_analyses_select on public.mood_analyses
  for select to authenticated using ((select public.is_member()));

-- anon rolüne hiçbir tabloda yetki verme.
revoke all on all tables in schema public from anon;

-- =========================================================================
-- Gerçek zamanlı senkron
-- =========================================================================

alter publication supabase_realtime add table
  public.members,
  public.plans,
  public.special_days,
  public.quick_notes,
  public.jar_cycles,
  public.jar_approvals,
  public.jar_notes,
  public.library_items,
  public.library_ratings,
  public.places,
  public.place_ratings,
  public.mood_entries,
  public.mood_analyses;
