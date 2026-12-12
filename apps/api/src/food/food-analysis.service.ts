import {
  Injectable,
  Inject,
  Logger,
  ServiceUnavailableException,
  BadGatewayException,
  GatewayTimeoutException,
} from '@nestjs/common';
import { createHash } from 'node:crypto';
import sharp from 'sharp';
import { isNull } from 'drizzle-orm';
import type { Db } from '../db/db';
import { DB } from '../db/db.module';
import { foodCategories } from '../db/schema/foodCategories';
import { RedisService } from '../redis/redis.service';
import {
  foodAnalysisItemSchema,
  type FoodAnalysisFoodItem,
  type FoodAnalysisItem,
  type FoodAnalysisResult,
} from './food.schema';
import { FoodMatcherService } from './food-matcher.service';
import { buildVisionProviders } from './vision/providers';
import type { VisionProvider } from './vision/vision.types';
import { env } from '../config/env';
import { AnalysisQuotaService } from './analysis-quota.service';
import { roundGrams, roundNutrition } from '../common/nutrition/precision';
import {
  WATER_AMOUNT_MAX_ML,
  WATER_AMOUNT_MIN_ML,
} from '../common/validation/waterAmount';

const PROVIDER_TIMEOUT_MS = 30_000;
const TIMEOUT_SENTINEL = 'vision-timeout';
const CACHE_MAX_ENTRIES = 500;
const REDIS_CACHE_PREFIX = 'nutriflow:food-analysis:';
const MAX_ITEMS = 8;
// Water items whose volumes differ by at most 10% describe the same container.
// A 30% window merged a 200 ml glass with a 250 ml glass, which are commonly
// different containers; 10% still collapses a bottle reported twice.
const WATER_DUPLICATE_TOLERANCE = 0.1;
const MAX_WATER_CONTAINERS = 8;

type CacheEntry = { result: FoodAnalysisResult; at: number };

@Injectable()
export class FoodAnalysisService {
  private readonly logger = new Logger(FoodAnalysisService.name);

  private readonly cache = new Map<string, CacheEntry>();

  // Analyses currently in flight, keyed by image hash. Concurrent requests for
  // the same image join the existing promise instead of calling the provider
  // again, so a double-tap or a retry cannot spend the quota twice.
  private readonly inFlight = new Map<string, Promise<FoodAnalysisResult>>();

  private readonly cacheTtlMs = env.ANALYSIS_CACHE_TTL_MS;

  private readonly providerTimeoutMs = PROVIDER_TIMEOUT_MS;

  private providers: VisionProvider[];

  constructor(
    private readonly matcher: FoodMatcherService,
    private readonly analysisQuota: AnalysisQuotaService,
    @Inject(DB) private readonly db: Db,
    private readonly redis: RedisService,
  ) {
    this.providers = buildVisionProviders();
  }

  /**
   * Shared catalog category names, the only ones the model may pick from.
   * Read on every analysis rather than cached: the query is trivial next to a
   * vision call, and a stale list would let a removed category slip through.
   */
  private async systemCategoryNames(): Promise<string[]> {
    const rows = await this.db
      .select({ name: foodCategories.name })
      .from(foodCategories)
      .where(isNull(foodCategories.createdBy))
      .orderBy(foodCategories.name);

    return rows.map((r) => r.name);
  }

