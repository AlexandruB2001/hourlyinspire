-- Step challenges: a private race over 1 to 4 weeks, for people who aren't
-- friends (coworkers, a class, a club).
--
-- * Creating one costs 25 coins (charge_coins, idempotent per request id).
-- * Others ask to join with the six-character code; the creator accepts or
--   declines each request. Nobody joins without the creator's yes.
-- * Accepted members see each other's step and distance totals for the
--   challenge's dates only, ranked by steps. Joining is the consent: it works
--   whether or not "share progress with friends" is on, and shows nothing
--   outside the challenge window. Members are not friends and see nothing else.
-- * Dates are calendar days (the same local dates the app and Apple Health
--   use), the same for every member. Held (implausible) days don't count.
-- * However members go, a running challenge keeps one owner: the
--   longest-standing accepted member takes over, and one with nobody left closes.

create table public.challenges (
    id uuid primary key default gen_random_uuid(),
    name text not null,
    join_code text not null unique,
    start_date date not null,
    end_date date not null,
    weeks integer not null,
    creation_request_id uuid not null unique,
    created_by uuid references public.profiles (id) on delete set null,
    created_at timestamptz not null default now(),
    constraint challenges_name check (char_length(name) between 3 and 40),
    constraint challenges_join_code check (join_code ~ '^[A-HJ-NP-Z2-9]{6}$'),
    constraint challenges_weeks check (weeks between 1 and 4),
    constraint challenges_dates check (end_date = start_date + weeks * 7 - 1)
);

create table public.challenge_members (
    challenge_id uuid not null references public.challenges (id) on delete cascade,
    user_id uuid not null references public.profiles (id) on delete cascade,
    role text not null default 'member',
    status text not null default 'pending',
    requested_at timestamptz not null default now(),
    joined_at timestamptz,
    primary key (challenge_id, user_id),
    constraint challenge_members_role check (role in ('owner', 'member')),
    constraint challenge_members_status check (status in ('pending', 'active')),
    constraint challenge_members_owner_active check (role = 'member' or status = 'active'),
    constraint challenge_members_joined check ((status = 'active') = (joined_at is not null))
);

create index challenge_members_user_idx on public.challenge_members (user_id);
create unique index challenge_members_one_owner on public.challenge_members (challenge_id) where role = 'owner';

alter table public.challenges enable row level security;
alter table public.challenge_members enable row level security;
revoke all on public.challenges, public.challenge_members from anon, authenticated;

create function public.keep_challenge_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    heir uuid;
begin
    if old.role <> 'owner' or not exists (select 1 from public.challenges c where c.id = old.challenge_id) then
        return null;
    end if;
    select m.user_id into heir from public.challenge_members m
    where m.challenge_id = old.challenge_id and m.status = 'active'
    order by m.joined_at, m.user_id limit 1;
    if heir is null then
        delete from public.challenges where id = old.challenge_id;
    else
        update public.challenge_members set role = 'owner' where challenge_id = old.challenge_id and user_id = heir;
    end if;
    return null;
end;
$$;

create trigger challenge_members_keep_owner after delete on public.challenge_members
for each row execute function public.keep_challenge_owner();

-- The caller's role in a challenge: 'owner', 'member', or an error.
create function public.require_challenge_role(p_challenge_id uuid, p_owner boolean)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    mine public.challenge_members;
begin
    select * into mine from public.challenge_members m
    where m.challenge_id = p_challenge_id and m.user_id = auth.uid() and m.status = 'active';
    if not found then
        raise exception 'challenge_not_found' using errcode = 'P0002';
    end if;
    if p_owner and mine.role <> 'owner' then
        raise exception 'not_challenge_owner' using errcode = '42501';
    end if;
end;
$$;

-- Challenges the caller is in or has asked to join, running and upcoming
-- first, then finished ones (kept so everyone can see the final results).
create function public.my_challenges()
returns table (id uuid, name text, join_code text, start_date date, end_date date, weeks integer, member_count integer,
               pending_count integer, is_owner boolean, status text)
language sql
stable
security definer
set search_path = ''
as $$
    select c.id, c.name, c.join_code, c.start_date, c.end_date, c.weeks,
           (select count(*)::integer from public.challenge_members x where x.challenge_id = c.id and x.status = 'active'),
           case when m.role = 'owner'
                then (select count(*)::integer from public.challenge_members x where x.challenge_id = c.id and x.status = 'pending')
                else 0 end,
           m.role = 'owner', m.status
    from public.challenge_members m
    join public.challenges c on c.id = m.challenge_id
    where m.user_id = auth.uid()
    order by c.end_date < (now() at time zone 'utc')::date - 1, c.start_date, c.created_at;
$$;

