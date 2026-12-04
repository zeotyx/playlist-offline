alter table public.account_profiles add column if not exists discoverable boolean not null default false;

create table if not exists public.friend_requests (
  sender uuid not null references auth.users(id) on delete cascade,
  recipient uuid not null references auth.users(id) on delete cascade,
  accepted boolean not null default false,
  primary key (sender, recipient),
  check (sender <> recipient)
);
alter table public.friend_requests enable row level security;
revoke all on public.friend_requests from anon, authenticated;
create unique index if not exists friend_requests_pair on public.friend_requests
  (least(sender, recipient), greatest(sender, recipient));

create or replace function public.manage_friends(action text, target uuid default null, query text default '')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'Sign in required'; end if;
  case action
    when 'search' then
      if char_length(trim(query)) not between 2 and 50 then return '[]'::jsonb; end if;
      return coalesce((select jsonb_agg(to_jsonb(result)) from (
        select p.user_id as id, p.display_name as name
        from public.account_profiles p
        where p.discoverable and p.user_id <> me and p.display_name <> ''
          and strpos(lower(p.display_name), lower(trim(query))) = 1
        order by p.display_name, p.user_id limit 20
      ) result), '[]'::jsonb);
    when 'list' then
      return coalesce((select jsonb_agg(to_jsonb(result)) from (
        select p.user_id as id, p.display_name as name,
          case when r.accepted then 'friend' when r.recipient = me then 'incoming' else 'outgoing' end as status
        from public.friend_requests r
        join public.account_profiles p on p.user_id = case when r.sender = me then r.recipient else r.sender end
        where me in (r.sender, r.recipient)
        order by r.accepted, p.display_name
      ) result), '[]'::jsonb);
    when 'request' then
      if target is null or target = me or not exists (
        select 1 from public.account_profiles where user_id = target and discoverable and display_name <> ''
      ) or not exists (
        select 1 from public.account_profiles where user_id = me and display_name <> ''
      ) then raise exception 'Both users need a display name and the recipient must allow search'; end if;
      insert into public.friend_requests (sender, recipient) values (me, target) on conflict do nothing;
    when 'accept' then
      update public.friend_requests set accepted = true where sender = target and recipient = me;
    when 'remove' then
      delete from public.friend_requests where (sender = me and recipient = target) or (sender = target and recipient = me);
    else raise exception 'Unknown friend action';
  end case;
  return '[]'::jsonb;
end;
$$;
revoke execute on function public.manage_friends(text, uuid, text) from public, anon;
grant execute on function public.manage_friends(text, uuid, text) to authenticated;
