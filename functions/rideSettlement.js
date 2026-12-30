// Amounts sent to Stripe are integer cents.
const cents = value => Math.round(Number(value) * 100);

function planSettlement(ride, payments) {
  const clientTotal = cents(ride.finalPrice ?? ride.price);
  const promoSubsidy = Math.max(0, cents(ride.gmhPromoSubsidy ?? 0));
  const grossTotal = clientTotal + promoSubsidy;
  const commission = cents(ride.commissionAmount);
  const payout = cents(ride.driverPayout);
  if (![clientTotal, promoSubsidy, grossTotal, commission, payout].every(Number.isSafeInteger) ||
      clientTotal < 0 || commission < 0 || payout < 0 || commission + payout !== grossTotal) {
    return { status: 'review', reason: 'invalid_amounts' };
  }
  if (ride.paymentMethod === 'Espèces') {
    // Promo codes are funded by GMH, not deducted from the driver:
    // reduce the cash commission owed by the driver by promoSubsidy.
    const netCommissionDue = Math.max(0, commission - promoSubsidy);
    const driverSubsidyCredit = Math.max(0, promoSubsidy - commission);
    if (netCommissionDue === 0 && driverSubsidyCredit > 0) {
      return {
        status: 'cash_promo_subsidy_due',
        commission: 0,
        grossCommission: commission,
        promoSubsidy,
        driverSubsidyCredit,
        payout,
      };
    }
    return {
      status: 'cash_commission_due',
      commission: netCommissionDue,
      ...(promoSubsidy > 0 ? { grossCommission: commission, promoSubsidy } : {}),
      payout,
    };
  }
  if (!ride.paymentIntentId || ride.groupId) {
    return { status: 'review', reason: 'payment_not_linked' };
  }
  if (clientTotal > 0 && (!payments.length || payments.some(p => p.status !== 'succeeded' ||
      p.currency !== 'eur' || !p.charge || !Number.isSafeInteger(p.amount) || p.amount < 0))) {
    return { status: 'review', reason: 'payment_not_confirmed' };
  }
  const paid = payments.reduce((sum, p) => sum + p.amount, 0);
  if (paid < clientTotal) return { status: 'balance_due', remaining: clientTotal - paid, paid };
  if (paid > clientTotal) return { status: 'review', reason: 'overpayment' };

  // Transfer from client charges first, up to what the client paid.
  let remaining = payout;
  const transfers = payments.map(p => {
    const amount = Math.min(remaining, p.amount);
    remaining -= amount;
    return { charge: p.charge, amount };
  }).filter(p => p.amount > 0);

  // If GMH funded a promo larger than its commission, the remainder is transferred
  // directly from the GMH platform balance (without source_transaction).
  const subsidyTransfer = Math.max(0, remaining);

  return {
    status: 'ready',
    commission,
    payout,
    ...(promoSubsidy > 0 ? { promoSubsidy } : {}),
    ...(subsidyTransfer > 0 ? { subsidyTransfer } : {}),
    transfers,
  };
}

module.exports = { cents, planSettlement };
