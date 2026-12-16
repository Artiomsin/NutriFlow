import { afterAll, beforeAll, describe, expect, it } from 'bun:test';
import { ConfigModule } from '@nestjs/config';
import { ConflictException, NotFoundException } from '@nestjs/common';
import { and, eq, sql } from 'drizzle-orm';
import { randomUUID } from 'node:crypto';

import { DbModule } from '../../src/db/db.module';
import { dailySummary } from '../../src/db/schema/dailySummary';
import { foodEntries } from '../../src/db/schema/foodEntries';
import { foodCategories } from '../../src/db/schema/foodCategories';
import { foods } from '../../src/db/schema/foods';
import { foodServings } from '../../src/db/schema/foodServings';
import {
  personalServingFoodLinks,
  personalServingTemplates,
} from '../../src/db/schema/personalServingTemplates';
import { userFoodStats } from '../../src/db/schema/userFoodStats';
import { FoodModule } from '../../src/food/food.module';
import { FoodService } from '../../src/food/food.service';
import { createTestModule } from '../utils/app';
import { createTestDb } from '../utils/db';
import type { TestDb, TestTx } from '../utils/db';
import { createCatalogFood, createCategory, createUser } from '../utils/seed';

let db: TestDb;
let tx: TestTx;
let rollback: () => Promise<void>;
let service: FoodService;

beforeAll(async () => {
  db = createTestDb();
  const opened = await db.openTx();
  tx = opened.tx;
  rollback = opened.rollback;

  const moduleRef = await createTestModule(
    {
      imports: [ConfigModule.forRoot({ isGlobal: true }), DbModule, FoodModule],
    },
    tx,
  );
  service = moduleRef.get(FoodService);
});

afterAll(async () => {
  await rollback();
  await db.close();
});

async function summaryCalories(userId: string, date: string) {
  const [row] = await tx
    .select()
    .from(dailySummary)
    .where(
      and(
        eq(dailySummary.userId, userId),
        sql`${dailySummary.date} = ${date}::date`,
      ),
    );
  return row?.totalCalories ?? 0;
}

async function statsFor(userId: string, foodId: string) {
  const [row] = await tx
    .select()
    .from(userFoodStats)
    .where(
      and(eq(userFoodStats.userId, userId), eq(userFoodStats.foodId, foodId)),
    );
  return row;
}

