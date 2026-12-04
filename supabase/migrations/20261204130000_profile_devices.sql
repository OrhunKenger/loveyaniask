-- Şifresiz giriş: her cihaz isimsiz (anonymous) bir Supabase oturumu açar ve
-- seçilen profile (orhun / sevval) bağlanır. Bir profile birden fazla cihaz
-- bağlanabilir. Erişim artık member_devices üzerinden kontrol edilir.

alter table public.members drop column auth_user_id;

create table public.member_devices (
  auth_user_id uuid primary key references auth.users (id) on delete cascade,
  member_key   text not null references public.members (key) on delete cascade,
  created_at   timestamptz not null default now()
);

create index member_devices_member_key_idx on public.member_devices (member_key);

alter table public.member_devices enable row level security;
-- Politika yok: istemci tabloya doğrudan erişemez, sadece aşağıdaki fonksiyonlarla.

create or replace function public.is_member()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.member_devices where auth_user_id = (select auth.uid())
  );
$$;

create or replace function public.current_member_key()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select member_key from public.member_devices where auth_user_id = (select auth.uid());
$$;

-- Bu cihazın oturumunu seçilen profile bağlar (profil değiştirmek de bununla).
create or replace function public.claim_member(p_key text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'oturum yok';
  end if;
  if not exists (select 1 from public.members where key = p_key) then
    raise exception 'bilinmeyen profil: %', p_key;
  end if;
  insert into public.member_devices (auth_user_id, member_key)
  values ((select auth.uid()), p_key)
  on conflict (auth_user_id) do update set member_key = excluded.member_key;
end;
$$;

-- Bu cihazın profil bağını kaldırır (çıkış).
create or replace function public.release_member()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.member_devices where auth_user_id = (select auth.uid());
$$;

revoke all on function public.claim_member(text) from public, anon;
revoke all on function public.release_member() from public, anon;
grant execute on function public.claim_member(text) to authenticated;
grant execute on function public.release_member() to authenticated;

-- İki profil satırı (bio / foto sonra taşınacak).
insert into public.members (key) values ('orhun'), ('sevval')
on conflict (key) do nothing;

revoke all on all tables in schema public from anon;
