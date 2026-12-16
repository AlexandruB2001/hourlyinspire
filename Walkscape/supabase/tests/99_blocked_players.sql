-- Listing and undoing blocks.
\set ON_ERROR_STOP on
set client_min_messages = notice;
reset role;

insert into tests.users values
    ('bp_ana', '00000000-0000-0000-0000-0000000000a0'),
    ('bp_ben', '00000000-0000-0000-0000-0000000000a1'),
    ('bp_cy',  '00000000-0000-0000-0000-0000000000a2');
insert into auth.users (id, email)
select id, name || '@example.com' from tests.users where name like 'bp_%';

select tests.as_user('bp_ana');
select public.block_user(tests.id('bp_ben'));
select tests.ok((select count(*) = 1 from public.my_blocked_players()), 'a block shows in the list');
select tests.ok((select user_id = tests.id('bp_ben') and username is not null from public.my_blocked_players()),
                'the list has the player''s name');
select public.unblock_user(tests.id('bp_ben'));
select tests.ok((select count(*) = 0 from public.my_blocked_players()), 'unblocking removes them');
reset role;

select tests.as_user('bp_cy');
select tests.ok((select count(*) = 0 from public.my_blocked_players()), 'you only see your own blocks');
reset role;

select tests.as_anon();
select tests.fails($$select * from public.my_blocked_players()$$, 'permission denied', 'signed-out callers can''t list blocks');
reset role;