describe('FoodService.create', () => {
  it('creates an entry from a visible food and updates summary and stats', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Oats',
      caloriesPer100g: 389,
      proteinPer100g: 17,
      fatPer100g: 7,
      carbsPer100g: 66,
      source: 'system',
    });

    const entry = await service.create(user.id, {
      name: 'Oats',
      foodId: food.id,
      grams: 100,
      calories: 389,
      protein: 17,
      fat: 7,
      carbs: 66,
      date: '2026-01-01',
    });

    expect(entry!.foodId).toBe(food.id);
    expect(await summaryCalories(user.id, '2026-01-01')).toBe(389);
    expect((await statsFor(user.id, food.id))?.frequency).toBe(1);
  });

  it('recalculates catalog nutrition from a three-decimal portion on create', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Precise chicken',
      caloriesPer100g: 165,
      proteinPer100g: 31,
      fatPer100g: 4,
      carbsPer100g: 0,
      source: 'system',
    });

    const entry = await service.create(user.id, {
      name: 'Precise chicken',
      foodId: food.id,
      grams: 1.559,
      // These deliberately stale values must never become persisted values.
      calories: 999,
      protein: 999,
      fat: 999,
      carbs: 999,
      date: '2026-01-01',
    });

    expect(entry).toMatchObject({
      grams: 1.559,
      calories: 2.6,
      protein: 0.5,
      fat: 0.1,
      carbs: 0,
    });
    expect(await summaryCalories(user.id, '2026-01-01')).toBe(2.6);
  });

  it("rejects another user's private food", async () => {
    const owner = await createUser(tx);
    const intruder = await createUser(tx);
    const secret = await createCatalogFood(tx, {
      name: 'Secret',
      source: 'user',
      createdBy: owner.id,
    });

    expect(
      service.create(intruder.id, {
        name: 'Secret',
        foodId: secret.id,
        calories: 10,
        date: '2026-01-02',
      }),
    ).rejects.toBeInstanceOf(NotFoundException);
  });

  it('creates a user food and computes per-100g values from the portion', async () => {
    const user = await createUser(tx);
    const entry = await service.create(user.id, {
      name: 'Apple',
      grams: 200,
      calories: 104,
      protein: 0,
      fat: 0,
      carbs: 28,
      date: '2026-01-03',
    });

    const [food] = await tx
      .select()
      .from(foods)
      .where(and(eq(foods.name, 'Apple'), eq(foods.createdBy, user.id)));

    expect(food).toBeDefined();
    expect(entry!.foodId).toBe(food!.id);
    expect(food!.caloriesPer100g).toBe(52);
    expect(food!.carbsPer100g).toBe(14);
  });

  it('creates a serving when servingGrams is provided', async () => {
    const user = await createUser(tx);
    const entry = await service.create(user.id, {
      name: 'Yogurt',
      grams: 200,
      calories: 120,
      servingGrams: 40,
      date: '2026-01-04',
    });

    const servings = await tx
      .select({
        name: personalServingTemplates.name,
        grams: personalServingTemplates.grams,
        createdBy: personalServingTemplates.createdBy,
        foodId: personalServingFoodLinks.foodId,
      })
      .from(personalServingTemplates)
      .innerJoin(
        personalServingFoodLinks,
        eq(personalServingFoodLinks.servingId, personalServingTemplates.id),
      )
      .where(eq(personalServingFoodLinks.foodId, entry!.foodId!));
    expect(servings).toHaveLength(1);
    expect(servings[0]).toMatchObject({
      name: 'serving (40g)',
      grams: 40,
      createdBy: user.id,
    });
  });

  it('creates and links a category from categoryName', async () => {
    const user = await createUser(tx);
    const entry = await service.create(user.id, {
      name: 'Chicken',
      grams: 150,
      calories: 250,
      categoryName: 'Meat',
      date: '2026-01-05',
    });

    const [food] = await tx
      .select()
      .from(foods)
      .where(eq(foods.id, entry!.foodId!));
    expect(food?.categoryId).not.toBeNull();
  });

  it('reuses an existing visible food by name', async () => {
    const user = await createUser(tx);
    const existing = await createCatalogFood(tx, {
      name: 'Milk',
      source: 'system',
    });

    const entry = await service.create(user.id, {
      name: 'Milk',
      grams: 100,
      calories: 60,
      date: '2026-01-06',
    });

    expect(entry!.foodId).toBe(existing.id);
    const rows = await tx.select().from(foods).where(eq(foods.name, 'Milk'));
    expect(rows).toHaveLength(1);
  });

  it("stores an image on the user's own product", async () => {
    const user = await createUser(tx);
    const own = await createCatalogFood(tx, {
      name: 'MyDish',
      source: 'user',
      createdBy: user.id,
    });

    await service.create(user.id, {
      name: 'MyDish',
      foodId: own.id,
      calories: 100,
      imageUrl: 'https://cdn/dish.webp',
      date: '2026-01-07',
    });

    const [food] = await tx.select().from(foods).where(eq(foods.id, own.id));
    expect(food?.imageUrl).toBe('https://cdn/dish.webp');
  });

  it('does not store an image on a shared catalog product', async () => {
    const user = await createUser(tx);
    const shared = await createCatalogFood(tx, {
      name: 'Shared',
      source: 'system',
    });

    await service.create(user.id, {
      name: 'Shared',
      foodId: shared.id,
      calories: 100,
      imageUrl: 'https://cdn/x.webp',
      date: '2026-01-08',
    });

    const [food] = await tx.select().from(foods).where(eq(foods.id, shared.id));
    expect(food?.imageUrl).toBeNull();
  });
});

describe('FoodService reads', () => {
  it('getToday returns entries with the joined category name', async () => {
    const user = await createUser(tx);
    const category = await createCategory(tx, 'Fruit');
    await tx
      .update(foodCategories)
      .set({ icon: 'apple.logo' })
      .where(eq(foodCategories.id, category.id));
    const food = await createCatalogFood(tx, {
      name: 'Pear',
      source: 'system',
      categoryId: category.id,
    });
    await service.create(user.id, {
      name: 'Pear',
      foodId: food.id,
      calories: 57,
      date: '2026-01-09',
    });

    const rows = await service.getToday(user.id, '2026-01-09');
    expect(rows).toHaveLength(1);
    expect(rows[0]?.categoryName).toBe('Fruit');
    expect(rows[0]?.categoryIcon).toBe('apple.logo');
  });

  it('getByDate returns the raw entries', async () => {
    const user = await createUser(tx);
    await service.create(user.id, {
      name: 'Rice',
      calories: 200,
      date: '2026-01-10',
    });

    const rows = await service.getByDate(user.id, '2026-01-10');
    expect(rows).toHaveLength(1);
    expect(rows[0]?.name).toBe('Rice');
  });
});

