-- Run in Supabase -> SQL Editor AFTER migration-4-payments.sql. Safe to run again.
-- Security fixes. If you ever run schema.sql or an older migration again, run this file again after it.

-- ---------- 1. Visitors who are not logged in cannot run the overdue/blacklist check ----------
-- (for logged-in users the function itself only allows admins)
revoke execute on function public.escalate_overdue() from public, anon;
grant execute on function public.escalate_overdue() to authenticated;

-- ---------- 2. No fake ratings ----------
-- A review or complaint must be about the customer's own booking, and each booking gets one review.
create or replace function public.prepare_report()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    new.customer_id := auth.uid();
    new.status := 'open';
    -- "for update" locks the booking, so two reviews sent at the same moment cannot both pass
    select khala_id into new.khala_id from public.bookings
     where id = new.booking_id and customer_id = auth.uid()
       and status in ('onway','ongoing','done')
       for update;
    if not found then
      raise exception 'শুধু নিজের চলমান বা শেষ হওয়া বুকিং নিয়ে রিভিউ বা অভিযোগ দেওয়া যায়।';
    end if;
    if new.type <> 'review' then
      new.rating := null;
    elsif exists (select 1 from public.reports where booking_id = new.booking_id and type = 'review') then
      raise exception 'এই বুকিংয়ের রিভিউ আগেই দেওয়া হয়েছে।';
    end if;
  end if;
  return new;
end $$;

-- ---------- 3. Verified photos cannot be swapped ----------
-- Uploaded files can no longer be overwritten (a new upload gets a new name).
drop policy if exists "kyc: replace own" on storage.objects;

-- A profile may only point to files in the person's own folder,
-- and a new police clearance file sends the account back to review.
create or replace function public.protect_profile_files()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  col text;
  path text;
  before jsonb := '{}'::jsonb;
begin
  if auth.uid() is null or public.is_admin() or pg_trigger_depth() > 1 then
    return new;
  end if;
  if tg_op = 'UPDATE' then
    before := to_jsonb(old);
    if new.police_path is distinct from old.police_path then
      new.verify_status := 'pending';
    end if;
  end if;
  foreach col in array array['nid_front_path','nid_back_path','selfie_path','police_path'] loop
    path := to_jsonb(new) ->> col;
    if path is not null and path is distinct from (before ->> col)
       and not starts_with(path, auth.uid()::text || '/') then
      raise exception 'not allowed';
    end if;
  end loop;
  return new;
end $$;

-- the name matters: this must run after trg_protect_profile (triggers run in A-Z order)
drop trigger if exists trg_protect_profile_files on public.profiles;
create trigger trg_protect_profile_files before insert or update on public.profiles
  for each row execute function public.protect_profile_files();

-- ---------- 4. Blocked / frozen khalas cannot see customer addresses ----------
create or replace function public.is_active_user()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and status = 'active');
$$;
grant execute on function public.is_active_user() to authenticated;

drop policy if exists "bookings: read own, assigned, admin" on public.bookings;
create policy "bookings: read own, assigned, admin" on public.bookings for select to authenticated
  using (customer_id = auth.uid() or public.is_admin()
         or (khala_id = auth.uid() and public.is_active_user()));

create or replace function public.my_jobs()
returns table (id bigint, services text[], plan text, scheduled_at timestamptz, area text,
               address text, note text, status text, customer_name text, customer_phone text)
language sql stable security definer set search_path = public as $$
  select b.id, b.services, b.plan, b.scheduled_at, b.area, b.address, b.note, b.status,
         c.full_name,
         case when b.status in ('assigned','onway','ongoing') then c.phone end
    from public.bookings b
    join public.profiles c on c.id = b.customer_id
   where b.khala_id = auth.uid() and public.is_active_user()
   order by b.scheduled_at desc nulls last, b.id desc;
$$;
