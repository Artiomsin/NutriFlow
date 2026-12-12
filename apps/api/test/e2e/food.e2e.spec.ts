import { afterAll, beforeAll, describe, expect, it } from 'bun:test';
import { randomUUID } from 'node:crypto';
import type { INestApplication } from '@nestjs/common';
import request from 'supertest';

import { createE2eApp } from '../utils/e2e';
import { createTestDb } from '../utils/db';
import type { TestDb } from '../utils/db';

let db: TestDb;
let rollback: () => Promise<void>;
let app: INestApplication;
const realFetch = globalThis.fetch;

beforeAll(async () => {
  // Keep the catalog search offline: USDA is only reached when local rows are
  // few, and the e2e suite must not depend on the network.
  globalThis.fetch = (async () =>
    ({
      ok: true,
      status: 200,
      json: async () => ({ foods: [] }),
    }) as unknown as Response) as unknown as typeof fetch;

  db = createTestDb();
  const opened = await db.openTx();
  rollback = opened.rollback;
  app = await createE2eApp(opened.tx);
});

afterAll(async () => {
  await app.close();
  await rollback();
  await db.close();
  globalThis.fetch = realFetch;
});

const http = () => request(app.getHttpServer());
const DATE = '2026-10-06';

async function register(): Promise<string> {
  const res = await http()
    .post('/api/auth/register')
    .send({
      email: `${randomUUID()}@test.com`,
      password: 'secret1',
      firstName: 'Ann',
      lastName: 'Lee',
    })
    .expect(201);
  return (res.body as { accessToken: string }).accessToken;
}

const auth = (token: string) => ({ Authorization: `Bearer ${token}` });

describe('food-entry routes', () => {
  it('rejects an unauthenticated create', async () => {
    await http()
      .post('/api/food-entry')
      .send({ name: 'Test', calories: 100 })
      .expect(401);
  });

  it('rejects an invalid body in the filter error shape', async () => {
    const token = await register();
    const res = await http()
      .post('/api/food-entry')
      .set(auth(token))
      .send({ calories: 100 })
      .expect(400);
    expect(res.body.status).toBe(400);
    expect(res.body.type).toBe(
      'https://api.nutriflow.app/problems/validation-failed',
    );
    expect(res.body.instance).toStartWith('urn:uuid:');
    expect(res.body.fieldErrors).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ field: 'name', code: 'REQUIRED' }),
      ]),
    );
  });

  it('creates an entry and returns it from today', async () => {
    const token = await register();
    const name = `e2e-food-${randomUUID()}`;

    const created = await http()
      .post('/api/food-entry')
      .set(auth(token))
      .send({
        name,
        calories: 250,
        protein: 10,
        fat: 5,
        carbs: 20,
        grams: 100,
        date: DATE,
      })
      .expect(201);
    expect(created.body.name).toBe(name);

    const today = await http()
      .get(`/api/food-entry/today?date=${DATE}`)
      .set(auth(token))
      .expect(200);
    expect(today.body).toBeArray();
    expect(
      today.body.some((e: { id: string }) => e.id === created.body.id),
    ).toBe(true);
  });

  it('updates an entry and rejects a non-uuid id', async () => {
    const token = await register();
    const name = `e2e-food-${randomUUID()}`;

    const created = await http()
      .post('/api/food-entry')
      .set(auth(token))
      .send({ name, calories: 200, grams: 100, date: DATE })
      .expect(201);

    const patched = await http()
      .patch(`/api/food-entry/${created.body.id}`)
      .set(auth(token))
      .send({ calories: 300 })
      .expect(200);
    expect(patched.body.id).toBe(created.body.id);

    await http()
      .patch('/api/food-entry/not-a-uuid')
      .set(auth(token))
      .send({ calories: 300 })
      .expect(400);
  });

  it('deletes an entry and returns an empty day', async () => {
    const token = await register();
    const name = `e2e-food-${randomUUID()}`;

    const created = await http()
      .post('/api/food-entry')
      .set(auth(token))
      .send({ name, calories: 150, date: DATE })
      .expect(201);

    await http()
      .delete(`/api/food-entry/${created.body.id}`)
      .set(auth(token))
      .expect(200);

    const today = await http()
      .get(`/api/food-entry/today?date=${DATE}`)
      .set(auth(token))
      .expect(200);
    expect(today.body).toBeArray();
    expect(today.body.length).toBe(0);
  });
});