describe('FoodService categories', () => {
  it('deletes an owned category and leaves its foods uncategorized', async () => {
    const user = await createUser(tx);
    const category = await createCategory(tx, 'Personal meals', user.id);
    const food = await createCatalogFood(tx, {
      name: 'My pasta',
      source: 'user',
      createdBy: user.id,
      categoryId: category.id,
    });

    await service.removeCategory(user.id, category.id);

    const [remainingCategory] = await tx
      .select()
      .from(foodCategories)
      .where(eq(foodCategories.id, category.id));
    const [updatedFood] = await tx
      .select()
      .from(foods)
      .where(eq(foods.id, food.id));

    expect(remainingCategory).toBeUndefined();
    expect(updatedFood?.categoryId).toBeNull();
  });
});

describe('FoodService.delete', () => {
  it('deletes the entry and decrements the summary', async () => {
    const user = await createUser(tx);
    const entry = await service.create(user.id, {
      name: 'Toast',
      calories: 150,
      date: '2026-02-01',
    });

    const result = await service.delete(user.id, entry!.id);
    expect(result).toEqual({ message: 'Deleted' });
    expect(await summaryCalories(user.id, '2026-02-01')).toBe(0);
  });

  it('throws for a missing entry', async () => {
    const user = await createUser(tx);
    expect(service.delete(user.id, randomUUID())).rejects.toBeInstanceOf(
      NotFoundException,
    );
  });

  it("throws for another user's entry", async () => {
    const owner = await createUser(tx);
    const intruder = await createUser(tx);
    const entry = await service.create(owner.id, {
      name: 'Soup',
      calories: 90,
      date: '2026-02-02',
    });

    expect(service.delete(intruder.id, entry!.id)).rejects.toBeInstanceOf(
      NotFoundException,
    );
  });
});

