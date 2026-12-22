-- Wishlist ("Хочу посетить"): a button under someone else's post that puts
-- the post's place on your own globe.
--
-- What is kept is a reference only (who, which post): the place, its name
-- and its photo are the post's own, read when shown, so a post edited moves
-- its wishlist pins and a post deleted takes them with it (cascade).
--
-- * wishlists: one row per person and post, made and removed by the phone
--   (PowerSync uploads it through PostgREST, as a like). Only someone else's
--   post that has a place and that you may see. Each person reads only their
--   own rows; the rest comes from the functions below.
-- * post_stats.wishlists_count: how many have it, beside likes_count, kept
--   by a trigger (and in feed_post, with wishlisted_by_me, for posts that
--   come from a server list).
-- * a push to the post's author, once per person and post
--   (wishlist_pushes): taking it off and adding it again sends nothing.
--   Push only, like 022's kinds: the notifications list in the app is left
--   alone (older builds show a kind they don't know as a like).
-- * post_wishlisters: who has it, as post_likers.
-- * wishlist_globe: a person's wishlist for their globe, as the viewer may
--   see it — a pin per post, regions counted (the app rings the regions the
--   person has no posts in). Shown only when the viewer may see that
--   person's profile, and per post only while both the person and the
--   viewer may still see it: a private account's post never shows to anyone
--   who doesn't follow it, through someone else's wishlist.
--
-- Older apps know nothing of it: no button, and the new feed_post fields
-- and post_stats column are ignored.

-- Whether [p_viewer] may see [p_author]'s posts: can_view_author for anyone,
-- not only the caller. Used inside the functions below only (it would tell
-- anyone who follows a private account), so nobody may call it.
create or replace function public.user_can_view_author(p_viewer uuid, p_author uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $function$
  select p_viewer is not null and p_author is not null
     and (p_author = p_viewer
          or (not public.blocked_between(p_viewer, p_author)
              and (not coalesce((select p.is_private from public.profiles p
                                  where p.id = p_author), false)
                   or exists (select 1 from public.subscriptions s
                               where s.subscriber_id = p_viewer
                                 and s.subscribed_to_id = p_author
                                 and s.status = 'accepted'))))
$function$;

revoke all on function public.user_can_view_author(uuid, uuid) from public, anon, authenticated;

create table public.wishlists (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null
             references public.profiles (id) on update cascade on delete cascade,
  post_id    uuid not null
             references public.posts (id) on update cascade on delete cascade,
  created_at timestamptz not null default now(),
  unique (user_id, post_id)
);

create index wishlists_post_idx on public.wishlists (post_id, created_at desc);

alter table public.wishlists enable row level security;

-- Someone else's post, with a place, that you may see.
create policy wishlists_insert on public.wishlists
  for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.posts p
       where p.id = post_id
         and p.user_id <> auth.uid()
         and p.location_lat is not null
         and p.location_lng is not null
         and public.can_view_author(p.user_id)));

create policy wishlists_select on public.wishlists
  for select to authenticated
  using (user_id = auth.uid());

-- The phone's upload is an upsert: a retried one lands here, changing
-- nothing (wishlists_keep below).
create policy wishlists_update on public.wishlists
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create policy wishlists_delete on public.wishlists
  for delete to authenticated
  using (user_id = auth.uid());

grant select, insert, update, delete on table public.wishlists to authenticated;
grant select on table public.wishlists to powersync;

-- An update never moves a row to another person or post (the count and the
-- push follow inserts and deletes only).
create or replace function public.wishlists_keep()
returns trigger
language plpgsql
set search_path to 'public'
as $function$
begin
  new.user_id := old.user_id;
  new.post_id := old.post_id;
  return new;
end;
$function$;

create trigger wishlists_keep before update on public.wishlists
  for each row execute function public.wishlists_keep();

create trigger server_created_at before insert or update on public.wishlists
  for each row execute function public.server_created_at();

-- The same post again (another id, from a second phone or a retry): dropped
-- quietly, as a repeated like, instead of failing the upload.
create or replace function public.ignore_repeat_insert()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
  repeated boolean;
