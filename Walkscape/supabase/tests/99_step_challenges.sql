-- Step challenges: tara creates one, uma and vic ask to join (tara accepts
-- uma, declines vic), wes is an outsider who never asks.
\set ON_ERROR_STOP on
set client_min_messages = notice;
reset role;

insert into tests.users values
    ('tara', '00000000-0000-0000-0000-0000000000e1'),
    ('uma', '00000000-0000-0000-0000-0000000000e2'),
    ('vic', '00000000-0000-0000-0000-0000000000e3'),
    ('wes', '00000000-0000-0000-0000-0000000000e4');
insert into auth.users (id, email)
select id, name || '@example.com' from tests.users where name in ('tara', 'uma', 'vic', 'wes');
update public.profiles set username = (select name from tests.users where id = profiles.id)
where id in (select id from tests.users where name in ('tara', 'uma', 'vic', 'wes'));

-- Creating ------------------------------------------------------------------------

select tests.as_user('tara');
select tests.fails($$select public.create_challenge(gen_random_uuid(), 'Office Steps', 2, current_date)$$, 'no_cloud_save',
                   'creating needs a cloud save to pay from');
select tests.give_coins(24);
select tests.fails($$select public.create_challenge(gen_random_uuid(), 'Office Steps', 2, current_date)$$,
                   'insufficient_coins', 'a challenge costs 25 coins');
select tests.give_coins(176);
select tests.fails($$select public.create_challenge(gen_random_uuid(), 'x', 2, current_date)$$, 'invalid_challenge_name',
                   'names need 3-40 characters');
select tests.fails($$select public.create_challenge(gen_random_uuid(), 'Office Steps', 5, current_date)$$,
                   'invalid_challenge_weeks', 'challenges last 1 to 4 weeks');
select tests.fails($$select public.create_challenge(gen_random_uuid(), 'Office Steps', 0, current_date)$$,
                   'invalid_challenge_weeks', 'and at least a week');
select tests.fails($$select public.create_challenge(gen_random_uuid(), 'Office Steps', 2, current_date + 31)$$,
                   'invalid_challenge_start', 'they start within 30 days');
select tests.fails($$select public.create_challenge(gen_random_uuid(), 'Office Steps', 2, current_date - 5)$$,
                   'invalid_challenge_start', 'and not in the past');
select tests.fails($$select public.create_challenge(gen_random_uuid(), 'Office Steps', current_date, current_date - 1)$$,
                   'invalid_challenge_dates', 'a calendar range can''t end before it starts');
select tests.fails($$select public.create_challenge(gen_random_uuid(), 'Office Steps', current_date, current_date + 28)$$,
                   'invalid_challenge_dates', 'or last more than 28 days');
select tests.ok(tests.coins() = 200, 'invalid requests take no coins');
select public.create_challenge('00000000-0000-0000-0000-0000000000e9', '  Office   Steps ', 2, current_date - 2 + 1)
       as office_id \gset
select tests.ok(tests.coins() = 175, 'creating a challenge takes exactly 25 coins');
select tests.ok(public.create_challenge('00000000-0000-0000-0000-0000000000e9', 'Office Steps', 2, current_date) = :'office_id',
                'retrying the same request returns the same challenge');
select tests.ok(tests.coins() = 175, 'and charges nothing again');
select tests.ok((select name = 'Office Steps' and is_owner and status = 'active' and member_count = 1 and weeks = 2
                        and end_date = start_date + 13 and join_code ~ '^[A-HJ-NP-Z2-9]{6}$'
                 from public.my_challenges()), 'the creator owns a tidy two-week challenge with a code');