  async analyzePhoto(
    userId: string,
    file: {
      buffer: Buffer;
      mimetype: string;
      originalname: string;
      size: number;
    },
  ): Promise<FoodAnalysisResult> {
    if (!this.providers.length) {
      this.logger.warn('No vision provider is configured');
      throw new ServiceUnavailableException(
        'Food analysis service is not configured',
      );
    }

    const { buffer, mimeType } = await this.compressImage(
      file.buffer,
      file.mimetype,
    );

    // The result depends on which products the caller may see, so the cache is
    // scoped to the user: a shared key would hand one user's matches to another.
    const cacheKey = `${userId}:${this.hashImage(buffer)}`;
    const cached = await this.cacheGet(cacheKey);
    if (cached) {
      this.logger.log('Vision cache hit, skipping providers');
      return cached;
    }

    const pending = this.inFlight.get(cacheKey);
    if (pending) {
      this.logger.log('Vision analysis already in flight, joining it');
      return pending;
    }

    const analysis = this.runReservedAnalysis(
      cacheKey,
      userId,
      buffer,
      mimeType,
    );
    this.inFlight.set(cacheKey, analysis);
    try {
      return await analysis;
    } finally {
      this.inFlight.delete(cacheKey);
    }
  }

  private async runReservedAnalysis(
    cacheKey: string,
    userId: string,
    buffer: Buffer,
    mimeType: string,
  ): Promise<FoodAnalysisResult> {
    // Reserve only after cache and in-flight checks have missed. A failed
    // analysis refunds its slot; a cache hit or joined request spends none.
    const reservation = await this.analysisQuota.tryReserve(userId);
    let result: FoodAnalysisResult;
    try {
      result = await this.runAnalysis(cacheKey, userId, buffer, mimeType);
    } catch (error) {
      // Once a provider timed out, it may already have accepted and billed the
      // request. Do not refund the slot: a retry must not turn one unknown
      // provider outcome into unbounded paid attempts.
      if (error instanceof GatewayTimeoutException) {
        await this.analysisQuota.consume(userId, reservation);
        throw error;
      }
      await this.analysisQuota.release(userId, reservation);
      throw error;
    }
    await this.analysisQuota.consume(userId, reservation);
    return result;
  }

  private async runAnalysis(
    cacheKey: string,
    userId: string,
    buffer: Buffer,
    mimeType: string,
  ): Promise<FoodAnalysisResult> {
    const raw = await this.analyzeWithProviders(buffer, mimeType);

    const allowed = new Set(await this.systemCategoryNames());
    const items = this.sanitizeCategories(
      this.normalizeItems(raw),
      allowed,
    ).slice(0, MAX_ITEMS);

    const parsed: FoodAnalysisItem[] = [];
    for (const item of items) {
      const rounded = this.round(item);
      const result = foodAnalysisItemSchema.safeParse(rounded);
      if (result.success) {
        parsed.push(result.data);
      } else if (item.kind === 'water') {
        this.logger.warn(
          'Dropping water item that could not be validated: ' +
            JSON.stringify(result.error.flatten()),
        );
      } else {
        this.logger.warn(
          'Vision response item failed Zod validation: ' +
            JSON.stringify(result.error.flatten()),
        );
      }
    }

    // Vision models frequently describe one container of water twice (the
    // bottle plus its reflection, label or a second estimate of the same
    // volume). Collapse those near-duplicate water items so a single bottle
    // is logged as a single item.
    const deduped = this.dedupeWater(parsed);
    const withContainers = this.expandWaterContainers(deduped).slice(
      0,
      MAX_ITEMS,
    );

    if (!withContainers.length) {
      await this.cacheSet(cacheKey, []);
      return [];
    }

    const foodItems = withContainers.filter(
      (item): item is FoodAnalysisFoodItem => item.kind === 'food',
    );
    const matchedFoodItems = await this.matcher.matchItems(foodItems, userId);

    // Food matching changes food values only. Reinsert those values into the
    // validated array so water stays in the same visual order as the photo.
    let foodIndex = 0;
    const result = withContainers.map((item) => {
      if (item.kind === 'water') {
        return item;
      }

      const matched = matchedFoodItems[foodIndex];
      foodIndex += 1;
      return matched ?? item;
    });

    await this.cacheSet(cacheKey, result);
    return result;
  }