begin
  if me is null then
    return new;
  end if;
  case tg_table_name
    when 'subscriptions' then
      repeated := new.subscriber_id = me and exists (
        select 1 from subscriptions s
         where s.subscriber_id = new.subscriber_id
           and s.subscribed_to_id = new.subscribed_to_id);
    when 'likes' then
      repeated := new.user_id = me and exists (
        select 1 from likes l
         where l.user_id = new.user_id
           and ((new.post_id is not null and l.post_id = new.post_id)
             or (new.comment_id is not null and l.comment_id = new.comment_id)));
    when 'saved_posts' then
      repeated := new.user_id = me and exists (
        select 1 from saved_posts s
         where s.user_id = new.user_id and s.post_id = new.post_id);
    when 'saved_profiles' then
      repeated := new.saver_id = me and exists (
        select 1 from saved_profiles s
         where s.saver_id = new.saver_id and s.profile_id = new.profile_id);
    when 'archived_posts' then
      repeated := new.user_id = me and exists (
        select 1 from archived_posts a
         where a.user_id = new.user_id and a.post_id = new.post_id);
    when 'blocked_users' then
      repeated := new.blocker_id = me and exists (
        select 1 from blocked_users b
         where b.blocker_id = new.blocker_id and b.blocked_id = new.blocked_id);
    when 'visited_regions' then
      repeated := new.user_id = me and exists (
        select 1 from visited_regions v
         where v.user_id = new.user_id and v.region_iso = new.region_iso);
    when 'location_stories' then
      -- Same as its unique key, which treats an absent lat/lng as equal.
      repeated := new.user_id = me and exists (
        select 1 from location_stories l
         where l.user_id = new.user_id
           and l.story_id = new.story_id
           and l.region_iso = new.region_iso
           and l.lat is not distinct from new.lat
           and l.lng is not distinct from new.lng);
    when 'story_highlight_items' then
      -- The item's owner is the highlight's (story_highlight_items_owner
      -- fills user_id in after this trigger).
      repeated := exists (
          select 1 from story_highlights h
           where h.id = new.highlight_id and h.user_id = me)
        and exists (
          select 1 from story_highlight_items i
           where i.highlight_id = new.highlight_id
             and i.story_id = new.story_id);
    when 'wishlists' then
      repeated := new.user_id = me and exists (
        select 1 from wishlists w
         where w.user_id = new.user_id and w.post_id = new.post_id);
    else
      return new;
  end case;
  if coalesce(repeated, false) then
    return null;
  end if;
  return new;
end;
$function$;

create trigger wishlists_ignore_repeat before insert on public.wishlists
  for each row execute function public.ignore_repeat_insert();

-- How many have the post on their wishlist.
alter table public.post_stats
  add column wishlists_count integer not null default 0;

create or replace function public.wishlists_count()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if tg_op = 'INSERT' then
    update post_stats set wishlists_count = wishlists_count + 1
     where id = new.post_id;
  else
    update post_stats set wishlists_count = greatest(wishlists_count - 1, 0)
     where id = old.post_id;
  end if;
  return null;
end;
$function$;

create trigger wishlists_count after insert or delete on public.wishlists
  for each row execute function public.wishlists_count();

-- Who was told about whose wishlist (once per person and post). The server's
-- own: nobody reads or writes it through the API.
create table public.wishlist_pushes (
  user_id    uuid not null
             references public.profiles (id) on update cascade on delete cascade,
  post_id    uuid not null
             references public.posts (id) on update cascade on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, post_id)
);

alter table public.wishlist_pushes enable row level security;
revoke all on table public.wishlist_pushes from public, anon, authenticated;

-- The push: "<name> added your post to their wishlist" (the push worker
-- puts it in Russian for a Russian phone).
create or replace function public.trg_push_on_wishlist()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_owner uuid;
begin
  select user_id into v_owner from posts where id = new.post_id;
  if v_owner is null or v_owner = new.user_id then
    return null;
  end if;
  insert into wishlist_pushes (user_id, post_id)
  values (new.user_id, new.post_id)
  on conflict do nothing;
  if not found then
    return null;
  end if;
  perform enqueue_push(
    v_owner, new.user_id, 'wishlist',
    push_actor_name(new.user_id), 'added your post to their wishlist',
    jsonb_build_object('type', 'wishlist', 'actor_id', new.user_id,
                       'post_id', new.post_id));
  return null;
end;
$function$;

create trigger push_on_wishlist after insert on public.wishlists
  for each row execute function public.trg_push_on_wishlist();

