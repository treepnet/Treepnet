-- In-app notification rows for the three kinds that so far only pushed (#100):
-- 'reply' (a reply to your comment), 'comment_like' (a like on your comment)
-- and 'follow_accepted' (your request to a private account was accepted).
-- Migration 022 sends their pushes; the notifications list showed nothing.
-- Every phone now runs 1.0.10 (minBuild 10), which knows these kinds (1.0.8
-- read an unknown kind as a like).
--
-- The rows follow the push rules of 022: never to yourself, and a reply
-- already reaches the post owner as their 'comment' row, so the 'reply' row
-- goes only to a parent comment's author who isn't the post owner.
-- A row goes when what made it goes (comment deleted, like taken back,
-- follow removed), as for the other kinds. Pushes are untouched: they come
-- from their own triggers (022), not from these rows. No backfill: only new
-- replies, comment likes and accepted requests get rows.
--
-- Each function is replaced whole, from its live definition as of
-- 2026-11-30; it stops if a function changed since then.

do $migration$
begin
  if md5(pg_get_functiondef('public.sync_scoping_on_comment'::regproc)) <> '141c590dd2e4141412004749bbd03b94'
     or md5(pg_get_functiondef('public.sync_scoping_on_like'::regproc)) <> '2d120a8789e22d6bff198014399aec26'
     or md5(pg_get_functiondef('public.sync_scoping_on_subscription'::regproc)) <> 'f6b078906988b6232e8586e566a79265' then
    raise exception 'a sync_scoping_on_* function changed since this file was written: update the file';
  end if;
end
$migration$;

alter table public.notifications drop constraint notifications_type_check;
alter table public.notifications add constraint notifications_type_check
  check (type = any (array['like', 'comment', 'follow', 'follow_request',
                           'reply', 'comment_like', 'follow_accepted']));

-- One source row can stand behind two notifications: a reply is also the post
-- owner's 'comment', and an accepted request is also the owner's 'follow'.
-- source_id is unique, so the second one is keyed by an id derived from the
-- source row's.
create or replace function public.notification_source(p_kind text, p_id uuid)
returns uuid
language sql
immutable
parallel safe
set search_path = public
as $$
  select md5(p_kind || ':' || p_id::text)::uuid
$$;
revoke all on function public.notification_source(text, uuid) from public, anon, authenticated;

create or replace function public.sync_scoping_on_comment()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_post posts%rowtype;
  v_has_post boolean;
  v_parent uuid;
begin
  if tg_op = 'INSERT' then
    update post_stats set comments_count = comments_count + 1
     where id = new.post_id;
    select * into v_post from posts where id = new.post_id;
    -- Kept: FOUND changes with every INSERT and PERFORM below.
    v_has_post := found;
    if v_has_post and new.user_id <> v_post.user_id then
      insert into notifications
        (recipient_id, actor_id, type, source_id, post_id, content, post_thumb,
         actor_username, actor_full_name, actor_avatar_url, created_at)
      values
        (v_post.user_id, new.user_id, 'comment', new.id, new.post_id,
         left(new.content, 300), post_thumb(v_post.media),
         new.author_username, new.author_full_name, new.author_avatar_url,
         new.created_at)
      on conflict (source_id) do nothing;
      perform notifications_prune(v_post.user_id);
    end if;
    -- A reply: its parent comment's author, unless that is the replier or
    -- the post owner (who has the 'comment' row above).
    if v_has_post and new.replied_to_comment_id is not null then
      select user_id into v_parent from comments
       where id = new.replied_to_comment_id;
      if v_parent is not null and v_parent <> new.user_id
         and v_parent <> v_post.user_id then
        insert into notifications
          (recipient_id, actor_id, type, source_id, post_id, content, post_thumb,
           actor_username, actor_full_name, actor_avatar_url, created_at)
        values
          (v_parent, new.user_id, 'reply',
           notification_source('reply', new.id), new.post_id,
           left(new.content, 300), post_thumb(v_post.media),
           new.author_username, new.author_full_name, new.author_avatar_url,
           new.created_at)
        on conflict (source_id) do nothing;
        perform notifications_prune(v_parent);
      end if;
    end if;
  else
    update post_stats set comments_count = greatest(comments_count - 1, 0)
     where id = old.post_id;
    delete from notifications
     where source_id in (old.id, notification_source('reply', old.id));
  end if;
  return null;
end;
$function$;

create or replace function public.sync_scoping_on_like()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_post posts%rowtype;
  v_like likes%rowtype;
  v_delta integer;
  v_comment comments%rowtype;
begin
  if tg_op = 'INSERT' then
    v_like := new;
    v_delta := 1;
  else
    v_like := old;
    v_delta := -1;
  end if;

  if v_like.post_id is not null then
    update post_stats set likes_count = greatest(likes_count + v_delta, 0)
     where id = v_like.post_id;
    if tg_op = 'INSERT' then
      select * into v_post from posts where id = v_like.post_id;
      if found and v_like.user_id <> v_post.user_id then
        insert into notifications
          (recipient_id, actor_id, type, source_id, post_id, post_thumb,
           actor_username, actor_full_name, actor_avatar_url, created_at)
        select v_post.user_id, v_like.user_id, 'like', v_like.id, v_like.post_id,
               post_thumb(v_post.media), a.username, a.full_name, a.avatar_url,
               v_like.created_at
          from profiles a where a.id = v_like.user_id
        on conflict (source_id) do nothing;
        perform notifications_prune(v_post.user_id);
      end if;
    else
      delete from notifications where source_id = v_like.id;
    end if;
  elsif v_like.comment_id is not null then
    update comments c
       set likes_count = greatest(c.likes_count + v_delta, 0),
           liked_by_author = case
             when v_like.user_id = c.post_owner_id then tg_op = 'INSERT'
             else c.liked_by_author
           end
     where c.id = v_like.comment_id;
    -- A like on a comment: the comment's author, unless it is their own.
    if tg_op = 'INSERT' then
      select * into v_comment from comments where id = v_like.comment_id;
      if found and v_like.user_id <> v_comment.user_id then
        select * into v_post from posts where id = v_comment.post_id;
        insert into notifications
          (recipient_id, actor_id, type, source_id, post_id, content, post_thumb,
           actor_username, actor_full_name, actor_avatar_url, created_at)
        select v_comment.user_id, v_like.user_id, 'comment_like', v_like.id,
               v_comment.post_id, left(v_comment.content, 300),
               post_thumb(v_post.media), a.username, a.full_name, a.avatar_url,
               v_like.created_at
          from profiles a where a.id = v_like.user_id
        on conflict (source_id) do nothing;
        perform notifications_prune(v_comment.user_id);
      end if;
    else
      delete from notifications where source_id = v_like.id;
    end if;
  end if;
  return null;
end;
$function$;

create or replace function public.sync_scoping_on_subscription()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  was_accepted boolean := tg_op <> 'INSERT' and old.status = 'accepted';
  is_accepted boolean := tg_op <> 'DELETE' and new.status = 'accepted';
  v_sub subscriptions%rowtype;
  v_delta integer;
begin
  if tg_op = 'DELETE' then v_sub := old; else v_sub := new; end if;

  v_delta := (case when is_accepted then 1 else 0 end)
           - (case when was_accepted then 1 else 0 end);
  if v_delta <> 0 then
    update profile_stats set followers_count = greatest(followers_count + v_delta, 0)
     where id = v_sub.subscribed_to_id;
    update profile_stats set following_count = greatest(following_count + v_delta, 0)
     where id = v_sub.subscriber_id;
  end if;

  if tg_op = 'DELETE' then
    delete from notifications
     where source_id in (old.id, notification_source('follow_accepted', old.id));
  elsif tg_op = 'INSERT' then
    if new.subscriber_id <> new.subscribed_to_id then
      insert into notifications
        (recipient_id, actor_id, type, source_id, actor_username,
         actor_full_name, actor_avatar_url, created_at)
      select new.subscribed_to_id, new.subscriber_id,
             case when new.status = 'pending' then 'follow_request' else 'follow' end,
             new.id, a.username, a.full_name, a.avatar_url, new.created_at
        from profiles a where a.id = new.subscriber_id
      on conflict (source_id) do nothing;
      perform notifications_prune(new.subscribed_to_id);
    end if;
  elsif new.status is distinct from old.status then
    update notifications
       set type = case when new.status = 'pending' then 'follow_request'
                       else 'follow' end
     where source_id = new.id;
    -- A request accepted: the one who asked, from the account they asked.
    if old.status = 'pending' and new.status = 'accepted'
       and new.subscriber_id <> new.subscribed_to_id then
      insert into notifications
        (recipient_id, actor_id, type, source_id, actor_username,
         actor_full_name, actor_avatar_url, created_at)
      select new.subscriber_id, new.subscribed_to_id, 'follow_accepted',
             notification_source('follow_accepted', new.id),
             a.username, a.full_name, a.avatar_url, now()
        from profiles a where a.id = new.subscribed_to_id
      on conflict (source_id) do nothing;
      perform notifications_prune(new.subscriber_id);
    end if;
  end if;
  return null;
end;
$function$;
