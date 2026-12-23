const { planSettlement } = require('./rideSettlement');

async function paymentDetails(stripe, id, finalAmount) {
  let intent = await stripe.paymentIntents.retrieve(id);
  if (intent.status === 'requires_capture') {
    const requested = Math.round(Number(finalAmount) * 100);
    const amountToCapture = Math.min(intent.amount_capturable, requested);
    if (!Number.isSafeInteger(amountToCapture) || amountToCapture < 1) {
      return { status: intent.status, currency: intent.currency, amount: 0, charge: null, userId: intent.metadata?.userId };
    }
    await stripe.paymentIntents.capture(id, { amount_to_capture: amountToCapture }, {
      idempotencyKey: `ride-capture-${id}-${amountToCapture}`,
    });
    intent = await stripe.paymentIntents.retrieve(id);
  }
  const chargeId = typeof intent.latest_charge === 'string' ? intent.latest_charge : intent.latest_charge?.id;
  const charge = chargeId ? await stripe.charges.retrieve(chargeId) : null;
  return {
    status: charge?.amount_refunded ? 'refunded' : intent.status,
    currency: intent.currency,
    amount: intent.amount_received,
    charge: chargeId,
    userId: intent.metadata?.userId,
  };
}

async function settleRide({ db, stripe, rideId, timestamp }) {
  const ref = db.collection('rides').doc(rideId);
  const snapshot = await ref.get();
  if (!snapshot.exists || snapshot.data().status !== 'completed') return { status: 'not_completed' };
  const ride = snapshot.data();
  if (ride.paymentSettlement?.status === 'cash_recorded') return { status: 'cash_recorded' };
  if (ride.paymentSettlement?.status === 'transferred' || ride.stripeTransferId) {
    return { status: 'transferred' };
  }
  const save = async result => {
    await ref.update({ paymentSettlement: { ...result, updatedAt: timestamp() } });
    return result;
  };
  if (ride.paymentMethod === 'Espèces' || !ride.paymentIntentId || ride.groupId) {
    return save(planSettlement(ride, []));
  }
  const ids = [...new Set([ride.paymentIntentId, ride.balancePaymentIntentId].filter(Boolean))];
  const payments = await Promise.all(ids.map(id => paymentDetails(
    stripe,
    id,
    id === ride.paymentIntentId ? (ride.finalPrice ?? ride.price) : Number.MAX_SAFE_INTEGER,
  )));
  if (payments.some(payment => payment.userId && payment.userId !== ride.clientId)) {
    return save({ status: 'review', reason: 'payment_owner_mismatch' });
  }
  // An unfinished supplemental payment must never be treated as collected.
  const confirmed = payments.filter(payment => payment.status === 'succeeded');
  const plan = planSettlement(ride, confirmed);
  if (plan.status !== 'ready') return save(plan);
  const driver = await db.collection('drivers').doc(ride.driverId).get();
  const account = driver.data()?.stripeAccountId;
  if (!account) return save({ status: 'review', reason: 'driver_account_missing' });

  // Recover transfers if a previous attempt succeeded before the database update.
  const existing = new Map();
  for await (const transfer of stripe.transfers.list({ transfer_group: rideId, limit: 100 })) {
    if (transfer.metadata?.rideId === rideId && transfer.source_transaction) {
      existing.set(String(transfer.source_transaction), transfer);
    }
  }
  const transferIds = [];
  for (const part of plan.transfers) {
    let transfer = existing.get(part.charge);
    if (transfer && (transfer.amount !== part.amount || transfer.destination !== account || transfer.reversed)) {
      return save({ status: 'review', reason: 'transfer_mismatch' });
    }
    if (!transfer) {
      transfer = await stripe.transfers.create({
        amount: part.amount, currency: 'eur', destination: account,
        source_transaction: part.charge, transfer_group: rideId,
        metadata: { rideId, driverId: ride.driverId },
      }, { idempotencyKey: `ride-${rideId}-${part.charge}` });
    }
    transferIds.push(transfer.id);
  }
  return save({
    status: 'transferred', commission: plan.commission, payout: plan.payout, transferIds,
  });
}

module.exports = { paymentDetails, settleRide };
