const test = require('node:test');
const assert = require('node:assert/strict');
const { planSettlement } = require('../rideSettlement');

const ride = {
  finalPrice: 25, commissionAmount: 5, driverPayout: 20,
  paymentMethod: 'Carte', paymentIntentId: 'pi_base',
};
const payment = { status: 'succeeded', currency: 'eur', charge: 'ch_base', amount: 2500 };

test('répartition d’une course payée', () => {
  assert.deepEqual(planSettlement(ride, [payment]), {
    status: 'ready', commission: 500, payout: 2000,
    transfers: [{ charge: 'ch_base', amount: 2000 }],
  });
});

test('frais d’attente et paiement complémentaire', () => {
  const updated = { ...ride, finalPrice: 30, commissionAmount: 6, driverPayout: 24 };
  assert.deepEqual(planSettlement(updated, [payment]), { status: 'balance_due', remaining: 500, paid: 2500 });
  const result = planSettlement(updated, [payment, { ...payment, charge: 'ch_extra', amount: 500 }]);
  assert.equal(result.status, 'ready');
  assert.equal(result.transfers.reduce((sum, item) => sum + item.amount, 0), 2400);
});

test('espèces et paiements à vérifier', () => {
  assert.equal(planSettlement({ ...ride, paymentMethod: 'Espèces' }, []).status, 'cash_commission_due');
  assert.equal(planSettlement({ ...ride, groupId: 'group' }, [payment]).status, 'review');
  assert.equal(planSettlement(ride, [{ ...payment, status: 'refunded' }]).status, 'review');
  assert.equal(planSettlement(ride, [{ ...payment, amount: 3000 }]).reason, 'overpayment');
  assert.equal(planSettlement({ ...ride, driverPayout: 21 }, [payment]).reason, 'invalid_amounts');
});

test('code promo financé par GMH : chauffeur payé sur base avant promo', () => {
  // Base 25 €, promo -5 € => client paie 20 €, commission 15% sur 25 € = 3.75 €, net chauffeur = 21.25 €
  const promoRide = {
    finalPrice: 20, gmhPromoSubsidy: 5, commissionAmount: 3.75, driverPayout: 21.25,
    paymentMethod: 'Carte', paymentIntentId: 'pi_promo',
  };
  const clientPayment = { status: 'succeeded', currency: 'eur', charge: 'ch_p', amount: 2000 };
  const plan = planSettlement(promoRide, [clientPayment]);
  assert.equal(plan.status, 'ready');
  assert.equal(plan.payout, 2125);
  assert.deepEqual(plan.transfers, [{ charge: 'ch_p', amount: 2000 }]);
  assert.equal(plan.subsidyTransfer, 125);

  // Même promo en espèces : GMH réduit la commission due (et constate le crédit si promo > commission)
  const cashPlan = planSettlement({ ...promoRide, paymentMethod: 'Espèces' }, []);
  assert.equal(cashPlan.status, 'cash_promo_subsidy_due');
  assert.equal(cashPlan.commission, 0);
  assert.equal(cashPlan.driverSubsidyCredit, 125);
});