describe('FoodService.update', () => {
  it('keeps manually entered nutrition when grams change', async () => {
    const user = await createUser(tx);
    const [entry] = await tx
      .insert(foodEntries)
      .values({
        userId: user.id,
        name: 'Manual',
        foodId: null,
        grams: 100,
        calories: 160,
        protein: 2,
        fat: 15,
        carbs: 9,
        nutritionMode: 'manual',
        entryDate: '2026-09-01',
      })
      .returning();

    const updated = await service.update(user.id, entry!.id, { grams: 200 });
    expect(updated!.calories).toBe(160);
    expect(updated!.protein).toBe(2);
    expect(updated!.fat).toBe(15);
    expect(updated!.carbs).toBe(9);
    expect(updated!.nutritionMode).toBe('manual');
  });

  it('keeps manual catalog-entry nutrition when only grams change', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Chicken breast',
      caloriesPer100g: 165,
      proteinPer100g: 31,
      source: 'system',
    });
    const entry = await service.create(user.id, {
      name: food.name,
      foodId: food.id,
      grams: 100,
      calories: 165,
      protein: 31,
      fat: 0,
      carbs: 0,
      date: '2026-09-02',
    });

    await service.update(user.id, entry!.id, {
      calories: 180,
      protein: 35,
    });
    const updated = await service.update(user.id, entry!.id, { grams: 200 });

    expect(updated!.calories).toBe(180);
    expect(updated!.protein).toBe(35);
    expect(updated!.nutritionMode).toBe('manual');
  });

  it('updates personal food nutrition only when explicitly requested', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'My oats',
      caloriesPer100g: 200,
      proteinPer100g: 10,
      fatPer100g: 6,
      carbsPer100g: 30,
      source: 'user',
      createdBy: user.id,
    });
    const entry = await service.create(user.id, {
      name: food.name,
      foodId: food.id,
      grams: 150,
      calories: 300,
      protein: 15,
      fat: 9,
      carbs: 45,
      date: '2026-09-03',
    });

    const entryOnly = await service.update(user.id, entry!.id, {
      calories: 330,
      protein: 30,
      fat: 12,
      carbs: 18,
    });
    const [unchangedFood] = await tx
      .select()
      .from(foods)
      .where(eq(foods.id, food.id));

    expect(entryOnly!.nutritionMode).toBe('manual');
    expect(unchangedFood!.caloriesPer100g).toBe(200);
    expect(unchangedFood!.proteinPer100g).toBe(10);

    const productUpdate = await service.update(user.id, entry!.id, {
      calories: 360,
      protein: 30,
      fat: 12,
      carbs: 18,
      updatePersonalFood: true,
    });
    const [updatedFood] = await tx
      .select()
      .from(foods)
      .where(eq(foods.id, food.id));

    expect(productUpdate!.nutritionMode).toBe('derived');
    expect(productUpdate!.calories).toBe(360);
    expect(updatedFood!.caloriesPer100g).toBe(240);
    expect(updatedFood!.proteinPer100g).toBe(20);
    expect(updatedFood!.fatPer100g).toBe(8);
    expect(updatedFood!.carbsPer100g).toBe(12);
  });

  it('restores catalog nutrition when a manual entry switches to derived', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Chicken breast',
      caloriesPer100g: 165,
      proteinPer100g: 31,
      fatPer100g: 4,
      carbsPer100g: 0,
      source: 'system',
    });
    const [entry] = await tx
      .insert(foodEntries)
      .values({
        userId: user.id,
        name: food.name,
        foodId: food.id,
        grams: 200,
        calories: 400,
        protein: 10,
        fat: 20,
        carbs: 5,
        nutritionMode: 'manual',
        entryDate: '2026-09-03',
      })
      .returning();

    const updated = await service.update(user.id, entry!.id, {
      nutritionMode: 'derived',
    });

    expect(updated!.calories).toBe(330);
    expect(updated!.protein).toBe(62);
    expect(updated!.fat).toBe(8);
    expect(updated!.carbs).toBe(0);
    expect(updated!.nutritionMode).toBe('derived');
  });

  it('forks a shared catalog product when its name changes', async () => {
    const user = await createUser(tx);
    const shared = await createCatalogFood(tx, {
      name: 'Milk',
      caloriesPer100g: 60,
      proteinPer100g: 3,
      fatPer100g: 3,
      carbsPer100g: 5,
      source: 'system',
    });
    const entry = await service.create(user.id, {
      name: 'Milk',
      foodId: shared.id,
      grams: 200,
      calories: 120,
      protein: 6,
      fat: 6,
      carbs: 10,
      date: '2026-10-01',
    });

    const updated = await service.update(user.id, entry!.id, {
      name: 'Milk 3%',
      grams: 200,
    });

    const [fork] = await tx
      .select()
      .from(foods)
      .where(and(eq(foods.source, 'user'), eq(foods.createdBy, user.id)));
    expect(fork).toBeDefined();
    expect(fork!.forkedFromId).toBe(shared.id);
    expect(fork!.name).toBe('Milk 3%');
    expect(fork!.caloriesPer100g).toBe(60);
    expect(updated!.foodId).toBe(fork!.id);
  });

  it('recomputes nutrients from the catalog when foodId changes', async () => {
    const user = await createUser(tx);
    const a = await createCatalogFood(tx, {
      name: 'A',
      caloriesPer100g: 100,
      source: 'system',
    });
    const b = await createCatalogFood(tx, {
      name: 'B',
      caloriesPer100g: 250,
      source: 'system',
    });
    const entry = await service.create(user.id, {
      name: 'A',
      foodId: a.id,
      grams: 100,
      calories: 100,
      date: '2026-10-02',
    });

    const updated = await service.update(user.id, entry!.id, { foodId: b.id });
    expect(updated!.foodId).toBe(b.id);
    expect(updated!.calories).toBe(250);
  });

  it('moves the entry to another date and shifts the summary', async () => {
    const user = await createUser(tx);
    const entry = await service.create(user.id, {
      name: 'Dinner',
      calories: 100,
      date: '2026-10-03',
    });

    await service.update(user.id, entry!.id, { date: '2026-10-04' });

    expect(await summaryCalories(user.id, '2026-10-03')).toBe(0);
    expect(await summaryCalories(user.id, '2026-10-04')).toBe(100);
  });

  it('sets and clears the category on a user-owned food', async () => {
    const user = await createUser(tx);
    const own = await createCatalogFood(tx, {
      name: 'Own',
      source: 'user',
      createdBy: user.id,
    });
    const entry = await service.create(user.id, {
      name: 'Own',
      foodId: own.id,
      calories: 10,
      date: '2026-10-05',
    });
    // Avoid colliding with the system catalog category seeded in the test DB.
    const category = await createCategory(tx, 'ZqSnacks');

    await service.update(user.id, entry!.id, { categoryName: 'ZqSnacks' });
    let [food] = await tx.select().from(foods).where(eq(foods.id, own.id));
    expect(food?.categoryId).toBe(category.id);

    await service.update(user.id, entry!.id, { categoryName: null });
    [food] = await tx.select().from(foods).where(eq(foods.id, own.id));
    expect(food?.categoryId).toBeNull();
  });

  it('keeps nutrients when a product-less entry is renamed and derives per-100g from its snapshot', async () => {
    const user = await createUser(tx);
    const [entry] = await tx
      .insert(foodEntries)
      .values({
        userId: user.id,
        foodId: null,
        name: 'Manual',
        grams: 150,
        unit: 'g',
        calories: 300,
        protein: 15,
        fat: 10,
        carbs: 30,
        nutritionMode: 'manual',
        entryDate: '2026-10-06',
      })
      .returning();

    const updated = await service.update(user.id, entry!.id, {
      name: 'Manual Renamed',
    });

    expect(updated!.name).toBe('Manual Renamed');
    expect(updated!.calories).toBe(300);
    expect(updated!.protein).toBe(15);
    expect(updated!.fat).toBe(10);
    expect(updated!.carbs).toBe(30);
    expect(updated!.foodId).not.toBeNull();

    const [product] = await tx
      .select()
      .from(foods)
      .where(eq(foods.id, updated!.foodId!));
    expect(product!.caloriesPer100g).toBe(200);
    expect(product!.proteinPer100g).toBe(10);
    expect(product!.fatPer100g).toBe(6.7);
    expect(product!.carbsPer100g).toBe(20);
  });

  it('throws for a missing entry', async () => {
    const user = await createUser(tx);
    expect(
      service.update(user.id, randomUUID(), { grams: 10 }),
    ).rejects.toBeInstanceOf(NotFoundException);
  });
});

