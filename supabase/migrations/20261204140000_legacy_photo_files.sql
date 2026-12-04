-- Firebase döneminde fotoğraflar sadece cihazda (yerel dosya) tutuluyordu;
-- veritabanında sadece dosya adı vardı. Yeni sürüm ilk açılışta bu dosyayı
-- cihazda bulursa Drive'a yükleyip photo_drive_id'yi doldurur ve bu alanı boşaltır.

alter table public.places       add column legacy_photo_file text;
alter table public.mood_entries add column legacy_photo_file text;
