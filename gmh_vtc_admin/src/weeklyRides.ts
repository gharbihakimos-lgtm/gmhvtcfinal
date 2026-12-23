// Reporting weeks use Paris local time, including daylight-saving changes.
const zone = 'Europe/Paris';
const partsFormatter = new Intl.DateTimeFormat('en-GB', {
  timeZone: zone, year: 'numeric', month: '2-digit', day: '2-digit',
  hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23',
});

function parisParts(date: Date) {
  const parts = Object.fromEntries(partsFormatter.formatToParts(date).map(p => [p.type, p.value]));
  return {
    year: Number(parts.year), month: Number(parts.month), day: Number(parts.day),
    hour: Number(parts.hour), minute: Number(parts.minute), second: Number(parts.second),
  };
}

// Calendar dates are represented in UTC for date arithmetic only.
function calendarDate(date: Date) {
  const p = parisParts(date);
  return new Date(Date.UTC(p.year, p.month - 1, p.day));
}

function addDays(date: Date, count: number) {
  const result = new Date(date);
  result.setUTCDate(result.getUTCDate() + count);
  return result;
}

function parisAtFour(day: Date) {
  const desired = Date.UTC(day.getUTCFullYear(), day.getUTCMonth(), day.getUTCDate(), 4);
  let instant = desired;
  for (let i = 0; i < 3; i++) {
    const p = parisParts(new Date(instant));
    const displayed = Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second);
    instant += desired - displayed;
  }
  return new Date(instant);
}

export function reportingWeek(now: Date, offset = 0) {
  const p = parisParts(now);
  let day = calendarDate(now);
  if (p.hour < 4) day = addDays(day, -1);
  const monday = addDays(day, -((day.getUTCDay() + 6) % 7) + offset * 7);
  const days = Array.from({ length: 7 }, (_, i) => addDays(monday, i));
  const boundaries = [...days.map(parisAtFour), parisAtFour(addDays(monday, 7))];
  return { days, boundaries, start: boundaries[0], end: boundaries[7] };
}

export function formatReportingDay(day: Date) {
  return new Intl.DateTimeFormat('fr-FR', {
    timeZone: 'UTC', weekday: 'short', day: 'numeric', month: 'short',
  }).format(day);
}

export interface WeeklyRide {
  driverId?: string;
  driverName?: string;
  vehicleType?: string;
  finalPrice?: number;
  price?: number;
  tipAmount?: number;
  commissionAmount?: number;
  commissionRate?: number;
  driverPayout?: number;
  paymentSettlement?: { status: string; commission?: number; remaining?: number };
  stripeTransferId?: string;
  completedAt?: { toDate: () => Date };
}

export interface WeeklyTotals {
  revenue: number;
  commission: number;
  payout: number;
  rides: number;
  questBonuses: number;
}

export const emptyTotals = (): WeeklyTotals => ({ revenue: 0, commission: 0, payout: 0, rides: 0, questBonuses: 0 });

export function summarizeWeek(rides: WeeklyRide[], week: ReturnType<typeof reportingWeek>, defaultRate = 0.2) {
  const total = emptyTotals();
  const daily = Array.from({ length: 7 }, emptyTotals);
  const drivers: Record<string, WeeklyTotals & { name: string }> = {};
  for (const ride of rides) {
    const date = ride.completedAt?.toDate?.();
    if (!date) continue;
    const day = week.boundaries.findIndex((start, i) => i < 7 && date >= start && date < week.boundaries[i + 1]);
    if (day < 0) continue;
    if (ride.vehicleType === 'Bonus Quête') {
      const bonus = Number(ride.tipAmount ?? 0);
      if (!Number.isFinite(bonus) || bonus < 0) continue;
      total.questBonuses += bonus;
      daily[day].questBonuses += bonus;
      if (ride.driverId) {
        const driver = drivers[ride.driverId] ??= { ...emptyTotals(), name: ride.driverName || 'Chauffeur' };
        driver.questBonuses += bonus;
      }
      continue;
    }
    const revenue = Number(ride.finalPrice ?? ride.price ?? 0);
    if (!Number.isFinite(revenue) || revenue < 0) continue;
    const rate = ride.commissionRate ?? defaultRate;
    const commission = Number(ride.commissionAmount ?? Math.round(revenue * rate * 100) / 100);
    const payout = Number(ride.driverPayout ?? Math.round((revenue - commission) * 100) / 100);
    if (!Number.isFinite(commission) || !Number.isFinite(payout)) continue;
    const add = (target: WeeklyTotals) => {
      target.revenue += revenue;
      target.commission += commission;
      target.payout += payout;
      target.rides++;
    };
    add(total);
    add(daily[day]);
    if (ride.driverId) {
      const driver = drivers[ride.driverId] ??= { ...emptyTotals(), name: ride.driverName || 'Chauffeur' };
      add(driver);
    }
  }
  return { total, daily, drivers };
}
