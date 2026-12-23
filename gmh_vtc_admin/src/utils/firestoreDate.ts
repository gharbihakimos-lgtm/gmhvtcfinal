export interface TimestampLike {
  toDate?: () => Date;
  toMillis?: () => number;
}

export function toDateSafe(value: unknown): Date | null {
  if (!value) return null;
  if (value instanceof Date) return Number.isNaN(value.getTime()) ? null : value;
  if (typeof value === 'object' && value !== null && 'toDate' in value) {
    const candidate = (value as TimestampLike).toDate?.();
    if (candidate instanceof Date && !Number.isNaN(candidate.getTime())) {
      return candidate;
    }
  }
  if (typeof value === 'string' || typeof value === 'number') {
    const parsed = new Date(value);
    return Number.isNaN(parsed.getTime()) ? null : parsed;
  }
  return null;
}

export function parseMoney(value: unknown): number {
  if (typeof value === 'number') {
    return Number.isFinite(value) ? value : 0;
  }
  if (typeof value === 'string') {
    const normalized = value.replace(',', '.').replace(/[^\d.-]/g, '');
    const parsed = Number.parseFloat(normalized);
    return Number.isFinite(parsed) ? parsed : 0;
  }
  return 0;
}

const parisDayFormatter = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'Europe/Paris',
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
});

const parisHourFormatter = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Europe/Paris',
  hour: '2-digit',
  hourCycle: 'h23',
});

/** Returns YYYY-MM-DD in Europe/Paris timezone. */
export function getParisDayKey(date: Date): string {
  return parisDayFormatter.format(date);
}

/** Returns 0..23 hour in Europe/Paris timezone. */
export function getParisHour(date: Date): number {
  const hour = Number.parseInt(parisHourFormatter.format(date), 10);
  return Number.isFinite(hour) && hour >= 0 && hour <= 23 ? hour : date.getHours();
}

/** Compares a YYYY-MM-DD date string strictly against today in local Europe/Paris time. */
export function isDateStringExpired(dateStr?: string): boolean {
  if (!dateStr || !/^\d{4}-\d{2}-\d{2}$/.test(dateStr)) return false;
  return dateStr < getParisDayKey(new Date());
}

export function formatShortParisDay(dayKey: string): string {
  const [year, month, day] = dayKey.split('-').map(Number);
  if (!year || !month || !day) return dayKey;
  return new Date(Date.UTC(year, month - 1, day, 12)).toLocaleDateString('fr-FR', {
    day: '2-digit',
    month: 'short',
    timeZone: 'Europe/Paris',
  });
}