  private async analyzeWithProviders(
    buffer: Buffer,
    mimeType: string,
  ): Promise<unknown> {
    const image = { data: buffer.toString('base64'), mimeType };
    const prompt = await this.prompt();
    let lastStatus: number | null = null;

    for (const provider of this.providers) {
      try {
        const text = await this.withTimeout((signal) =>
          provider.analyze(image, prompt, signal),
        );

        this.logger.log(
          `Vision (${provider.name}) raw response: ${text.slice(0, 1000)}`,
        );

        try {
          return this.parseJson(text);
        } catch {
          this.logger.warn(`Vision (${provider.name}) returned invalid JSON`);
          lastStatus = null;
          continue;
        }
      } catch (e) {
        const anyErr = e as { message?: string };

        if (anyErr?.message === TIMEOUT_SENTINEL) {
          this.logger.error(
            `Vision (${provider.name}) timed out after ${
              this.providerTimeoutMs / 1000
            }s`,
          );
          // Do not fail over after a timeout. The preceding provider may have
          // already accepted the request, so another paid call could duplicate
          // one photo analysis.
          throw this.toException(504);
        }

        const status = this.extractStatus(e);
        lastStatus = status;
        this.logger.error(
          `Vision (${provider.name}) request failed: ${status} — ${
            anyErr?.message ?? 'unknown error'
          }`,
        );

        if (status === 408 || status === 504) {
          // The provider reports an unknown timeout outcome. It may have
          // accepted the image, so do not start another paid provider call.
          throw this.toException(status);
        }

        if (this.isFallbackStatus(status)) {
          this.logger.warn(
            `Vision ${provider.name} unavailable, trying next provider`,
          );
          continue;
        }

        throw this.toException(status);
      }
    }

    throw this.toException(lastStatus);
  }

  private async withTimeout<T>(
    operation: (signal: AbortSignal) => Promise<T>,
  ): Promise<T> {
    const controller = new AbortController();
    const timer = setTimeout(
      () => controller.abort(TIMEOUT_SENTINEL),
      this.providerTimeoutMs,
    );
    try {
      return await operation(controller.signal);
    } catch (error) {
      if (controller.signal.aborted) {
        throw new Error(TIMEOUT_SENTINEL, { cause: error });
      }
      throw error;
    } finally {
      clearTimeout(timer);
    }
  }

  private parseJson(text: string): unknown {
    const trimmed = text.trim();
    const withoutFence = trimmed.startsWith('```')
      ? trimmed
          .replace(/^```[a-zA-Z]*\s*/, '')
          .replace(/```$/, '')
          .trim()
      : trimmed;
    return JSON.parse(withoutFence);
  }

  private hashImage(buffer: Buffer): string {
    return createHash('sha256').update(buffer).digest('hex');
  }

  private async cacheSet(
    key: string,
    result: FoodAnalysisResult,
  ): Promise<void> {
    this.setLocalCache(key, result);

    if (!Number.isFinite(this.cacheTtlMs) || this.cacheTtlMs <= 0) {
      return;
    }

    await this.redis.set(
      `${REDIS_CACHE_PREFIX}${key}`,
      JSON.stringify(result),
      this.cacheTtlMs,
    );
  }

  private setLocalCache(key: string, result: FoodAnalysisResult): void {
    if (this.cache.size >= CACHE_MAX_ENTRIES) {
      const oldest = this.cache.keys().next().value;
      if (oldest !== undefined) {
        this.cache.delete(oldest);
      }
    }
    this.cache.set(key, { result, at: Date.now() });
  }

  private async cacheGet(key: string): Promise<FoodAnalysisResult | null> {
    const local = this.cache.get(key);
    if (local) {
      if (Date.now() - local.at < this.cacheTtlMs) return local.result;
      this.cache.delete(key);
    }

    const redisKey = `${REDIS_CACHE_PREFIX}${key}`;
    const serialized = await this.redis.get(redisKey);
    if (!serialized) return null;

    try {
      const parsed = foodAnalysisItemSchema
        .array()
        .safeParse(JSON.parse(serialized));
      if (!parsed.success) {
        void this.redis.delete(redisKey);
        return null;
      }

      this.setLocalCache(key, parsed.data);
      return parsed.data;
    } catch {
      void this.redis.delete(redisKey);
      return null;
    }
  }

