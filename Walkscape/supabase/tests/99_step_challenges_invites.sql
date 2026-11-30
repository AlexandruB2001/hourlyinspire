-- Challenge invites: xena creates a challenge and is friends with yuri; yuri is
-- friends with zed and abe; abe isn't xena's friend at first.
\set ON_ERROR_STOP on
set client_min_messages = notice;
reset role;

insert into tests.users values
    ('xena', '00000000-0000-0000-0000-0000000000e5'),
    ('yuri', '00000000-0000-0000-0000-0000000000e6'),
    ('zed', '00000000-0000-0000-0000-0000000000e7'),
    ('abe', '00000000-0000-0000-0000-0000000000e8');
insert into auth.users (id, email)
select id, name || '@example.com' from tests.users where name in ('xena', 'yuri', 'zed', 'abe');
update public.profiles set username = (select name from tests.users where id = profiles.id)
where id in (select id from tests.users where name in ('xena', 'yuri', 'zed', 'abe'));
insert into public.friendships (requester_id, addressee_id, status)
values (tests.id('xena'), tests.id('yuri'), 'accepted'),
       (tests.id('yuri'), tests.id('zed'), 'accepted'),
       (tests.id('abe'), tests.id('yuri'), 'accepted');

select tests.as_user('xena');
select tests.give_coins(100);
select public.create_challenge(gen_random_uuid(), 'Friends Race', current_date, current_date + 9) as race_id \gset
select join_code as race_code from public.my_challenges() \gset
select tests.fails(format('select public.invite_to_challenge(%L, %L)', :'race_id', tests.id('abe')),
                   'not_friends', 'only friends can be invited');
select tests.ok(public.invite_to_challenge(:'race_id', tests.id('yuri')) = 'invited', 'inviting a friend');
select tests.ok(public.invite_to_challenge(:'race_id', tests.id('yuri')) = 'invited', 'inviting twice changes nothing');
select tests.ok((select array_agg(status) = array['invited'] from public.challenge_friend_statuses(:'race_id')
                 where user_id = tests.id('yuri')), 'the inviter sees the friend as invited');
select tests.ok((select member_count = 1 and pending_count = 0 from public.my_challenges()),
                'an invite isn''t a member or a request');
reset role;

-- Accepting an invite from the creator joins straight away -------------------------

select tests.as_user('yuri');
select tests.ok((select name = 'Friends Race' and inviter_name = 'xena' and member_count = 1
                 from public.my_challenge_invites()), 'the friend sees the invite and who sent it');
select tests.ok(public.respond_challenge_invite(:'race_id', true) = 'active', 'an invite from the creator lets them in');
select tests.ok((select status = 'active' from public.my_challenges()), 'they''re a member');
select tests.ok(tests.count('select * from public.my_challenge_invites()') = 0, 'and the invite is gone');
select tests.fails(format('select public.respond_challenge_invite(%L, true)', :'race_id'),
                   'challenge_not_found', 'an answered invite can''t be answered again');

-- A member's invite becomes a request for the creator ------------------------------
select tests.ok(public.invite_to_challenge(:'race_id', tests.id('zed')) = 'invited', 'members can invite their own friends');
select tests.ok(public.invite_to_challenge(:'race_id', tests.id('abe')) = 'invited', 'yuri invites abe too');
reset role;

select tests.as_user('zed');
select tests.ok(public.respond_challenge_invite(:'race_id', true) = 'pending',
                'accepting a member''s invite asks the creator');
select tests.fails(format('select public.invite_to_challenge(%L, %L)', :'race_id', tests.id('yuri')),
                   'challenge_not_found', 'a pending player can''t invite anyone');
reset role;

select tests.as_user('xena');
select tests.ok((select pending_count = 1 and member_count = 2 from public.my_challenges()),
                'the creator still decides: one request waiting');
reset role;

-- Declining ---------------------------------------------------------------------------

select tests.as_user('abe');
select tests.ok(public.respond_challenge_invite(:'race_id', false) is null, 'declining an invite');
select tests.ok(tests.count('select * from public.my_challenge_invites()') = 0
                and tests.count('select * from public.my_challenges()') = 0, 'leaves abe out with nothing waiting');
select public.request_challenge(:'race_code');
reset role;

-- The creator inviting someone who already asked accepts them -------------------------

insert into public.friendships (requester_id, addressee_id, status) values (tests.id('xena'), tests.id('abe'), 'accepted');
select tests.as_user('xena');
select tests.ok(public.invite_to_challenge(:'race_id', tests.id('abe')) = 'active',
                'inviting a friend who asked to join lets them in');
select tests.ok((select pending_count = 1 and member_count = 3 from public.my_challenges()), 'zed is still waiting');
select tests.ok((select count(*) = 2 from public.challenge_friend_statuses(:'race_id')),
                'statuses cover the creator''s friends only (yuri and abe, not zed)');
reset role;

select tests.as_user('abe');
select tests.ok((select status = 'active' from public.my_challenges()), 'abe is in');
reset role;

-- Blocking ends the friendship for invites -------------------------------------------------

insert into public.blocks (blocker_id, blocked_id) values (tests.id('zed'), tests.id('yuri'));
select tests.as_user('yuri');
select tests.fails(format('select public.invite_to_challenge(%L, %L)', :'race_id', tests.id('zed')),
                   'not_friends', 'nobody can invite someone they''re blocked with');
reset role;
