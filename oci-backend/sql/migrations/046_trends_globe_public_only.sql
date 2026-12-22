-- Trends' globe shows public accounts' posts only. A private account's
-- posts stay off it for everyone: its followers (they still have them in
-- their feed and on the profile) and the account itself, so its owner never
-- takes a post on Trends for one everyone can see. The regions' colours
-- count public accounts' posts only, too.
--
-- trends_globe (045) otherwise as it was: the same argument and columns,
-- the feed's rule besides (no blocks either way, uploaded files only), the
-- most popular first.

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
                 'thumb', public.post_thumb(pinned.media))
               order by pinned.score desc, pinned.created_at desc, pinned.id)
        from pinned
    ), '[]'::jsonb) as points;
$function$;

revoke all on function public.trends_globe(integer) from public, anon;
grant execute on function public.trends_globe(integer) to authenticated;
