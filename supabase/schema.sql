-- =====================================================================
--  খালা লাগবে (Khala Lagbe) — full database for Supabase
--  HOW TO RUN: Supabase Dashboard → SQL Editor → New query →
--  paste this whole file → Run. Run it ONCE on a new project.
-- =====================================================================

-- ---------- 1. PROFILES (customers, khalas, admins) ----------
create table if not exists public.profiles (
  id                uuid primary key references auth.users(id) on delete cascade,
  role              text not null default 'customer' check (role in ('customer','khala','admin')),
  full_name         text not null,
  phone             text,
  nid_number        text,
  address           text,
  area              text,
  permanent_address text,
  ref1              text,
  ref2              text,
  skills            text,
  nid_front_path    text,
  nid_back_path     text,
  selfie_path       text,
  face_challenge    text,
  police_path       text,
  verify_status     text not null default 'pending' check (verify_status in ('pending','verified','rejected')),
  status            text not null default 'active'  check (status in ('active','inactive','blocked','frozen')),
  rating            numeric(2,1) not null default 0,
  consent_at        timestamptz not null default now(),
  created_at        timestamptz not null default now()
);

-- Is the logged-in person an active admin?
create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles
                 where id = auth.uid() and role = 'admin' and status = 'active');
$$;

-- Users may fill in their own profile, but can NEVER make themselves
-- admin, verified, or unblocked. Only admins (or the SQL editor) can.
create or replace function public.protect_profile()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or public.is_admin() or pg_trigger_depth() > 1 then
    return new;      -- SQL editor, admin, or our own server-side triggers: allowed
  end if;
  if tg_op = 'INSERT' then
    if new.id <> auth.uid() then raise exception 'not allowed'; end if;
    if new.role not in ('customer','khala') then raise exception 'invalid role'; end if;
    new.verify_status := 'pending';
    new.status := case when new.role = 'khala' then 'inactive' else 'active' end;
    new.rating := 0;
    new.phone := (select phone from auth.users where id = auth.uid());
    new.consent_at := now();
    return new;
  end if;
  -- UPDATE by the owner: lock the sensitive columns
  new.role          := old.role;
  new.verify_status := old.verify_status;
  new.status        := old.status;
  new.rating        := old.rating;
  new.phone         := old.phone;
  -- changing identity documents sends the account back to review
  if new.nid_number is distinct from old.nid_number
     or new.nid_front_path is distinct from old.nid_front_path
     or new.nid_back_path  is distinct from old.nid_back_path
     or new.selfie_path    is distinct from old.selfie_path then
    new.verify_status := 'pending';
  end if;
  return new;
end $$;

drop trigger if exists trg_protect_profile on public.profiles;
create trigger trg_protect_profile before insert or update on public.profiles
  for each row execute function public.protect_profile();

-- ---------- 2. SERVICES & PRICES ----------
create table if not exists public.services (
  id          serial primary key,
  name        text unique not null,
  day_price   integer not null default 0,     -- one-day price (৳)
  month_price integer not null default 0,     -- monthly subscription price (৳)
  active      boolean not null default true,
  sort        integer not null default 0
);
insert into public.services (name, sort) values
  ('রান্না করা',1), ('রান্নাঘর পরিষ্কার',2), ('বাসন ধোয়া',3),
  ('ওয়াশরুম ক্লিন',4), ('রুম ক্লিন',5), ('পুরো বাসা ক্লিন',6), ('ঘর গোছানো',7)
on conflict (name) do nothing;

-- ---------- 3. SETTINGS ----------
create table if not exists public.settings (
  key   text primary key,
  value text
);
insert into public.settings (key, value) values
  ('helpline',''), ('protect_limit',''), ('report_hours','48'),
  ('reverify_months','12'), ('areas','মিরপুর, ধানমন্ডি, উত্তরা, গুলশান, বনানী')
on conflict (key) do nothing;

-- ---------- 4. BOOKINGS ----------
create table if not exists public.bookings (
  id           bigint generated always as identity (start with 1001) primary key,
  customer_id  uuid not null references public.profiles(id) on delete cascade,
  services     text[] not null check (array_length(services, 1) >= 1),
  plan         text not null default 'day' check (plan in ('day','month')),
  scheduled_at timestamptz,
  area         text,
  address      text,
  note         text,
  khala_id     uuid references public.profiles(id) on delete set null,
  status       text not null default 'pending'
               check (status in ('pending','assigned','onway','ongoing','done','cancelled')),
  amount       integer not null default 0,
  created_at   timestamptz not null default now()
);

