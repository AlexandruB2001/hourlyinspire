-- Step challenges: invite friends directly, without sharing the code.
--
-- Any accepted member can invite their own friends (accepted friendships, no
-- block either way). The friend sees the invite in their Challenges list and
-- accepts or declines it. An invite from the creator lets them straight in; an
-- invite from another member becomes a join request for the creator to answer,
-- so the creator still decides who's in. When the creator invites someone who
-- had already asked to join, that accepts their request.
--
-- Invites are their own table (like team_invites), so a database webhook can
-- push them to the invitee (see supabase/functions/send-push).

create table public.challenge_invites (
    id uuid primary key default gen_random_uuid(),
    challenge_id uuid not null references public.challenges (id) on delete cascade,
    invitee_id uuid not null references public.profiles (id) on delete cascade,
    inviter_id uuid not null references public.profiles (id) on delete cascade,
    created_at timestamptz not null default now(),
    constraint challenge_invites_no_self check (inviter_id <> invitee_id)
);

create unique index challenge_invites_pair_key on public.challenge_invites (challenge_id, invitee_id);
create index challenge_invites_invitee_idx on public.challenge_invites (invitee_id);

alter table public.challenge_invites enable row level security;
revoke all on public.challenge_invites from anon, authenticated;

-- Invites someone the caller is friends with. Returns where they stand now:
-- 'invited', 'pending' (asked to join, waiting for the creator) or 'active'.
create function public.invite_to_challenge(p_challenge_id uuid, p_user_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    me uuid := auth.uid();
    mine public.challenge_members;
    target public.challenges;
    existing text;
begin
    perform public.require_challenge_role(p_challenge_id, false);
    select * into mine from public.challenge_members m where m.challenge_id = p_challenge_id and m.user_id = me;
    select * into target from public.challenges c where c.id = p_challenge_id;
    if p_user_id is null or p_user_id = me or not public.is_friend_of_caller(p_user_id)
       or public.is_blocked_with_caller(p_user_id) then
        raise exception 'not_friends' using errcode = '42501';
    end if;
    if target.end_date < (now() at time zone 'utc')::date - 1 then
        raise exception 'challenge_ended' using errcode = '22023';
    end if;
    select m.status into existing from public.challenge_members m
    where m.challenge_id = p_challenge_id and m.user_id = p_user_id;
    if existing = 'active' then
        return 'active';
    end if;
    if existing = 'pending' then
        if mine.role = 'owner' then
            update public.challenge_members set status = 'active', joined_at = now()
            where challenge_id = p_challenge_id and user_id = p_user_id;
            return 'active';
        end if;
        return 'pending';
    end if;
    if exists (select 1 from public.challenge_invites i where i.challenge_id = p_challenge_id and i.invitee_id = p_user_id) then
        return 'invited';
    end if;
    if (select count(*) from public.challenge_members where challenge_id = p_challenge_id)
       + (select count(*) from public.challenge_invites where challenge_id = p_challenge_id) >= 100 then
        raise exception 'challenge_full' using errcode = '23514';
    end if;
    insert into public.challenge_invites (challenge_id, invitee_id, inviter_id)
    values (p_challenge_id, p_user_id, me)
    on conflict do nothing;
    return 'invited';
end;
$$;

-- Where each of the caller's friends stands in a challenge (only friends who
-- are in it, asked to join or were invited). Members only.
create function public.challenge_friend_statuses(p_challenge_id uuid)
returns table (user_id uuid, status text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    perform public.require_challenge_role(p_challenge_id, false);
    return query
        select m.user_id, m.status
        from public.challenge_members m
        where m.challenge_id = p_challenge_id and m.user_id <> auth.uid() and public.is_friend_of_caller(m.user_id)
        union all
        select i.invitee_id, 'invited'
        from public.challenge_invites i
        where i.challenge_id = p_challenge_id and public.is_friend_of_caller(i.invitee_id)
          and not exists (select 1 from public.challenge_members m
                          where m.challenge_id = i.challenge_id and m.user_id = i.invitee_id);
end;
$$;

-- Invites waiting for the caller, for challenges that haven't finished.
create function public.my_challenge_invites()
returns table (challenge_id uuid, name text, start_date date, end_date date, member_count integer, inviter_name text,
               invited_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
    select c.id, c.name, c.start_date, c.end_date,
           (select count(*)::integer from public.challenge_members x where x.challenge_id = c.id and x.status = 'active'),
           p.username, i.created_at
    from public.challenge_invites i
    join public.challenges c on c.id = i.challenge_id
    join public.profiles p on p.id = i.inviter_id
    where i.invitee_id = auth.uid()
      and c.end_date >= (now() at time zone 'utc')::date - 1
      and not exists (select 1 from public.challenge_members m where m.challenge_id = c.id and m.user_id = auth.uid())
    order by i.created_at;
$$;

-- Accepts or declines an invite. Accepting joins straight away when the
-- creator sent it, or asks the creator when another member did. Returns the
-- caller's status, or null after declining.
create function public.respond_challenge_invite(p_challenge_id uuid, p_accept boolean)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    me uuid := auth.uid();
    invite public.challenge_invites;
    target public.challenges;
    existing text;
    from_owner boolean;
begin
    if me is null then
        raise exception 'not_authenticated' using errcode = '28000';
    end if;
    select * into invite from public.challenge_invites i where i.challenge_id = p_challenge_id and i.invitee_id = me;
    if not found then
        raise exception 'challenge_not_found' using errcode = 'P0002';
    end if;
    if not p_accept then
        delete from public.challenge_invites where id = invite.id;
        return null;
    end if;
    select * into target from public.challenges c where c.id = p_challenge_id;
    perform pg_advisory_xact_lock(hashtextextended('challenges:' || me::text, 0));
    select m.status into existing from public.challenge_members m where m.challenge_id = p_challenge_id and m.user_id = me;
    if existing is not null then
        delete from public.challenge_invites where id = invite.id;
        return existing;
    end if;
    if target.end_date < (now() at time zone 'utc')::date - 1 then
        raise exception 'challenge_ended' using errcode = '22023';
    end if;
    if public.open_challenge_count(me) >= 5 then
        raise exception 'challenge_limit' using errcode = '23514';
    end if;
    if (select count(*) from public.challenge_members where challenge_id = p_challenge_id) >= 100 then
        raise exception 'challenge_full' using errcode = '23514';
    end if;
    from_owner := exists (select 1 from public.challenge_members m
                          where m.challenge_id = p_challenge_id and m.user_id = invite.inviter_id and m.role = 'owner');
    if from_owner then
        insert into public.challenge_members (challenge_id, user_id, status, joined_at)
        values (p_challenge_id, me, 'active', now());
    else
        insert into public.challenge_members (challenge_id, user_id) values (p_challenge_id, me);
    end if;
    delete from public.challenge_invites where id = invite.id;
    return case when from_owner then 'active' else 'pending' end;
end;
$$;

revoke all on function
    public.invite_to_challenge(uuid, uuid), public.challenge_friend_statuses(uuid), public.my_challenge_invites(),
    public.respond_challenge_invite(uuid, boolean)
from public, anon;

grant execute on function
    public.invite_to_challenge(uuid, uuid), public.challenge_friend_statuses(uuid), public.my_challenge_invites(),
    public.respond_challenge_invite(uuid, boolean)
to authenticated;
