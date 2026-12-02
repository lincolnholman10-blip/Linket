-- Linket Player Notes & Warning History setup
-- Run this additive migration once in the Linket Supabase SQL Editor.
-- Player notes and warning history for the Owner Dashboard
create table if not exists public.linket_owner_player_notes (
  id uuid primary key default gen_random_uuid(),
  player_id uuid not null references public.profiles(id) on delete cascade,
  note_type text not null check (note_type in ('admin_note','warning')),
  content text not null check (char_length(trim(content)) between 1 and 500),
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);
create index if not exists linket_owner_player_notes_player_created_idx
  on public.linket_owner_player_notes(player_id, created_at desc);
alter table public.linket_owner_player_notes enable row level security;
revoke all on public.linket_owner_player_notes from anon, authenticated;

create or replace function public.linket_owner_list_player_notes(p_user_id uuid)
returns table(id uuid, note_type text, content text, created_at timestamptz, created_by_username text)
language plpgsql stable security definer set search_path = public, pg_temp
as $$
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and is_owner is true) then
    raise exception 'Owner access only.';
  end if;
  return query
    select n.id, n.note_type, n.content, n.created_at,
           coalesce(a.username, 'Owner')::text
    from public.linket_owner_player_notes n
    left join public.profiles a on a.id = n.created_by
    where n.player_id = p_user_id
    order by n.created_at desc limit 50;
end;
$$;

create or replace function public.linket_owner_add_player_note(p_user_id uuid, p_note_type text, p_content text)
returns uuid
language plpgsql security definer set search_path = public, pg_temp
as $$
declare v_id uuid;
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and is_owner is true) then
    raise exception 'Owner access only.';
  end if;
  if p_note_type not in ('admin_note','warning') then raise exception 'Choose a valid note type.'; end if;
  if p_content is null or char_length(trim(p_content)) not between 1 and 500 then
    raise exception 'Enter between 1 and 500 characters.';
  end if;
  if not exists (select 1 from public.profiles where id = p_user_id) then raise exception 'Player account not found.'; end if;
  insert into public.linket_owner_player_notes(player_id,note_type,content,created_by)
  values(p_user_id,p_note_type,trim(p_content),auth.uid()) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.linket_owner_list_player_notes(uuid) from public, anon;
revoke all on function public.linket_owner_add_player_note(uuid,text,text) from public, anon;
grant execute on function public.linket_owner_list_player_notes(uuid) to authenticated;
grant execute on function public.linket_owner_add_player_note(uuid,text,text) to authenticated;
