-- Portion names are the identity a person picks from, so an owner must not have
-- two portions that read the same. Existing data may contain names that only
-- differ by case or surrounding spaces; rename the later duplicates (keeping
-- the first one) instead of deleting anything. The row id keeps the new name
-- unique even when the old suffix pattern is already taken.
WITH ranked AS (
  SELECT
    "id",
    row_number() OVER (
      PARTITION BY "created_by", lower(trim("name"))
      ORDER BY "created_at", "id"
    ) AS "rn"
  FROM "app"."personal_serving_templates"
)
UPDATE "app"."personal_serving_templates" AS t
SET "name" = left(trim(t."name"), 60) || ' [' || t."id"::text || ']'
FROM ranked
WHERE t."id" = ranked."id"
  AND ranked."rn" > 1;
--> statement-breakpoint
CREATE UNIQUE INDEX "uq_personal_serving_templates_owner_name" ON "app"."personal_serving_templates" USING btree ("created_by",lower(trim("name")));