-- Posts from a server list (the feed, a post page, saved posts): their
-- wishlist count and whether you have it, beside the likes.
alter type public.feed_post
  add attribute wishlists_count integer,
  add attribute wishlisted_by_me boolean;

create or replace function public.feed_post_rows(p_ids uuid[])
 returns setof feed_post
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select p.id, p.user_id, p.caption, p.media, p.created_at, p.updated_at,
         p.location, p.location_country, p.location_region, p.location_name,
         p.location_lat, p.location_lng,
         a.username, a.full_name, a.avatar_url, a.referral_tier,
         a.referral_tier_expires_at,
         coalesce(ps.likes_count, 0), coalesce(ps.comments_count, 0),
         exists (select 1 from likes l
                  where l.post_id = p.id and l.user_id = auth.uid()),
         coalesce(st.places_count, 0),
         coalesce(ps.wishlists_count, 0),
         exists (select 1 from wishlists w
                  where w.post_id = p.id and w.user_id = auth.uid())
    from unnest(p_ids) with ordinality as wanted(id, n)
    join posts p on p.id = wanted.id
    join profiles a on a.id = p.user_id
    left join post_stats ps on ps.id = p.id
    left join profile_stats st on st.id = p.user_id
   order by wanted.n
$function$;

-- Who has the post on their wishlist, newest first (as post_likers).
create or replace function public.post_wishlisters(
  p_post uuid, p_limit integer default 30, p_offset integer default 0)
returns table (id uuid, username text, full_name text, avatar_url text)
language sql
stable
security definer
set search_path to 'public'
as $function$
  select a.id, a.username, a.full_name, a.avatar_url
    from wishlists w
    join posts p on p.id = w.post_id
    join profiles a on a.id = w.user_id
   where w.post_id = p_post
     and can_view_author(p.user_id)
     and not blocked_between(auth.uid(), a.id)
   order by w.created_at desc, a.id
   limit least(greatest(coalesce(p_limit, 30), 1), 100)
  offset greatest(coalesce(p_offset, 0), 0)
$function$;

revoke all on function public.post_wishlisters(uuid, integer, integer) from public, anon;
grant execute on function public.post_wishlisters(uuid, integer, integer) to authenticated;

-- [p_user]'s wishlist on their globe, as the caller may see it: each post a
-- pin (its spot, name, region, small photo and how many photos), newest
-- first, and the regions they are in, counted.
create or replace function public.wishlist_globe(p_user uuid)
returns table (regions jsonb, points jsonb)
language sql
stable
security definer
set search_path to 'public'
as $function$
  with me as (
    select auth.uid() as id
  ),
  shown as (
    select p.id, p.user_id, p.location_lat as lat, p.location_lng as lng,
           p.location_name as name, p.location_region as region, p.media,
           w.created_at as at
      from wishlists w
      join posts p on p.id = w.post_id
      cross join me
     where me.id is not null
       and w.user_id = p_user
       and public.can_view_author(p_user)
       and p.location_lat is not null and p.location_lng is not null
       and public.user_can_view_author(p_user, p.user_id)
       and public.can_view_author(p.user_id)
     order by w.created_at desc, p.id
     limit 1000
  )
  select
    coalesce((
      select jsonb_object_agg(r.region, r.c)
        from (select region, count(*)::int as c
                from shown
               where region is not null and region <> ''
               group by region) r
    ), '{}'::jsonb) as regions,
    coalesce((
      select jsonb_agg(
               jsonb_build_object(
                 'post_id', s.id,
                 'user_id', s.user_id,
                 'lat', s.lat,
                 'lng', s.lng,
                 'name', s.name,
                 'region', s.region,
                 -- An upload not finished: its files are on its author's
                 -- phone only (as travel_maps).
                 'thumb', case
                            when coalesce(s.media, '') like '%file://%'
                                 and s.user_id is distinct from (select id from me)
                              then null
                            else public.post_thumb(s.media)
                          end,
                 'photos', public.post_photo_count(s.media))
               order by s.at desc, s.id)
        from shown s
    ), '[]'::jsonb) as points;
$function$;

revoke all on function public.wishlist_globe(uuid) from public, anon;
grant execute on function public.wishlist_globe(uuid) to authenticated;
