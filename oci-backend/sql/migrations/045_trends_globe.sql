-- Trends' globe (app 1.0.12 on): one globe of every post the signed-in user
-- may see that has a spot, each as a pin with its small photo, and the
-- regions coloured by how many of those posts are there.
--
-- Which posts: the feed's rule (feed_visible_posts, 010): their own, public
-- accounts', private accounts' they follow; no blocks either way; uploaded
-- files only. The pins come most popular first, by Trends' own score
-- (post_trend_score: likes, twice the comments, the age), so where photos
-- crowd on the globe the app shows the most popular one.
--
-- Scored live, as Trends' last 14 days are: cheap for the thousands of posts
-- to come (156 today). Far past that, read the stored score (post_trend) and
-- only the area in view.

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
      left join post_stats ps on ps.id = p.id
     where auth.uid() is not null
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
                 'thumb', public.post_thumb(pinned.media))
               order by pinned.score desc, pinned.created_at desc, pinned.id)
        from pinned
    ), '[]'::jsonb) as points;
$function$;

revoke all on function public.trends_globe(integer) from public, anon;
grant execute on function public.trends_globe(integer) to authenticated;
