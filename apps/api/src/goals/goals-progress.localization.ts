export type ProgressLocale = 'en' | 'ru';

/**
 * Canonical user-facing progress copy is English. It is persisted in
 * recommendation reasons and mirrored as catalog keys on the client, so
 * localization happens only here, at response serialization, keyed by the
 * exact English sentence. Unknown sentences pass through unchanged.
 */
const RU_BY_EN: Readonly<Record<string, string>> = {
  // Recommendation texts
  'Everything is on track. No changes needed.':
    'Всё идёт по плану. Изменений не требуется.',
  'Not enough data for a reliable conclusion. Keep logging your weight (>= 3 times per period) and nutrition (>= 4 days). No plan changes for now.':
    'Недостаточно данных для надёжного вывода. Продолжайте записывать вес (не менее 3 раз за период) и питание (не менее 4 дней). Пока без изменений плана.',
  'Everything is on track. Your trend and adherence are within the expected range.':
    'Всё идёт по плану. Ваш тренд и соблюдение плана в ожидаемом диапазоне.',
  'Your weight is changing faster than planned. Consider adjusting the plan to a safer, more sustainable pace.':
    'Ваш вес меняется быстрее, чем запланировано. Рассмотрите корректировку плана к более безопасному и устойчивому темпу.',
  'Your pace is consistently off plan despite good adherence. A moderate adjustment within safe limits may help.':
    'Ваш темп стабильно отличается от плана, несмотря на хорошее соблюдение. Умеренная корректировка в безопасных пределах может помочь.',
  'The plan may be hard to follow at your current adherence. Consider easing the goal (a more realistic pace/calorie target) instead of tightening it.':
    'План может быть трудно соблюдать при вашем текущем соблюдении. Рассмотрите смягчение цели (более реалистичный темп/цель калорий), а не её ужесточение.',
  'Adherence is low. Consider easing the goal and focusing on consistency.':
    'Соблюдение плана низкое. Рассмотрите смягчение цели и сосредоточьтесь на регулярности.',
  'There are small deviations, but no clear persistent issue. Keep monitoring.':
    'Есть небольшие отклонения, но явной устойчивой проблемы нет. Продолжайте отслеживать.',
  'There is a small deviation from the plan. You can adjust calories and macros without changing pace or target date.':
    'Есть небольшое отклонение от плана. Вы можете скорректировать калории и макросы, не меняя темп и дату цели.',
  'The small deviation remains. You can apply the next quick adjustment later.':
    'Небольшое отклонение сохраняется. Следующую быструю корректировку можно будет применить позже.',
  'Protein has been consistently low. Keep calories steady for now and prioritize protein before tightening.':
    'Белка стабильно не хватает. Пока держите калории без изменений и отдавайте приоритет белку, прежде чем ужесточать план.',
  'A plan recommendation is ready. Review it in Goals to apply or dismiss it.':
    'Готова рекомендация по плану. Проверьте её в разделе «Цели», чтобы применить или отклонить.',
  // Achievement messages
  'Not enough data to determine goal achievement from the trend.':
    'Недостаточно данных, чтобы определить достижение цели по тренду.',
  'Weight is stably holding within the target range based on trend.':
    'Вес стабильно удерживается в целевом диапазоне по тренду.',
  'Weight is within range based on trend, but stability is still being confirmed.':
    'Вес в диапазоне по тренду, но стабильность ещё подтверждается.',
  'Trend weight is below the target maintenance range.':
    'Вес по тренду ниже целевого диапазона поддержания.',
  'Trend weight is above the target maintenance range.':
    'Вес по тренду выше целевого диапазона поддержания.',
  'Target weight/range for maintenance is not set.':
    'Целевой вес/диапазон для поддержания не задан.',
  'Weight is staying within the target range based on trend.':
    'Вес остаётся в целевом диапазоне по тренду.',
  'Trend weight is outside the maintenance range.':
    'Вес по тренду вне диапазона поддержания.',
  'Target weight is not set.': 'Целевой вес не задан.',
  'Goal reached based on trend. You can switch to maintenance, set a new goal, or adjust your pace.':
    'Цель достигнута по тренду. Вы можете перейти к поддержанию, задать новую цель или скорректировать темп.',
  'Goal not reached yet based on trend.':
    'Цель по тренду пока не достигнута.',
  // Adjustment notes
  'Limited by safe calorie bounds.':
    'Ограничено безопасными границами калорий.',
  'Pace eased for better safety and sustainability.':
    'Темп смягчён ради безопасности и устойчивости.',
  'A small adjustment to return to maintenance.':
    'Небольшая корректировка для возврата к поддержанию.',
  'A moderate pace adjustment within safe limits.':
    'Умеренная корректировка темпа в безопасных пределах.',
  'Plan eased to make it easier to follow.':
    'План смягчён, чтобы его было легче соблюдать.',
  // Progress-apply errors (goals.controller)
  'A plan review is pending. Review it in Goals before applying a quick adjustment.':
    'План ожидает проверки. Проверьте его в разделе «Цели», прежде чем применять быструю корректировку.',
  'No quick adjustment to apply': 'Нет быстрой корректировки для применения',
  'Quick adjustment is not available yet. Keep following the current plan.':
    'Быстрая корректировка ещё недоступна. Пока следуйте текущему плану.',
  'Provided metrics do not match current progress adjustment. Refresh progress and retry.':
    'Переданные метрики не соответствуют текущей корректировке прогресса. Обновите прогресс и попробуйте снова.',
};

export function parseProgressLocale(
  acceptLanguage: string | undefined | null,
): ProgressLocale {
  if (!acceptLanguage) return 'en';
  const first = acceptLanguage.split(',')[0]?.trim().toLowerCase() ?? '';
  return first.startsWith('ru') ? 'ru' : 'en';
}

export function localizeProgressText(
  text: string,
  locale: ProgressLocale,
): string {
  if (locale === 'en') return text;
  return RU_BY_EN[text] ?? text;
}

const MACRO_NAMES: Record<ProgressLocale, Record<string, string>> = {
  en: { protein_low: 'protein', fat_low: 'fat', carbs_low: 'carbs' },
  ru: { protein_low: 'белок', fat_low: 'жиры', carbs_low: 'углеводы' },
};

export function buildMacroWarningText(
  warnings: readonly string[],
  locale: ProgressLocale,
): string | null {
  if (warnings.length === 0) return null;
  const names = warnings
    .map((w) => MACRO_NAMES[locale][w] ?? w)
    .join(', ');
  return locale === 'ru'
    ? `Регулярность макросов низкая (${names}). Сосредоточьтесь на балансе макросов; корректировка калорий остаётся основным сигналом.`
    : `Macro consistency is low (${names}). Focus on macro balance; calorie adjustment remains the primary signal.`;
}