describe('FoodService servings', () => {
  async function addCatalogServing(
    foodId: string,
    name: string,
    grams: number,
  ) {
    const [row] = await tx
      .insert(foodServings)
      .values({ foodId, name, grams, source: 'system', createdBy: null })
      .returning();
    return row!;
  }

  it('adds a personal portion to a catalog product', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Banana',
      caloriesPer100g: 89,
      source: 'system',
    });

    const serving = await service.addServing(user.id, food.id, {
      name: '1 banana',
      grams: 120,
    });

    expect(serving.source).toBe('user');
    expect(serving.createdBy).toBe(user.id);
    expect(serving.foodId).toBe(food.id);
  });

  it('rejects a duplicate portion name for the same owner', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Oats',
      source: 'system',
    });

    await service.addServing(user.id, food.id, { name: 'bowl', grams: 40 });

    await expect(
      service.addServing(user.id, food.id, { name: 'bowl', grams: 60 }),
    ).rejects.toBeInstanceOf(ConflictException);
  });

  it('returns catalog and own portions but hides foreign ones', async () => {
    const user = await createUser(tx);
    const other = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Milk',
      caloriesPer100g: 60,
      source: 'system',
    });

    await addCatalogServing(food.id, 'glass', 250);
    await service.addServing(user.id, food.id, {
      name: 'my glass',
      grams: 300,
    });
    await service.addServing(other.id, food.id, {
      name: 'foreign',
      grams: 100,
    });

    const result = await service.getById(food.id, user.id);

    expect(result.servings.map((s) => s.name).sort()).toEqual([
      'glass',
      'my glass',
    ]);
  });

  it('updates an own portion and reports a catalog one as missing', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Cottage',
      source: 'system',
    });
    const catalog = await addCatalogServing(food.id, 'pack', 200);
    const mine = await service.addServing(user.id, food.id, {
      name: 'half pack',
      grams: 100,
    });

    const updated = await service.updateServing(user.id, food.id, mine.id, {
      grams: 150,
    });
    expect(updated.grams).toBe(150);

    await expect(
      service.updateServing(user.id, food.id, catalog.id, { grams: 999 }),
    ).rejects.toBeInstanceOf(NotFoundException);
  });

  it("does not update another user's portion", async () => {
    const user = await createUser(tx);
    const other = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Bread',
      source: 'system',
    });
    const foreign = await service.addServing(other.id, food.id, {
      name: 'slice',
      grams: 30,
    });

    await expect(
      service.updateServing(user.id, food.id, foreign.id, { grams: 50 }),
    ).rejects.toBeInstanceOf(NotFoundException);
  });

  it('deletes an own portion and keeps the catalog one', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Soup',
      source: 'system',
    });
    const catalog = await addCatalogServing(food.id, 'bowl', 300);
    const mine = await service.addServing(user.id, food.id, {
      name: 'my bowl',
      grams: 250,
    });

    await expect(
      service.removeServing(user.id, food.id, mine.id),
    ).resolves.toEqual({ id: mine.id });

    const result = await service.getById(food.id, user.id);
    expect(result.servings.map((s) => s.id)).toEqual([catalog.id]);

    await expect(
      service.removeServing(user.id, food.id, catalog.id),
    ).rejects.toBeInstanceOf(NotFoundException);
  });

  it('marks a portion created from a food entry as personal', async () => {
    const user = await createUser(tx);
    const entry = await service.create(user.id, {
      name: 'Kefir',
      grams: 250,
      calories: 120,
      servingGrams: 50,
      date: '2026-01-05',
    });

    const view = await service.getById(entry!.foodId!, user.id);
    const serving = view.servings.find((item) => item.name === 'serving (50g)');

    expect(serving).toMatchObject({
      name: 'serving (50g)',
      grams: 50,
      source: 'user',
      createdBy: user.id,
    });
  });

  it('keeps user portions on a system food alongside system portions', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Rice',
      source: 'system',
    });
    await addCatalogServing(food.id, '100 g', 100);

    await service.addServing(user.id, food.id, {
      name: 'My bowl',
      grams: 180,
    });

    const result = await service.getById(food.id, user.id);
    expect(result.servings).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ name: '100 g', source: 'system' }),
        expect.objectContaining({
          name: 'My bowl',
          source: 'user',
          createdBy: user.id,
        }),
      ]),
    );
  });

  it('rejects a user serving name that conflicts with a visible system serving', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Buckwheat',
      source: 'system',
    });
    await addCatalogServing(food.id, '100 g', 100);

    await expect(
      service.addServing(user.id, food.id, { name: '100 g', grams: 150 }),
    ).rejects.toBeInstanceOf(ConflictException);
  });

  it('keeps a personal serving on a system food private and system servings read-only', async () => {
    const owner = await createUser(tx);
    const other = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Pasta',
      source: 'system',
    });
    const systemServing = await addCatalogServing(food.id, 'plate', 250);
    const ownServing = await service.addServing(owner.id, food.id, {
      name: 'my plate',
      grams: 200,
    });

    const ownerView = await service.getById(food.id, owner.id);
    expect(ownerView.servings.map((s) => s.name).sort()).toEqual([
      'my plate',
      'plate',
    ]);

    const otherView = await service.getById(food.id, other.id);
    expect(otherView.servings.map((s) => s.name)).toEqual(['plate']);

    await expect(
      service.updateServing(other.id, food.id, ownServing.id, { grams: 300 }),
    ).rejects.toBeInstanceOf(NotFoundException);
    await expect(
      service.removeServing(other.id, food.id, ownServing.id),
    ).rejects.toBeInstanceOf(NotFoundException);
    await expect(
      service.updateServing(owner.id, food.id, systemServing.id, {
        grams: 300,
      }),
    ).rejects.toBeInstanceOf(NotFoundException);
    await expect(
      service.removeServing(owner.id, food.id, systemServing.id),
    ).rejects.toBeInstanceOf(NotFoundException);
  });

  it('rejects a duplicate portion name that differs only by case or spaces', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Yogurt',
      source: 'system',
    });

    await service.addServing(user.id, food.id, { name: 'Bowl', grams: 200 });

    await expect(
      service.addServing(user.id, food.id, { name: '  bowl ', grams: 250 }),
    ).rejects.toBeInstanceOf(ConflictException);
  });

  it('rejects renaming a portion to another personal portion name', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Cereal',
      source: 'system',
    });
    await service.addServing(user.id, food.id, { name: 'bowl', grams: 200 });
    const plate = await service.addServing(user.id, food.id, {
      name: 'plate',
      grams: 250,
    });

    await expect(
      service.updateServing(user.id, food.id, plate.id, { name: 'BOWL' }),
    ).rejects.toBeInstanceOf(ConflictException);
  });

  it('rejects renaming a portion to a visible system serving name', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Quinoa',
      source: 'system',
    });
    await addCatalogServing(food.id, '100 g', 100);
    const mine = await service.addServing(user.id, food.id, {
      name: 'my scoop',
      grams: 150,
    });

    await expect(
      service.updateServing(user.id, food.id, mine.id, { name: '100 g' }),
    ).rejects.toBeInstanceOf(ConflictException);
  });

  it('rejects linking a portion to a food with a catalog serving of the same name', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Rice',
      source: 'system',
    });
    const other = await createCatalogFood(tx, {
      name: 'Pasta',
      source: 'system',
    });
    await addCatalogServing(other.id, 'my scoop', 150);
    const serving = await service.createPersonalServing(user.id, {
      name: 'my scoop',
      grams: 150,
      foodId: food.id,
    });

    await expect(
      service.linkPersonalServingFood(user.id, serving.id, other.id),
    ).rejects.toBeInstanceOf(ConflictException);
  });

  it('reuses one automatic portion across foods with the same weight', async () => {
    const user = await createUser(tx);
    const first = await service.create(user.id, {
      name: 'Kefir',
      grams: 250,
      calories: 120,
      servingGrams: 40,
      date: '2026-01-06',
    });
    const second = await service.create(user.id, {
      name: 'Ryazhenka',
      grams: 250,
      calories: 130,
      servingGrams: 40,
      date: '2026-01-06',
    });

    const templates = await tx
      .select({ id: personalServingTemplates.id })
      .from(personalServingTemplates)
      .where(
        and(
          eq(personalServingTemplates.createdBy, user.id),
          eq(personalServingTemplates.name, 'serving (40g)'),
        ),
      );
    expect(templates).toHaveLength(1);

    const links = await tx
      .select({ foodId: personalServingFoodLinks.foodId })
      .from(personalServingFoodLinks)
      .where(eq(personalServingFoodLinks.servingId, templates[0]!.id));
    expect(links.map((link) => link.foodId).sort()).toEqual(
      [first!.foodId!, second!.foodId!].sort(),
    );
  });
});

