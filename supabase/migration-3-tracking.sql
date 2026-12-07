-- Run ONCE in Supabase -> SQL Editor (already included in schema.sql for new projects).
-- Live location of the khala while a job is on the way / ongoing, and her photo for the customer.

create table if not exists public.khala_locations (
  booking_id bigint primary key references public.bookings(id) on delete cascade,
  khala_id   uuid not null references public.profiles(id) on delete cascade,
  lat        double precision not null check (lat between -90 and 90),
  lng        double precision not null check (lng between -180 and 180),
  accuracy   real,
  updated_at timestamptz not null default now()
);
alter table public.khala_locations enable row level security;

create or replace function public.touch_location() returns trigger
language plpgsql as $$ begin new.updated_at := now(); return new; end $$;
drop trigger if exists trg_touch_location on public.khala_locations;
create trigger trg_touch_location before insert or update on public.khala_locations
  for each row execute function public.touch_location();

-- the khala writes only for her own job that is on the way / ongoing
drop policy if exists "loc: khala writes own" on public.khala_locations;
create policy "loc: khala writes own" on public.khala_locations for insert to authenticated
  with check (khala_id = auth.uid() and exists (select 1 from public.bookings b
    where b.id = booking_id and b.khala_id = auth.uid() and b.status in ('onway','ongoing')));
drop policy if exists "loc: khala updates own" on public.khala_locations;
create policy "loc: khala updates own" on public.khala_locations for update to authenticated
  using (khala_id = auth.uid())
  with check (khala_id = auth.uid() and exists (select 1 from public.bookings b
    where b.id = booking_id and b.khala_id = auth.uid() and b.status in ('onway','ongoing')));
-- the customer sees it only for her own booking while the job is live; admin sees all
drop policy if exists "loc: read" on public.khala_locations;
create policy "loc: read" on public.khala_locations for select to authenticated
  using (khala_id = auth.uid() or public.is_admin() or exists (select 1 from public.bookings b
    where b.id = booking_id and b.customer_id = auth.uid() and b.status in ('onway','ongoing')));
drop policy if exists "loc: delete" on public.khala_locations;
create policy "loc: delete" on public.khala_locations for delete to authenticated
  using (khala_id = auth.uid() or public.is_admin());
grant select, insert, update, delete on public.khala_locations to authenticated;

-- when the job ends or is cancelled the location is erased
create or replace function public.clear_location() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status in ('done','cancelled','pending') then
    delete from public.khala_locations where booking_id = new.id;
  end if;
  return new;
end $$;
drop trigger if exists trg_clear_location on public.bookings;
create trigger trg_clear_location after update of status on public.bookings
  for each row execute function public.clear_location();

-- the assigned khala's photo (her verification selfie) is readable by the customer of an active booking
create or replace function public.can_see_khala_photo(p_name text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.bookings b join public.profiles k on k.id = b.khala_id
                  where b.customer_id = auth.uid()
                    and b.status in ('assigned','onway','ongoing')
                    and k.selfie_path = p_name);
$$;
grant execute on function public.can_see_khala_photo(text) to authenticated;
drop policy if exists "kyc: customer sees assigned khala photo" on storage.objects;
create policy "kyc: customer sees assigned khala photo" on storage.objects for select to authenticated
  using (bucket_id = 'kyc' and public.can_see_khala_photo(name));

-- my_bookings now also returns the khala's photo path (never NID)
drop function if exists public.my_bookings();
create or replace function public.my_bookings()
returns table (id bigint, services text[], plan text, scheduled_at timestamptz, area text,
               status text, amount integer, created_at timestamptz,
               khala_name text, khala_rating numeric, khala_phone text, khala_photo text)
language sql stable security definer set search_path = public as $$
  select b.id, b.services, b.plan, b.scheduled_at, b.area, b.status, b.amount, b.created_at,
         k.full_name, k.rating,
         case when b.status in ('assigned','onway','ongoing') then k.phone end,
         case when b.status in ('assigned','onway','ongoing') then k.selfie_path end
    from public.bookings b
    left join public.profiles k on k.id = b.khala_id
   where b.customer_id = auth.uid()
   order by b.id desc;
$$;
grant execute on function public.my_bookings() to authenticated;
