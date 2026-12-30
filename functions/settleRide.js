const { planSettlement } = require('./rideSettlement');

async function paymentDetails(stripe, id, maxAmountCents = null) {
  let intent = await stripe.paymentIntents.retrieve(id);
  const requested = maxAmountCents === null || maxAmountCents === undefined
    ? null
    : Math.max(0, Math.round(Number(maxAmountCents)));

  if (intent.status === 'requires_capture') {
    if (requested === 0) {
      await stripe.paymentIntents.cancel(id, {}, {
        idempotencyKey: `ride-cancel-zero-${id}`,
      });
      return {
        status: 'canceled',
        currency: intent.currency,
        amount: 0,
        charge: null,
        userId: intent.metadata?.userId,
      };
    }
    const amountToCapture = requested === null
      ? intent.amount_capturable
      : Math.min(intent.amount_capturable, requested);
    if (!Number.isSafeInteger(amountToCapture) || amountToCapture < 1) {
      return {
        status: intent.status,
        currency: intent.currency,
        amount: 0,
        charge: null,
        userId: intent.metadata?.userId,
      };
    }
    await stripe.paymentIntents.capture(id, { amount_to_capture: amountToCapture }, {
      idempotencyKey: `ride-capture-${id}-${amountToCapture}`,
    });
    intent = await stripe.paymentIntents.retrieve(id);
  }

  const chargeId = typeof intent.latest_charge === 'string' ? intent.latest_charge : intent.latest_charge?.id;
  let charge = chargeId ? await stripe.charges.retrieve(chargeId) : null;
  let refunded = Number(charge?.amount_refunded ?? 0);
  let netReceived = Math.max(0, Number(intent.amount_received ?? 0) - refunded);

  // If the payment was already captured/succeeded for more than the approved amount
  // (e.g., admin 50% adjustment or destination price decrease), refund the surplus.
  if (intent.status === 'succeeded' && requested !== null && netReceived > requested && stripe.refunds?.create) {
    const excess = netReceived - requested;
    await stripe.refunds.create(
      { payment_intent: id, amount: excess },
      { idempotencyKey: `ride-partial-refund-${id}-${excess}` },
    );
    if (chargeId && stripe.charges?.retrieve) {
      charge = await stripe.charges.retrieve(chargeId);
      refunded = Number(charge?.amount_refunded ?? (refunded + excess));
    } else {
      refunded += excess;
    }
    netReceived = Math.max(0, Number(intent.amount_received ?? 0) - refunded);
  }

  const fullyRefunded = refunded > 0 && netReceived === 0;
  // Backward-compatible: if no cap was requested and any refund occurred outside our flow, treat as refunded.
  const unexpectedRefund = requested === null && refunded > 0;

  return {
    status: (fullyRefunded || unexpectedRefund) ? 'refunded' : intent.status,
    currency: intent.currency,
    amount: netReceived,
    charge: chargeId,
    userId: intent.metadata?.userId,
  };
}

async function cancelOrRefundIntent(stripe, id, rideId) {
  const intent = await stripe.paymentIntents.retrieve(id);
  if (intent.status === 'requires_capture' || intent.status === 'requires_confirmation') {
    await stripe.paymentIntents.cancel(id, {}, {
      idempotencyKey: `admin-reject-cancel-${rideId}-${id}`,
    });
  } else if (intent.status === 'succeeded' && stripe.refunds?.create) {
    const chargeId = typeof intent.latest_charge === 'string' ? intent.latest_charge : intent.latest_charge?.id;
    const charge = chargeId && stripe.charges?.retrieve ? await stripe.charges.retrieve(chargeId) : null;
    const refundable = Math.max(0, Number(intent.amount_received ?? 0) - Number(charge?.amount_refunded ?? 0));
    if (refundable > 0) {
      await stripe.refunds.create(
        { payment_intent: id, amount: refundable },
        { idempotencyKey: `admin-reject-refund-${rideId}-${id}-${refundable}` },
      );
    }
  }
}

