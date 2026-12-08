-- ZCS Connect · links in posts: plain-text notifications, saved links. Rolled back.
begin;
create temp table _t (name text, ok boolean) on commit drop;
grant all on _t to authenticated;

create or replace function pg_temp.check(p_name text, p_ok boolean) returns void language plpgsql as $$
begin
  insert into _t values (p_name, coalesce(p_ok, false));
  if not coalesce(p_ok, false) then raise exception 'FAIL: %', p_name; end if;
end $$;

select pg_temp.check('a named link reads as its words',
  private.plain_text('Read [the newsletter](https://zcs.org/n) by Friday') = 'Read the newsletter by Friday');
select pg_temp.check('bare links and plain brackets are left alone',
  private.plain_text('See https://zcs.org and bring [crayons] (big box)') = 'See https://zcs.org and bring [crayons] (big box)');

-- a post with a named link: the notification text shows the words, not the markup
delete from pgmq.q_notify;
insert into public.posts (school_id, author_id, author_label, audience, audience_label, title, body, status, sent_at)
select s.id, p.id, 'Mrs. Smith', '[{"type":"school"}]', 'Everyone', 'Newsletter',
       'This week: [our class blog](https://example.org/blog)', 'sent', now()
from public.schools s join public.people p on p.school_id = s.id where p.email = 'rakesh+jen@syzygy.services' limit 1;
select pgmq.send('notify', jsonb_build_object('kind','post','post_id',(select id from public.posts where title = 'Newsletter'),
  'person_id', (select id from public.people where email = 'rakesh+sarah@syzygy.services'), 'context','parent','channel','push'));
select pg_temp.check('push text shows the link words',
  (select x->>'body' = 'This week: our class blog' from jsonb_array_elements(public.worker_claim(10)) x limit 1));

-- saved links: one per name (saving again updates it), 20 at most, bad addresses refused
create or replace function pg_temp.as_user(p_email text) returns void language plpgsql as $$
declare v_uid uuid;
begin
  reset role;
  select id into v_uid from auth.users where email = p_email;
  if v_uid is null then
    v_uid := gen_random_uuid();
    insert into auth.users (id, instance_id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values (v_uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', p_email, now(), '{"provider":"email"}', '{}', now(), now());
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated', 'email', p_email)::text, true);
  perform set_config('request.jwt.claim.sub', v_uid::text, true);
  set local role authenticated;
  perform public.link_account();
end $$;
select pg_temp.as_user('rakesh+jen@syzygy.services');
select public.save_link('Class blog', 'https://example.org/old');
select public.save_link('class blog', 'https://example.org/new');
select pg_temp.check('saving the same name again updates the address',
  (select count(*) = 1 and bool_and(url = 'https://example.org/new') from public.saved_links));
do $$ begin perform public.save_link('Bad', 'javascript:alert(1)'); raise exception 'saved a bad address';
exception when others then if sqlerrm = 'saved a bad address' then raise; end if; end $$;
select pg_temp.check('only web addresses can be saved', (select count(*) = 1 from public.saved_links));
select public.delete_saved_link((select id from public.saved_links limit 1));
select pg_temp.check('a saved link can be removed', (select count(*) = 0 from public.saved_links));

reset role;
select name || ': PASS' as result from _t;
rollback;
