-- Linket Rotating Daily Shop
-- Run this once in the Linket Supabase SQL Editor.

create table if not exists public.linket_daily_shop_purchases (
  user_id uuid not null references auth.users(id) on delete cascade,
  shop_date date not null default current_date,
  collectible_id text not null,
  purchased_at timestamptz not null default now(),
  primary key (user_id, shop_date, collectible_id)
);

alter table public.linket_daily_shop_purchases enable row level security;
revoke all on public.linket_daily_shop_purchases from anon, authenticated;

create or replace function public.linket_daily_shop_catalog()
returns table(collectible_id text, emoji text, rarity text, price numeric)
language sql
immutable
parallel safe
as $$
  values
    ('Happy Turtle','🐢','Common',150::numeric),
    ('Tiny Bee','🐝','Common',150::numeric),
    ('Bouncy Bunny','🐰','Common',150::numeric),
    ('Robot Buddy','🤖','Rare',300::numeric),
    ('Frost Wolf','🐺','Epic',650::numeric),
    ('Golden Owl','🦉','Legendary',1200::numeric),
    ('Crystal Cat','🐱','Legendary',1200::numeric),
    ('Lumi Fox','🦊','Mythical',4000::numeric),
    ('Galaxy Dragon','🐉','Mythical',4000::numeric),
    ('Starwing','🦄','Mythical',4000::numeric),
    ('Seashell Snail','🐌','Common',150::numeric),
    ('Surfer Seal','🦭','Common',150::numeric),
    ('Crab Pal','🦀','Rare',300::numeric),
    ('Coral Turtle','🐢','Epic',650::numeric),
    ('Pearl Dolphin','🐬','Legendary',1200::numeric),
    ('Tidal Phoenix','🦅','Mythical',4000::numeric),
    ('Moon Moth','🦋','Common',150::numeric),
    ('Astro Pup','🐕‍🦺','Common',150::numeric),
    ('Comet Cat','🐈','Rare',300::numeric),
    ('Nebula Fox','🦊','Epic',650::numeric),
    ('Solar Dragon','🐲','Legendary',1200::numeric)
$$;

create or replace function public.linket_daily_shop_offers()
returns table(
  collectible_id text,
  emoji text,
  rarity text,
  price numeric,
  purchased boolean
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with numbered as (
    select c.*,
           row_number() over (order by c.collectible_id)::integer as rn,
           count(*) over ()::integer as total
    from public.linket_daily_shop_catalog() c
  ),
  slots as (
    select generate_series(0, 2)::integer as slot
  ),
  selected as (
    select n.*
    from slots s
    cross join lateral (
      select x.*
      from numbered x
      where x.rn = mod((current_date - date '2026-01-01')::integer + s.slot * 7, x.total) + 1
    ) n
  )
  select s.collectible_id, s.emoji, s.rarity, s.price,
         exists (
           select 1 from public.linket_daily_shop_purchases p
           where p.user_id = auth.uid()
             and p.shop_date = current_date
             and p.collectible_id = s.collectible_id
         ) as purchased
  from selected s
  order by s.rarity, s.collectible_id
$$;

create or replace function public.linket_buy_daily_shop_item(p_collectible_id text)
returns table(collectible_id text, tokens_remaining numeric)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_offer record;
  v_balance numeric;
begin
  if v_user_id is null then
    raise exception 'Please sign in before shopping.';
  end if;

  select o.* into v_offer
  from public.linket_daily_shop_offers() o
  where o.collectible_id = p_collectible_id;

  if not found then
    raise exception 'That collectible is not in today''s shop.';
  end if;

  if v_offer.purchased then
    raise exception 'You already bought this daily offer. Check back tomorrow!';
  end if;

  update public.profiles
     set tokens = tokens - v_offer.price
   where id = v_user_id
     and coalesce(tokens, 0) >= v_offer.price
  returning tokens into v_balance;

  if not found then
    raise exception 'You do not have enough tokens for this offer.';
  end if;

  insert into public.owned_collectibles(user_id, collectible_id, quantity)
  values (v_user_id, v_offer.collectible_id, 1)
  on conflict (user_id, collectible_id)
  do update set quantity = public.owned_collectibles.quantity + 1;

  insert into public.linket_daily_shop_purchases(user_id, shop_date, collectible_id)
  values (v_user_id, current_date, v_offer.collectible_id);

  return query select v_offer.collectible_id, v_balance;
end;
$$;

revoke all on function public.linket_daily_shop_catalog() from public, anon;
revoke all on function public.linket_daily_shop_offers() from public, anon;
revoke all on function public.linket_buy_daily_shop_item(text) from public, anon;
grant execute on function public.linket_daily_shop_catalog() to authenticated;
grant execute on function public.linket_daily_shop_offers() to authenticated;
grant execute on function public.linket_buy_daily_shop_item(text) to authenticated;
