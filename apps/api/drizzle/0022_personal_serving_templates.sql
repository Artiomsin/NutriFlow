CREATE TABLE "app"."personal_serving_templates" (
    "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
    "name" varchar(100) NOT NULL,
    "grams" numeric(10, 3) NOT NULL,
    "created_by" uuid NOT NULL,
    "created_at" timestamp DEFAULT now() NOT NULL,
    CONSTRAINT "personal_serving_templates_valid_serving" CHECK (char_length(trim("name")) > 0 AND "grams" > 0 AND "grams" <= 10000)
);
--> statement-breakpoint
CREATE TABLE "app"."personal_serving_food_links" (
    "serving_id" uuid NOT NULL,
    "food_id" uuid NOT NULL,
    "created_at" timestamp DEFAULT now() NOT NULL,
    CONSTRAINT "personal_serving_food_links_serving_id_food_id_pk" PRIMARY KEY("serving_id", "food_id")
);
--> statement-breakpoint
ALTER TABLE "app"."personal_serving_templates" ADD CONSTRAINT "personal_serving_templates_created_by_users_id_fk" FOREIGN KEY ("created_by") REFERENCES "app"."users"("id") ON DELETE cascade ON UPDATE no action;
--> statement-breakpoint
ALTER TABLE "app"."personal_serving_food_links" ADD CONSTRAINT "personal_serving_food_links_serving_id_personal_serving_templates_id_fk" FOREIGN KEY ("serving_id") REFERENCES "app"."personal_serving_templates"("id") ON DELETE cascade ON UPDATE no action;
--> statement-breakpoint
ALTER TABLE "app"."personal_serving_food_links" ADD CONSTRAINT "personal_serving_food_links_food_id_foods_id_fk" FOREIGN KEY ("food_id") REFERENCES "app"."foods"("id") ON DELETE cascade ON UPDATE no action;
--> statement-breakpoint
CREATE INDEX "idx_personal_serving_templates_created_by" ON "app"."personal_serving_templates" USING btree ("created_by");
--> statement-breakpoint
CREATE INDEX "idx_personal_serving_food_links_food_id" ON "app"."personal_serving_food_links" USING btree ("food_id");
--> statement-breakpoint
INSERT INTO "app"."personal_serving_templates" ("id", "name", "grams", "created_by", "created_at")
SELECT "id", "name", "grams", "created_by", "created_at"
FROM "app"."food_servings"
WHERE "source" = 'user';
--> statement-breakpoint
INSERT INTO "app"."personal_serving_food_links" ("serving_id", "food_id", "created_at")
SELECT "id", "food_id", "created_at"
FROM "app"."food_servings"
WHERE "source" = 'user';
--> statement-breakpoint
DELETE FROM "app"."food_servings" WHERE "source" = 'user';
