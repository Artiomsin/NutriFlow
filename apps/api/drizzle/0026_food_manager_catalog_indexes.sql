CREATE INDEX "idx_foods_manager_personal_created" ON "app"."foods" USING btree ("created_by","created_at","id") WHERE "app"."foods"."source" = 'user';--> statement-breakpoint
CREATE INDEX "idx_foods_manager_catalog_created" ON "app"."foods" USING btree ("created_at","id") WHERE "app"."foods"."source" IN ('system', 'usda');--> statement-breakpoint
CREATE INDEX "idx_foods_manager_personal_name" ON "app"."foods" USING btree ("created_by",lower("name"),"id") WHERE "app"."foods"."source" = 'user';--> statement-breakpoint
CREATE INDEX "idx_foods_manager_catalog_name" ON "app"."foods" USING btree (lower("name"),"id") WHERE "app"."foods"."source" IN ('system', 'usda');--> statement-breakpoint
CREATE INDEX "idx_foods_manager_category_created" ON "app"."foods" USING btree ("category_id","created_at","id");--> statement-breakpoint
CREATE INDEX "idx_foods_manager_category_name" ON "app"."foods" USING btree ("category_id",lower("name"),"id");