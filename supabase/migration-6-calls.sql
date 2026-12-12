-- Run ONCE in Supabase -> SQL Editor. Safe to run again.
-- Phone-call dispatch: when a customer books, nearby khalas get an automatic phone call.
-- Pressing 0 accepts the job, pressing 1 declines. One row here = one call to one khala for one booking.

create table if not exists public.job_offers (
  id           bigint generated always as identity primary key,
  booking_id   bigint not null references public.bookings(id) on delete cascade,
  khala_id     uuid   not null references public.profiles(id) on delete cascade,
  -- calling     = call placed, waiting for an answer
  -- accepted    = pressed 0, the job is hers
  -- declined    = pressed 1
  -- no_answer   = phone was not picked up (or busy / unreachable)
  -- no_response = picked up but pressed nothing
  -- taken       = another khala accepted first
  -- failed      = the call could not be placed
  status       text not null default 'calling'
               check (status in ('calling','accepted','declined','no_answer','no_response','taken','failed')),
  attempts     int  not null default 1,
  call_sid     text,
  picked_up_at timestamptz,
  answered_at  timestamptz,
  note         text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  unique (booking_id, khala_id)
);
create index if not exists job_offers_booking_idx on public.job_offers (booking_id);

alter table public.job_offers enable row level security;

-- Only the server (service key) writes here. Admin sees everything, a khala sees her own rows.
drop policy if exists "offers: admin read" on public.job_offers;
create policy "offers: admin read" on public.job_offers for select to authenticated
  using (public.is_admin() or khala_id = auth.uid());
grant select on public.job_offers to authenticated;

create or replace function public.touch_offer() returns trigger
language plpgsql as $$ begin new.updated_at := now(); return new; end $$;
drop trigger if exists trg_touch_offer on public.job_offers;
create trigger trg_touch_offer before update on public.job_offers
  for each row execute function public.touch_offer();
