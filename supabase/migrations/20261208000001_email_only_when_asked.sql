-- ZCS Connect · email only when the sender asks (Dec 8 pilot feedback).
-- In the first class post, families who hadn't installed the app yet were
-- emailed right away, and app users who hadn't opened a post got an email 15
-- minutes later. Teachers want the app to be the channel and email to be a
-- choice. So each post now carries email_families (off by default):
--   * off: notifications go to the app only. Families without the app are
--     skipped ("no app installed"), and there's no 15-minute email fallback.
--   * on ("Also email" in the composer): the old behaviour. No app means an
--     email now; app users who haven't opened it get an email after 15 minutes.
-- Emergencies still email everyone, and Remind still emails the families the
-- teacher picks, because both are explicit choices.

alter table public.posts add column if not exists email_families boolean not null default false;

-- create_post gains p_email_families (a new trailing argument, so the old signature is dropped)
drop function if exists public.create_post(text, text, jsonb, public.post_priority, boolean, timestamptz, jsonb);
create or replace function public.create_post(
  p_title text, p_body text, p_audience jsonb,
  p_priority public.post_priority default 'normal', p_require_ack boolean default false,
  p_scheduled_at timestamptz default null, p_attachments jsonb default '[]',
  p_email_families boolean default false
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_me public.people; v_id uuid; v_label text; v_author text; n int := 0; a jsonb;
begin
  select * into v_me from public.people where id = private.me();
  if v_me.id is null then raise exception 'not linked' using errcode = '42501'; end if;
  if not private.can_post_to(p_audience, p_priority) then
    raise exception 'You can''t post to that audience' using errcode = '42501';
  end if;
  if p_scheduled_at is not null and p_scheduled_at > now() + interval '60 days' then
    raise exception 'Posts can be scheduled up to 60 days ahead';
  end if;
  v_label := private.audience_label(p_audience);
  v_author := case when exists (select 1 from jsonb_array_elements(p_audience) i where i->>'type' in ('school','staff'))
                    and private.has_role(array['office','emergency_sender']::public.role_kind[])
                   then (select s.short_name || ' Office' from public.schools s where s.id = v_me.school_id)
                   else private.staff_name(v_me) end;
  insert into public.posts (school_id, author_id, author_label, audience, audience_label, priority, title, body, require_ack, scheduled_at, email_families)
  values (v_me.school_id, v_me.id, v_author, p_audience, v_label, p_priority, trim(p_title), coalesce(p_body, ''), p_require_ack, p_scheduled_at, coalesce(p_email_families, false))
  returning id into v_id;

  for a in select * from jsonb_array_elements(coalesce(p_attachments, '[]')) loop
    if (a->>'storage_path') not like v_me.school_id::text || '/' || v_me.id::text || '/%' then
      raise exception 'attachment path not owned by sender';
    end if;
    insert into public.post_attachments (post_id, storage_path, kind, file_name, size_bytes, sort_order)
    values (v_id, a->>'storage_path', a->>'kind', a->>'file_name', (a->>'size_bytes')::bigint, coalesce((a->>'sort_order')::int, 0));
  end loop;

  perform private.audit('post.create', 'post', v_id::text,
    jsonb_build_object('audience', p_audience, 'priority', p_priority, 'scheduled_at', p_scheduled_at, 'email_families', coalesce(p_email_families, false)));
  if p_scheduled_at is null or p_scheduled_at <= now() then
    n := private.dispatch_post(v_id);
  end if;
  return jsonb_build_object('id', v_id, 'recipients', n, 'scheduled', p_scheduled_at is not null and p_scheduled_at > now());
end $$;
revoke execute on function public.create_post(text, text, jsonb, public.post_priority, boolean, timestamptz, jsonb, boolean) from public, anon;
grant execute on function public.create_post(text, text, jsonb, public.post_priority, boolean, timestamptz, jsonb, boolean) to authenticated;

-- worker: a push to someone without the app becomes an email only when the post asks for it
create or replace function public.worker_claim(p_n int default 100) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m record; v_out jsonb := '[]'; j jsonb; p public.people; v_post public.posts; v_msg record;
  v_tokens text[]; v_prefs public.notification_prefs; v_preview text; v_category text; v_enabled boolean;
  v_action text; v_reason text; v_title text; v_body text; v_route text; v_ctx_label text; v_is_read boolean;
  v_reminder boolean; v_emailed text[] := '{}'; v_key text; v_students uuid[];
begin
  for m in select * from pgmq.read('notify', 120, p_n) loop
    j := m.message; v_action := null; v_reason := null; v_post := null; v_msg := null; p := null;
    v_reminder := coalesce((j->>'reminder')::boolean, false);
    select * into p from public.people where id = (j->>'person_id')::uuid and is_active;

    if p.id is null then
      v_action := 'skip'; v_reason := 'recipient no longer active';
    else
      select coalesce(array_agg(d.expo_token), '{}') into v_tokens from public.devices d where d.person_id = p.id;
      select * into v_prefs from public.notification_prefs n where n.person_id = p.id and n.context = (j->>'context')::public.app_context;
      select s.notification_preview into v_preview from public.schools s where s.id = p.school_id;
      v_ctx_label := case when j->>'context' = 'parent' then p.last_name || ' family' else coalesce(nullif(p.honorific,'') || ' ' || p.last_name, p.first_name) end;

      if j->>'kind' = 'post' then
        select * into v_post from public.posts where id = (j->>'post_id')::uuid;
        if v_post.id is null then
          v_action := 'skip'; v_reason := 'post no longer exists';
        else
          v_category := case v_post.priority when 'normal' then case when v_post.audience @> '[{"type":"school"}]' then 'important' else 'class_posts' end else 'important' end;
          v_enabled := v_post.priority = 'emergency' or coalesce(case v_category when 'important' then v_prefs.important else v_prefs.class_posts end, true);
          v_is_read := exists (select 1 from public.post_reads r where r.post_id = v_post.id and r.person_id = p.id);
          v_title := case when v_post.priority = 'emergency' then 'Emergency · ' else '' end || v_post.title;
          v_body := case when v_preview = 'private' then 'New post from ' || v_post.author_label else left(regexp_replace(v_post.body, '\s+', ' ', 'g'), 160) end;
          v_route := '/post/' || v_post.id;
          v_key := v_post.id::text || ':' || p.id::text;
          select r.student_ids into v_students from public.post_recipients r
            where r.post_id = v_post.id and r.person_id = p.id and r.context = (j->>'context')::public.app_context;

          if v_post.status = 'cancelled' then v_action := 'skip'; v_reason := 'post cancelled';
          elsif j->>'context' = 'parent' and not exists (
                  select 1 from public.guardianships g join public.students s on s.id = g.student_id and s.is_active
                  where g.person_id = p.id and g.student_id = any(coalesce(v_students, '{}')) and g.is_active and not g.no_contact) then
            v_action := 'skip'; v_reason := 'no longer a contact for this student';
          elsif j->>'channel' = 'push' then
            if not v_enabled then v_action := 'skip'; v_reason := 'turned off in preferences';
            elsif cardinality(v_tokens) > 0 then v_action := 'push';
            -- no device: email instead, unless an email is already queued or sent for this post
            elsif v_post.priority = 'emergency' then v_action := 'skip'; v_reason := 'no app installed (emergency email sent separately)';
            elsif not v_post.email_families then v_action := 'skip'; v_reason := 'no app installed (email not requested)';
            elsif v_key = any(v_emailed) or exists (select 1 from public.deliveries d where d.post_id = v_post.id and d.person_id = p.id
                                                     and d.channel = 'email' and d.status in ('queued','sent','delivered')) then
              v_action := 'skip'; v_reason := 'no app installed (email already sent)';
            else v_action := 'email'; v_reason := 'no app installed'; end if;
          else
            if v_is_read and not v_reminder then v_action := 'skip'; v_reason := 'already read';
            elsif not v_enabled and not v_reminder then v_action := 'skip'; v_reason := 'turned off in preferences';
            elsif v_key = any(v_emailed) then v_action := 'skip'; v_reason := 'email already sent';
            elsif not v_reminder and exists (select 1 from public.deliveries d where d.post_id = v_post.id and d.person_id = p.id
                                             and d.channel = 'email' and d.status in ('sent','delivered')) then
              v_action := 'skip'; v_reason := 'email already sent';
            else v_action := 'email'; end if;
          end if;
          if v_action = 'email' then v_emailed := array_append(v_emailed, v_key); end if;
        end if;
      elsif j->>'kind' = 'message' then
        select m2.id, m2.body, m2.thread_id, sp.first_name, sp.last_name, sp.honorific,
               (select s.first_name from public.threads t join public.students s on s.id = t.student_id where t.id = m2.thread_id) as child
          into v_msg from public.messages m2 join public.people sp on sp.id = m2.sender_id where m2.id = (j->>'message_id')::uuid;
        if v_msg.id is null then
          v_action := 'skip'; v_reason := 'message no longer exists';
        elsif not private.person_can_use_thread(p.id, v_msg.thread_id) then
          v_action := 'skip'; v_reason := 'no longer part of this conversation';
        else
          v_enabled := coalesce(v_prefs.messages, true);
          v_title := coalesce(nullif(v_msg.honorific, '') || ' ' || v_msg.last_name, trim(v_msg.first_name || ' ' || v_msg.last_name)) || ' · ' || v_msg.child;
          v_body := case when v_preview = 'private' then 'New message' else left(v_msg.body, 160) end;
          v_route := '/thread/' || v_msg.thread_id;
          if not v_enabled then v_action := 'skip'; v_reason := 'turned off in preferences';
          elsif cardinality(v_tokens) = 0 then v_action := 'email'; v_reason := 'no app installed';
          else v_action := 'push'; end if;
        end if;
      else
        v_action := 'skip'; v_reason := 'unknown job';
      end if;
    end if;

    v_out := v_out || jsonb_build_object('msg_id', m.msg_id, 'attempt', m.read_ct, 'job', j, 'action', v_action, 'reason', v_reason,
      'email', p.email, 'first_name', p.first_name, 'tokens', to_jsonb(coalesce(v_tokens, '{}')),
      'title', v_title, 'body', v_body, 'route', v_route, 'context', j->>'context', 'context_label', v_ctx_label,
      'priority', coalesce(v_post.priority::text, 'normal'), 'email_families', coalesce(v_post.email_families, false), 'author', v_post.author_label, 'full_body', v_post.body);
    v_tokens := null; v_students := null;
  end loop;
  return v_out;
end $$;

-- 15-minute email fallback: only for posts sent with "Also email"
create or replace function private.queue_email_fallbacks() returns int
language plpgsql security definer set search_path = '' as $$
declare r record; n int := 0;
begin
  for r in
    select pr.post_id, pr.person_id, pr.context, p.priority from public.post_recipients pr
    join public.posts p on p.id = pr.post_id
    where p.status = 'sent' and p.sent_at > now() - interval '24 hours' and p.email_families
      and exists (select 1 from public.deliveries d where d.post_id = pr.post_id and d.person_id = pr.person_id
                  and d.channel = 'push' and d.status in ('sent', 'delivered', 'failed') and d.created_at < now() - interval '15 minutes')
      and not exists (select 1 from public.post_reads x where x.post_id = pr.post_id and x.person_id = pr.person_id)
      and not exists (select 1 from public.deliveries d where d.post_id = pr.post_id and d.person_id = pr.person_id and d.channel = 'email')
    limit 2000
  loop
    -- placeholder row stops this job from re-queuing the same recipient next run
    insert into public.deliveries (post_id, person_id, channel, status, detail) values (r.post_id, r.person_id, 'email', 'queued', 'fallback');
    perform pgmq.send('notify', jsonb_build_object('kind','post','post_id',r.post_id,'person_id',r.person_id,'context',r.context,'channel','email','fallback',true),
                      case when r.priority = 'emergency' then 0 else private.in_quiet_hours(r.person_id, r.context) end);
    n := n + 1;
  end loop;
  if n > 0 then perform private.kick_worker(); end if;
  return n;
end $$;