describe('food catalog routes', () => {
  it('requires a query and returns results for one', async () => {
    const token = await register();

    await http().get('/api/foods/search').set(auth(token)).expect(400);

    const res = await http()
      .get('/api/foods/search?q=chicken')
      .set(auth(token))
      .expect(200);
    expect(res.body.foods).toBeArray();
  });

  it('rejects a non-uuid food id', async () => {
    const token = await register();
    await http().get('/api/foods/not-a-uuid').set(auth(token)).expect(400);
  });

  it('reads a saved food through the barcode HTTP endpoint', async () => {
    const token = await register();
    const barcode = '4006381333931';
    const name = `barcode-food-${randomUUID()}`;

    await http()
      .post('/api/foods')
      .set(auth(token))
      .send({ name, caloriesPer100g: 120, barcode })
      .expect(201);

    const response = await http()
      .get(`/api/foods/barcode/${barcode}`)
      .set(auth(token))
      .expect(200);

    expect(response.body).toMatchObject({
      name,
      barcode,
      caloriesPer100g: 120,
      source: 'user',
      provider: 'local-database',
      cached: false,
    });
  });

  it('returns a field-level validation problem for an invalid barcode', async () => {
    const token = await register();

    const response = await http()
      .get('/api/foods/barcode/123')
      .set(auth(token))
      .expect(400);

    expect(response.body).toMatchObject({
      type: 'https://api.nutriflow.app/problems/validation-failed',
      status: 400,
      fieldErrors: [{ field: 'barcode', code: 'INVALID_FORMAT' }],
    });
  });

  it('returns a not-found problem for an unknown valid barcode', async () => {
    const token = await register();

    const response = await http()
      .get('/api/foods/barcode/96385074')
      .set(auth(token))
      .expect(404);

    expect(response.body).toMatchObject({
      type: 'https://api.nutriflow.app/problems/not-found',
      status: 404,
      detail: 'Food with this barcode was not found',
    });
  });
});

describe('personal food routes', () => {
  async function createPersonalFood(token: string): Promise<string> {
    const res = await http()
      .post('/api/foods')
      .set(auth(token))
      .send({
        name: `e2e-personal-${randomUUID()}`,
        caloriesPer100g: 389,
        proteinPer100g: 17,
        fatPer100g: 7,
        carbsPer100g: 66,
      })
      .expect(201);
    return (res.body as { id: string }).id;
  }

  it('updates a personal food and removes it from My Foods', async () => {
    const token = await register();
    const foodId = await createPersonalFood(token);

    const patched = await http()
      .patch(`/api/foods/${foodId}`)
      .set(auth(token))
      .send({
        name: 'Renamed oats',
        caloriesPer100g: 400,
        categoryId: null,
        imageUrl: '/api/uploads/e2e-photo',
      })
      .expect(200);
    expect(patched.body).toMatchObject({
      id: foodId,
      name: 'Renamed oats',
      caloriesPer100g: 400,
      proteinPer100g: 17,
      categoryId: null,
      imageUrl: '/api/uploads/e2e-photo',
      source: 'user',
    });
    expect(Array.isArray(patched.body.servings)).toBe(true);

    const removed = await http()
      .delete(`/api/foods/${foodId}`)
      .set(auth(token))
      .expect(200);
    expect(removed.body).toEqual({ id: foodId });

    await http().get(`/api/foods/${foodId}`).set(auth(token)).expect(404);
  });

  it("rejects updating and deleting another user's food", async () => {
    const ownerToken = await register();
    const intruderToken = await register();
    const foodId = await createPersonalFood(ownerToken);

    await http()
      .patch(`/api/foods/${foodId}`)
      .set(auth(intruderToken))
      .send({ caloriesPer100g: 1 })
      .expect(404);

    await http()
      .delete(`/api/foods/${foodId}`)
      .set(auth(intruderToken))
      .expect(404);

    const stillThere = await http()
      .get(`/api/foods/${foodId}`)
      .set(auth(ownerToken))
      .expect(200);
    expect(stillThere.body.caloriesPer100g).toBe(389);
  });

  it('validates the patch body, ids and auth', async () => {
    const token = await register();
    const foodId = await createPersonalFood(token);

    const invalid = await http()
      .patch(`/api/foods/${foodId}`)
      .set(auth(token))
      .send({ caloriesPer100g: 1001 })
      .expect(400);
    expect(invalid.body.fieldErrors).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ field: 'caloriesPer100g' }),
      ]),
    );

    await http()
      .patch('/api/foods/not-a-uuid')
      .set(auth(token))
      .send({ caloriesPer100g: 100 })
      .expect(400);

    await http().delete('/api/foods/not-a-uuid').set(auth(token)).expect(400);

    await http()
      .patch(`/api/foods/${randomUUID()}`)
      .send({ caloriesPer100g: 100 })
      .expect(401);
  });
});

