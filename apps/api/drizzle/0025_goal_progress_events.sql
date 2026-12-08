CREATE TABLE "app"."goal_progress_events" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"user_id" uuid NOT NULL,
	"event_name" varchar(64) NOT NULL,
	"source" varchar(16) DEFAULT 'api' NOT NULL,
	"screen" varchar(64),
	"period_days" integer,
	"status" varchar(32),
	"reason" varchar(32),
	"direction" varchar(32),
	"micro_present" boolean,
	"micro_can_apply" boolean,
	"micro_block_reason" varchar(48),
	"pending_personalization" boolean,
	"next_available_at" timestamp with time zone,
	"current_calories_goal" numeric(7, 2),
	"proposed_calories_goal" numeric(7, 2),
	"delta_kcal" numeric(7, 2),
	"payload" jsonb,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
ALTER TABLE "app"."goal_progress_events" ADD CONSTRAINT "goal_progress_events_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "app"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "idx_goal_progress_events_user_created" ON "app"."goal_progress_events" USING btree ("user_id","created_at");--> statement-breakpoint
CREATE INDEX "idx_goal_progress_events_event_created" ON "app"."goal_progress_events" USING btree ("event_name","created_at");