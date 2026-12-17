import {
  BadRequestException,
  ConflictException,
  Inject,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import type { Db, Transaction } from '../db/db';
import { DB } from '../db/db.module';
import { foodEntries } from '../db/schema/foodEntries';
import { foods } from '../db/schema/foods';
import {
  foodServings,
  SERVING_SOURCE_SYSTEM,
  SERVING_SOURCE_USER,
} from '../db/schema/foodServings';
import type { FoodServing } from '../db/schema/foodServings';
import {
  personalServingFoodLinks,
  personalServingTemplates,
} from '../db/schema/personalServingTemplates';
import { userFoodStats } from '../db/schema/userFoodStats';
import {
  eq,
  and,
  sql,
  desc,
  asc,
  gt,
  lt,
  or,
  ne,
  isNull,
  inArray,
  type SQL,
} from 'drizzle-orm';
import { DailySummaryService } from '../daily-summary/daily-summary.service';
import { foodCategories } from '../db/schema/foodCategories';
import {
  ProblemDetailsException,
  ProblemType,
} from '../common/http/problem-details';
import { FieldErrorCode } from '../common/validation/field-errors';
import { env } from '../config/env';
import type {
  CreateFoodEntryDto,
  UpdateFoodEntryDto,
  CreateFoodDto,
  UpdateFoodDto,
  CreateFoodCategoryDto,
  UpdateFoodCategoryDto,
  CreateFoodServingDto,
  UpdateFoodServingDto,
  CreatePersonalServingDto,
  UpdatePersonalServingDto,
  SearchFoodQueryDto,
  BulkUpdateFoodCategoryDto,
  ManagerFoodsQueryDto,
} from './food.schema';
import { currentUserDate } from '../common/time/user-date';
import { RedisService } from '../redis/redis.service';
import { BarcodeLookupService } from './barcode/barcode-lookup.service';
import {
  clampNutrition,
  roundGrams,
  roundNutrition,
} from '../common/nutrition/precision';

interface OFProduct {
  id: string;
  name: string;
  brand: string | null;
  categoryName: string | null;
  categoryId: string | null;
  caloriesPer100g: number;
  proteinPer100g: number;
  fatPer100g: number;
  carbsPer100g: number;
  barcode: string | null;
  imageUrl: string | null;
  source: string;
  createdBy: string | null;
  createdAt: string;
  updatedAt: string;
  servings?: Array<{
    id: string;
    foodId: string;
    name: string;
    grams: number;
    createdAt: string | null;
  }>;
  score?: number;
  frequency?: number;
}

@Injectable()
export class FoodService {
  private normalizeCache = new Map<string, string>();
  private readonly NORMALIZE_CACHE_MAX = 500;
  private static readonly PRELOAD_PAGE_SIZE = 20;

  constructor(
    private readonly dailySummaryService: DailySummaryService,
    @Inject(DB) private readonly db: Db,
    private readonly redis: RedisService,
    private readonly barcodeLookup: BarcodeLookupService,
  ) {}

  private visibilityClause(userId: string) {
    return or(
      sql`${foods.source} IN ('usda', 'system')`,
      and(eq(foods.source, 'user'), eq(foods.createdBy, userId)),
    );
  }

  private async findVisibleFood(
    id: string,
    userId: string,
    executor: Db | Transaction = this.db,
  ) {
    const [food] = await executor
      .select()
      .from(foods)
      .where(and(eq(foods.id, id), this.visibilityClause(userId)))
      .limit(1);
    return food;
  }

  /**
   * Catalog portions ('system') are readable by everyone who may see the
   * food; personal portions ('user') belong to their creator alone.
   */
  private servingVisibilityClause(userId?: string) {
    if (!userId) return eq(foodServings.source, SERVING_SOURCE_SYSTEM);

    return or(
      eq(foodServings.source, SERVING_SOURCE_SYSTEM),
      and(
        eq(foodServings.source, SERVING_SOURCE_USER),
        eq(foodServings.createdBy, userId),
      ),
    );
  }

  /**
   * Categories a user may see: the shared catalog ones plus their own.
   * Ownership is expressed in SQL rather than checked after the fact, so a
   * missing row and a foreign row are indistinguishable to the caller.
   */
  private categoryVisibilityClause(userId: string): SQL {
    return or(
      isNull(foodCategories.createdBy),
      eq(foodCategories.createdBy, userId),
    )!;
  }

  /** Case-insensitive name comparison: "Fruits" and "fruits" are one name. */
  private categoryNameClause(name: string): SQL {
    return sql`lower(${foodCategories.name}) = lower(${name})`;
  }

  /** Keeps display and uniqueness semantics aligned for every category write. */
  private normalizeCategoryName(name: string): string {
    return name.trim().replace(/\s+/g, ' ');
  }

  /**
   * A name clash is a field-level problem, not a generic conflict: the app can
   * point at the name input and localize the message from the stable code.
   */
  private duplicateCategoryProblem(name: string): ProblemDetailsException {
    return new ProblemDetailsException({
      type: ProblemType.conflict,
      title: 'Conflict',
      status: 409,
      detail: `Category "${name}" already exists`,
      fieldErrors: [{ field: 'name', code: FieldErrorCode.alreadyExists }],
    });
  }

  private isUniqueViolation(error: unknown): boolean {
    return (
      typeof error === 'object' &&
      error !== null &&
      'code' in error &&
      (error as { code?: unknown }).code === '23505'
    );
  }

  /** Every write of a personal category goes through the owner scope. */
  private categoryOwnershipClause(userId: string, id: string): SQL {
    return and(
      eq(foodCategories.id, id),
      eq(foodCategories.createdBy, userId),
    )!;
  }

  /**
   * Every write of a personal food goes through the owner scope. A shared
   * catalog product and another person's food are reported as missing,
   * never as forbidden, so ids cannot be probed across users.
   */
  private foodOwnershipClause(userId: string, id: string): SQL {
    return and(
      eq(foods.id, id),
      eq(foods.source, 'user'),
      eq(foods.createdBy, userId),
    )!;
  }

  /**
   * Maps a free-form category name onto a category the user may use.
   *
   * A system category wins when it exists, then the user's own one is reused,
   * and only otherwise is a personal category created. Runtime code never adds
   * rows to the shared catalog: that stays the job of the seed script.
   */
  private async resolveCategory(
    executor: Db | Transaction,
    userId: string,
    name: string | null | undefined,
  ): Promise<string | null> {
    if (!name?.trim()) return null;

    const normalizedName = this.normalizeCategoryName(name);

    const [existing] = await executor
      .select({ id: foodCategories.id })
      .from(foodCategories)
      .where(
        and(
          this.categoryNameClause(normalizedName),
          this.categoryVisibilityClause(userId),
        ),
      )
      .orderBy(sql`${foodCategories.createdBy} IS NOT NULL`)
      .limit(1);

    if (existing) return existing.id;

    const [created] = await executor
      .insert(foodCategories)
      .values({ name: normalizedName, createdBy: userId })
      // The partial unique indexes are authoritative under concurrent writes.
      // Do not surface a duplicate error while creating a food entry: another
      // request may have created the same personal category moments earlier.
      .onConflictDoNothing()
      .returning({ id: foodCategories.id });

    if (created) return created.id;

    const [concurrentCategory] = await executor
      .select({ id: foodCategories.id })
      .from(foodCategories)
      .where(
        and(
          this.categoryNameClause(normalizedName),
          this.categoryVisibilityClause(userId),
        ),
      )
      .orderBy(sql`${foodCategories.createdBy} IS NOT NULL`)
      .limit(1);

    return concurrentCategory?.id ?? null;
  }

  /**
   * Guards a category id supplied by a client. A shared category and one of
   * the caller's own are both acceptable; anything else is reported as missing
   * so a foreign category cannot be probed or attached to a product.
   */
  private async assertVisibleCategory(
    executor: Db | Transaction,
    userId: string,
    categoryId: string,
  ): Promise<void> {
    const [visible] = await executor
      .select({ id: foodCategories.id })
      .from(foodCategories)
      .where(
        and(
          eq(foodCategories.id, categoryId),
          this.categoryVisibilityClause(userId),
        ),
      )
      .limit(1);

    if (!visible) throw new NotFoundException('Category not found');
  }

  private async listServings(
    foodId: string,
    userId?: string,
    executor: Db | Transaction = this.db,
  ) {
    const systemServings = await executor
      .select()
      .from(foodServings)
      .where(
        and(
          eq(foodServings.foodId, foodId),
          eq(foodServings.source, SERVING_SOURCE_SYSTEM),
        ),
      )
      .orderBy(foodServings.grams, foodServings.name);

    if (!userId) return systemServings;

    const personalServings = await executor
      .select({
        id: personalServingTemplates.id,
        foodId: personalServingFoodLinks.foodId,
        name: personalServingTemplates.name,
        grams: personalServingTemplates.grams,
        createdBy: personalServingTemplates.createdBy,
        createdAt: personalServingTemplates.createdAt,
      })
      .from(personalServingFoodLinks)
      .innerJoin(
        personalServingTemplates,
        eq(personalServingFoodLinks.servingId, personalServingTemplates.id),
      )
      .where(
        and(
          eq(personalServingFoodLinks.foodId, foodId),
          eq(personalServingTemplates.createdBy, userId),
        ),
      )
      .orderBy(personalServingTemplates.grams, personalServingTemplates.name);

    return [
      ...systemServings,
      ...personalServings.map((serving) => ({
        ...serving,
        source: 'user',
      })),
    ].sort(
      (left, right) =>
        left.grams - right.grams || left.name.localeCompare(right.name),
    );
  }

  async create(userId: string, data: CreateFoodEntryDto) {
    const entryDate = data.date ?? (await currentUserDate(userId, this.db));
    const result = await this.db.transaction(async (tx) => {
      let foodId = data.foodId;

      const requestedCategoryId =
        data.categoryId === undefined
          ? await this.resolveCategory(tx, userId, data.categoryName)
          : data.categoryId;

      if (requestedCategoryId) {
        await this.assertVisibleCategory(tx, userId, requestedCategoryId);
      }

      if (foodId && !(await this.findVisibleFood(foodId, userId, tx))) {
        throw new NotFoundException('Food not found');
      }

      if (data.createPersonalFood) {
        const [matchedFood] = foodId
          ? await tx.select().from(foods).where(eq(foods.id, foodId)).limit(1)
          : await tx
              .select()
              .from(foods)
              .where(
                and(
                  eq(foods.name, data.name),
                  eq(foods.source, 'user'),
                  eq(foods.createdBy, userId),
                ),
              )
              .limit(1);

        if (
          matchedFood?.source === 'user' &&
          matchedFood.createdBy === userId
        ) {
          foodId = matchedFood.id;
        } else {
          const [existingFork] = matchedFood
            ? await tx
                .select()
                .from(foods)
                .where(
                  and(
                    eq(foods.source, 'user'),
                    eq(foods.createdBy, userId),
                    eq(foods.forkedFromId, matchedFood.id),
                  ),
                )
                .limit(1)
            : [undefined];

          if (existingFork) {
            foodId = existingFork.id;
          } else {
            const ratio = data.grams && data.grams > 0 ? 100 / data.grams : 1;
            const per100g = (value: number, max: number) =>
              clampNutrition(value * ratio, max);
            const [created] = await tx
              .insert(foods)
              .values({
                name: data.name,
                brand: data.brand ?? matchedFood?.brand,
                categoryId: requestedCategoryId,
                barcode: data.barcode ?? matchedFood?.barcode,
                imageUrl: data.imageUrl ?? matchedFood?.imageUrl,
                caloriesPer100g: per100g(data.calories, 1000),
                proteinPer100g: per100g(data.protein ?? 0, 100),
                fatPer100g: per100g(data.fat ?? 0, 100),
                carbsPer100g: per100g(data.carbs ?? 0, 100),
                source: 'user',
                createdBy: userId,
                forkedFromId: matchedFood?.id,
              })
              .returning();
            foodId = created!.id;
          }
        }

        // A scan belongs to the person who saved it. Its explicit selection,
        // including null for "Uncategorized", updates only that personal food.
        if (foodId && data.categoryId !== undefined) {
          await tx
            .update(foods)
            .set({ categoryId: requestedCategoryId })
            .where(
              and(
                eq(foods.id, foodId),
                eq(foods.source, 'user'),
                eq(foods.createdBy, userId),
              ),
            );
        }

        // AI matches are suggestions. Only an explicit edit in the scan form
        // is allowed to replace a person's saved product details.
        if (foodId && data.updatePersonalFood) {
          const ratio = data.grams && data.grams > 0 ? 100 / data.grams : 1;
          const per100g = (value: number, max: number) =>
            clampNutrition(value * ratio, max);
          const updates = {
            name: data.name,
            caloriesPer100g: per100g(data.calories, 1000),
            proteinPer100g: per100g(data.protein ?? 0, 100),
            fatPer100g: per100g(data.fat ?? 0, 100),
            carbsPer100g: per100g(data.carbs ?? 0, 100),
            ...(data.imageUrl ? { imageUrl: data.imageUrl } : {}),
            updatedAt: new Date(),
          };

          await tx
            .update(foods)
            .set(updates)
            .where(
              and(
                eq(foods.id, foodId),
                eq(foods.source, 'user'),
                eq(foods.createdBy, userId),
              ),
            );
        }
      } else if (!foodId && data.name) {
        const [existing] = await tx
          .select()
          .from(foods)
          .where(and(eq(foods.name, data.name), this.visibilityClause(userId)))
          .limit(1);

        if (existing) {
          foodId = existing.id;
        } else {
          // A category named by the client becomes a personal one: the shared
          // catalog only ever grows through the seed script.
          const ratio = data.grams && data.grams > 0 ? 100 / data.grams : 1;
          const source = 'user';

          const per100g = (value: number, max: number) =>
            clampNutrition(value * ratio, max);

          const [created] = await tx
            .insert(foods)
            .values({
              name: data.name,
              brand: data.brand,
              categoryId: requestedCategoryId,
              barcode: data.barcode,
              imageUrl: data.imageUrl,
              caloriesPer100g: per100g(data.calories, 1000),
              proteinPer100g: per100g(data.protein ?? 0, 100),
              fatPer100g: per100g(data.fat ?? 0, 100),
              carbsPer100g: per100g(data.carbs ?? 0, 100),
              source,
              createdBy: userId,
            })
            .returning();
          foodId = created!.id;

          if (data.servingGrams && data.servingGrams > 0) {
            // The automatic portion is reusable: a person who logs two foods
            // with the same weight keeps one "serving (40g)" instead of a new
            // duplicate for every product.
            await this.ensurePersonalServingLink(
              tx,
              userId,
              foodId,
              `serving (${data.servingGrams}g)`,
              data.servingGrams,
            );
          }
        }
      }

      const entryNutrition = {
        calories: data.calories,
        protein: data.protein ?? 0,
        fat: data.fat ?? 0,
        carbs: data.carbs ?? 0,
      };
      const nutritionMode =
        data.nutritionMode ?? (foodId ? 'derived' : 'manual');

      // A catalog-backed entry always derives its nutrition from the product
      // and the validated portion. This keeps Food Analysis, the iOS preview,
      // and persisted totals from drifting when a person changes the weight.
      if (nutritionMode === 'derived' && foodId && data.grams !== undefined) {
        const [food] = await tx
          .select()
          .from(foods)
          .where(eq(foods.id, foodId))
          .limit(1);

        if (!food) {
          throw new NotFoundException('Food not found');
        }

        const ratio = data.grams / 100;
        entryNutrition.calories = roundNutrition(food.caloriesPer100g * ratio);
        entryNutrition.protein = roundNutrition(
          (food.proteinPer100g ?? 0) * ratio,
        );
        entryNutrition.fat = roundNutrition((food.fatPer100g ?? 0) * ratio);
        entryNutrition.carbs = roundNutrition((food.carbsPer100g ?? 0) * ratio);
      }

      const [entry] = await tx
        .insert(foodEntries)
        .values({
          userId,
          foodId,
          grams: data.grams,
          unit: data.unit ?? 'g',
          name: data.name,
          calories: entryNutrition.calories,
          protein: entryNutrition.protein,
          fat: entryNutrition.fat,
          carbs: entryNutrition.carbs,
          nutritionMode,
          imageUrl: data.imageUrl,
          entryDate,
        })
        .returning();

      // The catalog must not change based on someone else's choice: an
      // image can only be saved onto the user's own product.
      if (foodId && data.imageUrl) {
        const [food] = await tx
          .select({ source: foods.source, createdBy: foods.createdBy })
          .from(foods)
          .where(eq(foods.id, foodId))
          .limit(1);

        if (food && food.source === 'user' && food.createdBy === userId) {
          await tx
            .update(foods)
            .set({ imageUrl: data.imageUrl })
            .where(eq(foods.id, foodId));
        }
      }

      if (foodId) {
        await tx
          .insert(userFoodStats)
          .values({ userId, foodId, frequency: 1 })
          .onConflictDoUpdate({
            target: [userFoodStats.userId, userFoodStats.foodId],
            set: {
              frequency: sql`${userFoodStats.frequency} + 1`,
              lastUsedAt: sql`NOW()`,
            },
          });
      }

      await this.dailySummaryService.adjust(
        userId,
        {
          calories: entryNutrition.calories,
          protein: entryNutrition.protein,
          fat: entryNutrition.fat,
          carbs: entryNutrition.carbs,
          date: entryDate,
        },
        tx,
      );

      return entry;
    });

    if (data.barcode) {
      await this.barcodeLookup.invalidate(data.barcode, userId);
    }

    return result;
  }

  async getToday(userId: string, dateStr?: string) {
    const date = dateStr ?? (await currentUserDate(userId, this.db));
    const dateClause = sql`${date}::date`;
    return this.db
      .select({
        id: foodEntries.id,
        userId: foodEntries.userId,
        foodId: foodEntries.foodId,
        name: foodEntries.name,
        grams: foodEntries.grams,
        unit: foodEntries.unit,
        calories: foodEntries.calories,
        protein: foodEntries.protein,
        fat: foodEntries.fat,
        carbs: foodEntries.carbs,
        nutritionMode: foodEntries.nutritionMode,
        createdAt: foodEntries.createdAt,
        updatedAt: foodEntries.updatedAt,
        categoryName: foodCategories.name,
        categoryIcon: foodCategories.icon,
        categoryColor: foodCategories.color,
        imageUrl: sql`COALESCE(${foodEntries.imageUrl}, ${foods.imageUrl})`,
        foodSource: foods.source,
      })
      .from(foodEntries)
      .leftJoin(foods, eq(foodEntries.foodId, foods.id))
      .leftJoin(foodCategories, eq(foods.categoryId, foodCategories.id))
      .where(
        and(
          eq(foodEntries.userId, userId),
          eq(foodEntries.entryDate, dateClause),
        ),
      );
  }

  async getByDate(userId: string, date: string) {
    return this.db
      .select()
      .from(foodEntries)
      .where(
        and(
          eq(foodEntries.userId, userId),
          eq(foodEntries.entryDate, sql`${date}::date`),
        ),
      );
  }

  async delete(userId: string, id: string, date?: string) {
    const result = await this.db.transaction(async (tx) => {
      const [deleted] = await tx
        .delete(foodEntries)
        .where(and(eq(foodEntries.id, id), eq(foodEntries.userId, userId)))
        .returning();

      if (!deleted) {
        throw new NotFoundException('Food entry not found');
      }

      const deletedDate =
        deleted.entryDate ??
        date ??
        (deleted.createdAt instanceof Date
          ? deleted.createdAt.toISOString().split('T')[0]
          : undefined);
      await this.dailySummaryService.adjust(
        userId,
        {
          calories: -deleted.calories,
          protein: -(deleted.protein ?? 0),
          fat: -(deleted.fat ?? 0),
          carbs: -(deleted.carbs ?? 0),
          date: deletedDate,
        },
        tx,
      );

      return { message: 'Deleted' };
    });
    return result;
  }

  async update(userId: string, id: string, data: UpdateFoodEntryDto) {
    const [existing] = await this.db
      .select()
      .from(foodEntries)
      .where(and(eq(foodEntries.id, id), eq(foodEntries.userId, userId)))
      .limit(1);

    if (!existing) {
      throw new NotFoundException('Food entry not found');
    }

    let newFoodId = existing.foodId;
    let newName = data.name ?? existing.name;
    let newGrams = data.grams ?? existing.grams;
    let newCalories = data.calories ?? existing.calories;
    let newProtein = data.protein ?? existing.protein ?? 0;
    let newFat = data.fat ?? existing.fat ?? 0;
    let newCarbs = data.carbs ?? existing.carbs ?? 0;
    const hasManualNutritionPatch =
      data.calories !== undefined ||
      data.protein !== undefined ||
      data.fat !== undefined ||
      data.carbs !== undefined;
    let newNutritionMode =
      data.nutritionMode ??
      (hasManualNutritionPatch ? 'manual' : existing.nutritionMode);
    let newEntryDate: string | SQL<unknown> =
      data.date ?? existing.entryDate ?? sql`CURRENT_DATE`;
    let newImageUrl = data.imageUrl ?? existing.imageUrl;
    let newUnit = data.unit ?? existing.unit;
    const [originalFood] =
      existing.foodId && !data.foodId
        ? await this.db
            .select()
            .from(foods)
            .where(eq(foods.id, existing.foodId))
            .limit(1)
        : [undefined];
    const isUserFood =
      originalFood?.source === 'user' && originalFood?.createdBy === userId;
    // This is an explicit product correction, not a one-off diary override.
    // Keep the current entry linked to the corrected product even if an older
    // client did not send nutritionMode alongside the new flag.
    const updatesPersonalFood =
      data.updatePersonalFood === true && isUserFood && hasManualNutritionPatch;
    if (updatesPersonalFood) newNutritionMode = 'derived';
    const needsFork = !!(
      originalFood &&
      !isUserFood &&
      !data.foodId &&
      data.name
    );

    const needTransaction = !!(
      data.name ||
      data.foodId ||
      data.grams !== undefined ||
      data.calories !== undefined ||
      data.protein !== undefined ||
      data.fat !== undefined ||
      data.carbs !== undefined ||
      data.nutritionMode !== undefined ||
      data.imageUrl ||
      data.date ||
      data.unit !== undefined ||
      data.categoryName !== undefined ||
      needsFork
    );

    if (data.foodId) {
      if (!(await this.findVisibleFood(data.foodId, userId))) {
        throw new NotFoundException('Food not found');
      }
      newFoodId = data.foodId;
    }

    await this.db.transaction(async (tx) => {
      if (needTransaction) {
        if (data.name && !data.foodId) {
          const [matched] = await tx
            .select()
            .from(foods)
            .where(
              and(eq(foods.name, data.name), this.visibilityClause(userId)),
            )
            .limit(1);

          if (matched) {
            newFoodId = matched.id;
          } else if (!matched) {
            if (existing.foodId && (isUserFood || needsFork)) {
              newName = data.name;
            } else {
              const snapGrams =
                existing.grams && existing.grams > 0 ? existing.grams : 0;
              const per100g = (value: number, max: number) =>
                snapGrams > 0
                  ? clampNutrition((value * 100) / snapGrams, max)
                  : 0;

              const [created] = await tx
                .insert(foods)
                .values({
                  name: data.name,
                  source: 'user',
                  createdBy: userId,
                  caloriesPer100g: per100g(existing.calories, 1000),
                  proteinPer100g: per100g(existing.protein ?? 0, 100),
                  fatPer100g: per100g(existing.fat ?? 0, 100),
                  carbsPer100g: per100g(existing.carbs ?? 0, 100),
                })
                .returning();
              newFoodId = created!.id;
              newName = data.name;
            }
          }
        }

        if (newFoodId) {
          const [food] = await tx
            .select()
            .from(foods)
            .where(eq(foods.id, newFoodId))
            .limit(1);

          if (food) {
            const g = newGrams ?? 100;
            const ratio = g > 0 ? g / 100 : 1;
            // A changed portion is authoritative. Recalculate from the
            // catalog's per-100g values using the validated three-decimal
            // amount, instead of accepting stale client-side totals.
            const foodChanged = newFoodId !== existing.foodId;
            const nutritionModeChanged =
              newNutritionMode !== existing.nutritionMode;
            // Recompute from the catalog when the product, the portion size,
            // or the nutrition source changes. Switching a manual entry back
            // to derived makes the catalog authoritative again.
            const weightChanged = data.grams !== undefined || foodChanged;
            const shouldDeriveNutrition =
              newNutritionMode === 'derived' &&
              (weightChanged || nutritionModeChanged);
            newCalories = shouldDeriveNutrition
              ? (data.calories ?? roundNutrition(food.caloriesPer100g * ratio))
              : newCalories;
            newProtein = shouldDeriveNutrition
              ? (data.protein ??
                roundNutrition((food.proteinPer100g ?? 0) * ratio))
              : newProtein;
            newFat = shouldDeriveNutrition
              ? (data.fat ?? roundNutrition((food.fatPer100g ?? 0) * ratio))
              : newFat;
            newCarbs = shouldDeriveNutrition
              ? (data.carbs ?? roundNutrition((food.carbsPer100g ?? 0) * ratio))
              : newCarbs;

            if (needsFork && food.source !== 'user') {
              const per100gRatio = g > 0 ? 100 / g : 1;

              const [forked] = await tx
                .insert(foods)
                .values({
                  name: newName,
                  categoryId: food.categoryId,
                  caloriesPer100g: clampNutrition(
                    newCalories * per100gRatio,
                    1000,
                  ),
                  proteinPer100g: clampNutrition(
                    newProtein * per100gRatio,
                    100,
                  ),
                  fatPer100g: clampNutrition(newFat * per100gRatio, 100),
                  carbsPer100g: clampNutrition(newCarbs * per100gRatio, 100),
                  imageUrl: newImageUrl,
                  source: 'user',
                  createdBy: userId,
                  forkedFromId: food.id,
                })
                .returning();

              newFoodId = forked!.id;
            } else if (
              newFoodId === existing.foodId &&
              food.source === 'user' &&
              food.createdBy === userId &&
              (data.name || data.imageUrl || updatesPersonalFood)
            ) {
              const foodUpdates: Record<string, unknown> = {};
              if (data.name) foodUpdates.name = data.name;
              if (data.imageUrl) foodUpdates.imageUrl = data.imageUrl;
              if (
                updatesPersonalFood &&
                (data.calories !== undefined ||
                  data.protein !== undefined ||
                  data.fat !== undefined ||
                  data.carbs !== undefined)
              ) {
                const per100gRatio = g > 0 ? 100 / g : 1;
                if (data.calories !== undefined)
                  foodUpdates.caloriesPer100g = clampNutrition(
                    newCalories * per100gRatio,
                    1000,
                  );
                if (data.protein !== undefined)
                  foodUpdates.proteinPer100g = clampNutrition(
                    newProtein * per100gRatio,
                    100,
                  );
                if (data.fat !== undefined)
                  foodUpdates.fatPer100g = clampNutrition(
                    newFat * per100gRatio,
                    100,
                  );
                if (data.carbs !== undefined)
                  foodUpdates.carbsPer100g = clampNutrition(
                    newCarbs * per100gRatio,
                    100,
                  );
              }
              if (Object.keys(foodUpdates).length > 0) {
                foodUpdates.updatedAt = new Date();
                await tx
                  .update(foods)
                  .set(foodUpdates)
                  .where(eq(foods.id, existing.foodId));
              }
            }
          }
        }

        await tx
          .update(foodEntries)
          .set({
            name: newName,
            grams: newGrams,
            unit: newUnit,
            foodId: newFoodId,
            calories: newCalories,
            protein: newProtein,
            fat: newFat,
            carbs: newCarbs,
            nutritionMode: newNutritionMode,
            imageUrl: newImageUrl,
            entryDate: newEntryDate as any,
            updatedAt: new Date(),
          })
          .where(and(eq(foodEntries.id, id), eq(foodEntries.userId, userId)));
      } else {
        await tx
          .update(foodEntries)
          .set({
            imageUrl: newImageUrl,
            entryDate: newEntryDate as any,
            updatedAt: new Date(),
          })
          .where(and(eq(foodEntries.id, id), eq(foodEntries.userId, userId)));
      }

      if (newFoodId !== existing.foodId && existing.foodId && newFoodId) {
        await tx
          .insert(userFoodStats)
          .values({ userId, foodId: existing.foodId, frequency: 1 })
          .onConflictDoUpdate({
            target: [userFoodStats.userId, userFoodStats.foodId],
            set: {
              frequency: sql`GREATEST(${userFoodStats.frequency} - 1, 0)`,
            },
          });

        await tx
          .insert(userFoodStats)
          .values({ userId, foodId: newFoodId, frequency: 1 })
          .onConflictDoUpdate({
            target: [userFoodStats.userId, userFoodStats.foodId],
            set: {
              frequency: sql`${userFoodStats.frequency} + 1`,
            },
          });
      }

      const calDelta = newCalories - existing.calories;
      const protDelta = newProtein - (existing.protein ?? 0);
      const fatDelta = newFat - (existing.fat ?? 0);
      const carbsDelta = newCarbs - (existing.carbs ?? 0);

      if (existing.entryDate !== newEntryDate) {
        if (
          existing.calories ||
          existing.protein ||
          existing.fat ||
          existing.carbs
        ) {
          await this.dailySummaryService.adjust(
            userId,
            {
              calories: -existing.calories,
              protein: -(existing.protein ?? 0),
              fat: -(existing.fat ?? 0),
              carbs: -(existing.carbs ?? 0),
              date: existing.entryDate ?? undefined,
            },
            tx,
          );
        }
        await this.dailySummaryService.adjust(
          userId,
          {
            calories: newCalories,
            protein: newProtein,
            fat: newFat,
            carbs: newCarbs,
            date: typeof newEntryDate === 'string' ? newEntryDate : undefined,
          },
          tx,
        );
      } else if (calDelta || protDelta || fatDelta || carbsDelta) {
        await this.dailySummaryService.adjust(
          userId,
          {
            calories: calDelta,
            protein: protDelta,
            fat: fatDelta,
            carbs: carbsDelta,
            date: typeof newEntryDate === 'string' ? newEntryDate : undefined,
          },
          tx,
        );
      }

      if (data.categoryName !== undefined && newFoodId) {
        const [food] = await tx
          .select()
          .from(foods)
          .where(eq(foods.id, newFoodId))
          .limit(1);

        // Never alter a shared catalog product. A forked or user-owned food
        // may either receive a category name or be explicitly uncategorized.
        if (food && food.source === 'user' && food.createdBy === userId) {
          if (data.categoryName === null) {
            await tx
              .update(foods)
              .set({ categoryId: null })
              .where(eq(foods.id, newFoodId));
          } else {
            // Same resolution as on create, so a named category is either an
            // existing visible one or a fresh personal one.
            const categoryId = await this.resolveCategory(
              tx,
              userId,
              data.categoryName,
            );

            if (categoryId) {
              await tx
                .update(foods)
                .set({ categoryId })
                .where(eq(foods.id, newFoodId));
            }
          }
        }
      }
    });

    const [updated] = await this.db
      .select()
      .from(foodEntries)
      .where(eq(foodEntries.id, id))
      .limit(1);

    return updated;
  }

  /**
   * A cursor is tied to one sort order. Keeping the last sort value and id
   * avoids duplicates and gaps when products are added while the user scrolls.
   */
  private decodeManagerCursor(
    encoded: string | undefined,
    query: Pick<
      ManagerFoodsQueryDto,
      'categoryId' | 'uncategorized' | 'scope' | 'sort'
    >,
  ): { value: string; id: string } | undefined {
    if (!encoded) return undefined;

    try {
      const parsed: unknown = JSON.parse(
        Buffer.from(encoded, 'base64url').toString('utf8'),
      );
      if (
        typeof parsed !== 'object' ||
        parsed === null ||
        !('sort' in parsed) ||
        !('scope' in parsed) ||
        !('categoryId' in parsed) ||
        !('uncategorized' in parsed) ||
        !('value' in parsed) ||
        !('id' in parsed) ||
        (parsed as { sort: unknown }).sort !== query.sort ||
        (parsed as { scope: unknown }).scope !== query.scope ||
        (parsed as { categoryId: unknown }).categoryId !==
          (query.categoryId ?? null) ||
        (parsed as { uncategorized: unknown }).uncategorized !==
          query.uncategorized ||
        typeof (parsed as { value: unknown }).value !== 'string' ||
        typeof (parsed as { id: unknown }).id !== 'string' ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
          (parsed as { id: string }).id,
        )
      ) {
        throw new Error('Invalid cursor');
      }

      const cursor = parsed as { value: string; id: string };
      if (query.sort === 'recentlyAdded' || query.sort === 'oldestFirst') {
        if (Number.isNaN(Date.parse(cursor.value))) {
          throw new Error('Invalid cursor timestamp');
        }
      }

      return cursor;
    } catch {
      throw new BadRequestException('Invalid manager catalog cursor');
    }
  }

  private encodeManagerCursor(
    query: Pick<
      ManagerFoodsQueryDto,
      'categoryId' | 'uncategorized' | 'scope' | 'sort'
    >,
    value: string,
    id: string,
  ): string {
    return Buffer.from(
      JSON.stringify({
        sort: query.sort,
        scope: query.scope,
        categoryId: query.categoryId ?? null,
        uncategorized: query.uncategorized,
        value,
        id,
      }),
    ).toString('base64url');
  }

  private managerScopeClause(
    scope: ManagerFoodsQueryDto['scope'],
    userId: string,
  ): SQL {
    switch (scope) {
      case 'personal':
        return and(eq(foods.source, 'user'), eq(foods.createdBy, userId))!;
      case 'system':
        return sql`${foods.source} IN ('system', 'usda')`;
      case 'all':
        return this.visibilityClause(userId)!;
    }
  }

  /**
   * Flat, server-filtered catalog for the manager. Unlike the legacy grouped
   * endpoint, every page carries enough metadata to render chips and summary
   * statistics without downloading the full catalog.
   */
  async getManagerFoods(query: ManagerFoodsQueryDto, userId: string) {
    const { categoryId, uncategorized, scope, sort, limit } = query;
    const scopeClause = this.managerScopeClause(scope, userId);
    const cursor = this.decodeManagerCursor(query.cursor, query);
    const conditions: SQL[] = [scopeClause];

    if (uncategorized) {
      conditions.push(isNull(foods.categoryId));
    } else if (categoryId) {
      conditions.push(eq(foods.categoryId, categoryId));
    }

    if (cursor) {
      const cursorCondition = (() => {
        switch (sort) {
          case 'recentlyAdded': {
            const value = new Date(cursor.value);
            return or(
              lt(foods.createdAt, value),
              and(eq(foods.createdAt, value), lt(foods.id, cursor.id)),
            );
          }
          case 'oldestFirst': {
            const value = new Date(cursor.value);
            return or(
              gt(foods.createdAt, value),
              and(eq(foods.createdAt, value), gt(foods.id, cursor.id)),
            );
          }
          case 'nameAscending':
            return or(
              sql`lower(${foods.name}) > ${cursor.value}`,
              and(
                eq(sql`lower(${foods.name})`, cursor.value),
                gt(foods.id, cursor.id),
              ),
            );
          case 'nameDescending':
            return or(
              sql`lower(${foods.name}) < ${cursor.value}`,
              and(
                eq(sql`lower(${foods.name})`, cursor.value),
                lt(foods.id, cursor.id),
              ),
            );
        }
      })();

      conditions.push(cursorCondition!);
    }

    const orderBy = (() => {
      switch (sort) {
        case 'recentlyAdded':
          return [desc(foods.createdAt), desc(foods.id)] as const;
        case 'oldestFirst':
          return [asc(foods.createdAt), asc(foods.id)] as const;
        case 'nameAscending':
          return [asc(sql`lower(${foods.name})`), asc(foods.id)] as const;
        case 'nameDescending':
          return [desc(sql`lower(${foods.name})`), desc(foods.id)] as const;
      }
    })();

    const rows = await this.db
      .select({
        food: foods,
        categoryName: foodCategories.name,
        categoryIcon: foodCategories.icon,
        nameSort: sql<string>`lower(${foods.name})`,
      })
      .from(foods)
      .leftJoin(foodCategories, eq(foods.categoryId, foodCategories.id))
      .where(and(...conditions))
      .orderBy(...orderBy)
      .limit(limit + 1);

    const hasMore = rows.length > limit;
    const pageRows = hasMore ? rows.slice(0, limit) : rows;
    const last = pageRows.at(-1);
    const nextCursor = last
      ? this.encodeManagerCursor(
          query,
          sort === 'recentlyAdded' || sort === 'oldestFirst'
            ? last.food.createdAt.toISOString()
            : last.nameSort,
          last.food.id,
        )
      : null;

    const [summary] = await this.db
      .select({
        total: sql<number>`count(${foods.id})::int`,
        personal: sql<number>`count(${foods.id}) filter (where ${foods.source} = 'user')::int`,
        system: sql<number>`count(${foods.id}) filter (where ${foods.source} IN ('system', 'usda'))::int`,
        uncategorized: sql<number>`count(${foods.id}) filter (where ${foods.categoryId} IS NULL)::int`,
      })
      .from(foods)
      .where(scopeClause);

    const categoryCounts = await this.db
      .select({
        id: foods.categoryId,
        count: sql<number>`count(${foods.id})::int`,
      })
      .from(foods)
      .where(and(scopeClause, sql`${foods.categoryId} IS NOT NULL`))
      .groupBy(foods.categoryId);

    return {
      foods: pageRows.map(({ food, categoryName, categoryIcon }) => ({
        ...food,
        categoryName,
        categoryIcon,
      })),
      page: {
        nextCursor: hasMore ? nextCursor : null,
        hasMore,
        total: summary?.total ?? 0,
      },
      facets: {
        total: summary?.total ?? 0,
        personal: summary?.personal ?? 0,
        system: summary?.system ?? 0,
        uncategorized: summary?.uncategorized ?? 0,
        categories: categoryCounts
          .filter((category) => category.id !== null)
          .map((category) => ({ id: category.id!, count: category.count })),
      },
    };
  }

  async bulkUpdateCategory(userId: string, data: BulkUpdateFoodCategoryDto) {
    return this.db.transaction(async (tx) => {
      const { foodIds, categoryId } = data;

      // Only personal foods can be modified.
      const ownedFoods = await tx
        .select({ id: foods.id })
        .from(foods)
        .where(
          and(
            inArray(foods.id, foodIds),
            eq(foods.source, 'user'),
            eq(foods.createdBy, userId),
          ),
        );

      if (ownedFoods.length !== foodIds.length) {
        throw new NotFoundException('One or more foods not found');
      }

      // A shared category or the user's own category is allowed.
      if (categoryId !== null) {
        await this.assertVisibleCategory(tx, userId, categoryId);
      }

      const updated = await tx
        .update(foods)
        .set({
          categoryId,
          updatedAt: new Date(),
        })
        .where(
          and(
            inArray(foods.id, foodIds),
            eq(foods.source, 'user'),
            eq(foods.createdBy, userId),
          ),
        )
        .returning({ id: foods.id });

      if (updated.length !== foodIds.length) {
        throw new NotFoundException('One or more foods not found');
      }

      return {
        updatedCount: updated.length,
        foodIds: updated.map((food) => food.id),
        categoryId,
      };
    });
  }

  // ── Food Categories ──────────────────────────────────────────

  /**
   * The count is computed from the foods the caller can see, not stored on the
   * category row. Every category response goes through this query so GET and
   * PATCH keep the same shape.
   */
  private categoryWithCountQuery(userId: string) {
    return this.db
      .select({
        category: foodCategories,
        foodCount: sql<number>`count(${foods.id})::int`,
      })
      .from(foodCategories)
      .leftJoin(
        foods,
        and(
          eq(foods.categoryId, foodCategories.id),
          this.visibilityClause(userId),
        ),
      )
      .groupBy(foodCategories.id);
  }

  /** Shared catalog categories plus the ones owned by the caller. */
  async getCategories(userId: string) {
    const rows = await this.categoryWithCountQuery(userId)
      .where(this.categoryVisibilityClause(userId))
      .orderBy(foodCategories.name);

    return rows.map(({ category, foodCount }) => ({
      ...category,
      foodCount,
    }));
  }

  async createCategory(userId: string, data: CreateFoodCategoryDto) {
    const name = this.normalizeCategoryName(data.name);

    // A name already taken in either scope would put two look-alike entries in
    // the list the user sees, so both cases are rejected.
    const [clash] = await this.db
      .select({ id: foodCategories.id })
      .from(foodCategories)
      .where(
        and(
          this.categoryNameClause(name),
          this.categoryVisibilityClause(userId),
        ),
      )
      .limit(1);

    if (clash) throw this.duplicateCategoryProblem(name);

    try {
      const [category] = await this.db
        .insert(foodCategories)
        .values({ name, icon: data.icon, color: data.color, createdBy: userId })
        .returning();

      return category;
    } catch (error) {
      // Two clients can pass the check above at the same time. The unique
      // index is the source of truth, and a collision is still a name clash.
      if (this.isUniqueViolation(error)) {
        throw this.duplicateCategoryProblem(name);
      }
      throw error;
    }
  }

  async updateCategory(
    userId: string,
    id: string,
    data: UpdateFoodCategoryDto,
  ) {
    // Same rule as on delete: a system or foreign category must be
    // indistinguishable from a missing one, so ownership is verified before
    // the name clash is even considered.
    const [owned] = await this.db
      .select({ id: foodCategories.id })
      .from(foodCategories)
      .where(this.categoryOwnershipClause(userId, id))
      .limit(1);

    if (!owned) throw new NotFoundException('Category not found');

    const patch: { name?: string; icon?: string | null; color?: string } = {};

    if (data.name !== undefined) {
      const name = this.normalizeCategoryName(data.name);

      const [clash] = await this.db
        .select({ id: foodCategories.id })
        .from(foodCategories)
        .where(
          and(
            this.categoryNameClause(name),
            this.categoryVisibilityClause(userId),
            ne(foodCategories.id, id),
          ),
        )
        .limit(1);

      if (clash) throw this.duplicateCategoryProblem(name);

      patch.name = name;
    }

    if (data.icon !== undefined) patch.icon = data.icon;

    // The database keeps a non-null color so every category has a predictable
    // UI fallback. A PATCH with `null` clears a custom color back to default.
    if (data.color !== undefined) patch.color = data.color ?? '#10B981';

    try {
      const [updated] = await this.db
        .update(foodCategories)
        .set(patch)
        .where(this.categoryOwnershipClause(userId, id))
        .returning();

      if (!updated) throw new NotFoundException('Category not found');

      // UPDATE ... RETURNING cannot include the computed count, so read the
      // updated category back with the same aggregation getCategories() uses.
      const [withCount] = await this.categoryWithCountQuery(userId)
        .where(this.categoryOwnershipClause(userId, id))
        .limit(1);

      if (!withCount) throw new NotFoundException('Category not found');

      return { ...withCount.category, foodCount: withCount.foodCount };
    } catch (error) {
      if (patch.name && this.isUniqueViolation(error)) {
        throw this.duplicateCategoryProblem(patch.name);
      }
      throw error;
    }
  }

  async removeCategory(userId: string, id: string) {
    // Ownership is checked first so a system category and someone else's look
    // exactly like a missing one.
    const [owned] = await this.db
      .select({ id: foodCategories.id })
      .from(foodCategories)
      .where(this.categoryOwnershipClause(userId, id))
      .limit(1);

    if (!owned) throw new NotFoundException('Category not found');

    // foods.categoryId is declared with ON DELETE SET NULL. Deleting a
    // personal category therefore keeps the user's foods and nutrition data,
    // while making those foods uncategorized.
    const [deleted] = await this.db
      .delete(foodCategories)
      .where(this.categoryOwnershipClause(userId, id))
      .returning();

    if (!deleted) throw new NotFoundException('Category not found');

    return deleted;
  }

  // ── Food Catalog ──────────────────────────────────────────────

  async search(query: SearchFoodQueryDto, userId?: string) {
    const { q, limit, offset } = query;

    // Extract weight from the string (hint for the client)
    const weightMatch = q.match(/(\d+([.,]\d+)?)\s*(g|kg|ml|l|oz|lb)\b/i);
    let suggestedGrams: number | null = null;
    let suggestedUnit: string | null = null;

    if (weightMatch?.[1]) {
      const value = parseFloat(weightMatch[1].replace(',', '.'));
      const rawUnit = (weightMatch[3] ?? '').toLowerCase();

      const unitMap: Record<string, { mul: number; display: string }> = {
        g: { mul: 1, display: 'g' },
        kg: { mul: 1000, display: 'g' },
        ml: { mul: 1, display: 'ml' },
        l: { mul: 1000, display: 'ml' },
        oz: { mul: 28.35, display: 'g' },
        lb: { mul: 453.6, display: 'g' },
      };

      const conversion = unitMap[rawUnit];
      if (conversion) {
        suggestedGrams = roundGrams(value * conversion.mul);
        suggestedUnit = conversion.display;
      }
    }

    // Clean query (weight is stripped from the search)
    const cleanQuery = q
      .toLowerCase()
      .trim()
      .replace(/\b\d+([.,]\d+)?\s?(g|kg|ml|l|oz|lb)\b/gi, '')
      .replace(/[^\p{L}\p{N}\s]/gu, ' ')
      .replace(/\s+/g, ' ')
      .trim();

    const required = offset + limit + FoodService.PRELOAD_PAGE_SIZE;
    const full = await this.buildSearchResults(cleanQuery, userId, required);

    const total = full.length;
    const hasMore = offset + limit < total;
    const foods = full.slice(offset, offset + limit);

    return {
      foods,
      suggestedGrams,
      suggestedUnit,
      total,
      offset,
      limit,
      hasMore,
    };
  }

  /** Full ranked list; fetches more from USDA when local results are few */
  private async buildSearchResults(
    cleanQuery: string,
    userId?: string,
    required = 40,
  ): Promise<OFProduct[]> {
    const term = `%${cleanQuery}%`;
    const visibilityClause = userId
      ? or(
          sql`${foods.source} IN ('usda', 'system')`,
          and(eq(foods.source, 'user'), eq(foods.createdBy, userId)),
        )
      : sql`${foods.source} IN ('usda', 'system')`;

    const localRows = await this.db
      .select({
        food: foods,
        categoryName: foodCategories.name,
      })
      .from(foods)
      .leftJoin(foodCategories, eq(foods.categoryId, foodCategories.id))
      .where(
        and(
          visibilityClause,
          or(
            sql`to_tsvector('simple', ${foods.name}) @@ plainto_tsquery('simple', ${cleanQuery})`,
            sql`${foods.name} ILIKE ${term}`,
            sql`${foods.barcode} LIKE ${term}`,
          ),
        ),
      );

    const localIds = localRows.map((r) => r.food.id);

    const localServings = localIds.length
      ? await this.db
          .select()
          .from(foodServings)
          .where(
            and(
              inArray(foodServings.foodId, localIds),
              this.servingVisibilityClause(userId),
            ),
          )
      : [];

    // How often this user picks each item — used for ranking
    const freqMap = new Map<string, number>();
    if (userId && localIds.length) {
      const stats = await this.db
        .select({
          foodId: userFoodStats.foodId,
          frequency: userFoodStats.frequency,
        })
        .from(userFoodStats)
        .where(
          and(
            eq(userFoodStats.userId, userId),
            inArray(userFoodStats.foodId, localIds),
          ),
        );
      for (const s of stats) freqMap.set(s.foodId, s.frequency ?? 0);
    }

    const local: OFProduct[] = localRows.map((row) => {
      const f = row.food;
      return {
        id: f.id,
        name: f.name,
        brand: f.brand,
        categoryName: row.categoryName ?? null,
        categoryId: f.categoryId,
        caloriesPer100g: f.caloriesPer100g,
        proteinPer100g: f.proteinPer100g ?? 0,
        fatPer100g: f.fatPer100g ?? 0,
        carbsPer100g: f.carbsPer100g ?? 0,
        barcode: f.barcode,
        imageUrl: f.imageUrl,
        source: f.source,
        createdBy: f.createdBy,
        createdAt:
          f.createdAt instanceof Date
            ? f.createdAt.toISOString()
            : String(f.createdAt),
        updatedAt:
          f.updatedAt instanceof Date
            ? f.updatedAt.toISOString()
            : String(f.updatedAt),
        frequency: freqMap.get(f.id) ?? 0,
        servings: localServings
          .filter((s) => s.foodId === f.id)
          .map((s) => ({
            id: s.id,
            foodId: s.foodId,
            name: s.name,
            grams: s.grams,
            createdAt:
              s.createdAt instanceof Date ? s.createdAt.toISOString() : null,
          })),
      };
    });

    // Rank the DB results
    const localRanked = this.rank(local, cleanQuery, userId);
    const enoughLocal = localRanked.length >= required;

    if (enoughLocal) {
      return localRanked;
    }

    // USDA is optional enrichment. A shared deadline covers both queueing and
    // network work, so an unavailable third party never makes food search slow.
    const [srLegacyRes, brandedRes] =
      await this.searchUSDAWithinDeadline(cleanQuery);

    const srItems: OFProduct[] =
      srLegacyRes.status === 'fulfilled' ? srLegacyRes.value : [];
    const brandedItems: OFProduct[] =
      brandedRes.status === 'fulfilled' ? brandedRes.value : [];

    const allUsda = [...srItems, ...brandedItems];

    // Dedup (locals go before external results)
    const merged = [...localRanked, ...allUsda];
    const deduped = this.deduplicate(merged);

    return this.rank(deduped, cleanQuery, userId);
  }

  private normalize(name: string): string {
    if (this.normalizeCache.has(name)) return this.normalizeCache.get(name)!;

    const result = name
      .toLowerCase()
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .replace(/\([^)]*\)/g, '')
      .replace(/\[[^\]]*]/g, '')
      .replace(/\b\d+([.,]\d+)?\s?(g|kg|ml|l|oz|lb)\b/g, '')
      .replace(
        /\b(organic|bio|fresh|natural|premium|classic|original|traditional|pure|real|whole|light|extra|aged|mild|mature|smoked)\b/g,
        '',
      )
      .replace(/[^a-z0-9\s]/g, ' ')
      .replace(/\s+/g, ' ')
      .trim();

    this.normalizeCache.set(name, result);
    if (this.normalizeCache.size > this.NORMALIZE_CACHE_MAX) {
      const firstKey = this.normalizeCache.keys().next().value;
      if (firstKey) this.normalizeCache.delete(firstKey);
    }
    return result;
  }

  private normalizeKey(name: string): string {
    return this.normalize(name)
      .replace(/\b(cheese|food|product|pack|piece|slices|slice|block)\b/g, '')
      .replace(/\s+/g, ' ')
      .trim();
  }

  private tokenize(name: string): Set<string> {
    return new Set(
      this.normalize(name)
        .split(/\s+/)
        .filter((t) => t.length > 2),
    );
  }

  private usdaQueue: Promise<void> = Promise.resolve();

  private async searchUSDAWithinDeadline(
    query: string,
  ): Promise<
    [PromiseSettledResult<OFProduct[]>, PromiseSettledResult<OFProduct[]>]
  > {
    const signal = AbortSignal.timeout(env.USDA_SEARCH_TIMEOUT_MS);
    const searches = Promise.allSettled([
      this.searchUSDA(query, 25, 'SR Legacy', signal),
      this.searchUSDA(query, 25, 'Branded', signal),
    ]);

    try {
      return await Promise.race([
        searches,
        new Promise<never>((_resolve, reject) => {
          signal.addEventListener('abort', () => reject(signal.reason), {
            once: true,
          });
        }),
      ]);
    } catch {
      return [
        { status: 'rejected', reason: signal.reason },
        { status: 'rejected', reason: signal.reason },
      ];
    }
  }

  private async rateLimitedFetch(
    url: string,
    signal: AbortSignal,
  ): Promise<Response> {
    const previous = this.usdaQueue;
    const queued = previous.then(async () => {
      if (signal.aborted) throw signal.reason;
      await this.delayWithSignal(250, signal);
      return fetch(url, { signal });
    });

    // Keep the rate-limit queue alive after an external failure or timeout.
    this.usdaQueue = queued.then(
      () => undefined,
      () => undefined,
    );
    return queued;
  }

  private delayWithSignal(milliseconds: number, signal: AbortSignal) {
    return new Promise<void>((resolve, reject) => {
      const timer = setTimeout(resolve, milliseconds);
      signal.addEventListener(
        'abort',
        () => {
          clearTimeout(timer);
          reject(signal.reason);
        },
        { once: true },
      );
    });
  }

  private async searchUSDA(
    query: string,
    pageSize: number,
    dataType: string,
    signal: AbortSignal,
  ): Promise<OFProduct[]> {
    const cacheKey = this.usdaCacheKey(query, dataType);
    const cached = await this.redis.get(cacheKey);
    if (cached) {
      const products = this.parseCachedUSDA(cached);
      if (products) return products;
      await this.redis.delete(cacheKey);
    }

    const url = new URL('https://api.nal.usda.gov/fdc/v1/foods/search');
    url.searchParams.set('api_key', env.USDA_API_KEY);
    url.searchParams.set('query', query);
    url.searchParams.set('pageSize', String(pageSize));
    url.searchParams.set('dataType', dataType);

    const res = await this.rateLimitedFetch(url.toString(), signal);
    if (!res.ok) {
      console.error(
        `[USDA] ${dataType} returned ${res.status}: ${res.statusText}`,
      );
      return [];
    }

    const body = (await res.json()) as {
      foods?: Array<{
        fdcId: number;
        description: string;
        foodNutrients?: Array<{
          nutrientId: number;
          value?: number;
        }>;
        gtinUpc?: string;
        brandName?: string;
        brandOwner?: string;
        foodCategory?: string;
      }>;
    };

    if (!body.foods?.length) return [];

    const products = body.foods
      .filter((f) => f.description)
      .map((f) => ({
        id: '',
        name: f.description.slice(0, 255),
        brand: f.brandName ?? f.brandOwner ?? null,
        categoryName: f.foodCategory ?? null,
        categoryId: null,
        caloriesPer100g: this.extractNutrient(f.foodNutrients, 1008),
        proteinPer100g: this.extractNutrient(f.foodNutrients, 1003),
        fatPer100g: this.extractNutrient(f.foodNutrients, 1004),
        carbsPer100g: this.extractNutrient(f.foodNutrients, 1005),
        barcode: f.gtinUpc ?? null,
        imageUrl: null,
        source: dataType === 'SR Legacy' ? 'usda_sr' : 'usda',
        createdBy: null,
        createdAt: new Date().toISOString(),
        updatedAt: new Date().toISOString(),
      }));

    await this.redis.set(
      cacheKey,
      JSON.stringify(products),
      env.USDA_SEARCH_CACHE_TTL_MS,
    );
    return products;
  }

  private usdaCacheKey(query: string, dataType: string) {
    return `nutriflow:usda-search:v1:${encodeURIComponent(query)}:${encodeURIComponent(dataType)}`;
  }

  private parseCachedUSDA(value: string): OFProduct[] | null {
    try {
      const parsed: unknown = JSON.parse(value);
      if (
        !Array.isArray(parsed) ||
        !parsed.every(
          (item) =>
            typeof item === 'object' &&
            item !== null &&
            typeof item.name === 'string' &&
            typeof item.source === 'string',
        )
      ) {
        return null;
      }
      return parsed as OFProduct[];
    } catch {
      return null;
    }
  }

  private extractNutrient(
    nutrients: Array<{ nutrientId: number; value?: number }> | undefined,
    id: number,
  ): number {
    return roundNutrition(
      nutrients?.find((n) => n.nutrientId === id)?.value ?? 0,
    );
  }

  async getPopular(userId: string) {
    const results = await this.db
      .select({
        food: foods,
        frequency: userFoodStats.frequency,
      })
      .from(userFoodStats)
      .where(eq(userFoodStats.userId, userId))
      .innerJoin(foods, eq(userFoodStats.foodId, foods.id))
      .orderBy(desc(userFoodStats.frequency))
      .limit(20);

    return results.map((r) => r.food);
  }

  async getByBarcode(barcode: string, userId: string) {
    const [food] = await this.db
      .select()
      .from(foods)
      .where(and(eq(foods.barcode, barcode), this.visibilityClause(userId)))
      .orderBy(
        sql`CASE WHEN ${foods.source} = 'user' AND ${foods.createdBy} = ${userId} THEN 0 ELSE 1 END`,
      )
      .limit(1);

    if (!food) return null;

    const servings = await this.listServings(food.id, userId);

    return { ...food, servings };
  }

  async getById(id: string, userId: string) {
    const food = await this.findVisibleFood(id, userId);
    if (!food) throw new NotFoundException('Food not found');

    const servings = await this.listServings(id, userId);

    return { ...food, servings };
  }

  // ── Servings (portions of a product) ─────────────────────────

  /** Returns every reusable serving owned by the current user and its foods. */
  async listPersonalServings(userId: string) {
    const rows = await this.db
      .select({
        id: personalServingTemplates.id,
        name: personalServingTemplates.name,
        grams: personalServingTemplates.grams,
        createdAt: personalServingTemplates.createdAt,
        foodId: foods.id,
        foodName: foods.name,
        foodImageUrl: foods.imageUrl,
      })
      .from(personalServingTemplates)
      .leftJoin(
        personalServingFoodLinks,
        eq(personalServingFoodLinks.servingId, personalServingTemplates.id),
      )
      .leftJoin(foods, eq(personalServingFoodLinks.foodId, foods.id))
      .where(eq(personalServingTemplates.createdBy, userId))
      .orderBy(personalServingTemplates.name, personalServingTemplates.grams);

    const templates = new Map<
      string,
      {
        id: string;
        name: string;
        grams: number;
        createdAt: Date;
        foods: Array<{ id: string; name: string; imageUrl: string | null }>;
      }
    >();

    for (const row of rows) {
      let template = templates.get(row.id);
      if (!template) {
        template = {
          id: row.id,
          name: row.name,
          grams: row.grams,
          createdAt: row.createdAt,
          foods: [],
        };
        templates.set(row.id, template);
      }

      if (row.foodId && row.foodName) {
        template.foods.push({
          id: row.foodId,
          name: row.foodName,
          imageUrl: row.foodImageUrl,
        });
      }
    }

    return Array.from(templates.values());
  }

  private async assertPersonalServingOwner(userId: string, servingId: string) {
    const [serving] = await this.db
      .select({ id: personalServingTemplates.id })
      .from(personalServingTemplates)
      .where(
        and(
          eq(personalServingTemplates.id, servingId),
          eq(personalServingTemplates.createdBy, userId),
        ),
      )
      .limit(1);

    if (!serving) throw new NotFoundException('Serving not found');
  }

  private async personalServingById(userId: string, servingId: string) {
    const servings = await this.listPersonalServings(userId);
    const serving = servings.find((item) => item.id === servingId);
    if (!serving) throw new NotFoundException('Serving not found');
    return serving;
  }

  /**
   * A portion name is what the person sees and picks, so it must be unambiguous
   * in the namespace they can see: their own portions and the catalog portions
   * of every food the portion is attached to. Comparison is case-insensitive
   * and ignores surrounding spaces because "Bowl", "bowl " and "bowl" are the
   * same portion to a person.
   */
  private async assertServingNameAvailable(
    userId: string,
    name: string,
    options: { foodId?: string; excludeServingId?: string } = {},
    executor: Db | Transaction = this.db,
  ) {
    const normalized = name.trim();

    const [duplicate] = await executor
      .select({ id: personalServingTemplates.id })
      .from(personalServingTemplates)
      .where(
        and(
          eq(personalServingTemplates.createdBy, userId),
          sql`lower(trim(${personalServingTemplates.name})) = lower(trim(${normalized}))`,
          ...(options.excludeServingId
            ? [ne(personalServingTemplates.id, options.excludeServingId)]
            : []),
        ),
      )
      .limit(1);
    if (duplicate) {
      throw new ConflictException('A portion with this name already exists');
    }

    const foodIds = new Set<string>();
    if (options.foodId) foodIds.add(options.foodId);

    if (options.excludeServingId) {
      const links = await executor
        .select({ foodId: personalServingFoodLinks.foodId })
        .from(personalServingFoodLinks)
        .where(
          eq(personalServingFoodLinks.servingId, options.excludeServingId),
        );
      for (const link of links) foodIds.add(link.foodId);
    }

    if (foodIds.size === 0) return;

    await this.assertNoSystemServingConflict(executor, foodIds, normalized);
  }

  /**
   * A personal portion must not shadow or duplicate a catalog portion of any
   * food it is attached to, otherwise the person sees two identical names.
   */
  private async assertNoSystemServingConflict(
    executor: Db | Transaction,
    foodIds: Iterable<string>,
    name: string,
  ) {
    const ids = [...foodIds];
    if (ids.length === 0) return;

    const [systemConflict] = await executor
      .select({ id: foodServings.id })
      .from(foodServings)
      .where(
        and(
          inArray(foodServings.foodId, ids),
          eq(foodServings.source, SERVING_SOURCE_SYSTEM),
          sql`lower(trim(${foodServings.name})) = lower(trim(${name.trim()}))`,
        ),
      )
      .limit(1);
    if (systemConflict) {
      throw new ConflictException('A portion with this name already exists');
    }
  }

  /**
   * Personal portions are reusable across foods. When the same portion is
   * created again for another food (for example the automatic `serving (40g)`),
   * reuse the existing template and link it instead of creating a duplicate
   * name. A same-name template with a different weight is ambiguous, so it is a
   * conflict rather than silently changing an existing portion.
   */
  private async ensurePersonalServingLink(
    executor: Db | Transaction,
    userId: string,
    foodId: string,
    name: string,
    grams: number,
  ): Promise<string> {
    const normalized = name.trim();
    const findExisting = () =>
      executor
        .select({
          id: personalServingTemplates.id,
          grams: personalServingTemplates.grams,
        })
        .from(personalServingTemplates)
        .where(
          and(
            eq(personalServingTemplates.createdBy, userId),
            sql`lower(trim(${personalServingTemplates.name})) = lower(trim(${normalized}))`,
          ),
        )
        .limit(1);

    let [existing] = await findExisting();
    let servingId = existing?.id;

    if (existing && roundGrams(existing.grams) !== roundGrams(grams)) {
      throw new ConflictException('A portion with this name already exists');
    }

    if (!servingId) {
      const [created] = await executor
        .insert(personalServingTemplates)
        .values({ name: normalized, grams, createdBy: userId })
        .onConflictDoNothing()
        .returning({ id: personalServingTemplates.id });

      if (created) {
        servingId = created.id;
      } else {
        // Another request inserted the same name between our lookup and this
        // insert. Re-read the row the unique index protected for us.
        [existing] = await findExisting();
        if (!existing) throw new Error('Failed to create serving');
        if (roundGrams(existing.grams) !== roundGrams(grams)) {
          throw new ConflictException(
            'A portion with this name already exists',
          );
        }
        servingId = existing.id;
      }
    }

    await executor
      .insert(personalServingFoodLinks)
      .values({ servingId, foodId })
      .onConflictDoNothing();

    return servingId;
  }

  async createPersonalServing(userId: string, data: CreatePersonalServingDto) {
    const servingId = await this.db.transaction(async (tx) => {
      await this.assertServingNameAvailable(
        userId,
        data.name,
        { foodId: data.foodId },
        tx,
      );

      let serving: { id: string } | undefined;
      try {
        [serving] = await tx
          .insert(personalServingTemplates)
          .values({
            name: data.name.trim(),
            grams: data.grams,
            createdBy: userId,
          })
          .returning({ id: personalServingTemplates.id });
      } catch (error) {
        // The check above returns the friendly error in the common case; the
        // unique index catches a concurrent create with the same name.
        if (this.isUniqueViolation(error)) {
          throw new ConflictException(
            'A portion with this name already exists',
          );
        }
        throw error;
      }

      if (!serving) throw new Error('Failed to create serving');

      if (data.foodId) {
        const food = await this.findVisibleFood(data.foodId, userId, tx);
        if (!food) throw new NotFoundException('Food not found');

        await tx
          .insert(personalServingFoodLinks)
          .values({ servingId: serving.id, foodId: data.foodId })
          .onConflictDoNothing();
      }

      return serving.id;
    });

    return this.personalServingById(userId, servingId);
  }

  async updatePersonalServing(
    userId: string,
    servingId: string,
    data: UpdatePersonalServingDto,
  ) {
    await this.assertPersonalServingOwner(userId, servingId);

    if (data.name !== undefined) {
      await this.assertServingNameAvailable(
        userId,
        data.name,
        { excludeServingId: servingId },
        this.db,
      );
    }

    try {
      await this.db
        .update(personalServingTemplates)
        .set({
          ...(data.name !== undefined ? { name: data.name.trim() } : {}),
          ...(data.grams !== undefined ? { grams: data.grams } : {}),
        })
        .where(eq(personalServingTemplates.id, servingId));
    } catch (error) {
      if (this.isUniqueViolation(error)) {
        throw new ConflictException('A portion with this name already exists');
      }
      throw error;
    }

    return this.personalServingById(userId, servingId);
  }

  async deletePersonalServing(userId: string, servingId: string) {
    await this.assertPersonalServingOwner(userId, servingId);
    await this.db
      .delete(personalServingTemplates)
      .where(eq(personalServingTemplates.id, servingId));
    return { id: servingId };
  }

  async linkPersonalServingFood(
    userId: string,
    servingId: string,
    foodId: string,
  ) {
    await this.assertPersonalServingOwner(userId, servingId);
    const food = await this.findVisibleFood(foodId, userId);
    if (!food) throw new NotFoundException('Food not found');

    const [serving] = await this.db
      .select({ name: personalServingTemplates.name })
      .from(personalServingTemplates)
      .where(eq(personalServingTemplates.id, servingId))
      .limit(1);
    if (!serving) throw new NotFoundException('Serving not found');

    // The same portion can be shared with another food only if that food does
    // not already expose a catalog portion with this name.
    await this.assertNoSystemServingConflict(this.db, [foodId], serving.name);

    await this.db
      .insert(personalServingFoodLinks)
      .values({ servingId, foodId })
      .onConflictDoNothing();

    return this.personalServingById(userId, servingId);
  }

  async unlinkPersonalServingFood(
    userId: string,
    servingId: string,
    foodId: string,
  ) {
    await this.assertPersonalServingOwner(userId, servingId);
    const [deleted] = await this.db
      .delete(personalServingFoodLinks)
      .where(
        and(
          eq(personalServingFoodLinks.servingId, servingId),
          eq(personalServingFoodLinks.foodId, foodId),
        ),
      )
      .returning({ foodId: personalServingFoodLinks.foodId });

    if (!deleted) throw new NotFoundException('Serving link not found');
    return { servingId, foodId };
  }

  /** Adds a reusable personal portion and attaches it to this product. */
  async addServing(
    userId: string,
    foodId: string,
    data: CreateFoodServingDto,
  ): Promise<FoodServing> {
    const serving = await this.createPersonalServing(userId, {
      ...data,
      foodId,
    });
    return {
      id: serving.id,
      foodId,
      name: serving.name,
      grams: serving.grams,
      source: SERVING_SOURCE_USER,
      createdBy: userId,
      createdAt: serving.createdAt,
    };
  }

  async updateServing(
    userId: string,
    foodId: string,
    servingId: string,
    data: UpdateFoodServingDto,
  ): Promise<FoodServing> {
    const linked = await this.db
      .select({ servingId: personalServingFoodLinks.servingId })
      .from(personalServingFoodLinks)
      .innerJoin(
        personalServingTemplates,
        eq(personalServingFoodLinks.servingId, personalServingTemplates.id),
      )
      .where(
        and(
          eq(personalServingFoodLinks.servingId, servingId),
          eq(personalServingFoodLinks.foodId, foodId),
          eq(personalServingTemplates.createdBy, userId),
        ),
      )
      .limit(1);
    if (!linked[0]) throw new NotFoundException('Serving not found');

    const serving = await this.updatePersonalServing(userId, servingId, data);
    return {
      id: serving.id,
      foodId,
      name: serving.name,
      grams: serving.grams,
      source: SERVING_SOURCE_USER,
      createdBy: userId,
      createdAt: serving.createdAt,
    };
  }

  async removeServing(userId: string, foodId: string, servingId: string) {
    await this.unlinkPersonalServingFood(userId, servingId, foodId);
    return { id: servingId };
  }

  async createFood(userId: string, data: CreateFoodDto) {
    const result = await this.db.transaction(async (tx) => {
      if (data.categoryId) {
        await this.assertVisibleCategory(tx, userId, data.categoryId);
      }

      const [food] = await tx
        .insert(foods)
        .values({
          name: data.name,
          categoryId: data.categoryId,
          caloriesPer100g: data.caloriesPer100g,
          proteinPer100g: data.proteinPer100g ?? 0,
          fatPer100g: data.fatPer100g ?? 0,
          carbsPer100g: data.carbsPer100g ?? 0,
          barcode: data.barcode,
          imageUrl: data.imageUrl,
          source: 'user',
          createdBy: userId,
        })
        .returning();

      if (!food) throw new Error('Failed to create food');

      if (data.servings?.length) {
        // Reuse an existing portion with the same name and weight (for example
        // "slice (30g)" already used by another product) and only link it.
        for (const serving of data.servings) {
          await this.ensurePersonalServingLink(
            tx,
            userId,
            food.id,
            serving.name,
            serving.grams,
          );
        }
      }

      const servings = await this.listServings(food.id, userId, tx);

      return { ...food, servings };
    });

    // A freshly saved product must be scannable immediately, even when the
    // barcode was cached as "not found" a minute ago.
    if (result.barcode) {
      await this.barcodeLookup.invalidate(result.barcode, userId);
    }

    return result;
  }

  /**
   * Edits a personal food in "My Foods": name, photo, category and the
   * per-100g nutrition the product carries as its base. Only a food the
   * caller owns can change — a catalog original behind a fork is never
   * touched. Diary entries keep the totals they were saved with; the new
   * base applies to future entries, exactly like an explicit nutrition
   * correction through the entry editor.
   */
  async updateFood(userId: string, id: string, data: UpdateFoodDto) {
    return this.db.transaction(async (tx) => {
      const [food] = await tx
        .select()
        .from(foods)
        .where(this.foodOwnershipClause(userId, id))
        .limit(1);

      if (!food) throw new NotFoundException('Food not found');

      // A named category must be one the caller may use; null detaches.
      if (data.categoryId) {
        await this.assertVisibleCategory(tx, userId, data.categoryId);
      }

      const updates: {
        name?: string;
        categoryId?: string | null;
        caloriesPer100g?: number;
        proteinPer100g?: number;
        fatPer100g?: number;
        carbsPer100g?: number;
        imageUrl?: string | null;
        updatedAt?: Date;
      } = {};

      if (data.name !== undefined) updates.name = data.name;
      if (data.categoryId !== undefined) updates.categoryId = data.categoryId;
      if (data.caloriesPer100g !== undefined) {
        updates.caloriesPer100g = data.caloriesPer100g;
      }
      if (data.proteinPer100g !== undefined) {
        updates.proteinPer100g = data.proteinPer100g;
      }
      if (data.fatPer100g !== undefined) updates.fatPer100g = data.fatPer100g;
      if (data.carbsPer100g !== undefined) {
        updates.carbsPer100g = data.carbsPer100g;
      }
      if (data.imageUrl !== undefined) updates.imageUrl = data.imageUrl;

      if (Object.keys(updates).length === 0) {
        const servings = await this.listServings(food.id, userId, tx);
        return { ...food, servings };
      }

      updates.updatedAt = new Date();

      const [updated] = await tx
        .update(foods)
        .set(updates)
        .where(this.foodOwnershipClause(userId, id))
        .returning();

      if (!updated) throw new NotFoundException('Food not found');

      const servings = await this.listServings(updated.id, userId, tx);

      return { ...updated, servings };
    });
  }

  /**
   * Removes a personal food from "My Foods" — and only from there. Diary
   * entries keep their saved name and nutrition snapshot: their foodId is
   * declared ON DELETE SET NULL, so history survives with the link cleared
   * and daily summaries stay untouched. Serving links and usage stats for
   * the food cascade away; reusable portion templates themselves survive
   * for the other foods they are attached to.
   */
  async deleteFood(userId: string, id: string) {
    const [deleted] = await this.db
      .delete(foods)
      .where(this.foodOwnershipClause(userId, id))
      .returning({ id: foods.id, barcode: foods.barcode });

    if (!deleted) throw new NotFoundException('Food not found');

    // A freshly removed product must stop answering barcode lookups, even
    // when a previous scan cached it.
    if (deleted.barcode) {
      await this.barcodeLookup.invalidate(deleted.barcode, userId);
    }

    return { id: deleted.id };
  }

  /** Records a user's product pick/add so frequently chosen items
   *  float higher (used in search and popular lists). */
  async trackSelection(userId: string, foodId: string) {
    const food = await this.findVisibleFood(foodId, userId);

    if (!food) throw new NotFoundException('Food not found');

    await this.db
      .insert(userFoodStats)
      .values({ userId, foodId, frequency: 1 })
      .onConflictDoUpdate({
        target: [userFoodStats.userId, userFoodStats.foodId],
        set: {
          frequency: sql`${userFoodStats.frequency} + 1`,
          lastUsedAt: sql`NOW()`,
        },
      });

    return { ok: true };
  }

  // ── Dedup (3 levels) ─────────────────────────────────────────

  private deduplicate(items: OFProduct[]): OFProduct[] {
    const seenBarcodes = new Set<string>();
    const seenNames = new Set<string>();
    const seenTokens: Set<string>[] = [];
    const result: OFProduct[] = [];

    for (const item of items) {
      if (item.barcode) {
        if (seenBarcodes.has(item.barcode)) continue;
        seenBarcodes.add(item.barcode);
      }

      const normalized = this.normalizeKey(item.name);
      if (!normalized.length) continue;
      if (seenNames.has(normalized)) continue;

      const tokens = this.tokenize(item.name);
      if (tokens.size) {
        const isDup = seenTokens.some((seen) => {
          if (!seen.size) return false;
          const intersection = new Set([...seen].filter((t) => tokens.has(t)));
          const union = new Set([...seen, ...tokens]);
          return intersection.size / union.size >= 0.55;
        });
        if (isDup) continue;
      }

      seenNames.add(normalized);
      seenTokens.push(tokens);
      result.push(item);
    }

    return result;
  }

  // ── Ranking ────────────────────────────────────────────────

  private rank(
    items: OFProduct[],
    query: string,
    userId?: string,
  ): OFProduct[] {
    const qLower = query.toLowerCase();
    const qWords = qLower.split(/\s+/).filter((w) => w.length > 0);
    const isMine = (item: OFProduct) =>
      item.source === 'user' && !!userId && item.createdBy === userId;

    return items
      .map((item) => {
        const nameLower = item.name.toLowerCase();
        let score = 0;

        // Source priority: my own products always float to the top
        if (isMine(item)) score += 100;
        else if (item.source === 'system') score += 5;
        else if (item.source === 'usda_sr') score += 4;
        else if (item.source === 'usda') score += 3;

        // Frequently picked by this user — floats higher
        if (userId && (item.frequency ?? 0) > 0) {
          score += Math.min(item.frequency ?? 0, 20) / 2;
        }

        // Match against the query
        if (nameLower === qLower) score += 50;
        else if (nameLower.startsWith(qLower)) score += 30;
        else if (nameLower.includes(qLower)) score += 10;

        for (const qw of qWords) {
          if (
            nameLower.split(/\s+/).some((nw) => nw === qw || nw.startsWith(qw))
          ) {
            score += 0.5;
          }
        }

        // Card quality
        if (item.imageUrl) score += 3;
        if (item.brand) score += 2;
        if (item.servings?.length) score += 2;

        return { ...item, score };
      })
      .sort((a, b) => {
        const diff = (b.score ?? 0) - (a.score ?? 0);
        if (diff !== 0) return diff;
        // Stability: on equal score — alphabetical, then by name
        return a.name.localeCompare(b.name);
      });
  }
}