describe('food upload route', () => {
  it('rejects a missing file', async () => {
    const token = await register();
    await http().post('/api/food/upload').set(auth(token)).expect(400);
  });

  it('rejects an unsupported mime type', async () => {
    const token = await register();
    await http()
      .post('/api/food/upload')
      .set(auth(token))
      .attach('file', Buffer.from('not an image'), {
        filename: 'note.txt',
        contentType: 'text/plain',
      })
      .expect(400);
  });
});

describe('food serving routes', () => {
  async function createFood(token: string): Promise<string> {
    const res = await http()
      .post('/api/foods')
      .set(auth(token))
      .send({ name: `e2e-product-${randomUUID()}`, caloriesPer100g: 100 })
      .expect(201);
    return (res.body as { id: string }).id;
  }

  it('creates, updates and deletes a personal portion', async () => {
    const token = await register();
    const foodId = await createFood(token);

    const created = await http()
      .post(`/api/foods/${foodId}/servings`)
      .set(auth(token))
      .send({ name: 'cup', grams: 240 })
      .expect(201);
    expect(created.body.source).toBe('user');

    const patched = await http()
      .patch(`/api/foods/${foodId}/servings/${created.body.id as string}`)
      .set(auth(token))
      .send({ grams: 300 })
      .expect(200);
    expect(patched.body.grams).toBe(300);

    const listed = await http()
      .get(`/api/foods/${foodId}`)
      .set(auth(token))
      .expect(200);
    expect(listed.body.servings).toHaveLength(1);

    await http()
      .delete(`/api/foods/${foodId}/servings/${created.body.id as string}`)
      .set(auth(token))
      .expect(200);

    const after = await http()
      .get(`/api/foods/${foodId}`)
      .set(auth(token))
      .expect(200);
    expect(after.body.servings).toHaveLength(0);
  });

  it('rejects a duplicate portion name with 409', async () => {
    const token = await register();
    const foodId = await createFood(token);

    await http()
      .post(`/api/foods/${foodId}/servings`)
      .set(auth(token))
      .send({ name: 'cup', grams: 240 })
      .expect(201);

    await http()
      .post(`/api/foods/${foodId}/servings`)
      .set(auth(token))
      .send({ name: 'cup', grams: 300 })
      .expect(409);
  });

  it('reports an unknown portion as missing', async () => {
    const token = await register();
    const foodId = await createFood(token);

    await http()
      .patch(`/api/foods/${foodId}/servings/${randomUUID()}`)
      .set(auth(token))
      .send({ grams: 100 })
      .expect(404);

    await http()
      .delete(`/api/foods/${foodId}/servings/${randomUUID()}`)
      .set(auth(token))
      .expect(404);
  });

  it('rejects a zero-gram portion and a non-uuid food id', async () => {
    const token = await register();
    const foodId = await createFood(token);

    await http()
      .post(`/api/foods/${foodId}/servings`)
      .set(auth(token))
      .send({ name: 'cup', grams: 0 })
      .expect(400);

    await http()
      .post('/api/foods/not-a-uuid/servings')
      .set(auth(token))
      .send({ name: 'cup', grams: 100 })
      .expect(400);
  });
});
