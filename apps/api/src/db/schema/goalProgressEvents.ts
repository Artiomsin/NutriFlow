import {
  pgSchema,
  uuid,
  varchar,
  integer,
  numeric,
  boolean,
  timestamp,
  jsonb,
  index,
} from 'drizzle-orm/pg-core';
import { users } from './users';

const app = pgSchema('app');

export const goalProgressEvents = app.table(
  'goal_progress_events',
  {
    id: uuid('id').primaryKey().defaultRandom(),

    userId: uuid('user_id')
      .notNull()
      .references(() => users.id, { onDelete: 'cascade' }),

    eventName: varchar('event_name', { length: 64 }).notNull(),
    source: varchar('source', { length: 16 }).notNull().default('api'),
    screen: varchar('screen', { length: 64 }),

    periodDays: integer('period_days'),
    status: varchar('status', { length: 32 }),
    reason: varchar('reason', { length: 32 }),
    direction: varchar('direction', { length: 32 }),

    microPresent: boolean('micro_present'),
    microCanApply: boolean('micro_can_apply'),
    microBlockReason: varchar('micro_block_reason', { length: 48 }),
    pendingPersonalization: boolean('pending_personalization'),
    nextAvailableAt: timestamp('next_available_at', { withTimezone: true }),

    currentCaloriesGoal: numeric('current_calories_goal', {
      precision: 7,
      scale: 2,
      mode: 'number',
    }),
    proposedCaloriesGoal: numeric('proposed_calories_goal', {
      precision: 7,
      scale: 2,
      mode: 'number',
    }),
    deltaKcal: numeric('delta_kcal', {
      precision: 7,
      scale: 2,
      mode: 'number',
    }),

    payload: jsonb('payload').$type<Record<string, unknown> | null>(),

    createdAt: timestamp('created_at', { withTimezone: true })
      .defaultNow()
      .notNull(),
  },
  (table) => ({
    userCreatedIdx: index('idx_goal_progress_events_user_created').on(
      table.userId,
      table.createdAt,
    ),
    eventCreatedIdx: index('idx_goal_progress_events_event_created').on(
      table.eventName,
      table.createdAt,
    ),
  }),
);
