import { z } from 'zod';
import { calendarDateSchema } from '../common/validation/date.schema';
import { waterAmountSchema } from '../common/validation/waterAmount';
import { roundGrams, roundNutrition } from '../common/nutrition/precision';
import { normalizeGtin } from './barcode/gtin';

export const dateString = calendarDateSchema;

const nutritionNumber = (max: number) =>
  z.number().finite().min(0).max(max).transform(roundNutrition);

const gramsNumber = z
  .number()
  .finite()
  .min(0)
  .max(10_000)
  .transform(roundGrams);

const nutritionModeSchema = z.enum(['derived', 'manual']);

// ── Food Entry (daily diary) ──────────────────────────────────────

export const createFoodEntrySchema = z.object({
  name: z.string().min(1).max(120),

  foodId: z.string().uuid().optional(),
  grams: gramsNumber.optional(),

  calories: nutritionNumber(5000),
  protein: nutritionNumber(1000).optional(),
  fat: nutritionNumber(1000).optional(),
  carbs: nutritionNumber(1000).optional(),
  nutritionMode: nutritionModeSchema.optional(),

  unit: z.string().max(10).optional(),

  brand: z.string().max(200).optional(),
  imageUrl: z.string().max(500).optional(),
  // In POST, an omitted key and null both mean "no category"; the field is
  // encoded explicitly so the client never has to stay silent to say so.
  categoryName: z.string().max(100).nullable().optional(),
  // The stable category ID is used by new clients. `categoryName` remains
  // accepted for older clients and manual entry compatibility.
  categoryId: z.string().uuid().nullable().optional(),
  // A scan must become a private product even when its nutrients came from a
  // shared catalog match. The match is only a suggestion, never the owner of
  // the saved product.
  createPersonalFood: z.boolean().optional(),
  // Set only after the person explicitly edits the scanned product details.
  // Routine AI scans must not overwrite a person's saved corrections.
  updatePersonalFood: z.boolean().optional(),
  barcode: z.string().max(50).optional(),
  servingGrams: gramsNumber.optional(),

  date: dateString.optional(),
});

export const updateFoodEntrySchema = createFoodEntrySchema.partial().extend({
  // In PATCH, omission means "leave unchanged" while null explicitly
  // detaches a user-owned food from its category.
  categoryName: z.string().max(100).nullable().optional(),
});

export type CreateFoodEntryDto = z.infer<typeof createFoodEntrySchema>;
export type UpdateFoodEntryDto = z.infer<typeof updateFoodEntrySchema>;

export const optionalDateQuerySchema = z.object({
  date: dateString.optional(),
});
export const requiredDateQuerySchema = z.object({ date: dateString });
export type OptionalDateQueryDto = z.infer<typeof optionalDateQuerySchema>;
export type RequiredDateQueryDto = z.infer<typeof requiredDateQuerySchema>;

// ── Food Categories ───────────────────────────────────────────────

export const createFoodCategorySchema = z.object({
  name: z.string().trim().min(1).max(100),
  icon: z.string().trim().max(50).optional(),
  color: z.string().trim().max(20).optional(),
});

export type CreateFoodCategoryDto = z.infer<typeof createFoodCategorySchema>;

// A partial patch: an absent field is left untouched, `null` clears an icon.
export const updateFoodCategorySchema = createFoodCategorySchema
  .partial()
  .extend({
    icon: z.string().trim().max(50).nullable().optional(),
    color: z.string().trim().max(20).nullable().optional(),
  });

export type UpdateFoodCategoryDto = z.infer<typeof updateFoodCategorySchema>;

export const bulkUpdateFoodCategorySchema = z.object({
  foodIds: z
    .array(z.string().uuid())
    .min(1)
    .max(100)
    .refine((ids) => new Set(ids).size === ids.length, {
      message: 'Food IDs must be unique',
    }),
  categoryId: z.string().uuid().nullable(),
});

export type BulkUpdateFoodCategoryDto = z.infer<
  typeof bulkUpdateFoodCategorySchema
>;

// ── Food Catalog ──────────────────────────────────────────────────

const managerFoodScopeSchema = z.enum(['all', 'personal', 'system']);
const managerFoodSortSchema = z.enum([
  'recentlyAdded',
  'oldestFirst',
  'nameAscending',
  'nameDescending',
]);

/**
 * Query for the management catalog. It intentionally has its own endpoint so
 * older consumers of GET /foods can continue receiving grouped results.
 */
export const managerFoodsQuerySchema = z
  .object({
    categoryId: z.string().uuid().optional(),
    uncategorized: z.coerce.boolean().optional().default(false),
    scope: managerFoodScopeSchema.optional().default('all'),
    sort: managerFoodSortSchema.optional().default('recentlyAdded'),
    cursor: z.string().min(1).max(512).optional(),
    limit: z.coerce.number().int().min(1).max(100).optional().default(30),
  })
  .superRefine((value, context) => {
    if (value.categoryId && value.uncategorized) {
      context.addIssue({
        code: z.ZodIssueCode.custom,
        message: 'categoryId and uncategorized cannot be used together',
        path: ['uncategorized'],
      });
    }
  });

export type ManagerFoodsQueryDto = z.infer<typeof managerFoodsQuerySchema>;

