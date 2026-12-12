import { z } from 'zod';

/**
 * One volume rule for every water entry: manual tracking, scan analysis and
 * the database check constraint. Keeping these in sync avoids the situation
 * where a detected or entered volume is accepted by one layer and rejected by
 * another (which used to drop scan items silently).
 */
export const WATER_AMOUNT_MIN_ML = 1;
export const WATER_AMOUNT_MAX_ML = 3000;

export const waterAmountSchema = z
  .number()
  .int()
  .min(WATER_AMOUNT_MIN_ML)
  .max(WATER_AMOUNT_MAX_ML);