-- ---------- 5. SUBSCRIPTIONS ----------
create table if not exists public.subscriptions (
  id          bigint generated always as identity primary key,
  customer_id uuid not null references public.profiles(id) on delete cascade,
  booking_id  bigint references public.bookings(id) on delete set null,
  khala_id    uuid references public.profiles(id) on delete set null,
  services    text[] not null,
  start_date  date not null default current_date,
  end_date    date not null default (current_date + interval '1 month')::date,
  status      text not null default 'active' check (status in ('active','cancelled','expired')),
  created_at  timestamptz not null default now()
);

-- ---------- 6. PAYMENTS ----------
create table if not exists public.payments (
  id          bigint generated always as identity primary key,
  booking_id  bigint references public.bookings(id) on delete set null,
  customer_id uuid not null references public.profiles(id) on delete cascade,
  amount      integer not null default 0,
  method      text not null default 'cash' check (method in ('cash','bkash','nagad','card','other')),
  note        text,
  status      text not null default 'due' check (status in ('due','paid','refunded')),
  paid_at     timestamptz,
  created_at  timestamptz not null default now()
);

-- ---------- 7. REVIEWS & COMPLAINTS ----------
create table if not exists public.reports (
  id          bigint generated always as identity primary key,
  booking_id  bigint references public.bookings(id) on delete set null,
  customer_id uuid not null references public.profiles(id) on delete cascade,
  khala_id    uuid references public.profiles(id) on delete set null,
  type        text not null check (type in ('review','damage','theft','behaviour','other')),
  rating      integer check (rating between 1 and 5),
  text        text,
  status      text not null default 'open' check (status in ('open','investigating','closed')),
  created_at  timestamptz not null default now()
);

