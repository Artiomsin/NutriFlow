import { describe, expect, it } from 'bun:test';

import { rangeQuerySchema } from './analytics.schema';

describe('analytics.schema', () => {
  it('strips the retired tz query param so older clients still work', () => {
    const result = rangeQuerySchema.safeParse({
      from: '2026-01-05',
      to: '2026-01-11',
      tz: 'UTC',
    });
    if (!result.success) throw new Error('Unexpected validation failure');
    expect(result.data).toEqual({
      from: '2026-01-05',
      to: '2026-01-11',
    });
  });
});
