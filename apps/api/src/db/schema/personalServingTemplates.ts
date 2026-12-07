import {
  index,
  check,
  numeric,
  pgSchema,
  primaryKey,
  timestamp,
  uniqueIndex,
  uuid,
  varchar,
} from 'drizzle-orm/pg-core';
import { foods } from './foods';
import { users } from './users';
import { sql } from 'drizzle-orm';

const app = pgSchema('app');

/** A reusable portion owned by one person, independent of any food. */
export const personalServingTemplates = app.table(
  'personal_serving_templates',
  {
    id: uuid('id').primaryKey().defaultRandom(),
    name: varchar('name', { length: 100 }).notNull(),
    grams: numeric('grams', {
      precision: 10,
      scale: 3,
      mode: 'number',
    }).notNull(),
    createdBy: uuid('created_by')
      .notNull()
      .references(() => users.id, { onDelete: 'cascade' }),
    createdAt: timestamp('created_at').defaultNow().notNull(),
  },
  (table) => ({
    ownerIdx: index('idx_personal_serving_templates_created_by').on(
      table.createdBy,
    ),
    // A portion name is the identity a person picks from, so it must be unique
    // per owner. The app also checks this to return a friendly 409, but the
    // index is the source of truth for concurrent creates and renames.
    ownerNameUnique: uniqueIndex('uq_personal_serving_templates_owner_name').on(
      table.createdBy,
      sql`lower(trim(${table.name}))`,
    ),
    validServing: check(
      'personal_serving_templates_valid_serving',
      sql`char_length(trim(${table.name})) > 0 AND ${table.grams} > 0 AND ${table.grams} <= 10000`,
    ),
  }),
);

/** The foods on which a person's reusable portion is available. */
export const personalServingFoodLinks = app.table(
  'personal_serving_food_links',
  {
    servingId: uuid('serving_id')
      .notNull()
      .references(() => personalServingTemplates.id, { onDelete: 'cascade' }),
    foodId: uuid('food_id')
      .notNull()
      .references(() => foods.id, { onDelete: 'cascade' }),
    createdAt: timestamp('created_at').defaultNow().notNull(),
  },
  (table) => ({
    pk: primaryKey({ columns: [table.servingId, table.foodId] }),
    foodIdx: index('idx_personal_serving_food_links_food_id').on(table.foodId),
  }),
);

export type PersonalServingTemplate =
  typeof personalServingTemplates.$inferSelect;