-- ---------- 8. NID ACCESS LOG (who looked at whose NID, and when) ----------
create table if not exists public.nid_access_log (
  id         bigint generated always as identity primary key,
  admin_id   uuid not null references public.profiles(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  viewed_at  timestamptz not null default now()
);

-- ---------- 9. BOOKING RULES (price is calculated on the server) ----------
create or replace function public.prepare_booking()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    new.customer_id := auth.uid();
    new.status := 'pending';
    new.khala_id := null;
  end if;
  select coalesce(sum(case when new.plan = 'month' then s.month_price else s.day_price end), 0)
    into new.amount
    from public.services s
   where s.name = any(new.services) and s.active;
  return new;
end $$;

drop trigger if exists trg_prepare_booking on public.bookings;
create trigger trg_prepare_booking before insert on public.bookings
  for each row execute function public.prepare_booking();

-- after a booking: create the payment due + subscription (if monthly)
create or replace function public.after_booking()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.payments (booking_id, customer_id, amount, note)
  values (new.id, new.customer_id, new.amount,
          'বুকিং #' || new.id || case when new.plan = 'month' then ' (মাসিক)' else '' end);
  if new.plan = 'month' then
    insert into public.subscriptions (customer_id, booking_id, services, start_date, end_date)
    values (new.customer_id, new.id, new.services,
            coalesce(new.scheduled_at::date, current_date),
            (coalesce(new.scheduled_at::date, current_date) + interval '1 month')::date);
  end if;
  return new;
end $$;

drop trigger if exists trg_after_booking on public.bookings;
create trigger trg_after_booking after insert on public.bookings
  for each row execute function public.after_booking();

-- when a khala is assigned to a monthly booking, put them on the subscription too
create or replace function public.sync_sub_khala()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.khala_id is distinct from old.khala_id then
    update public.subscriptions set khala_id = new.khala_id where booking_id = new.id;
  end if;
  return new;
end $$;
drop trigger if exists trg_sync_sub_khala on public.bookings;
create trigger trg_sync_sub_khala after update on public.bookings
  for each row execute function public.sync_sub_khala();

-- complaints: fill khala from the booking, keep status 'open' for users
create or replace function public.prepare_report()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    new.customer_id := auth.uid();
    new.status := 'open';
    if new.booking_id is not null then
      select khala_id into new.khala_id from public.bookings
       where id = new.booking_id and customer_id = auth.uid();
    end if;
  end if;
  return new;
end $$;
drop trigger if exists trg_prepare_report on public.reports;
create trigger trg_prepare_report before insert on public.reports
  for each row execute function public.prepare_report();

-- keep each khala's average rating up to date
create or replace function public.update_rating()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.khala_id is not null and new.rating is not null then
    update public.profiles p
       set rating = (select round(avg(rating)::numeric, 1) from public.reports
                      where khala_id = new.khala_id and rating is not null)
     where p.id = new.khala_id;
  end if;
  return new;
end $$;
drop trigger if exists trg_update_rating on public.reports;
create trigger trg_update_rating after insert on public.reports
  for each row execute function public.update_rating();

-- ---------- 10. SAFE FUNCTIONS THE WEBSITE CALLS ----------
-- Customer: my bookings, with only the khala's NAME and RATING (never their NID)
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

-- Khala: my assigned jobs, with the customer's name, phone and address
create or replace function public.my_jobs()
returns table (id bigint, services text[], plan text, scheduled_at timestamptz, area text,
               address text, note text, status text, customer_name text, customer_phone text)
language sql stable security definer set search_path = public as $$
  select b.id, b.services, b.plan, b.scheduled_at, b.area, b.address, b.note, b.status,
         c.full_name,
         case when b.status in ('assigned','onway','ongoing') then c.phone end
    from public.bookings b
    join public.profiles c on c.id = b.customer_id
   where b.khala_id = auth.uid()
   order by b.scheduled_at desc nulls last, b.id desc;
$$;

-- Khala updates job progress: onway → ongoing → done
create or replace function public.khala_set_status(p_booking bigint, p_status text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_status not in ('onway','ongoing','done') then raise exception 'invalid status'; end if;
  update public.bookings set status = p_status
   where id = p_booking and khala_id = auth.uid()
     and status in ('assigned','onway','ongoing')
     and exists (select 1 from public.profiles where id = auth.uid() and status = 'active');
  if not found then raise exception 'not allowed'; end if;
end $$;

-- Customer cancels a booking that has not started yet
create or replace function public.cancel_my_booking(p_booking bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.bookings set status = 'cancelled'
   where id = p_booking and customer_id = auth.uid() and status in ('pending','assigned');
  if not found then raise exception 'not allowed'; end if;
  update public.payments set status = 'refunded'
   where booking_id = p_booking and status = 'due';
  update public.subscriptions set status = 'cancelled' where booking_id = p_booking;
end $$;

-- ---------- 11. ROW LEVEL SECURITY (who can see / change what) ----------
alter table public.profiles       enable row level security;
alter table public.services       enable row level security;
alter table public.settings       enable row level security;
alter table public.bookings       enable row level security;
alter table public.subscriptions  enable row level security;
alter table public.payments       enable row level security;
alter table public.reports        enable row level security;
alter table public.nid_access_log enable row level security;

-- profiles
drop policy if exists "profiles: read own or admin" on public.profiles;
create policy "profiles: read own or admin" on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_admin());
drop policy if exists "profiles: create own" on public.profiles;
create policy "profiles: create own" on public.profiles for insert to authenticated
  with check (id = auth.uid());
drop policy if exists "profiles: update own or admin" on public.profiles;
create policy "profiles: update own or admin" on public.profiles for update to authenticated
  using (id = auth.uid() or public.is_admin()) with check (id = auth.uid() or public.is_admin());
drop policy if exists "profiles: admin delete" on public.profiles;
create policy "profiles: admin delete" on public.profiles for delete to authenticated
  using (public.is_admin());

-- services & settings: everyone can read, only admins change
drop policy if exists "services: public read" on public.services;
create policy "services: public read" on public.services for select to anon, authenticated using (true);
drop policy if exists "services: admin write" on public.services;
create policy "services: admin write" on public.services for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
drop policy if exists "settings: public read" on public.settings;
create policy "settings: public read" on public.settings for select to anon, authenticated using (true);
drop policy if exists "settings: admin write" on public.settings;
create policy "settings: admin write" on public.settings for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- bookings
drop policy if exists "bookings: read own, assigned, admin" on public.bookings;
create policy "bookings: read own, assigned, admin" on public.bookings for select to authenticated
  using (customer_id = auth.uid() or khala_id = auth.uid() or public.is_admin());
drop policy if exists "bookings: active customer creates" on public.bookings;
create policy "bookings: active customer creates" on public.bookings for insert to authenticated
  with check (public.is_admin() or (
    customer_id = auth.uid()
    and exists (select 1 from public.profiles p where p.id = auth.uid()
                and p.role = 'customer' and p.status = 'active')));
drop policy if exists "bookings: admin update" on public.bookings;
create policy "bookings: admin update" on public.bookings for update to authenticated
  using (public.is_admin()) with check (public.is_admin());
drop policy if exists "bookings: admin delete" on public.bookings;
create policy "bookings: admin delete" on public.bookings for delete to authenticated
  using (public.is_admin());

-- subscriptions & payments: owner reads, admin manages
drop policy if exists "subs: read own or admin" on public.subscriptions;
create policy "subs: read own or admin" on public.subscriptions for select to authenticated
  using (customer_id = auth.uid() or khala_id = auth.uid() or public.is_admin());
drop policy if exists "subs: admin write" on public.subscriptions;
create policy "subs: admin write" on public.subscriptions for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
drop policy if exists "payments: read own or admin" on public.payments;
create policy "payments: read own or admin" on public.payments for select to authenticated
  using (customer_id = auth.uid() or public.is_admin());
drop policy if exists "payments: admin write" on public.payments;
create policy "payments: admin write" on public.payments for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- reports
drop policy if exists "reports: read own or admin" on public.reports;
create policy "reports: read own or admin" on public.reports for select to authenticated
  using (customer_id = auth.uid() or public.is_admin());
drop policy if exists "reports: customer creates" on public.reports;
create policy "reports: customer creates" on public.reports for insert to authenticated
  with check (customer_id = auth.uid() or public.is_admin());
drop policy if exists "reports: admin update" on public.reports;
create policy "reports: admin update" on public.reports for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- NID access log: admins only
drop policy if exists "nidlog: admin" on public.nid_access_log;
create policy "nidlog: admin" on public.nid_access_log for all to authenticated
  using (public.is_admin()) with check (public.is_admin() and admin_id = auth.uid());

-- ---------- 12. PERMISSIONS FOR THE WEBSITE ----------
grant usage on schema public to anon, authenticated;
grant select on public.services, public.settings to anon, authenticated;
grant select, insert, update, delete on
  public.profiles, public.services, public.settings, public.bookings,
  public.subscriptions, public.payments, public.reports, public.nid_access_log
  to authenticated;
grant usage, select on all sequences in schema public to authenticated;
grant execute on function public.is_admin(), public.my_bookings(), public.my_jobs(),
  public.khala_set_status(bigint, text), public.cancel_my_booking(bigint) to authenticated;

-- ---------- 13. PRIVATE STORAGE FOR NID / SELFIE / POLICE FILES ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('kyc', 'kyc', false, 5242880,
        array['image/jpeg','image/png','image/webp','image/heic','application/pdf'])
on conflict (id) do nothing;

drop policy if exists "kyc: upload own folder" on storage.objects;
create policy "kyc: upload own folder" on storage.objects for insert to authenticated
  with check (bucket_id = 'kyc' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "kyc: read own or admin" on storage.objects;
create policy "kyc: read own or admin" on storage.objects for select to authenticated
  using (bucket_id = 'kyc' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));
drop policy if exists "kyc: replace own" on storage.objects;
create policy "kyc: replace own" on storage.objects for update to authenticated
  using (bucket_id = 'kyc' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "kyc: admin delete" on storage.objects;
create policy "kyc: admin delete" on storage.objects for delete to authenticated
  using (bucket_id = 'kyc' and public.is_admin());

-- ---------- 11. LIVE TRACKING OF THE KHALA ----------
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


-- =====================================================================
--  MAKE YOURSELF ADMIN (run AFTER you have logged in once on the website
--  with your phone number). Replace the number, keep the 880 format:
--
--  update public.profiles
--     set role = 'admin', verify_status = 'verified', status = 'active'
--   where phone = '8801XXXXXXXXX';
-- =====================================================================
