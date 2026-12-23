// Amounts sent to Stripe are integer cents.
const cents = value => Math.round(Number(value) * 100);

function planSettlement(ride, payments) {
  const total = cents(ride.finalPrice ?? ride.price);
  const commission = cents(ride.commissionAmount);
  const payout = cents(ride.driverPayout);
  if (![total, commission, payout].every(Number.isSafeInteger) ||
      total < 0 || commission < 0 || payout < 0 || commission + payout !== total) {
    return { status: 'review', reason: 'invalid_amounts' };
  }
  if (ride.paymentMethod === 'Espèces') {
    return { status: 'cash_commission_due', commission, payout };
  }
  if (!ride.paymentIntentId || ride.groupId) {
    return { status: 'review', reason: 'payment_not_linked' };
  }
  if (!payments.length || payments.some(p => p.status !== 'succeeded' ||
      p.currency !== 'eur' || !p.charge || !Number.isSafeInteger(p.amount) || p.amount < 0)) {
    return { status: 'review', reason: 'payment_not_confirmed' };
  }
  const paid = payments.reduce((sum, p) => sum + p.amount, 0);
  if (paid < total) return { status: 'balance_due', remaining: total - paid, paid };
  if (paid > total) return { status: 'review', reason: 'overpayment' };
  let remaining = payout;
  const transfers = payments.map(p => {
    const amount = Math.min(remaining, p.amount);
    remaining -= amount;
    return { charge: p.charge, amount };
  }).filter(p => p.amount > 0);
  return { status: 'ready', commission, payout, transfers };
}

module.exports = { cents, planSettlement };
