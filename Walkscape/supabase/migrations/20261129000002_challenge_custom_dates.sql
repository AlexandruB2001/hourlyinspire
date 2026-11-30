-- Step challenges: the creator picks the start and end dates on a calendar.
--
-- A challenge lasts 1 to 28 days (up to 4 weeks) and starts within the next
-- 30 days. `weeks` stays as the number of started weeks (1-4) for older
-- builds. The original create_challenge(…, p_weeks, p_start) still works:
-- it now calls the new one with whole weeks.

alter table public.challenges drop constraint challenges_dates;
alter table public.challenges drop constraint challenges_weeks;
alter table public.challenges add constraint challenges_dates check (end_date between start_date and start_date + 27);
alter table public.challenges add constraint challenges_weeks check (weeks = (end_date - start_date) / 7 + 1);

-- Creates a challenge for 25 coins, running from `p_start` through `p_end`
-- (inclusive). `p_request_id` is fixed per attempt in the app, so a retry
-- returns the same challenge without charging again.
create function public.create_challenge(p_request_id uuid, p_name text, p_start date, p_end date)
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
    if p_start is null or p_start < utc_today - 1 or p_start > utc_today + 30 then
        raise exception 'invalid_challenge_start' using errcode = '22023';
    end if;
    if p_end is null or p_end < p_start or p_end > p_start + 27 then
        raise exception 'invalid_challenge_dates' using errcode = '22023';
    end if;
    perform pg_advisory_xact_lock(hashtextextended('challenges:' || me::text, 0));
    if public.open_challenge_count(me) >= 5 then
        raise exception 'challenge_limit' using errcode = '23514';
    end if;
    perform public.charge_coins(me, 'challenge-' || p_request_id::text, 25);
    loop
        begin
            insert into public.challenges (name, join_code, start_date, end_date, weeks, creation_request_id, created_by)
            values (clean_name, public.new_group_code(), p_start, p_end, (p_end - p_start) / 7 + 1, p_request_id, me)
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

-- Build 38's call: whole weeks from a start day.
create or replace function public.create_challenge(p_request_id uuid, p_name text, p_weeks integer, p_start date)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
    if p_weeks is null or p_weeks not between 1 and 4 then
        raise exception 'invalid_challenge_weeks' using errcode = '22023';
    end if;
    return public.create_challenge(p_request_id, p_name, p_start, p_start + p_weeks * 7 - 1);
end;
$$;

revoke all on function public.create_challenge(uuid, text, date, date) from public, anon;
grant execute on function public.create_challenge(uuid, text, date, date) to authenticated;
