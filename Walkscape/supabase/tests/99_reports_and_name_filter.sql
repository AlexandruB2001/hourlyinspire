-- Reporting players and content, and the offensive-name filter.
\set ON_ERROR_STOP on
set client_min_messages = notice;
reset role;

insert into tests.users values
    ('rp_ana', '00000000-0000-0000-0000-000000000090'),
    ('rp_ben', '00000000-0000-0000-0000-000000000091');
insert into auth.users (id, email)
select id, name || '@example.com' from tests.users where name like 'rp_%';

-- The word check.
select tests.ok(public.contains_offensive_words('big_fuck_walker'), 'catches a word inside a username');
select tests.ok(public.contains_offensive_words('Sh1t Walkers'), 'catches number-for-letter spellings');
select tests.ok(public.contains_offensive_words('the ass crew'), 'catches a short word on its own');
select tests.ok(not public.contains_offensive_words('class of 2026'), 'a short word inside a longer one is fine');
select tests.ok(not public.contains_offensive_words('pedometer pals'), 'pedometer is fine');
select tests.ok(not public.contains_offensive_words('Office Step-Off'), 'ordinary names pass');
select tests.ok(not public.contains_offensive_words(null), 'empty text passes');

-- Usernames.
select tests.as_user('rp_ana');
select tests.fails($$update public.profiles set username = 'shit_walker' where id = auth.uid()$$,
                   'name_not_allowed', 'an offensive username is refused');
update public.profiles set username = 'rp_ana_walks' where id = auth.uid();
select tests.ok((select username = 'rp_ana_walks' from public.profiles where id = auth.uid()), 'a normal username saves');
reset role;

-- A row saved before the filter keeps working when other columns change.
alter table public.profiles disable trigger profiles_username_filter;
update public.profiles set username = 'old_shit_name' where id = tests.id('rp_ben');
alter table public.profiles enable trigger profiles_username_filter;
update public.profiles set avatar_id = avatar_id where id = tests.id('rp_ben');
select tests.ok(true, 'an older username doesn''t block other updates');
update public.profiles set username = 'rp_ben' where id = tests.id('rp_ben');

-- Reports.
select tests.as_user('rp_ana');
select public.report_content('user', null, tests.id('rp_ben'), 'offensive_name', 'rp_ben');
select public.report_content('group', 'abc', null, 'spam', 'Some Group');
reset role;
select tests.ok((select count(*) = 2 from public.reports where reporter_id = tests.id('rp_ana')), 'reports are saved');
select tests.ok((select reported_user_id = tests.id('rp_ben') and status = 'open' from public.reports
                 where reporter_id = tests.id('rp_ana') and target_kind = 'user'), 'a user report names the player');

select tests.as_user('rp_ana');
select tests.fails($$select public.report_content('user', null, auth.uid(), 'spam', 'me')$$,
                   'cannot_report_yourself', 'you can''t report yourself');
select tests.fails($$select public.report_content('planet', null, null, 'spam', 'x')$$,
                   'reports_kind', 'unknown kinds are refused');
select tests.fails($$select * from public.reports$$, 'permission denied', 'players can''t read reports');
reset role;

select tests.as_anon();
select tests.fails($$select public.report_content('user', null, null, 'spam', 'x')$$,
                   'permission denied', 'signed-out callers can''t report');
reset role;