async function findPendingCashCommissions(db, driverId, currentRideId) {
  const ridesCol = db.collection('rides');
  if (typeof ridesCol.where !== 'function' || !driverId) return [];
  const snap = await ridesCol
    .where('driverId', '==', driverId)
    .where('paymentMethod', '==', 'Espèces')
    .where('paymentSettlement.status', '==', 'cash_commission_due')
    .get();
  if (!snap || snap.empty || !Array.isArray(snap.docs)) return [];
  return snap.docs
    .filter((doc) => doc.id !== currentRideId)
    .map((doc) => ({ id: doc.id, ref: doc.ref, data: doc.data() }))
    .filter(({ data }) => data.status === 'completed')
    .sort((a, b) => {
      const aMs = a.data.completedAt?.toMillis?.() ?? a.data.createdAt?.toMillis?.() ?? 0;
      const bMs = b.data.completedAt?.toMillis?.() ?? b.data.createdAt?.toMillis?.() ?? 0;
      return aMs - bMs;
    });
}

async function settleRide({ db, stripe, rideId, timestamp }) {
  const ref = db.collection('rides').doc(rideId);
  const snapshot = await ref.get();
  if (!snapshot.exists || snapshot.data().status !== 'completed') return { status: 'not_completed' };
  const ride = snapshot.data();
  if (ride.vehicleType === 'Bonus Quête') return { status: 'bonus_manual' };
  if (ride.paymentSettlement?.status === 'cash_recorded') return { status: 'cash_recorded' };
  if (ride.paymentSettlement?.status === 'cash_deducted') return { status: 'cash_deducted' };
  if (ride.paymentSettlement?.status === 'cancelled_by_admin') return { status: 'cancelled_by_admin' };
  if (ride.paymentSettlement?.status === 'transferred' ||
      ride.paymentSettlement?.status === 'offset_by_cash_commission' ||
      ride.stripeTransferId) {
    return { status: ride.paymentSettlement?.status || 'transferred' };
  }
  const save = async result => {
    await ref.update({ paymentSettlement: { ...result, updatedAt: timestamp() } });
    return result;
  };

  // Hold capture & transfer while safety check / admin payment review is pending.
  if (ride.paymentReviewStatus === 'pending_admin_review') {
    return save({ status: 'pending_admin_review' });
  }

  const extraIds = Array.isArray(ride.extraPaymentIntentIds) ? ride.extraPaymentIntentIds : [];
  const ids = [...new Set([ride.paymentIntentId, ...extraIds, ride.balancePaymentIntentId].filter(Boolean))];

  // Admin decided 0% (no payment): release/refund all card intents and pay 0 to driver.
  if (ride.paymentReviewStatus === 'rejected_none') {
    if (ride.paymentMethod !== 'Espèces' && ids.length > 0 && !ride.groupId) {
      for (const id of ids) {
        await cancelOrRefundIntent(stripe, id, rideId);
      }
    }
    return save({ status: 'cancelled_by_admin', commission: 0, payout: 0 });
  }

  if (ride.paymentMethod === 'Espèces' || !ride.paymentIntentId || ride.groupId) {
    return save(planSettlement(ride, []));
  }

  // Capture/reconcile sequentially against the authoritative finalPrice (in cents)
  // so multi-intent rides and 50% admin approvals never over-capture.
  const totalTargetCents = Math.max(0, Math.round(Number(ride.finalPrice ?? ride.price) * 100));
  let remainingTargetCents = totalTargetCents;
  const payments = [];
  for (const id of ids) {
    const cap = remainingTargetCents;
    const detail = await paymentDetails(stripe, id, cap);
    payments.push(detail);
    if (detail.status === 'succeeded' && detail.amount > 0) {
      remainingTargetCents = Math.max(0, remainingTargetCents - detail.amount);
    }
  }

  if (payments.some(payment => payment.userId && payment.userId !== ride.clientId)) {
    return save({ status: 'review', reason: 'payment_owner_mismatch' });
  }
  // An unfinished or zeroed supplemental payment must never be treated as collected.
  const confirmed = payments.filter(payment => payment.status === 'succeeded' && payment.amount > 0);
  const plan = planSettlement(ride, confirmed);
  if (plan.status !== 'ready') return save(plan);
  const driver = await db.collection('drivers').doc(ride.driverId).get();
  const account = driver.data()?.stripeAccountId;
  if (!account) return save({ status: 'review', reason: 'driver_account_missing' });

  // Automatic netting: deduct unpaid cash commissions owed by this driver
  // from the Stripe transfer of this card ride.
  const pendingCashRides = await findPendingCashCommissions(db, ride.driverId, rideId);
  let remainingOffset = plan.payout;
  const cashDeductions = [];
  for (const cashRide of pendingCashRides) {
    if (remainingOffset <= 0) break;
    const settlement = cashRide.data.paymentSettlement || {};
    const totalDue = Number.isSafeInteger(settlement.remainingDueCents)
      ? settlement.remainingDueCents
      : Math.round(Number(settlement.commission ?? (Number(cashRide.data.commissionAmount) * 100 || 0)));
    if (!Number.isSafeInteger(totalDue) || totalDue <= 0) continue;
    const applied = Math.min(remainingOffset, totalDue);
    const newRemaining = totalDue - applied;
    cashDeductions.push({
      cashRideId: cashRide.id,
      ref: cashRide.ref,
      applied,
      previousDeducted: Number.isSafeInteger(settlement.deductedCents) ? settlement.deductedCents : 0,
      newRemaining,
      settlement,
    });
    remainingOffset -= applied;
  }
  const totalDeducted = plan.payout - remainingOffset;

  // Apply the offset across the transfer parts (and any GMH promo subsidy top-up).
  let offsetLeft = totalDeducted;
  const adjustedTransfers = plan.transfers.map((part) => {
    const cut = Math.min(part.amount, offsetLeft);
    offsetLeft -= cut;
    return { charge: part.charge, amount: part.amount - cut };
  }).filter((part) => part.amount > 0);

  let adjustedSubsidyTransfer = Number(plan.subsidyTransfer ?? 0);
  if (adjustedSubsidyTransfer > 0 && offsetLeft > 0) {
    const cut = Math.min(adjustedSubsidyTransfer, offsetLeft);
    adjustedSubsidyTransfer -= cut;
    offsetLeft -= cut;
  }

  // Recover transfers if a previous attempt succeeded before the database update.
  const existing = new Map();
  let existingSubsidyTransfer = null;
  for await (const transfer of stripe.transfers.list({ transfer_group: rideId, limit: 100 })) {
    if (transfer.metadata?.rideId === rideId && transfer.source_transaction) {
      existing.set(String(transfer.source_transaction), transfer);
    } else if (transfer.metadata?.rideId === rideId && transfer.metadata?.type === 'promo_subsidy') {
      existingSubsidyTransfer = transfer;
    }
  }
  const transferIds = [];
  for (const part of adjustedTransfers) {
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
  if (adjustedSubsidyTransfer > 0) {
    let subTransfer = existingSubsidyTransfer;
    if (subTransfer && (subTransfer.amount !== adjustedSubsidyTransfer || subTransfer.destination !== account || subTransfer.reversed)) {
      return save({ status: 'review', reason: 'transfer_mismatch' });
    }
    if (!subTransfer) {
      subTransfer = await stripe.transfers.create({
        amount: adjustedSubsidyTransfer, currency: 'eur', destination: account,
        transfer_group: rideId,
        metadata: { rideId, driverId: ride.driverId, type: 'promo_subsidy' },
      }, { idempotencyKey: `ride-promo-subsidy-${rideId}` });
    }
    transferIds.push(subTransfer.id);
  }

  // Mark the offset cash rides as deducted (partially or fully).
  for (const item of cashDeductions) {
    const updatedCashSettlement = {
      ...item.settlement,
      status: item.newRemaining === 0 ? 'cash_deducted' : 'cash_commission_due',
      deductedCents: item.previousDeducted + item.applied,
      remainingDueCents: item.newRemaining,
      deductedFromRideId: rideId,
      deductedAt: timestamp(),
      updatedAt: timestamp(),
    };
    await item.ref.update({ paymentSettlement: updatedCashSettlement });
  }

  return save({
    status: (adjustedTransfers.length > 0 || adjustedSubsidyTransfer > 0)
      ? 'transferred'
      : 'offset_by_cash_commission',
    commission: plan.commission,
    payout: plan.payout,
    ...(plan.promoSubsidy > 0 ? { promoSubsidy: plan.promoSubsidy } : {}),
    ...(adjustedSubsidyTransfer > 0 ? { subsidyTransferredCents: adjustedSubsidyTransfer } : {}),
    netTransferredCents: remainingOffset,
    ...(totalDeducted > 0 ? {
      cashCommissionDeductedCents: totalDeducted,
      deductedCashRideIds: cashDeductions.map((d) => d.cashRideId),
    } : {}),
    transferIds,
  });
}

module.exports = { paymentDetails, settleRide };