export const createFoodSchema = z.object({
  name: z.string().min(1).max(255),
  categoryId: z.string().uuid().optional(),
  caloriesPer100g: nutritionNumber(1000),
  proteinPer100g: nutritionNumber(100).optional(),
  fatPer100g: nutritionNumber(100).optional(),
  carbsPer100g: nutritionNumber(100).optional(),
  // A barcode is an identifier: reject values that cannot be a valid GTIN
  // instead of persisting a typo that will never be found by a scanner.
  barcode: z
    .string()
    .max(50)
    .refine((value) => normalizeGtin(value) !== null, {
      message: 'Invalid barcode',
    })
    .transform((value) => normalizeGtin(value) as string)
    .optional(),
  imageUrl: z.string().max(500).optional(),
  servings: z
    .array(
      z.object({
        name: z.string().trim().min(1).max(100),
        grams: gramsNumber.refine((value) => value > 0),
      }),
    )
    .optional(),
});

export type CreateFoodDto = z.infer<typeof createFoodSchema>;

// A patch of a personal food ("My Foods"). Omission leaves a field unchanged
// while null explicitly clears the category or the photo. Barcode and
// servings are deliberately absent: a barcode is an identifier that feeds
// lookups and caches, and portions are managed through the servings routes
// so a reusable personal portion stays shared between foods.
export const updateFoodSchema = z.object({
  name: z.string().min(1).max(255).optional(),
  categoryId: z.string().uuid().nullable().optional(),
  caloriesPer100g: nutritionNumber(1000).optional(),
  proteinPer100g: nutritionNumber(100).optional(),
  fatPer100g: nutritionNumber(100).optional(),
  carbsPer100g: nutritionNumber(100).optional(),
  imageUrl: z.string().max(500).nullable().optional(),
});

export type UpdateFoodDto = z.infer<typeof updateFoodSchema>;

// ── Food Servings (portions of a product) ───────────────────────

// A personal portion on top of the catalog ones. Stricter than the
// servings embedded in createFoodSchema: a 0 g portion is useless.
export const createFoodServingSchema = z.object({
  name: z.string().trim().min(1).max(100),
  grams: gramsNumber.refine((value) => value > 0),
});

// Omission means "leave unchanged".
export const updateFoodServingSchema = createFoodServingSchema.partial();

export type CreateFoodServingDto = z.infer<typeof createFoodServingSchema>;
export type UpdateFoodServingDto = z.infer<typeof updateFoodServingSchema>;

// ── Reusable personal servings ──────────────────────────────────

export const createPersonalServingSchema = createFoodServingSchema.extend({
  foodId: z.string().uuid().optional(),
});

export const updatePersonalServingSchema = updateFoodServingSchema;

export const personalServingFoodLinkSchema = z.object({
  foodId: z.string().uuid(),
});

export type CreatePersonalServingDto = z.infer<
  typeof createPersonalServingSchema
>;
export type UpdatePersonalServingDto = z.infer<
  typeof updatePersonalServingSchema
>;
export type PersonalServingFoodLinkDto = z.infer<
  typeof personalServingFoodLinkSchema
>;

export const searchFoodQuerySchema = z.object({
  q: z.string().trim().min(1).max(100),
  limit: z.coerce.number().int().min(1).max(50).optional().default(20),
  offset: z.coerce.number().int().min(0).max(500).optional().default(0),
});

export type SearchFoodQueryDto = z.infer<typeof searchFoodQuerySchema>;

export const foodAnalysisFoodItemSchema = z.object({
  kind: z.literal('food'),
  name: z.string().max(255).nullable(),
  category: z.string().max(100).nullish(),
  grams: gramsNumber.nullable(),
  calories: nutritionNumber(5000).nullable(),
  protein: nutritionNumber(1000).nullable(),
  fat: nutritionNumber(1000).nullable(),
  carbs: nutritionNumber(1000).nullable(),
  unit: z.enum(['g', 'ml']).nullish(),
  imageUrl: z.string().max(500).nullish(),
  confidence: z.number().min(0).max(1).nullable(),
  foodId: z.string().uuid().nullish(),
  source: z.enum(['ai', 'catalog']).nullish(),
  aiCalories: z.number().nonnegative().nullish(),
  catalogCalories: z.number().nonnegative().nullish(),
  catalogCaloriesPer100g: z.number().nonnegative().nullish(),
  catalogProteinPer100g: z.number().nonnegative().nullish(),
  catalogFatPer100g: z.number().nonnegative().nullish(),
  catalogCarbsPer100g: z.number().nonnegative().nullish(),
});

export const foodAnalysisWaterItemSchema = z.object({
  kind: z.literal('water'),
  amountMl: waterAmountSchema,
  // How many identical containers this object stands for. The model reports
  // one object with containers: 2 instead of repeating the same volume, which
  // is the only reliable way to tell two bottles from one bottle seen twice.
  containers: z.number().int().min(1).max(8).optional(),
  confidence: z.number().min(0).max(1).nullable(),
});

export const foodAnalysisItemSchema = z.discriminatedUnion('kind', [
  foodAnalysisFoodItemSchema,
  foodAnalysisWaterItemSchema,
]);

export const foodAnalysisResponseSchema = z.array(foodAnalysisItemSchema);

export type FoodAnalysisFoodItem = z.infer<typeof foodAnalysisFoodItemSchema>;
export type FoodAnalysisWaterItem = z.infer<typeof foodAnalysisWaterItemSchema>;
export type FoodAnalysisItem = z.infer<typeof foodAnalysisItemSchema>;
export type FoodAnalysisResult = z.infer<typeof foodAnalysisResponseSchema>;