  private isFallbackStatus(status: number | null): boolean {
    if (status === null) return false;
    return (
      status === 401 ||
      status === 403 ||
      status === 404 ||
      status === 429 ||
      (status >= 500 && status !== 504)
    );
  }

  private toException(status: number | null): Error {
    if (status === 408 || status === 504) {
      return new GatewayTimeoutException(
        'Food analysis service timed out. Please try again later.',
      );
    }
    if (status === 429) {
      return new ServiceUnavailableException(
        'Too many analysis requests. Please wait a moment and try again.',
      );
    }
    if (status === 503) {
      return new ServiceUnavailableException(
        'Food analysis service is temporarily overloaded. Please try again later.',
      );
    }
    return new BadGatewayException(
      'Food analysis service failed. Please try again later.',
    );
  }

  private extractStatus(e: unknown): number | null {
    if (typeof e !== 'object' || e === null) return null;

    const anyErr = e as {
      status?: number | string;
      code?: number | string;
      error?: { code?: number | string; status?: number | string };
    };

    const raw =
      anyErr.error?.code ??
      anyErr.code ??
      anyErr.error?.status ??
      anyErr.status;
    if (raw == null) return null;

    const num = typeof raw === 'number' ? raw : Number(raw);
    return Number.isFinite(num) ? num : null;
  }

  private normalizeItems(raw: unknown): Array<Record<string, unknown>> {
    if (Array.isArray(raw)) {
      return raw;
    }
    if (raw && typeof raw === 'object') {
      const wrapped = (raw as { items?: unknown }).items;
      if (Array.isArray(wrapped)) {
        return wrapped as Array<Record<string, unknown>>;
      }
      return [raw as Record<string, unknown>];
    }
    return [];
  }

  /**
   * Drops categories the model invented. The prompt already restricts it to
   * the system list, but a hallucinated name would otherwise reach the client
   * and, from there, create a stray personal category on save. An unknown or
   * blank value becomes null, which the client shows as "uncategorized".
   */
  private sanitizeCategories(
    items: Array<Record<string, unknown>>,
    allowed: Set<string>,
  ): Array<Record<string, unknown>> {
    return items.map((item) => {
      const raw = item['category'];
      if (typeof raw !== 'string') return item;

      const clean = raw.trim();
      if (allowed.has(clean)) {
        return item['category'] === clean ? item : { ...item, category: clean };
      }

      if (clean) {
        this.logger.warn(`Vision returned unknown category "${clean}"`);
      }
      return { ...item, category: null };
    });
  }

  /**
   * Collapses water items that describe the same physical container. The
   * first occurrence keeps its position (visual order); the amount and
   * confidence come from the highest-confidence detection in the group.
   * Clearly different volumes (a glass and a bottle) are kept apart.
   *
   * Two identical bottles are indistinguishable from one bottle reported
   * twice without object positions, so the prompt asks the model to report an
   * explicit `containers` count for identical containers instead of repeating
   * the same volume. Items with an explicit count bypass this heuristic.
   */
  private dedupeWater(items: FoodAnalysisItem[]): FoodAnalysisItem[] {
    const kept: FoodAnalysisItem[] = [];
    const isSingleContainer = (item: FoodAnalysisItem): boolean =>
      item.kind === 'water' && (item.containers ?? 1) <= 1;

    for (const item of items) {
      if (item.kind !== 'water' || !isSingleContainer(item)) {
        kept.push(item);
        continue;
      }

      const duplicateIndex = kept.findIndex(
        (candidate) =>
          isSingleContainer(candidate) &&
          candidate.kind === 'water' &&
          this.isSameWaterVolume(candidate.amountMl, item.amountMl),
      );

      const existing = duplicateIndex === -1 ? undefined : kept[duplicateIndex];
      if (duplicateIndex === -1 || existing?.kind !== 'water') {
        kept.push(item);
        continue;
      }

      const existingConfidence = existing.confidence ?? 0;
      const itemConfidence = item.confidence ?? 0;
      const winner = itemConfidence > existingConfidence ? item : existing;

      kept[duplicateIndex] = {
        kind: 'water',
        amountMl: winner.amountMl,
        confidence: winner.confidence,
      };

      this.logger.log(
        `Collapsed duplicate water item (${item.amountMl} ml), ` +
          `keeping one water item at ${winner.amountMl} ml`,
      );
    }

    return kept;
  }

