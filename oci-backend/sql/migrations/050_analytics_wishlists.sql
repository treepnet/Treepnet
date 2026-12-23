-- The admin panel shows wishlists (who put which post on their globe, 048) in
-- place of stories and saves. analytics_ro reads analytics.* only, so the
-- rows reach it through this view: who, which post, when — no more than
-- analytics.saves gives for saved posts. The post's place comes from
-- analytics.posts (location_country, …), as for any post.

create or replace view analytics.wishlists as
  select user_id, post_id, created_at from public.wishlists;

grant select on table analytics.wishlists to analytics_ro;
