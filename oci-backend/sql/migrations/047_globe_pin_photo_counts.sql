-- How many photos each post on a globe has, with its pin: a post of
-- several shows the grids' layers mark on its small photo (the new feed's
-- other posts — travel_maps — and Trends' — trends_globe). The phone's own
-- reads count them itself.
--
-- post_photo_count: a post's media (a JSON array, kept as text) counted;
-- 0 for none or for media that isn't one, never an error (that would lose
-- every pin).
--
-- travel_maps (042) and trends_globe (046) otherwise as they were: the same
-- arguments and columns, one more key in each post pin ("photos"; a story
-- pin's is null). Older apps ignore it.

create or replace function public.post_photo_count(p_media text)
returns integer
language plpgsql
immutable
set search_path to 'public'
as $function$
begin
  if p_media is null or not pg_input_is_valid(p_media, 'jsonb') then
    return 0;
  end if;
  if jsonb_typeof(p_media::jsonb) <> 'array' then
    return 0;
  end if;
  return jsonb_array_length(p_media::jsonb);
end;
$function$;

create or replace function public.travel_maps(p_ids text[])
returns table (user_id uuid, regions jsonb, points jsonb)
language sql
stable
security definer
set search_path to 'public'
as $function$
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

revoke all on function public.travel_maps(text[]) from public, anon;
grant execute on function public.travel_maps(text[]) to authenticated;

create or replace function public.trends_globe(p_limit integer default 1000)
returns table (regions jsonb, points jsonb)
language sql
stable
security definer
set search_path to 'public'
as $function$
  with seen as (
    select p.id, p.user_id, p.created_at,
           p.location_lat as lat, p.location_lng as lng,
           p.location_name as name, p.location_region as region, p.media,
           post_trend_score(ps.likes_count, ps.comments_count, p.created_at)
             as score
      from feed_visible_posts v
      join posts p on p.id = v.id
      join profiles a on a.id = p.user_id
      left join post_stats ps on ps.id = p.id
     where auth.uid() is not null
       and not coalesce(a.is_private, false)
  ),
  pinned as (
    select *
      from seen
     where lat is not null and lng is not null
     order by score desc, created_at desc, id
     limit least(greatest(coalesce(p_limit, 1000), 1), 2000)
  )
  select
    coalesce((
      select jsonb_object_agg(r.region, r.c)
        from (
          select region, count(*)::int as c
            from seen
           where region is not null and region <> ''
           group by region
        ) r
    ), '{}'::jsonb) as regions,
    coalesce((
      select jsonb_agg(
               jsonb_build_object(
                 'post_id', pinned.id,
                 'user_id', pinned.user_id,
                 'lat', pinned.lat,
                 'lng', pinned.lng,
                 'name', pinned.name,
                 'thumb', public.post_thumb(pinned.media),
                 'photos', public.post_photo_count(pinned.media))
               order by pinned.score desc, pinned.created_at desc, pinned.id)
        from pinned
    ), '[]'::jsonb) as points;
$function$;

revoke all on function public.trends_globe(integer) from public, anon;
grant execute on function public.trends_globe(integer) to authenticated;
