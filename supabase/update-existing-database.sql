-- Run ONCE in Supabase -> SQL Editor if your database is already set up.
-- Adds the column that remembers which pose the person was asked to show in the face photo.
alter table public.profiles add column if not exists face_challenge text;

-- New service: dish washing only
insert into public.services (name, sort) values ('বাসন ধোয়া', 3) on conflict (name) do nothing;
update public.services set sort = 4 where name = 'ওয়াশরুম ক্লিন';
update public.services set sort = 5 where name = 'রুম ক্লিন';
update public.services set sort = 6 where name = 'পুরো বাসা ক্লিন';
update public.services set sort = 7 where name = 'ঘর গোছানো';
-- then set its price in the admin panel -> Services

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
-- Run ONCE in Supabase -> SQL Editor (existing database). Safe to run again.
-- Payments: bKash / Nagad / Rocket / bank / cards, payment deadline, overdue ladder, blacklist.

alter table public.profiles add column if not exists blacklisted boolean not null default false;
alter table public.profiles add column if not exists blacklist_reason text;
alter table public.profiles add column if not exists blacklisted_at timestamptz;

alter table public.payments add column if not exists trx_id text;
alter table public.payments add column if not exists sender_number text;
alter table public.payments add column if not exists gateway_ref text;
alter table public.payments add column if not exists due_at timestamptz;
alter table public.payments add column if not exists escalation text not null default 'none';
alter table public.payments add column if not exists escalated_at timestamptz;
alter table public.payments add column if not exists case_ref text;
alter table public.payments add column if not exists case_note text;
alter table public.payments drop constraint if exists payments_method_check;
alter table public.payments add constraint payments_method_check check (method in ('cash','bkash','nagad','rocket','bank','card','gateway','other'));
alter table public.payments drop constraint if exists payments_status_check;
alter table public.payments add constraint payments_status_check check (status in ('due','submitted','paid','refunded'));
alter table public.payments drop constraint if exists payments_escalation_check;
alter table public.payments add constraint payments_escalation_check check (escalation in ('none','reminded','notice','blacklisted','legal'));
create unique index if not exists payments_trx_unique on public.payments (lower(trx_id)) where trx_id is not null;

insert into public.settings (key, value) values
  ('pay_deadline_hours','2'), ('notice_after_days','3'), ('blacklist_after_days','7'), ('legal_after_days','15'),
  ('bkash_number',''), ('nagad_number',''), ('rocket_number',''), ('bank_details','')
on conflict (key) do nothing;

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
  new.blacklisted      := old.blacklisted;
  new.blacklist_reason := old.blacklist_reason;
  new.blacklisted_at   := old.blacklisted_at;
  -- changing identity documents sends the account back to review
  if new.nid_number is distinct from old.nid_number
     or new.nid_front_path is distinct from old.nid_front_path
     or new.nid_back_path  is distinct from old.nid_back_path
     or new.selfie_path    is distinct from old.selfie_path then
    new.verify_status := 'pending';
  end if;
  return new;
end $$;

create or replace function public.prepare_booking()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    new.customer_id := auth.uid();
    new.status := 'pending';
    new.khala_id := null;
    if exists (select 1 from public.payments p
                where p.customer_id = auth.uid() and p.status = 'due'
                  and p.due_at is not null and p.due_at < now()) then
      raise exception 'আপনার বকেয়া পেমেন্ট আছে। আগে বকেয়া পরিশোধ করুন, তারপর নতুন বুকিং করা যাবে।';
    end if;
  end if;
  select coalesce(sum(case when new.plan = 'month' then s.month_price else s.day_price end), 0)
    into new.amount
    from public.services s
   where s.name = any(new.services) and s.active;
  return new;
end $$;

-- ---------- 12. PAYMENTS: methods, deadlines, overdue escalation ----------
create or replace function public.setting_int(k text, d integer)
returns integer language sql stable security definer set search_path = public as $$
  select coalesce((select nullif(trim(value), '')::integer from public.settings where key = k), d);
$$;

