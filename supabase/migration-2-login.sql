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
