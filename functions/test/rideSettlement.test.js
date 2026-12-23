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
