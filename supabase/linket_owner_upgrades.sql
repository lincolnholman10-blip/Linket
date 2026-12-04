-- Linket Owner Dashboard upgrades
-- Run this entire file in Supabase SQL Editor.
-- Adds private moderation appeals and season records. It does not alter existing tables.

create table if not exists public.linket_ban_appeals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  username text not null default 'Player',
  message text not null check (char_length(message) between 15 and 1200),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  owner_note text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id)
);

alter table public.linket_ban_appeals enable row level security;
grant insert on table public.linket_ban_appeals to authenticated;

drop policy if exists "Players can submit own Linket appeals" on public.linket_ban_appeals;
create policy "Players can submit own Linket appeals"
on public.linket_ban_appeals for insert to authenticated
with check (auth.uid() = user_id and status = 'pending');

create or replace function public.linket_owner_list_ban_appeals()
returns table (
  id uuid,
  username text,
  message text,
  status text,
  owner_note text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_owner = true) then
    raise exception 'Owner access required';
  end if;
  return query
    select a.id, a.username, a.message, a.status, a.owner_note, a.created_at
    from public.linket_ban_appeals a
    order by case when a.status = 'pending' then 0 else 1 end, a.created_at desc;
end;
$$;

create or replace function public.linket_owner_review_ban_appeal(
  p_appeal_id uuid,
  p_status text,
  p_owner_note text default ''
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_owner = true) then
    raise exception 'Owner access required';
  end if;
  if p_status not in ('approved','rejected') then
    raise exception 'Status must be approved or rejected';
  end if;
  update public.linket_ban_appeals a
     set status = p_status,
         owner_note = left(coalesce(p_owner_note,''),300),
         reviewed_at = now(),
         reviewed_by = auth.uid()
   where a.id = p_appeal_id;
  if not found then raise exception 'Appeal not found'; end if;
end;
$$;

grant execute on function public.linket_owner_list_ban_appeals() to authenticated;
grant execute on function public.linket_owner_review_ban_appeal(uuid,text,text) to authenticated;

create table if not exists public.linket_seasons (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 1 and 100),
  description text not null default '',
  starts_at timestamptz,
  ends_at timestamptz,
  featured_reward text not null default '',
  status text not null default 'draft' check (status in ('draft','scheduled','active','ended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references auth.users(id)
);

alter table public.linket_seasons enable row level security;

create or replace function public.linket_owner_list_seasons()
returns setof public.linket_seasons
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_owner = true) then
    raise exception 'Owner access required';
  end if;
  return query select s.* from public.linket_seasons s order by s.created_at desc;
end;
$$;

create or replace function public.linket_owner_save_season(
  p_id uuid,
  p_title text,
  p_description text,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_featured_reward text,
  p_status text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  saved_id uuid;
begin
  if not exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_owner = true) then
    raise exception 'Owner access required';
  end if;
  if nullif(trim(p_title),'') is null then raise exception 'Season title is required'; end if;
  if p_status not in ('draft','scheduled','active','ended') then raise exception 'Invalid season status'; end if;
  if p_starts_at is not null and p_ends_at is not null and p_ends_at <= p_starts_at then
    raise exception 'Season end must be later than its start';
  end if;

  if p_id is null then
    insert into public.linket_seasons(title,description,starts_at,ends_at,featured_reward,status,created_by)
    values(left(trim(p_title),100),left(coalesce(p_description,''),600),p_starts_at,p_ends_at,left(coalesce(p_featured_reward,''),120),p_status,auth.uid())
    returning id into saved_id;
  else
    update public.linket_seasons s
       set title = left(trim(p_title),100),
           description = left(coalesce(p_description,''),600),
           starts_at = p_starts_at,
           ends_at = p_ends_at,
           featured_reward = left(coalesce(p_featured_reward,''),120),
           status = p_status,
           updated_at = now()
     where s.id = p_id
     returning s.id into saved_id;
    if saved_id is null then raise exception 'Season not found'; end if;
  end if;
  return saved_id;
end;
$$;

grant execute on function public.linket_owner_list_seasons() to authenticated;
grant execute on function public.linket_owner_save_season(uuid,text,text,timestamptz,timestamptz,text,text) to authenticated;
