import { describe, expect, it } from 'bun:test';

import {
  createFoodEntrySchema,
  createFoodSchema,
  createFoodServingSchema,
  managerFoodsQuerySchema,
  searchFoodQuerySchema,
  updateFoodEntrySchema,
  updateFoodSchema,
  updateFoodServingSchema,
} from './food.schema';

describe('createFoodEntrySchema', () => {
  it('accepts a minimal valid entry', () => {
    const result = createFoodEntrySchema.safeParse({
      name: 'Banana',
      calories: 89,
    });
    expect(result.success).toBe(true);
  });

  it('rejects an empty name', () => {
    const result = createFoodEntrySchema.safeParse({ name: '', calories: 10 });
    expect(result.success).toBe(false);
  });

  it('rejects out-of-range calories', () => {
    expect(
      createFoodEntrySchema.safeParse({ name: 'X', calories: -1 }).success,
    ).toBe(false);
    expect(
      createFoodEntrySchema.safeParse({ name: 'X', calories: 5001 }).success,
    ).toBe(false);
  });

  it('rejects grams above 10000', () => {
    const result = createFoodEntrySchema.safeParse({
      name: 'X',
      calories: 10,
      grams: 10001,
    });
    expect(result.success).toBe(false);
  });

  it('accepts an explicit null category', () => {
    const result = createFoodEntrySchema.safeParse({
      name: 'X',
      calories: 10,
      categoryName: null,
    });
    expect(result.success).toBe(true);
  });

  it('rejects an impossible calendar date', () => {
    const result = createFoodEntrySchema.safeParse({
      name: 'X',
      calories: 10,
      date: '2026-02-30',
    });
    expect(result.success).toBe(false);
  });
});

describe('updateFoodEntrySchema', () => {
  it('accepts an empty patch', () => {
    expect(updateFoodEntrySchema.safeParse({}).success).toBe(true);
  });

  it('accepts detaching a category with null', () => {
    expect(
      updateFoodEntrySchema.safeParse({ categoryName: null }).success,
    ).toBe(true);
  });

  it('rejects a category name longer than 100 chars', () => {
    const result = updateFoodEntrySchema.safeParse({
      categoryName: 'x'.repeat(101),
    });
    expect(result.success).toBe(false);
  });
});

describe('createFoodSchema', () => {
  it('accepts a catalog food with servings', () => {
    const result = createFoodSchema.safeParse({
      name: 'Oats',
      caloriesPer100g: 389,
      servings: [{ name: 'bowl', grams: 40 }],
    });
    expect(result.success).toBe(true);
  });

  it('rejects caloriesPer100g above 1000', () => {
    const result = createFoodSchema.safeParse({
      name: 'Oats',
      caloriesPer100g: 1001,
    });
    expect(result.success).toBe(false);
  });

  it('rejects a serving with a blank name', () => {
    const result = createFoodSchema.safeParse({
      name: 'Oats',
      caloriesPer100g: 389,
      servings: [{ name: '', grams: 40 }],
    });
    expect(result.success).toBe(false);
  });
});

describe('updateFoodSchema', () => {
  it('accepts an empty patch', () => {
    expect(updateFoodSchema.safeParse({}).success).toBe(true);
  });

  it('accepts a partial per-100g nutrition patch', () => {
    const result = updateFoodSchema.safeParse({
      name: 'Renamed oats',
      caloriesPer100g: 389,
      proteinPer100g: 17,
    });
    expect(result.success).toBe(true);
    if (result.success) {
      expect(result.data.caloriesPer100g).toBe(389);
      expect(result.data.fatPer100g).toBeUndefined();
    }
  });

  it('accepts explicit nulls to clear the category and photo', () => {
    const result = updateFoodSchema.safeParse({
      categoryId: null,
      imageUrl: null,
    });
    expect(result.success).toBe(true);
    if (result.success) {
      expect(result.data.categoryId).toBeNull();
      expect(result.data.imageUrl).toBeNull();
    }
  });

  it('rejects out-of-range per-100g values', () => {
    expect(updateFoodSchema.safeParse({ caloriesPer100g: 1001 }).success).toBe(
      false,
    );
    expect(updateFoodSchema.safeParse({ proteinPer100g: 101 }).success).toBe(
      false,
    );
    expect(updateFoodSchema.safeParse({ fatPer100g: -1 }).success).toBe(false);
    expect(updateFoodSchema.safeParse({ carbsPer100g: -0.5 }).success).toBe(
      false,
    );
  });

  it('rejects an empty name and a non-uuid category', () => {
    expect(updateFoodSchema.safeParse({ name: '' }).success).toBe(false);
    expect(updateFoodSchema.safeParse({ categoryId: 'nope' }).success).toBe(
      false,
    );
  });

  it('ignores a barcode instead of accepting it as editable', () => {
    const result = updateFoodSchema.safeParse({
      barcode: '4006381333931',
      caloriesPer100g: 100,
    });
    expect(result.success).toBe(true);
    if (result.success) {
      expect('barcode' in result.data).toBe(false);
    }
  });
});

