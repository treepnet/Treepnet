-- A wish of one's own ("Хочу посетить", made on Plus as a post is: photos, a
-- description, a place): a post marked is_wish. It is a post in everything
-- else — liked, commented on, wishlisted by others, shared, deleted — so
-- every rule and push for posts holds for it.
--
-- Where it shows: its author's wishlist on their globe (wishlist_globe, as a
-- wishlist pin beside the posts they have added), and the Home feed of its
-- author and their followers, which the app makes from what the phone syncs
-- (sync-config: the `wish_posts` table, an alias of posts that apps before
-- this one don't have, so they never see a wish).
--
-- Where it never shows, whatever app asks: the server feed and Trends (the
-- feed views below, behind feed_posts, feed_position and trends_globe), the
-- travel map's regions and pins (travel_maps), the counts on the profile
-- (profile_stats: posts_count, places_count — the "locations" beside a post)
-- and the travel tier (refresh_referral_tier). A wish is no place you have
-- been.
--
-- A post is a wish or not from the start: is_wish never changes (a trigger),
-- and a wish always has a place (a check). Every post so far is not one.
-- A single wish still opens by its id (post_by_id, via feed_post_rows, now
-- with is_wish), as any post you may see.

do $migration$
begin
  if md5(pg_get_functiondef('public.sync_scoping_on_post'::regproc)) <> '152aa0f55e79bb6c59cecd3fe88063c2'
     or md5(pg_get_functiondef('public.refresh_referral_tier'::regproc)) <> '5a3caacb1befcd8aaf5e6c4d1177f315'
     or md5(pg_get_functiondef('public.travel_maps'::regproc)) <> '62bab81ae59669e42bd022fddb454f45'
     or md5(pg_get_functiondef('public.wishlist_globe'::regproc)) <> '4801493c191eced0f8edaa64568b07a1'
     or md5(pg_get_functiondef('public.feed_post_rows'::regproc)) <> 'a43839f8e31374e2af559c32f75cdbbc'
     or md5(pg_get_viewdef('public.feed_visible_posts'::regclass, true)) <> 'd3bcd0ba6e7a87a2f5d4dd3a1aed2962'
     or md5(pg_get_viewdef('public.feed_other_posts'::regclass, true)) <> 'e9b66d01536f383e92036b0096401be4' then
    raise exception 'a function or view this file replaces changed since it was written: update the file';
  end if;
end
$migration$;

alter table public.posts add column is_wish boolean not null default false;

alter table public.posts add constraint posts_wish_has_place
  check (not is_wish or (location_lat is not null and location_lng is not null));

-- Made a wish or a post, it stays one.
create or replace function public.posts_wish_fixed()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.is_wish is distinct from old.is_wish then
    raise exception 'a post can''t become a wish, nor a wish a post'
      using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke all on function public.posts_wish_fixed() from public, anon, authenticated;

create trigger posts_wish_fixed before update of is_wish on public.posts
  for each row execute function public.posts_wish_fixed();

-- The profile's counts: a wish is not among their posts or places.
CREATE OR REPLACE FUNCTION public.sync_scoping_on_post()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'INSERT' then
    insert into post_stats (id, user_id) values (new.id, new.user_id)
    on conflict (id) do nothing;
    -- A wish is no post of theirs and no place they have been.
    if not new.is_wish then
      update profile_stats
         set posts_count = posts_count + 1,
             places_count = places_count
               + case when new.location_lat is not null then 1 else 0 end
       where id = new.user_id;
    end if;
  elsif tg_op = 'DELETE' then
    if not old.is_wish then
      update profile_stats
         set posts_count = greatest(posts_count - 1, 0),
             places_count = greatest(places_count
               - case when old.location_lat is not null then 1 else 0 end, 0)
       where id = old.user_id;
    end if;
  else
    if not new.is_wish
       and (new.location_lat is null) is distinct from (old.location_lat is null) then
      update profile_stats
         set places_count = greatest(places_count
               + case when new.location_lat is not null then 1 else -1 end, 0)
       where id = new.user_id;
    end if;
    if new.media is distinct from old.media then
      update notifications set post_thumb = post_thumb(new.media)
       where post_id = new.id;
    end if;
  end if;
  return null;
end;
$function$;

-- The travel tier: from the places they have been, not their wishes.
CREATE OR REPLACE FUNCTION public.refresh_referral_tier(p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tier      int := 0;
  v_locations int;
  v_regions   int;
  v_ratio     numeric;
  v_end       timestamptz := null;
  r           record;
begin
  -- Colour: how widely they explore.
  select count(*) filter (where location_lat is not null),
         count(distinct location_region)
           filter (where location_region is not null and location_region <> '')
    into v_locations, v_regions
    from public.posts
   where user_id = p_user
     and not is_wish;

  if v_locations > 0 and v_regions > 0 then
    v_ratio := case
                 when v_regions >= 2 then v_locations::numeric / v_regions
                 else v_locations::numeric / 2
               end;
    v_tier := case
                when v_ratio < 10 then 1
                when v_ratio < 20 then 2
                when v_ratio < 30 then 3
                when v_ratio < 40 then 4
                else 5
              end;
  end if;

  -- Duration: every 5th invite tops the subscription up by a month, extending
  -- the balance rather than restarting it.
  for r in
    select created_at,
           row_number() over (order by created_at) as rn
      from public.referrals
     where referrer_id = p_user
     order by created_at
  loop
    if r.rn % 5 = 0 then
      v_end := greatest(coalesce(v_end, r.created_at), r.created_at)
                 + interval '1 month';
    end if;
  end loop;

  -- Nothing on the map means nothing to show, however much premium is banked.
  if v_locations = 0 then
    v_tier := 0;
  end if;

  update public.profiles
     set referral_tier            = v_tier,
         referral_tier_expires_at = v_end
   where id = p_user;
end;
$function$;

-- The server feed and Trends: posts, not wishes (010's views, with that).
create or replace view public.feed_visible_posts as
  select p.id, p.user_id, p.created_at
    from public.posts p
    join public.profiles a on a.id = p.user_id
   where coalesce(p.media, '') not like '%file://%'
     and not p.is_wish
     and not exists (select 1 from public.blocked_users b
                      where (b.blocker_id = auth.uid() and b.blocked_id = p.user_id)
                         or (b.blocker_id = p.user_id and b.blocked_id = auth.uid()))
     and (p.user_id = auth.uid()
          or not coalesce(a.is_private, false)
          or exists (select 1 from public.subscriptions s
                      where s.subscriber_id = auth.uid()
                        and s.subscribed_to_id = p.user_id
                        and s.status = 'accepted'));

create or replace view public.feed_other_posts as
  select p.id, p.user_id, p.created_at
    from public.posts p
    join public.profiles a on a.id = p.user_id
   where coalesce(p.media, '') not like '%file://%'
     and not p.is_wish
     and not exists (select 1 from public.blocked_users b
                      where (b.blocker_id = auth.uid() and b.blocked_id = p.user_id)
                         or (b.blocker_id = p.user_id and b.blocked_id = auth.uid()))
     and p.user_id is distinct from auth.uid()
     and not coalesce(a.is_private, false)
     and not exists (select 1 from public.subscriptions s
                      where s.subscriber_id = auth.uid()
                        and s.subscribed_to_id = p.user_id);

revoke all on table public.feed_visible_posts, public.feed_other_posts
  from public, anon, authenticated;

-- Their travel map (the profile's and the Home feed's globe): the places
-- they have been, no wish among its regions or pins.
CREATE OR REPLACE FUNCTION public.travel_maps(p_ids text[])
 RETURNS TABLE(user_id uuid, regions jsonb, points jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with me as (
    select auth.uid() as id
  ),
  wanted as (
    select distinct x::uuid as id
      from unnest(p_ids[1:50]) x
     where x ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  ),
  visible as (
    select p.id
      from profiles p
      join wanted w on w.id = p.id
      cross join me
     where me.id is not null
       and (
         p.id = me.id
         or (
           not exists (
             select 1 from blocked_users b
              where (b.blocker_id = me.id and b.blocked_id = p.id)
                 or (b.blocker_id = p.id and b.blocked_id = me.id))
           and (
             not coalesce(p.is_private, false)
             or exists (
               select 1 from subscriptions s
                where s.subscriber_id = me.id
                  and s.subscribed_to_id = p.id
                  and coalesce(s.status, 'accepted') = 'accepted')
           )
         )
       )
  )
  select
    v.id,
    coalesce((
      select jsonb_object_agg(r.region, r.c)
        from (
          select region, sum(c)::int as c
            from (
              select location_region as region, count(*) as c
                from posts
               where posts.user_id = v.id
                 and not posts.is_wish
                 and location_region is not null and location_region <> ''
               group by location_region
              union all
              select region_iso, 1
                from visited_regions
               where visited_regions.user_id = v.id
              union all
              select ls.region_iso, count(*)
                from location_stories ls
                join stories s on s.id = ls.story_id and s.user_id = ls.user_id
               where ls.user_id = v.id
                 and ls.lat is not null and ls.lng is not null
                 and ls.region_iso is not null and ls.region_iso <> ''
               group by ls.region_iso
            ) parts
           group by region
        ) r
    ), '{}'::jsonb) as regions,
    coalesce((
      select jsonb_agg(
               jsonb_build_object(
                 'post_id', pt.post_id,
                 'lat', pt.lat,
                 'lng', pt.lng,
                 'name', pt.name,
                 'thumb', pt.thumb,
                 'photos', pt.photos)
               order by pt.part, pt.at desc)
        from (
          (select 0 as part, posts.created_at as at,
                  posts.id::text as post_id, location_lat as lat,
                  location_lng as lng, location_name as name,
                  case
                    when coalesce(posts.media, '') like '%file://%'
                         and posts.user_id is distinct from (select id from me)
                      then null
                    else public.post_thumb(posts.media)
                  end as thumb,
                  public.post_photo_count(posts.media) as photos
             from posts
            where posts.user_id = v.id
                 and not posts.is_wish
              and location_lat is not null and location_lng is not null
            order by created_at desc
            limit 1000)
          union all
          (select 1, ls.created_at, null, ls.lat, ls.lng, s.location_name,
                  null::text, null::integer
             from location_stories ls
             join stories s on s.id = ls.story_id and s.user_id = ls.user_id
            where ls.user_id = v.id
              and ls.lat is not null and ls.lng is not null
            order by ls.created_at desc
            limit 1000)
        ) pt
    ), '[]'::jsonb) as points
  from visible v;
$function$;

-- A post from a server list or opened by its id says whether it is a wish.
alter type public.feed_post add attribute is_wish boolean;

CREATE OR REPLACE FUNCTION public.feed_post_rows(p_ids uuid[])
 RETURNS SETOF feed_post
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
                  where w.post_id = p.id and w.user_id = auth.uid()),
         p.is_wish
    from unnest(p_ids) with ordinality as wanted(id, n)
    join posts p on p.id = wanted.id
    join profiles a on a.id = p.user_id
    left join post_stats ps on ps.id = p.id
    left join profile_stats st on st.id = p.user_id
   order by wanted.n
$function$;

-- [p_user]'s wishlist on their globe, as the caller may see it: the posts
-- they have added (048), and now their own wishes too — each a pin (its
-- spot, name, region, small photo and how many photos), newest first, and
-- the regions they are in, counted. Their wishes show to whoever may see
-- them (their posts' rule).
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
  added as (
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
  ),
  own as (
    select p.id, p.user_id, p.location_lat as lat, p.location_lng as lng,
           p.location_name as name, p.location_region as region, p.media,
           p.created_at as at
      from posts p
      cross join me
     where me.id is not null
       and p.user_id = p_user
       and p.is_wish
       and public.can_view_author(p_user)
       and p.location_lat is not null and p.location_lng is not null
     order by p.created_at desc, p.id
     limit 1000
  ),
  shown as (
    select * from (select * from added union all select * from own) u
     order by u.at desc, u.id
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
