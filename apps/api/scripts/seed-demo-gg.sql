-- Demo seed for the local test database (docker nutriflow_test).
-- Target user: GG@gmail.com (password 123456).
--
-- Adds:
--   * a few shared ("system") foods and personal foods with categories,
--   * system portions on catalog foods,
--   * reusable personal portions on both personal and catalog foods,
--   * diary entries across several days, mixing personal and catalog foods,
--   * matching daily_summary totals and user_food_stats frequencies.
--
-- Safe to re-run: fixed UUIDs + "on conflict do nothing" for reference rows,
-- and entries are inserted only when the same (user, food, date, grams) is absent.

begin;

do $$
begin
  if not exists (
    select 1 from app.users where lower(email) = lower('GG@gmail.com')
  ) then
    raise exception 'User GG@gmail.com not found: seed this database after creating the user';
  end if;
end $$;

-- Make sure the requested credentials work.
update app.users
set password_hash = '$2b$10$6MbPsTVMhpfs4Ydg3gDpU.S2ybicOy0gpno8yI1rmpKQssBkEELLu',
    updated_at = now()
where lower(email) = lower('GG@gmail.com');

-- ── Categories ────────────────────────────────────────────────

insert into app.food_categories (id, name, icon, color, created_by) values
  ('c1000000-0000-4000-8000-000000000001', 'Breakfast', 'cup.and.saucer.fill', '#F59E0B', (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('c1000000-0000-4000-8000-000000000002', 'Lunch', 'takeoutbag.and.cup.and.straw', '#10B981', (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('c1000000-0000-4000-8000-000000000003', 'Dinner', 'frying.pan', '#6366F1', (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('c1000000-0000-4000-8000-000000000004', 'Snacks', 'popcorn', '#EF4444', (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  -- Shared catalog categories (created_by is null).
  ('c1000000-0000-4000-8000-000000000011', 'Meat & Poultry', 'flame.fill', '#B91C1C', null),
  ('c1000000-0000-4000-8000-000000000012', 'Dairy', 'drop.fill', '#3B82F6', null),
  ('c1000000-0000-4000-8000-000000000013', 'Grains', 'basket.fill', '#D97706', null),
  ('c1000000-0000-4000-8000-000000000014', 'Fruits & Vegetables', 'carrot.fill', '#22C55E', null)
on conflict do nothing;

-- ── Shared ("system") foods ───────────────────────────────────

insert into app.foods (id, name, category_id, calories_per_100g, protein_per_100g, fat_per_100g, carbs_per_100g, source, created_by) values
  ('f0000000-0000-4000-8000-000000000001', 'Chicken Breast, grilled', 'c1000000-0000-4000-8000-000000000011', 165, 31.0, 3.6, 0, 'system', null),
  ('f0000000-0000-4000-8000-000000000002', 'Greek Yogurt, 2%', 'c1000000-0000-4000-8000-000000000012', 73, 10.0, 2.0, 4.0, 'system', null),
  ('f0000000-0000-4000-8000-000000000003', 'Oatmeal, cooked', 'c1000000-0000-4000-8000-000000000013', 71, 2.5, 1.5, 12.0, 'system', null),
  ('f0000000-0000-4000-8000-000000000004', 'Banana', 'c1000000-0000-4000-8000-000000000014', 89, 1.1, 0.3, 22.8, 'system', null)
on conflict (id) do nothing;

-- ── Personal foods of GG@gmail.com ────────────────────────────

insert into app.foods (id, name, category_id, calories_per_100g, protein_per_100g, fat_per_100g, carbs_per_100g, source, created_by) values
  ('f0000000-0000-4000-8000-000000000101', 'Overnight Oats with Berries', 'c1000000-0000-4000-8000-000000000001', 140, 6.0, 4.0, 20.0, 'user', (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('f0000000-0000-4000-8000-000000000102', 'Chicken Rice Bowl', 'c1000000-0000-4000-8000-000000000002', 155, 12.0, 5.0, 16.0, 'user', (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('f0000000-0000-4000-8000-000000000103', 'Salmon with Vegetables', 'c1000000-0000-4000-8000-000000000003', 160, 14.0, 8.0, 6.0, 'user', (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('f0000000-0000-4000-8000-000000000104', 'Cottage Cheese Pancakes', 'c1000000-0000-4000-8000-000000000001', 190, 12.0, 9.0, 16.0, 'user', (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('f0000000-0000-4000-8000-000000000105', 'Protein Smoothie', 'c1000000-0000-4000-8000-000000000004', 75, 6.0, 2.0, 8.0, 'user', (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('f0000000-0000-4000-8000-000000000106', 'Caesar Salad with Chicken', 'c1000000-0000-4000-8000-000000000002', 130, 10.0, 7.0, 6.0, 'user', (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('f0000000-0000-4000-8000-000000000107', 'Homemade Borscht', 'c1000000-0000-4000-8000-000000000003', 55, 2.0, 3.0, 5.0, 'user', (select id from app.users where lower(email) = lower('GG@gmail.com')))
on conflict (id) do nothing;

-- ── System portions on catalog foods ──────────────────────────

insert into app.food_servings (id, food_id, name, grams, source, created_by) values
  ('e0000000-0000-4000-8000-000000000001', 'f0000000-0000-4000-8000-000000000001', 'half breast', 85, 'system', null),
  ('e0000000-0000-4000-8000-000000000002', 'f0000000-0000-4000-8000-000000000001', 'fillet', 120, 'system', null),
  ('e0000000-0000-4000-8000-000000000003', 'f0000000-0000-4000-8000-000000000002', 'cup', 170, 'system', null),
  ('e0000000-0000-4000-8000-000000000004', 'f0000000-0000-4000-8000-000000000002', 'tablespoon', 15, 'system', null),
  ('e0000000-0000-4000-8000-000000000005', 'f0000000-0000-4000-8000-000000000003', 'bowl', 250, 'system', null),
  ('e0000000-0000-4000-8000-000000000006', 'f0000000-0000-4000-8000-000000000003', 'cup, cooked', 234, 'system', null),
  ('e0000000-0000-4000-8000-000000000007', 'f0000000-0000-4000-8000-000000000004', 'medium', 118, 'system', null),
  ('e0000000-0000-4000-8000-000000000008', 'f0000000-0000-4000-8000-000000000004', 'large', 136, 'system', null)
on conflict (id) do nothing;

-- ── Reusable personal portions of GG@gmail.com ────────────────

insert into app.personal_serving_templates (id, name, grams, created_by) values
  ('d0000000-0000-4000-8000-000000000001', 'my bowl', 350, (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('d0000000-0000-4000-8000-000000000002', 'my glass', 250, (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('d0000000-0000-4000-8000-000000000003', 'small plate', 150, (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('d0000000-0000-4000-8000-000000000004', 'big plate', 300, (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('d0000000-0000-4000-8000-000000000005', 'yogurt cup', 170, (select id from app.users where lower(email) = lower('GG@gmail.com'))),
  ('d0000000-0000-4000-8000-000000000006', 'oatmeal bowl', 250, (select id from app.users where lower(email) = lower('GG@gmail.com')))
on conflict (id) do nothing;

insert into app.personal_serving_food_links (serving_id, food_id) values
  ('d0000000-0000-4000-8000-000000000001', 'f0000000-0000-4000-8000-000000000102'), -- my bowl -> Chicken Rice Bowl
  ('d0000000-0000-4000-8000-000000000001', 'f0000000-0000-4000-8000-000000000103'), -- my bowl -> Salmon with Vegetables
  ('d0000000-0000-4000-8000-000000000001', 'f0000000-0000-4000-8000-000000000106'), -- my bowl -> Caesar Salad
  ('d0000000-0000-4000-8000-000000000002', 'f0000000-0000-4000-8000-000000000105'), -- my glass -> Protein Smoothie
  ('d0000000-0000-4000-8000-000000000003', 'f0000000-0000-4000-8000-000000000101'), -- small plate -> Overnight Oats
  ('d0000000-0000-4000-8000-000000000003', 'f0000000-0000-4000-8000-000000000104'), -- small plate -> Pancakes
  ('d0000000-0000-4000-8000-000000000003', 'f0000000-0000-4000-8000-000000000107'), -- small plate -> Borscht
  ('d0000000-0000-4000-8000-000000000003', 'f0000000-0000-4000-8000-000000000004'), -- small plate -> Banana (catalog)
  ('d0000000-0000-4000-8000-000000000004', 'f0000000-0000-4000-8000-000000000102'), -- big plate -> Chicken Rice Bowl
  ('d0000000-0000-4000-8000-000000000004', 'f0000000-0000-4000-8000-000000000106'), -- big plate -> Caesar Salad
  ('d0000000-0000-4000-8000-000000000004', 'f0000000-0000-4000-8000-000000000103'), -- big plate -> Salmon
  ('d0000000-0000-4000-8000-000000000005', 'f0000000-0000-4000-8000-000000000002'), -- yogurt cup -> Greek Yogurt (catalog)
  ('d0000000-0000-4000-8000-000000000006', 'f0000000-0000-4000-8000-000000000003')  -- oatmeal bowl -> Oatmeal (catalog)
on conflict do nothing;

-- ── Diary entries across days (today, -1, -2, -3, -5, -6) ─────
-- Nutrition is derived from each product's per-100g values, like the API does.

with base as (
  select ((now() at time zone 'Europe/Minsk')::date) as today
),
plan (food_id, grams, days_ago) as (
  values
    -- today
    ('f0000000-0000-4000-8000-000000000101'::uuid, 250::numeric, 0),
    ('f0000000-0000-4000-8000-000000000002'::uuid, 170::numeric, 0),
    ('f0000000-0000-4000-8000-000000000102'::uuid, 350::numeric, 0),
    ('f0000000-0000-4000-8000-000000000004'::uuid, 118::numeric, 0),
    -- yesterday
    ('f0000000-0000-4000-8000-000000000003'::uuid, 250::numeric, 1),
    ('f0000000-0000-4000-8000-000000000104'::uuid, 200::numeric, 1),
    ('f0000000-0000-4000-8000-000000000106'::uuid, 300::numeric, 1),
    -- 2 days ago
    ('f0000000-0000-4000-8000-000000000105'::uuid, 300::numeric, 2),
    ('f0000000-0000-4000-8000-000000000103'::uuid, 250::numeric, 2),
    ('f0000000-0000-4000-8000-000000000004'::uuid, 136::numeric, 2),
    -- 3 days ago
    ('f0000000-0000-4000-8000-000000000003'::uuid, 234::numeric, 3),
    ('f0000000-0000-4000-8000-000000000107'::uuid, 300::numeric, 3),
    ('f0000000-0000-4000-8000-000000000001'::uuid, 120::numeric, 3),
    -- 5 days ago
    ('f0000000-0000-4000-8000-000000000101'::uuid, 200::numeric, 5),
    ('f0000000-0000-4000-8000-000000000002'::uuid, 170::numeric, 5),
    ('f0000000-0000-4000-8000-000000000106'::uuid, 300::numeric, 5),
    -- 6 days ago
    ('f0000000-0000-4000-8000-000000000104'::uuid, 150::numeric, 6),
    ('f0000000-0000-4000-8000-000000000102'::uuid, 350::numeric, 6),
    ('f0000000-0000-4000-8000-000000000004'::uuid, 118::numeric, 6)
),
u as (
  select id from app.users where lower(email) = lower('GG@gmail.com')
)
insert into app.food_entries (
  user_id, food_id, name, grams, unit,
  calories, protein, fat, carbs, nutrition_mode, entry_date
)
select
  u.id,
  f.id,
  f.name,
  p.grams,
  'g',
  round(f.calories_per_100g * p.grams / 100, 1),
  round(coalesce(f.protein_per_100g, 0) * p.grams / 100, 1),
  round(coalesce(f.fat_per_100g, 0) * p.grams / 100, 1),
  round(coalesce(f.carbs_per_100g, 0) * p.grams / 100, 1),
  'derived',
  b.today - p.days_ago
from plan p
join app.foods f on f.id = p.food_id
cross join u
cross join base b
where not exists (
  select 1
  from app.food_entries e
  where e.user_id = u.id
    and e.food_id = f.id
    and e.entry_date = b.today - p.days_ago
    and e.grams = p.grams
);

-- ── Keep dashboard totals and "popular" stats consistent ──────

insert into app.daily_summary (user_id, date, total_calories, total_protein, total_fat, total_carbs)
select
  e.user_id,
  e.entry_date,
  round(sum(e.calories), 1),
  round(sum(coalesce(e.protein, 0)), 1),
  round(sum(coalesce(e.fat, 0)), 1),
  round(sum(coalesce(e.carbs, 0)), 1)
from app.food_entries e
where e.user_id = (select id from app.users where lower(email) = lower('GG@gmail.com'))
group by e.user_id, e.entry_date
on conflict (user_id, date) do update set
  total_calories = excluded.total_calories,
  total_protein = excluded.total_protein,
  total_fat = excluded.total_fat,
  total_carbs = excluded.total_carbs;

insert into app.user_food_stats (user_id, food_id, frequency, last_used_at)
select
  e.user_id,
  e.food_id,
  count(*)::int,
  max(e.created_at)
from app.food_entries e
where e.user_id = (select id from app.users where lower(email) = lower('GG@gmail.com'))
  and e.food_id is not null
group by e.user_id, e.food_id
on conflict (user_id, food_id) do update set
  frequency = excluded.frequency,
  last_used_at = excluded.last_used_at;

commit;