describe('FoodService personal food update/delete', () => {
  it('updates name, photo, category and per-100g nutrition of an owned food', async () => {
    const user = await createUser(tx);
    const category = await createCategory(tx, 'Breakfasts', user.id);
    const food = await createCatalogFood(tx, {
      name: 'Old oats',
      source: 'user',
      createdBy: user.id,
      caloriesPer100g: 389,
      proteinPer100g: 17,
      fatPer100g: 7,
      carbsPer100g: 66,
    });

    const updated = await service.updateFood(user.id, food.id, {
      name: 'New oats',
      categoryId: category.id,
      caloriesPer100g: 400,
      proteinPer100g: 18,
      imageUrl: '/api/uploads/oats-photo',
    });

    // Fields left out of the patch keep their previous values.
    expect(updated).toMatchObject({
      id: food.id,
      name: 'New oats',
      categoryId: category.id,
      caloriesPer100g: 400,
      proteinPer100g: 18,
      fatPer100g: 7,
      carbsPer100g: 66,
      imageUrl: '/api/uploads/oats-photo',
      source: 'user',
      createdBy: user.id,
    });
    expect(Array.isArray(updated.servings)).toBe(true);

    const [row] = await tx.select().from(foods).where(eq(foods.id, food.id));
    expect(row).toMatchObject({
      name: 'New oats',
      categoryId: category.id,
      caloriesPer100g: 400,
    });
  });

  it('clears the category and photo with explicit nulls', async () => {
    const user = await createUser(tx);
    const category = await createCategory(tx, 'Clearable', user.id);
    const food = await createCatalogFood(tx, {
      name: 'Clearable food',
      source: 'user',
      createdBy: user.id,
      categoryId: category.id,
      imageUrl: '/api/uploads/old-photo',
    });

    const updated = await service.updateFood(user.id, food.id, {
      categoryId: null,
      imageUrl: null,
    });

    expect(updated.categoryId).toBeNull();
    expect(updated.imageUrl).toBeNull();
  });

  it('accepts an empty patch and returns the food unchanged', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Untouched',
      source: 'user',
      createdBy: user.id,
      caloriesPer100g: 120,
    });

    const updated = await service.updateFood(user.id, food.id, {});

    expect(updated).toMatchObject({
      id: food.id,
      name: 'Untouched',
      caloriesPer100g: 120,
    });
  });

  it('editing a fork leaves the catalog original untouched', async () => {
    const user = await createUser(tx);
    const catalog = await createCatalogFood(tx, {
      name: 'Chicken breast',
      source: 'system',
      caloriesPer100g: 165,
      proteinPer100g: 31,
    });
    const fork = await createCatalogFood(tx, {
      name: 'Chicken breast',
      source: 'user',
      createdBy: user.id,
      caloriesPer100g: 165,
      proteinPer100g: 31,
      forkedFromId: catalog.id,
    });

    await service.updateFood(user.id, fork.id, {
      name: 'My chicken',
      caloriesPer100g: 180,
    });

    const [catalogRow] = await tx
      .select()
      .from(foods)
      .where(eq(foods.id, catalog.id));
    expect(catalogRow).toMatchObject({
      name: 'Chicken breast',
      caloriesPer100g: 165,
      source: 'system',
      createdBy: null,
    });

    const [forkRow] = await tx
      .select()
      .from(foods)
      .where(eq(foods.id, fork.id));
    expect(forkRow).toMatchObject({
      name: 'My chicken',
      caloriesPer100g: 180,
      forkedFromId: catalog.id,
    });
  });

  it("rejects updating a catalog food, another user's food and a foreign category", async () => {
    const owner = await createUser(tx);
    const intruder = await createUser(tx);

    const catalog = await createCatalogFood(tx, {
      name: 'Catalog oats',
      source: 'system',
      caloriesPer100g: 389,
    });
    expect(
      service.updateFood(owner.id, catalog.id, { caloriesPer100g: 1 }),
    ).rejects.toBeInstanceOf(NotFoundException);

    const owned = await createCatalogFood(tx, {
      name: 'Owner-only',
      source: 'user',
      createdBy: owner.id,
      caloriesPer100g: 100,
    });
    expect(
      service.updateFood(intruder.id, owned.id, { caloriesPer100g: 1 }),
    ).rejects.toBeInstanceOf(NotFoundException);

    const foreignCategory = await createCategory(
      tx,
      'Foreign pantry',
      intruder.id,
    );
    expect(
      service.updateFood(owner.id, owned.id, {
        categoryId: foreignCategory.id,
      }),
    ).rejects.toBeInstanceOf(NotFoundException);

    const [catalogRow] = await tx
      .select()
      .from(foods)
      .where(eq(foods.id, catalog.id));
    expect(catalogRow?.caloriesPer100g).toBe(389);

    const [ownedRow] = await tx
      .select()
      .from(foods)
      .where(eq(foods.id, owned.id));
    expect(ownedRow).toMatchObject({
      caloriesPer100g: 100,
      categoryId: null,
    });
  });

  it('does not rewrite diary history when per-100g nutrition changes', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'History chicken',
      source: 'user',
      createdBy: user.id,
      caloriesPer100g: 165,
      proteinPer100g: 31,
    });

    const entry = await service.create(user.id, {
      name: 'History chicken',
      foodId: food.id,
      grams: 200,
      calories: 999,
      date: '2026-03-01',
    });
    expect(entry!.calories).toBe(330);

    await service.updateFood(user.id, food.id, { caloriesPer100g: 200 });

    const [entryRow] = await tx
      .select()
      .from(foodEntries)
      .where(eq(foodEntries.id, entry!.id));
    expect(entryRow).toMatchObject({
      name: 'History chicken',
      calories: 330,
      foodId: food.id,
    });
    expect(await summaryCalories(user.id, '2026-03-01')).toBe(330);
  });

  it('deletes an owned food but keeps diary entries, summary and serving templates', async () => {
    const user = await createUser(tx);
    const food = await createCatalogFood(tx, {
      name: 'Removable',
      source: 'user',
      createdBy: user.id,
      caloriesPer100g: 100,
      proteinPer100g: 10,
    });

    const entry = await service.create(user.id, {
      name: 'Removable',
      foodId: food.id,
      grams: 250,
      calories: 1,
      date: '2026-03-02',
    });
    expect(entry!.calories).toBe(250);

    const serving = await service.addServing(user.id, food.id, {
      name: '1 portion',
      grams: 250,
    });
    expect(await summaryCalories(user.id, '2026-03-02')).toBe(250);
    expect((await statsFor(user.id, food.id))?.frequency).toBe(1);

    const result = await service.deleteFood(user.id, food.id);
    expect(result).toEqual({ id: food.id });

    const [foodRow] = await tx
      .select()
      .from(foods)
      .where(eq(foods.id, food.id));
    expect(foodRow).toBeUndefined();

    // The diary entry survives as a nutrition snapshot with its link cleared.
    const [entryRow] = await tx
      .select()
      .from(foodEntries)
      .where(eq(foodEntries.id, entry!.id));
    expect(entryRow).toMatchObject({
      name: 'Removable',
      calories: 250,
      foodId: null,
    });
    expect(await summaryCalories(user.id, '2026-03-02')).toBe(250);

    const today = await service.getToday(user.id, '2026-03-02');
    expect(today).toHaveLength(1);
    expect(today[0]).toMatchObject({
      name: 'Removable',
      calories: 250,
      foodId: null,
    });

    // Usage stats and serving links for the food are gone; the reusable
    // template itself remains for the foods it is also attached to.
    expect(await statsFor(user.id, food.id)).toBeUndefined();

    const links = await tx
      .select()
      .from(personalServingFoodLinks)
      .where(eq(personalServingFoodLinks.foodId, food.id));
    expect(links).toHaveLength(0);

    const [template] = await tx
      .select()
      .from(personalServingTemplates)
      .where(eq(personalServingTemplates.id, serving.id));
    expect(template).toBeDefined();
  });

  it("rejects deleting a catalog food, another user's food and a missing food", async () => {
    const owner = await createUser(tx);
    const intruder = await createUser(tx);

    const catalog = await createCatalogFood(tx, {
      name: 'Undeletable catalog',
      source: 'system',
    });
    expect(service.deleteFood(owner.id, catalog.id)).rejects.toBeInstanceOf(
      NotFoundException,
    );

    const owned = await createCatalogFood(tx, {
      name: "Someone else's",
      source: 'user',
      createdBy: owner.id,
    });
    expect(service.deleteFood(intruder.id, owned.id)).rejects.toBeInstanceOf(
      NotFoundException,
    );
    expect(service.deleteFood(owner.id, randomUUID())).rejects.toBeInstanceOf(
      NotFoundException,
    );

    const [catalogRow] = await tx
      .select()
      .from(foods)
      .where(eq(foods.id, catalog.id));
    expect(catalogRow).toBeDefined();

    const [ownedRow] = await tx
      .select()
      .from(foods)
      .where(eq(foods.id, owned.id));
    expect(ownedRow).toBeDefined();
  });
});