  private isSameWaterVolume(a: number, b: number): boolean {
    const largest = Math.max(a, b);
    if (largest <= 0) return false;
    return Math.abs(a - b) / largest <= WATER_DUPLICATE_TOLERANCE;
  }

  /**
   * Turns one water object that reports several identical containers into one
   * item per container, so the client keeps its existing shape and each
   * bottle stays visible/editable in the scan result.
   */
  private expandWaterContainers(items: FoodAnalysisItem[]): FoodAnalysisItem[] {
    const expanded: FoodAnalysisItem[] = [];

    for (const item of items) {
      if (item.kind !== 'water' || (item.containers ?? 1) <= 1) {
        expanded.push(item);
        continue;
      }

      const count = Math.min(item.containers ?? 1, MAX_WATER_CONTAINERS);
      const water: FoodAnalysisItem = {
        kind: 'water',
        amountMl: item.amountMl,
        confidence: item.confidence,
      };
      for (let i = 0; i < count; i += 1) {
        expanded.push(water);
      }
    }

    return expanded;
  }

  private async prompt() {
    const categories = await this.systemCategoryNames();

    return [
      'Analyze visible food and plain drinking water in this photo.',
      'There may be one or more food dishes, and separate containers of water.',
      'Return ONLY valid JSON with no markdown: an ARRAY of objects.',
      'Every object must include a "kind" field.',
      'For food return:',
      '{ "kind": "food", "name": string, "category": string, "grams": number,',
      '  "calories": number, "protein": number, "fat": number, "carbs": number,',
      '  "unit": "g" | "ml", "confidence": number }',
      'For plain drinking water return:',
      `{ "kind": "water", "amountMl": number between ${WATER_AMOUNT_MIN_ML} and ${WATER_AMOUNT_MAX_ML}, "containers": number,`,
      '  "confidence": number }',
      'Use kind "water" ONLY for plain still or sparkling water.',
      'Do NOT classify tea, coffee, juice, milk, alcohol, soup, smoothies,',
      'cocktails, or flavored drinks as water.',
      'Return EXACTLY ONE water object per distinct container volume.',
      'Never emit several water objects for the same container: a bottle, its',
      'reflection, its label, and its cap are ONE container. If the photo shows',
      'only one container of water, the array must contain exactly one water object.',
      'If two or more IDENTICAL containers are visible (for example two identical',
      'bottles), return ONE water object with amountMl set to the volume of ONE',
      'container and containers set to how many identical containers you see.',
      'Otherwise set containers to 1.',
      'Use kind "food" for food and calorie-containing drinks.',
      'Nutrients are for the estimated portion, not per 100g.',
      'For grams, estimate with up to THREE decimal places.',
      'For calories, protein, fat, and carbs, estimate to ONE decimal place.',
      'Do not round food nutrition values to whole numbers.',
      'For "category" choose ONE value from this list, copied exactly:',
      categories.length ? categories.join(', ') : '(none available)',
      'If none of them fits, set "category" to null. Never invent a new',
      'category name: anything outside the list is rejected.',
    ].join(' ');
  }

