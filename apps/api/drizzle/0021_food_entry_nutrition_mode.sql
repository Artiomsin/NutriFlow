ALTER TABLE "app"."food_entries" ADD COLUMN "nutrition_mode" varchar(10) DEFAULT 'derived' NOT NULL;--> statement-breakpoint
-- Entries without a linked product already contain user-entered totals.
-- Preserve their established semantics during the rollout.
UPDATE "app"."food_entries" SET "nutrition_mode" = 'manual' WHERE "food_id" IS NULL;--> statement-breakpoint
ALTER TABLE "app"."food_entries" ADD CONSTRAINT "food_entries_nutrition_mode_values" CHECK ("app"."food_entries"."nutrition_mode" IN ('derived', 'manual'));