describe('searchFoodQuerySchema', () => {
  it('applies default limit and offset', () => {
    const result = searchFoodQuerySchema.safeParse({ q: 'apple' });
    expect(result.success).toBe(true);
    if (result.success) {
      expect(result.data.limit).toBe(20);
      expect(result.data.offset).toBe(0);
    }
  });

  it('coerces numeric strings', () => {
    const result = searchFoodQuerySchema.safeParse({
      q: 'apple',
      limit: '5',
      offset: '10',
    });
    expect(result.success).toBe(true);
    if (result.success) {
      expect(result.data.limit).toBe(5);
      expect(result.data.offset).toBe(10);
    }
  });

  it('trims the query and rejects blank input', () => {
    expect(searchFoodQuerySchema.safeParse({ q: '  ' }).success).toBe(false);
    const result = searchFoodQuerySchema.safeParse({ q: '  apple  ' });
    expect(result.success).toBe(true);
    if (result.success) expect(result.data.q).toBe('apple');
  });

  it('rejects limit above 50', () => {
    expect(
      searchFoodQuerySchema.safeParse({ q: 'apple', limit: '51' }).success,
    ).toBe(false);
  });
});

describe('managerFoodsQuerySchema', () => {
  it('applies catalog defaults', () => {
    const result = managerFoodsQuerySchema.safeParse({});
    expect(result.success).toBe(true);
    if (result.success) {
      expect(result.data).toMatchObject({
        scope: 'all',
        sort: 'recentlyAdded',
        limit: 30,
        uncategorized: false,
      });
    }
  });

  it('accepts a cursor, scope, and a server-supported sort', () => {
    const result = managerFoodsQuerySchema.safeParse({
      scope: 'system',
      sort: 'nameDescending',
      cursor: 'eyJzb3J0IjoibmFtZURlc2NlbmRpbmcifQ',
      limit: '20',
    });
    expect(result.success).toBe(true);
  });

  it('rejects simultaneous category and uncategorized filters', () => {
    const result = managerFoodsQuerySchema.safeParse({
      categoryId: '4cf8c276-1f4d-4b6e-8994-f42b94a181ac',
      uncategorized: true,
    });
    expect(result.success).toBe(false);
  });
});

describe('createFoodServingSchema', () => {
  it('accepts a personal portion', () => {
    const result = createFoodServingSchema.safeParse({
      name: '1 banana',
      grams: 120,
    });
    expect(result.success).toBe(true);
  });

  it('trims the portion name', () => {
    const result = createFoodServingSchema.safeParse({
      name: '  cup  ',
      grams: 240,
    });
    expect(result.success).toBe(true);
    if (result.success) expect(result.data.name).toBe('cup');
  });

  it('rejects a blank name', () => {
    expect(
      createFoodServingSchema.safeParse({ name: '   ', grams: 100 }).success,
    ).toBe(false);
  });

  // Stricter than the servings embedded in createFoodSchema: a 0 g portion
  // has no meaning for the user.
  it('rejects zero grams', () => {
    expect(
      createFoodServingSchema.safeParse({ name: 'cup', grams: 0 }).success,
    ).toBe(false);
  });

  it('accepts decimal grams and rejects invalid portions', () => {
    expect(
      createFoodServingSchema.safeParse({ name: 'cup', grams: 12.5 }).success,
    ).toBe(true);
    expect(
      createFoodServingSchema.safeParse({ name: 'cup', grams: -1 }).success,
    ).toBe(false);
    expect(
      createFoodServingSchema.safeParse({ name: 'cup', grams: 10001 }).success,
    ).toBe(false);
  });
});

describe('updateFoodServingSchema', () => {
  it('accepts an empty patch', () => {
    expect(updateFoodServingSchema.safeParse({}).success).toBe(true);
  });

  it('accepts changing only the grams', () => {
    expect(updateFoodServingSchema.safeParse({ grams: 150 }).success).toBe(
      true,
    );
  });

  it('accepts changing only the name', () => {
    expect(updateFoodServingSchema.safeParse({ name: 'big cup' }).success).toBe(
      true,
    );
  });

  it('rejects a grams value outside the allowed range', () => {
    expect(updateFoodServingSchema.safeParse({ grams: 0 }).success).toBe(false);
    expect(updateFoodServingSchema.safeParse({ grams: 10001 }).success).toBe(
      false,
    );
  });
});
