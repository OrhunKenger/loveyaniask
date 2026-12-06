-- Maça özel oyun ayarları (ör. Kasa Kırıcı'da hane sayısı: {"digits": 6}).
-- Daveti gönderen seçer; rövanşta ayar verilmezse önceki maçınki kullanılır.

alter table public.game_matches
  add column if not exists options jsonb not null default '{}'::jsonb;

alter table public.game_matches
  drop constraint if exists game_matches_options_check;
alter table public.game_matches
  add constraint game_matches_options_check
  check (jsonb_typeof(options) = 'object' and pg_column_size(options) < 2000);

drop function if exists public.game_invite(text, text, uuid);

create or replace function public.game_invite(
  p_game_key   text,
  p_prize      text default null,
  p_rematch_of uuid default null,
  p_options    jsonb default '{}'::jsonb
)
returns public.game_matches
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me      text := public.current_member_key();
  v_other   text;
  v_prev    public.game_matches;
  v_row     public.game_matches;
  v_options jsonb := coalesce(p_options, '{}'::jsonb);
begin
  if v_me is null then raise exception 'not_member'; end if;
  if jsonb_typeof(v_options) <> 'object' then raise exception 'bad_input'; end if;
  perform public.game_sweep();

  if p_rematch_of is not null then
    select * into v_prev from public.game_matches where id = p_rematch_of;
    if not found then raise exception 'not_found'; end if;
    if v_prev.status <> 'finished' or v_prev.game_key <> p_game_key then
      raise exception 'bad_state';
    end if;
    if v_options = '{}'::jsonb then v_options := v_prev.options; end if;
  end if;

  select key into v_other from public.members where key <> v_me limit 1;
  if v_other is null then raise exception 'not_found'; end if;

  begin
    insert into public.game_matches (game_key, inviter_key, invitee_key, prize, rematch_of, options)
    values (p_game_key, v_me, v_other, nullif(btrim(coalesce(p_prize, '')), ''), p_rematch_of, v_options)
    returning * into v_row;
  exception
    when unique_violation then raise exception 'open_match_exists';
    when check_violation then raise exception 'bad_input';
  end;
  return v_row;
end;
$$;

revoke all on function public.game_invite(text, text, uuid, jsonb) from public, anon;
grant execute on function public.game_invite(text, text, uuid, jsonb) to authenticated;
