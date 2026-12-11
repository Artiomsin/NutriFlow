import { describe, expect, test } from 'bun:test';
import {
  buildMacroWarningText,
  localizeProgressText,
  parseProgressLocale,
} from './goals-progress.localization';

describe('parseProgressLocale', () => {
  test('defaults to en', () => {
    expect(parseProgressLocale(undefined)).toBe('en');
    expect(parseProgressLocale(null)).toBe('en');
    expect(parseProgressLocale('en-US,en;q=0.9')).toBe('en');
    expect(parseProgressLocale('de-DE,de;q=0.9')).toBe('en');
  });

  test('detects ru as first language', () => {
    expect(parseProgressLocale('ru')).toBe('ru');
    expect(parseProgressLocale('ru-RU,ru;q=0.9,en;q=0.8')).toBe('ru');
  });
});

describe('localizeProgressText', () => {
  test('returns canonical copy for en', () => {
    const text = 'Everything is on track. No changes needed.';
    expect(localizeProgressText(text, 'en')).toBe(text);
  });

  test('translates known progress sentences for ru', () => {
    expect(
      localizeProgressText(
        'Everything is on track. No changes needed.',
        'ru',
      ),
    ).toBe('Всё идёт по плану. Изменений не требуется.');
  });

  test('passes unknown sentences through unchanged', () => {
    expect(localizeProgressText('Something else entirely.', 'ru')).toBe(
      'Something else entirely.',
    );
  });
});

describe('buildMacroWarningText', () => {
  test('is null without warnings', () => {
    expect(buildMacroWarningText([], 'ru')).toBeNull();
  });

  test('localizes macro names and sentence', () => {
    expect(buildMacroWarningText(['protein_low', 'carbs_low'], 'en')).toBe(
      'Macro consistency is low (protein, carbs). Focus on macro balance; calorie adjustment remains the primary signal.',
    );
    expect(buildMacroWarningText(['protein_low', 'carbs_low'], 'ru')).toBe(
      'Регулярность макросов низкая (белок, углеводы). Сосредоточьтесь на балансе макросов; корректировка калорий остаётся основным сигналом.',
    );
  });
});