  private async compressImage(
    buffer: Buffer,
    mimetype: string,
  ): Promise<{ buffer: Buffer; mimeType: string }> {
    if (!mimetype.startsWith('image/')) {
      return { buffer, mimeType: mimetype };
    }

    try {
      const compressed = await sharp(buffer)
        .rotate()
        .resize({
          width: 1024,
          height: 1024,
          fit: 'inside',
          withoutEnlargement: true,
        })
        .jpeg({ quality: 70, progressive: true })
        .toBuffer();
      this.logger.log(
        `Image compressed: ${buffer.length} -> ${compressed.length} bytes`,
      );

      if (compressed.length >= buffer.length) {
        this.logger.log('Compressed image is larger — sending original');
        return { buffer, mimeType: mimetype };
      }

      return { buffer: compressed, mimeType: 'image/jpeg' };
    } catch (e) {
      this.logger.warn(
        'Image compression failed, sending original: ' + (e as Error).message,
      );
      return { buffer, mimeType: mimetype };
    }
  }

  /**
   * Vision JSON often carries `null` or `""` for optional numbers. `Number()`
   * would turn those into 0, which is a real value here: 0 ml gets clamped to
   * 1 ml and `containers: 0` fails validation, dropping the whole water card.
   */
  private finiteOrNull(value: unknown): number | null {
    if (typeof value === 'number') {
      return Number.isFinite(value) ? value : null;
    }
    if (typeof value === 'string' && value.trim() !== '') {
      const parsed = Number(value);
      return Number.isFinite(parsed) ? parsed : null;
    }
    return null;
  }

  private round(raw: Record<string, unknown>): Record<string, unknown> {
    const confidence = Number(raw.confidence);
    const roundedConfidence = Number.isFinite(confidence) ? confidence : null;

    if (raw.kind === 'water') {
      const amountMl = this.finiteOrNull(raw.amountMl);
      const containers = this.finiteOrNull(raw.containers);

      // The vision model occasionally reports a volume outside the supported
      // range (e.g. a 5 ml sip or a 5 l jug). Clamp recoverable values instead
      // of letting Zod silently drop the whole item: losing a water card was
      // invisible to the user. Only a missing/non-numeric volume is dropped.
      let normalizedAmount: number | null = null;
      if (amountMl !== null) {
        const roundedAmount = Math.round(amountMl);
        normalizedAmount = Math.min(
          WATER_AMOUNT_MAX_ML,
          Math.max(WATER_AMOUNT_MIN_ML, roundedAmount),
        );
        if (normalizedAmount !== roundedAmount) {
          this.logger.warn(
            `Clamped detected water amount ${roundedAmount} ml into the supported ${WATER_AMOUNT_MIN_ML}–${WATER_AMOUNT_MAX_ML} ml range`,
          );
        }
      } else {
        this.logger.warn(
          'Dropping water item with a missing or non-numeric amount',
        );
      }

      const rounded: Record<string, unknown> = {
        kind: 'water',
        amountMl: normalizedAmount,
        confidence: roundedConfidence,
      };
      if (containers !== null) {
        // A non-positive or oversized count would fail the schema and take the
        // whole water card with it, so keep it inside the supported range.
        rounded.containers = Math.min(
          MAX_WATER_CONTAINERS,
          Math.max(1, Math.round(containers)),
        );
      }
      return rounded;
    }

    const rounded: Record<string, unknown> = {
      ...raw,
      kind: 'food',
      unit: raw.unit === 'ml' ? 'ml' : 'g',
      confidence: roundedConfidence,
    };
    const grams = Number(raw.grams);
    rounded.grams = Number.isFinite(grams) ? roundGrams(grams) : null;

    for (const k of ['calories', 'protein', 'fat', 'carbs']) {
      const v = Number(raw[k]);
      rounded[k] = Number.isFinite(v) ? roundNutrition(v) : null;
    }
    return rounded;
  }
}