-- the payment deadline starts the moment the khala marks the job done
create or replace function public.set_payment_due()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'done' and old.status is distinct from 'done' then
    update public.payments
       set due_at = now() + make_interval(hours => public.setting_int('pay_deadline_hours', 2))
     where booking_id = new.id and status = 'due' and due_at is null;
  end if;
  return new;
end $$;
drop trigger if exists trg_set_payment_due on public.bookings;
create trigger trg_set_payment_due after update of status on public.bookings
  for each row execute function public.set_payment_due();

-- customer reports a manual payment (bKash / Nagad / Rocket send-money, or bank transfer)
create or replace function public.pay_submit(p_payment bigint, p_method text, p_trx text, p_sender text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not allowed'; end if;
  if p_method not in ('bkash','nagad','rocket','bank') then raise exception 'পেমেন্টের মাধ্যম ঠিক নয়'; end if;
  if length(trim(coalesce(p_trx, ''))) < 6 then raise exception 'লেনদেন আইডি (TrxID) / রেফারেন্স সঠিকভাবে লিখুন'; end if;
  update public.payments
     set method = p_method, trx_id = trim(p_trx), sender_number = nullif(trim(coalesce(p_sender, '')), ''), status = 'submitted'
   where id = p_payment and customer_id = auth.uid() and status = 'due';
  if not found then raise exception 'পেমেন্টটি পাওয়া যায়নি বা আগেই জমা দেওয়া হয়েছে'; end if;
exception when unique_violation then
  raise exception 'এই লেনদেন আইডি আগেই ব্যবহার হয়েছে';
end $$;

-- the customer's own payments
create or replace function public.my_payments()
returns table (id bigint, booking_id bigint, amount integer, status text, method text, note text,
               due_at timestamptz, escalation text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select p.id, p.booking_id, p.amount, p.status, p.method, p.note, p.due_at, p.escalation, p.created_at
    from public.payments p where p.customer_id = auth.uid() order by p.id desc;
$$;

-- Overdue ladder. Run from the admin panel (or on a schedule with pg_cron).
-- reminded -> notice -> blacklisted -> legal. Payments the customer has already
-- reported ("submitted") are never escalated while the admin is checking them.
create or replace function public.escalate_overdue()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  r record; days integer; lvl text; rk integer; cur integer; n jsonb := '{"reminded":0,"notice":0,"blacklisted":0,"legal":0}'::jsonb;
  d_notice integer := public.setting_int('notice_after_days', 3);
  d_black  integer := public.setting_int('blacklist_after_days', 7);
  d_legal  integer := public.setting_int('legal_after_days', 15);
begin
  if auth.uid() is not null and not public.is_admin() then raise exception 'not allowed'; end if;
  for r in select * from public.payments where status = 'due' and due_at is not null and due_at < now() loop
    days := floor(extract(epoch from (now() - r.due_at)) / 86400);
    lvl := case when days >= d_legal then 'legal' when days >= d_black then 'blacklisted'
                when days >= d_notice then 'notice' else 'reminded' end;
    rk  := case lvl when 'reminded' then 1 when 'notice' then 2 when 'blacklisted' then 3 else 4 end;
    cur := case r.escalation when 'none' then 0 when 'reminded' then 1 when 'notice' then 2 when 'blacklisted' then 3 else 4 end;
    if rk > cur then
      update public.payments set escalation = lvl, escalated_at = now() where id = r.id;
      n := jsonb_set(n, array[lvl], to_jsonb((n ->> lvl)::int + 1));
    end if;
    if rk >= 3 then
      update public.profiles
         set blacklisted = true, blacklisted_at = coalesce(blacklisted_at, now()),
             blacklist_reason = coalesce(blacklist_reason, 'বকেয়া পেমেন্ট — বুকিং #' || coalesce(r.booking_id::text, '?')),
             status = 'blocked'
       where id = r.customer_id and role = 'customer';
    end if;
  end loop;
  return n;
end $$;

grant execute on function public.pay_submit(bigint, text, text, text), public.my_payments(),
  public.escalate_overdue() to authenticated;
