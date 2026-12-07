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