-- Challenges that still count towards the limit: not finished yet.
create function public.open_challenge_count(p_user uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select count(*)::integer
    from public.challenge_members m
    join public.challenges c on c.id = m.challenge_id
    where m.user_id = p_user and c.end_date >= (now() at time zone 'utc')::date - 1;
$$;

-- Creates a challenge for 25 coins. It runs `p_weeks` weeks from `p_start`
-- (the creator's chosen first day, today or within the next two weeks).
-- `p_request_id` is fixed per attempt in the app, so a retry returns the same
-- challenge without charging again.
create function public.create_challenge(p_request_id uuid, p_name text, p_weeks integer, p_start date)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    me uuid := auth.uid();
    clean_name text;
    utc_today date := (now() at time zone 'utc')::date;
    new_id uuid;
    attempt integer := 0;
begin
    if me is null then
        raise exception 'not_authenticated' using errcode = '28000';
    end if;
    if p_request_id is null then
        raise exception 'missing_request_id' using errcode = '22023';
    end if;
    select c.id into new_id from public.challenges c where c.creation_request_id = p_request_id and c.created_by = me;
    if new_id is not null then
        return new_id;
    end if;
    begin
        clean_name := public.clean_group_name(p_name);
    exception when others then
        raise exception 'invalid_challenge_name' using errcode = '22023';
    end;
    if p_weeks is null or p_weeks not between 1 and 4 then
        raise exception 'invalid_challenge_weeks' using errcode = '22023';
    end if;
    if p_start is null or p_start < utc_today - 1 or p_start > utc_today + 14 then
        raise exception 'invalid_challenge_start' using errcode = '22023';
    end if;
    perform pg_advisory_xact_lock(hashtextextended('challenges:' || me::text, 0));
    if public.open_challenge_count(me) >= 5 then
        raise exception 'challenge_limit' using errcode = '23514';
    end if;
    perform public.charge_coins(me, 'challenge-' || p_request_id::text, 25);
    loop
        begin
            insert into public.challenges (name, join_code, start_date, end_date, weeks, creation_request_id, created_by)
            values (clean_name, public.new_group_code(), p_start, p_start + p_weeks * 7 - 1, p_weeks, p_request_id, me)
            returning id into new_id;
            exit;
        exception when unique_violation then
            select c.id into new_id from public.challenges c where c.creation_request_id = p_request_id;
            if new_id is not null then
                return new_id;
            end if;
            attempt := attempt + 1;
            if attempt >= 20 then
                raise;
            end if;
        end;
    end loop;
    insert into public.challenge_members (challenge_id, user_id, role, status, joined_at)
    values (new_id, me, 'owner', 'active', now());
    return new_id;
end;
$$;

-- What a code leads to, before asking to join. Only an exact code reveals a
-- challenge. `my_status` is 'none', 'pending' or 'active'.
create function public.preview_challenge(p_code text)
returns table (id uuid, name text, start_date date, end_date date, weeks integer, member_count integer,
               owner_name text, my_status text)
language sql
stable
security definer
set search_path = ''
as $$
    select c.id, c.name, c.start_date, c.end_date, c.weeks,
           (select count(*)::integer from public.challenge_members x where x.challenge_id = c.id and x.status = 'active'),
           (select p.username from public.challenge_members x join public.profiles p on p.id = x.user_id
            where x.challenge_id = c.id and x.role = 'owner'),
           coalesce((select x.status from public.challenge_members x where x.challenge_id = c.id and x.user_id = auth.uid()),
                    'none')
    from public.challenges c
    where auth.uid() is not null and c.join_code = upper(trim(coalesce(p_code, '')));
$$;

-- Asks to join. Free; the creator decides. Asking again changes nothing.
-- Returns 'pending' or 'active' (already in).
create function public.request_challenge(p_code text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    me uuid := auth.uid();
    target public.challenges;
    existing text;
begin
    if me is null then
        raise exception 'not_authenticated' using errcode = '28000';
    end if;
    select * into target from public.challenges c where c.join_code = upper(trim(coalesce(p_code, '')));
    if not found then
        raise exception 'challenge_not_found' using errcode = 'P0002';
    end if;
    perform pg_advisory_xact_lock(hashtextextended('challenges:' || me::text, 0));
    select m.status into existing from public.challenge_members m where m.challenge_id = target.id and m.user_id = me;
    if existing is not null then
        return existing;
    end if;
    if target.end_date < (now() at time zone 'utc')::date - 1 then
        raise exception 'challenge_ended' using errcode = '22023';
    end if;
    if public.open_challenge_count(me) >= 5 then
        raise exception 'challenge_limit' using errcode = '23514';
    end if;
    if (select count(*) from public.challenge_members where challenge_id = target.id) >= 100 then
        raise exception 'challenge_full' using errcode = '23514';
    end if;
    insert into public.challenge_members (challenge_id, user_id) values (target.id, me);
    return 'pending';
end;
$$;

-- Requests waiting for the owner, oldest first. Owner only.
create function public.challenge_requests(p_challenge_id uuid)
returns table (user_id uuid, username text, avatar_id text, requested_at timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    perform public.require_challenge_role(p_challenge_id, true);
    return query
        select m.user_id, p.username, p.avatar_id, m.requested_at
        from public.challenge_members m
        join public.profiles p on p.id = m.user_id
        where m.challenge_id = p_challenge_id and m.status = 'pending'
        order by m.requested_at, m.user_id;
end;
$$;

-- Accepts or declines a request. Owner only. A request that's gone (withdrawn
-- or already answered) changes nothing.
create function public.respond_challenge_request(p_challenge_id uuid, p_user_id uuid, p_accept boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform public.require_challenge_role(p_challenge_id, true);
    if p_accept then
        update public.challenge_members set status = 'active', joined_at = now()
        where challenge_id = p_challenge_id and user_id = p_user_id and status = 'pending';
    else
        delete from public.challenge_members
        where challenge_id = p_challenge_id and user_id = p_user_id and status = 'pending';
    end if;
end;
$$;

-- Leaves a challenge, or withdraws a request.
create function public.leave_challenge(p_challenge_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if auth.uid() is null then
        raise exception 'not_authenticated' using errcode = '28000';
    end if;
    if not exists (select 1 from public.challenge_members m where m.challenge_id = p_challenge_id and m.user_id = auth.uid()) then
        raise exception 'challenge_not_found' using errcode = 'P0002';
    end if;
    delete from public.challenge_members where challenge_id = p_challenge_id and user_id = auth.uid();
end;
$$;

create function public.remove_challenge_member(p_challenge_id uuid, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform public.require_challenge_role(p_challenge_id, true);
    if p_user_id = auth.uid() then
        raise exception 'use_leave_challenge' using errcode = '22023';
    end if;
    delete from public.challenge_members where challenge_id = p_challenge_id and user_id = p_user_id;
end;
$$;

-- Standings, accepted members only: each member's steps and distance from
-- the first day through `p_today` (the caller's local date; nothing after
-- the last day), plus their steps on `p_today`. Ranked by steps, then
-- distance. `under_review` tells the caller (only about themselves) that one
-- of their days is held.
create function public.challenge_standings(p_challenge_id uuid, p_today date)
returns table (user_id uuid, username text, avatar_id text, rank integer, steps integer, distance_meters integer,
               today_steps integer, estimated boolean, updated_at timestamptz, is_me boolean, is_owner boolean,
               under_review boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    c public.challenges;
    last_day date;
begin
    perform public.require_challenge_role(p_challenge_id, false);
    if p_today is null or p_today > (now() at time zone 'utc')::date + 1 or p_today < (now() at time zone 'utc')::date - 1 then
        raise exception 'invalid_day' using errcode = '22023';
    end if;
    select * into c from public.challenges x where x.id = p_challenge_id;
    last_day := least(c.end_date, p_today);
    return query
        with days as (
            select d.user_id, d.local_date, d.steps, d.distance_meters, d.distance_source, d.updated_at,
                   public.progress_review_reason(d.local_date, d.time_zone, d.steps, d.distance_meters,
                                                 d.updated_at) is not null as held
            from public.challenge_members m
            join public.daily_progress d on d.user_id = m.user_id and d.local_date between c.start_date and last_day
            where m.challenge_id = p_challenge_id and m.status = 'active'
        ), totals as (
            select m.user_id, p.username, p.avatar_id, m.role = 'owner' as owner,
                   coalesce(sum(d.steps) filter (where not d.held), 0)::integer as steps,
                   coalesce(sum(d.distance_meters) filter (where not d.held), 0)::integer as meters,
                   coalesce(sum(d.steps) filter (where not d.held and d.local_date = p_today), 0)::integer as today,
                   coalesce(bool_or(d.distance_source = 'estimatedFromSteps' and not d.held), false) as estimated,
                   coalesce(bool_or(d.held), false) as held,
                   max(d.updated_at) as updated_at
            from public.challenge_members m
            join public.profiles p on p.id = m.user_id
            left join days d on d.user_id = m.user_id
            where m.challenge_id = p_challenge_id and m.status = 'active'
            group by m.user_id, p.username, p.avatar_id, m.role
        )
        select t.user_id, t.username, t.avatar_id,
               (rank() over (order by t.steps desc, t.meters desc))::integer,
               t.steps, t.meters, t.today, t.estimated, t.updated_at, t.user_id = auth.uid(), t.owner,
               t.user_id = auth.uid() and t.held
        from totals t
        order by t.steps desc, t.meters desc, t.username;
end;
$$;

revoke all on function
    public.keep_challenge_owner(), public.require_challenge_role(uuid, boolean), public.open_challenge_count(uuid)
from public, anon, authenticated;

revoke all on function
    public.my_challenges(), public.create_challenge(uuid, text, integer, date), public.preview_challenge(text),
    public.request_challenge(text), public.challenge_requests(uuid), public.respond_challenge_request(uuid, uuid, boolean),
    public.leave_challenge(uuid), public.remove_challenge_member(uuid, uuid), public.challenge_standings(uuid, date)
from public, anon;

grant execute on function
    public.my_challenges(), public.create_challenge(uuid, text, integer, date), public.preview_challenge(text),
    public.request_challenge(text), public.challenge_requests(uuid), public.respond_challenge_request(uuid, uuid, boolean),
    public.leave_challenge(uuid), public.remove_challenge_member(uuid, uuid), public.challenge_standings(uuid, date)
to authenticated;
