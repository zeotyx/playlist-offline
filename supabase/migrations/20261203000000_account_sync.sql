create table if not exists public.account_sync (
  user_id uuid primary key default auth.uid()
    references auth.users(id) on delete cascade,
  data jsonb not null default '{}'::jsonb
    check (jsonb_typeof(data) = 'object'),
  revision bigint not null default 0
);

alter table public.account_sync enable row level security;
revoke all on public.account_sync from anon, authenticated;
grant select, insert, update on public.account_sync to authenticated;

drop policy if exists account_sync_owner on public.account_sync;
create policy account_sync_owner on public.account_sync
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
