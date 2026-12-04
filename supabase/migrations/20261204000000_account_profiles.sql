create table if not exists public.account_profiles (
  user_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  display_name text not null default '' check (char_length(display_name) <= 50),
  bio text not null default '' check (char_length(bio) <= 500),
  location text not null default '' check (char_length(location) <= 80),
  website text not null default ''
    check (char_length(website) <= 250 and (website = '' or website ~ '^https://')),
  avatar text check (
    char_length(avatar) <= 96000 and avatar ~ '^data:image/jpeg;base64,[A-Za-z0-9+/=]+$'
  )
);
alter table public.account_profiles enable row level security;
grant select, insert, update on public.account_profiles to authenticated;
drop policy if exists account_profiles_owner on public.account_profiles;
create policy account_profiles_owner on public.account_profiles for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
