-- Safety for player-made content (App Review guideline 1.2).
--
-- * Players can report another player, or a team, group or challenge, from the
--   app. Reports land in public.reports for the developer to review within 24
--   hours. Nobody can read them through the API.
-- * Usernames, team, group and challenge names, and group descriptions are
--   checked against a list of offensive words. The app runs the same check
--   first (WalkscapeDomain ContentFilter), so this is the backstop.
--   The check runs in triggers only when the text changes, so rows saved before
--   this change keep working.

-- ---------------------------------------------------------------------------
-- Offensive-word check. Keep in step with ContentFilter.swift.
-- ---------------------------------------------------------------------------

create function public.contains_offensive_words(p_text text)
returns boolean
language sql
immutable
set search_path = ''
as $$
    with normalized as (
        select translate(lower(coalesce(p_text, '')), '013457@$!', 'oieastasi') as t
    )
    select t ~ '(fuck|shit|cunt|nigg|fagg|bitch|whore|slut|porn|hitler|nazi|retard|pussy|penis|vagina|rapist|tranny|kike|wank|twat|jizz|dildo|molest|pedophil|paedophil|kill.?yourself)'
        or t ~ '(^|[^a-z])(ass|arse|asshole|cock|dick|cum|tit|tits|sex|sexy|rape|fag|spic|chink|dyke|kys|anal|nude|nudes|boob|boobs|bastard|coon|gook|wetback|negro|pedo|paedo)([^a-z]|$)'
    from normalized;
$$;

create function public.reject_offensive_text()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    col text;
    new_value text;
    old_value text;
begin
    foreach col in array tg_argv loop
        new_value := to_jsonb(new) ->> col;
        old_value := case when tg_op = 'UPDATE' then to_jsonb(old) ->> col end;
        if new_value is distinct from old_value and public.contains_offensive_words(new_value) then
            raise exception 'name_not_allowed' using errcode = '22023';
        end if;
    end loop;
    return new;
end;
$$;

create trigger profiles_username_filter before insert or update of username on public.profiles
    for each row execute function public.reject_offensive_text('username');
create trigger teams_name_filter before insert or update of name on public.teams
    for each row execute function public.reject_offensive_text('name');
create trigger groups_text_filter before insert or update of name, description on public.groups
    for each row execute function public.reject_offensive_text('name', 'description');
create trigger challenges_name_filter before insert or update of name on public.challenges
    for each row execute function public.reject_offensive_text('name');

-- ---------------------------------------------------------------------------
-- Reports
-- ---------------------------------------------------------------------------

create table public.reports (
    id uuid primary key default gen_random_uuid(),
    reporter_id uuid not null references public.profiles (id) on delete cascade,
    reported_user_id uuid references public.profiles (id) on delete set null,
    target_kind text not null,
    target_id text,
    reason text not null,
    snapshot text,
    status text not null default 'open',
    created_at timestamptz not null default now(),
    constraint reports_kind check (target_kind in ('user', 'team', 'group', 'challenge')),
    constraint reports_reason check (reason in ('offensive_name', 'harassment', 'spam', 'cheating', 'other')),
    constraint reports_snapshot check (char_length(snapshot) <= 200),
    constraint reports_status check (status in ('open', 'actioned', 'dismissed')),
    constraint reports_no_self check (reported_user_id is null or reported_user_id <> reporter_id)
);

create index reports_open_idx on public.reports (created_at) where status = 'open';
create index reports_reporter_idx on public.reports (reporter_id, created_at);

alter table public.reports enable row level security;
revoke all on public.reports from anon, authenticated;

-- Files a report. p_snapshot is the name or text as the reporter saw it, so the
-- report still makes sense if it's renamed later. At most 30 reports a day.
create function public.report_content(p_kind text, p_target_id text, p_user_id uuid, p_reason text, p_snapshot text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    me uuid := auth.uid();
begin
    if me is null then
        raise exception 'not_authenticated' using errcode = '28000';
    end if;
    if p_user_id = me then
        raise exception 'cannot_report_yourself' using errcode = '22023';
    end if;
    if (select count(*) from public.reports r
        where r.reporter_id = me and r.created_at > now() - interval '1 day') >= 30 then
        raise exception 'too_many_reports' using errcode = '54000';
    end if;
    insert into public.reports (reporter_id, reported_user_id, target_kind, target_id, reason, snapshot)
    values (me,
            case when exists (select 1 from public.profiles p where p.id = p_user_id) then p_user_id end,
            p_kind, left(p_target_id, 64), p_reason, left(p_snapshot, 200));
end;
$$;

revoke all on function public.report_content(text, text, uuid, text, text) from public, anon;
grant execute on function public.report_content(text, text, uuid, text, text) to authenticated;
revoke all on function public.contains_offensive_words(text), public.reject_offensive_text() from public, anon, authenticated;
