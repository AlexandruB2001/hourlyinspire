-- Lets players see who they've blocked, so they can unblock them in the app
-- (Profile > Help & safety > Blocked players). Unblocking uses unblock_user.

create function public.my_blocked_players()
returns table (user_id uuid, username text, avatar_id text, blocked_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
    select b.blocked_id, p.username, p.avatar_id, b.created_at
    from public.blocks b
    join public.profiles p on p.id = b.blocked_id
    where b.blocker_id = auth.uid()
    order by b.created_at desc;
$$;

revoke all on function public.my_blocked_players() from public, anon;
grant execute on function public.my_blocked_players() to authenticated;
