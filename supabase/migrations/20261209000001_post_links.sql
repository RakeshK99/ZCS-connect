-- ZCS Connect · links in posts (Dec 8 pilot feedback).
-- Mrs. Vargas shares the same link (her weekly newsletter / class blog) every
-- Friday and wants it one tap away, with the link behind words instead of a
-- long address. Posts and messages can now carry [words](https://…): the app
-- shows the words as a link, and push notifications show just the words.
-- Each staff member can keep a short list of saved links to insert in one tap.

create table if not exists public.saved_links (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id) on delete cascade,
  person_id uuid not null references public.people(id) on delete cascade,
  label text not null check (char_length(label) between 1 and 80),
  url text not null check (url ~* '^https?://[^\s]+$' and char_length(url) <= 2000),
  created_at timestamptz not null default now()
);
create unique index if not exists saved_links_label on public.saved_links (person_id, lower(label));
alter table public.saved_links enable row level security;
drop policy if exists saved_links_own on public.saved_links;
create policy saved_links_own on public.saved_links for select to authenticated using (person_id = (select private.me()));
revoke insert, update, delete on public.saved_links from authenticated, anon;

-- Save (or update, matched by name) one of my links. Staff only; 20 at most.
create or replace function public.save_link(p_label text, p_url text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_me public.people; v_id uuid; v_label text := btrim(p_label); v_url text := btrim(p_url);
begin
  select * into v_me from public.people where id = private.me();
  if v_me.id is null then raise exception 'not signed in' using errcode = '28000'; end if;
  if not private.has_role(array['teacher','aide','group_leader','principal','office','admin']::public.role_kind[]) then
    raise exception 'Only staff can save links' using errcode = '42501';
  end if;
  if v_label = '' or char_length(v_label) > 80 then raise exception 'Give the link a short name'; end if;
  if v_url !~* '^https?://[^\s]+$' then raise exception 'Enter a web address that starts with https://'; end if;
  select id into v_id from public.saved_links where person_id = v_me.id and lower(label) = lower(v_label);
  if v_id is not null then
    update public.saved_links set url = v_url, label = v_label where id = v_id;
  else
    if (select count(*) from public.saved_links where person_id = v_me.id) >= 20 then
      raise exception 'You can save up to 20 links. Remove one first.';
    end if;
    insert into public.saved_links (school_id, person_id, label, url) values (v_me.school_id, v_me.id, v_label, v_url) returning id into v_id;
  end if;
  perform private.audit('link.save', 'saved_link', v_id::text, jsonb_build_object('label', v_label));
  return v_id;
end $$;

create or replace function public.delete_saved_link(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if private.me() is null then raise exception 'not signed in' using errcode = '28000'; end if;
  delete from public.saved_links where id = p_id and person_id = private.me();
end $$;

revoke execute on function public.save_link(text, text), public.delete_saved_link(uuid) from public, anon;
grant execute on function public.save_link(text, text), public.delete_saved_link(uuid) to authenticated;
grant select on public.saved_links to authenticated;

-- What a reader sees: [words](https://…) becomes just the words (for notification previews).
create or replace function private.plain_text(p text) returns text
language sql immutable set search_path = '' as $$
  select regexp_replace(coalesce(p, ''), '\[([^]\n]{1,200})\]\((https?://[^\s()<>]+)\)', '\1', 'g')
$$;

-- worker: notification text shows link words, not markup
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
          v_body := case when v_preview = 'private' then 'New post from ' || v_post.author_label else left(regexp_replace(private.plain_text(v_post.body), '\s+', ' ', 'g'), 160) end;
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
          v_body := case when v_preview = 'private' then 'New message' else left(private.plain_text(v_msg.body), 160) end;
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
