-- Arşiv: cihazda yüz tanımayla "ikimiz" diye ayrılan fotoğraflar.
--
-- Fotoğrafın kendisi Drive'da (photos Edge Function → Apps Script köprüsü,
-- "archive" klasörü); burada sadece Drive kimlikleri ve tarih/yer durur.
-- asset_key: fotoğrafı ekleyen telefondaki galeri kimliğinden türetilir;
-- aynı fotoğraf ikinci kez yüklenmesin diye (added_by, asset_key) tekil.
-- "Arşivden çıkar" satırı silmez, hidden = true yapar: yeniden taramada
-- aynı fotoğraf tekrar eklenmez.

create table public.archive_photos (
  id                  uuid primary key default gen_random_uuid(),
  drive_file_id       text not null check (drive_file_id ~ '^[A-Za-z0-9_-]{10,200}$'),
  thumb_drive_file_id text not null check (thumb_drive_file_id ~ '^[A-Za-z0-9_-]{10,200}$'),
  taken_at            timestamptz not null,
  latitude            double precision check (latitude is null or latitude between -90 and 90),
  longitude           double precision check (longitude is null or longitude between -180 and 180),
  place_name          text check (place_name is null or length(place_name) <= 120),
  width               integer check (width is null or width > 0),
  height              integer check (height is null or height > 0),
  asset_key           text not null check (length(asset_key) between 8 and 128),
  added_by            text not null references public.members (key),
  hidden              boolean not null default false,
  created_at          timestamptz not null default now(),
  unique (added_by, asset_key)
);

create index archive_photos_taken_at_idx on public.archive_photos (taken_at desc);

alter table public.archive_photos enable row level security;

create policy archive_photos_select on public.archive_photos
  for select to authenticated
  using ((select public.is_member()));

create policy archive_photos_insert on public.archive_photos
  for insert to authenticated
  with check ((select public.is_member()) and added_by = (select public.current_member_key()));

-- Güncelleme sadece gizleme/yer adı için; ikisi de yapabilir.
create policy archive_photos_update on public.archive_photos
  for update to authenticated
  using ((select public.is_member()))
  with check ((select public.is_member()));

revoke delete on public.archive_photos from authenticated;

alter publication supabase_realtime add table public.archive_photos;