select tests.ok((select (save #>> '{wallet,spent,challenge-00000000-0000-0000-0000-0000000000e9}')::integer = 25
                 from public.get_player_save()), 'the charge is recorded in the cloud save for the app to merge');
select join_code as office_code from public.my_challenges() \gset

-- Picked on a calendar: any start within 30 days, 1 to 28 days long.
select public.create_challenge('00000000-0000-0000-0000-0000000000ea', 'Ten Day Dash', current_date + 3, current_date + 12)
       as dash_id \gset
select tests.ok((select start_date = current_date + 3 and end_date = current_date + 12 and weeks = 2
                 from public.my_challenges() where id = :'dash_id'), 'a ten-day challenge keeps its exact dates');
select tests.ok(tests.coins() = 150, 'and costs 25 coins too');
select tests.ok(public.create_challenge('00000000-0000-0000-0000-0000000000ea', 'Ten Day Dash', current_date + 3, current_date + 12)
                = :'dash_id' and tests.coins() = 150, 'a retry returns it without charging again');
select public.create_challenge(gen_random_uuid(), 'One Day Blitz', current_date + 30, current_date + 30) as blitz_id \gset
select tests.ok((select end_date = start_date and weeks = 1 from public.my_challenges() where id = :'blitz_id'),
                'a one-day challenge 30 days out is fine');
select public.leave_challenge(:'dash_id');
select public.leave_challenge(:'blitz_id');
reset role;

-- Asking to join ----------------------------------------------------------------------

select tests.as_user('uma');
select tests.ok(tests.count($$select * from public.preview_challenge('ZZZZZZ')$$) = 0, 'an unknown code shows nothing');
select tests.fails($$select public.request_challenge('ZZZZZZ')$$, 'challenge_not_found', 'an unknown code can''t be joined');
select tests.ok((select name = 'Office Steps' and owner_name = 'tara' and member_count = 1 and my_status = 'none'
                 from public.preview_challenge(lower(:'office_code'))), 'a code previews the challenge, in any case');
select tests.ok(public.request_challenge(:'office_code') = 'pending', 'asking to join leaves a pending request');
select tests.ok(public.request_challenge(:'office_code') = 'pending', 'asking twice changes nothing');
select tests.ok((select status = 'pending' and not is_owner from public.my_challenges()), 'the request shows as pending');
select tests.fails(format('select * from public.challenge_standings(%L, current_date)', :'office_id'),
                   'challenge_not_found', 'a pending request doesn''t open the standings');
select tests.fails(format('select * from public.challenge_requests(%L)', :'office_id'),
                   'challenge_not_found', 'nor the request list');
reset role;

select tests.as_user('vic');
select public.request_challenge(:'office_code');
reset role;

select tests.as_user('tara');
select tests.ok((select pending_count = 2 from public.my_challenges()), 'the owner sees two requests waiting');
select tests.ok((select array_agg(username order by requested_at) = array['uma', 'vic']
                 from public.challenge_requests(:'office_id')), 'oldest request first');
select public.respond_challenge_request(:'office_id', tests.id('uma'), true);
select public.respond_challenge_request(:'office_id', tests.id('vic'), false);
select tests.ok((select pending_count = 0 and member_count = 2 from public.my_challenges()),
                'accepting adds a member; declining removes the request');
reset role;

select tests.as_user('uma');
select tests.ok((select status = 'active' from public.my_challenges()), 'an accepted member is in');
select tests.fails(format('select public.respond_challenge_request(%L, %L, true)', :'office_id', tests.id('vic')),
                   'not_challenge_owner', 'only the owner answers requests');
select tests.fails(format('select public.remove_challenge_member(%L, %L)', :'office_id', tests.id('tara')),
                   'not_challenge_owner', 'only the owner removes members');
reset role;

select tests.as_user('vic');
select tests.ok(tests.count('select * from public.my_challenges()') = 0, 'a declined request is gone');
reset role;

-- Standings ---------------------------------------------------------------------------------

-- In the window: yesterday and today. Before the window: three days ago (doesn't count).
insert into public.daily_progress (user_id, local_date, time_zone, steps, distance_meters, distance_source, client_updated_at)
values (tests.id('tara'), current_date, 'America/Toronto', 6000, 4500, 'recorded', now()),
       (tests.id('tara'), current_date - 1, 'America/Toronto', 7000, 5000, 'recorded', now()),
       (tests.id('uma'), current_date, 'America/Toronto', 15000, 9000, 'recorded', now()),
       (tests.id('uma'), current_date - 3, 'America/Toronto', 40000, 30000, 'recorded', now()),
       (tests.id('vic'), current_date, 'America/Toronto', 50000, 35000, 'recorded', now());
update public.profiles set share_progress = false where id = tests.id('uma');

select tests.as_user('tara');
select tests.ok((select array_agg(username order by rank) = array['uma', 'tara']
                 from public.challenge_standings(:'office_id', current_date)),
                'members only, ranked by steps (declined requests never show)');
select tests.ok((select steps = 13000 and distance_meters = 9500 and today_steps = 6000 and is_me and is_owner
                 from public.challenge_standings(:'office_id', current_date) where username = 'tara'),
                'totals add up the challenge days, with today''s steps apart');
select tests.ok((select steps = 15000 from public.challenge_standings(:'office_id', current_date) where username = 'uma'),
                'days before the start don''t count, and joining shows totals even with friend sharing off');
select tests.fails(format('select * from public.challenge_standings(%L, current_date - 5)', :'office_id'),
                   'invalid_day', 'the day must be today in some time zone');
reset role;
update public.profiles set share_progress = true where id = tests.id('uma');

select tests.as_user('wes');
select tests.fails(format('select * from public.challenge_standings(%L, current_date)', :'office_id'),
                   'challenge_not_found', 'outsiders can''t read the standings');
select tests.fails(format('select public.leave_challenge(%L)', :'office_id'),
                   'challenge_not_found', 'or leave what they''re not in');
reset role;

-- Limits ---------------------------------------------------------------------------------------

select tests.as_user('wes');
select tests.give_coins(500);
select public.create_challenge(gen_random_uuid(), 'Wes Walk ' || n, 1, current_date) from generate_series(1, 5) n;
select tests.fails($$select public.create_challenge(gen_random_uuid(), 'One Too Many', 1, current_date)$$,
                   'challenge_limit', 'five open challenges at a time');
select tests.fails(format('select public.request_challenge(%L)', :'office_code'),
                   'challenge_limit', 'requests count towards the limit too');
select tests.ok(tests.coins() = 375, 'only the five that were made were charged');
reset role;

-- Leaving and ownership -------------------------------------------------------------------------

select tests.as_user('tara');
select public.leave_challenge(:'office_id');
reset role;

select tests.as_user('uma');
select tests.ok((select is_owner and member_count = 1 from public.my_challenges()),
                'when the owner leaves, the longest-standing member takes over');
select public.leave_challenge(:'office_id');
select tests.ok(tests.count('select * from public.my_challenges()') = 0, 'leaving empties the list');
reset role;

select tests.ok(not exists (select 1 from public.challenges where id = :'office_id'), 'a challenge with nobody left closes');
