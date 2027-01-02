'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  getQuarterKey,
  tierForPoints,
  clientTierForRides,
  getEffectiveDriverCommissionRate,
  getClientLoyaltyDiscountPromo,
  calculateRidePoints,
  applyQuarterlyPoints,
} = require('../loyaltyPoints');

test('getQuarterKey maps dates to Europe/Paris quarters', () => {
  assert.equal(getQuarterKey(new Date('2027-01-15T12:00:00Z')), '2027-Q1');
  assert.equal(getQuarterKey(new Date('2027-04-02T12:00:00Z')), '2027-Q2');
  assert.equal(getQuarterKey(new Date('2027-08-20T12:00:00Z')), '2027-Q3');
  assert.equal(getQuarterKey(new Date('2027-12-31T12:00:00Z')), '2027-Q4');
});

test('driver commission rates match 20% / 17% / 15% / 12%', () => {
  assert.equal(tierForPoints(0, 'driver').commissionRate, 0.20);
  assert.equal(tierForPoints(100, 'driver').commissionRate, 0.17);
  assert.equal(tierForPoints(300, 'driver').commissionRate, 0.15);
  assert.equal(tierForPoints(600, 'driver').commissionRate, 0.12);
});

test('driver gets 15% launch commission during first 15 days then tier rate', () => {
  const now = new Date('2027-01-20T12:00:00Z');
  const newDriver = { approvedAt: '2027-01-10T12:00:00Z', loyalty: { quarter: '2027-Q1', points: 0 } };
  assert.equal(getEffectiveDriverCommissionRate({ driver: newDriver, now }), 0.15);

  const regularDriver = { approvedAt: '2026-12-01T12:00:00Z', loyalty: { quarter: '2027-Q1', points: 0 } };
  assert.equal(getEffectiveDriverCommissionRate({ driver: regularDriver, now }), 0.20);

  const silverDriver = { approvedAt: '2026-12-01T12:00:00Z', loyalty: { quarter: '2027-Q1', points: 120 } };
  assert.equal(getEffectiveDriverCommissionRate({ driver: silverDriver, now }), 0.17);

  const platinumDriver = { approvedAt: '2026-12-01T12:00:00Z', loyalty: { quarter: '2027-Q1', points: 650 } };
  assert.equal(getEffectiveDriverCommissionRate({ driver: platinumDriver, now }), 0.12);
});

test('client discounts match 15->10%, 50->15%, 100->25% per quarter', () => {
  assert.equal(clientTierForRides(14).discountPercent, 0);
  assert.equal(clientTierForRides(15).discountPercent, 10);
  assert.equal(clientTierForRides(50).discountPercent, 15);
  assert.equal(clientTierForRides(100).discountPercent, 25);

  const now = new Date('2027-02-01T12:00:00Z');
  assert.equal(
    getClientLoyaltyDiscountPromo({ loyalty: { quarter: '2027-Q1', ridesCount: 52 } }, now)?.discountPercent,
    15,
  );
  // Previous quarter rides reset to 0% in new quarter
  assert.equal(
    getClientLoyaltyDiscountPromo({ loyalty: { quarter: '2026-Q4', ridesCount: 120 } }, now),
    null,
  );
});

test('calculates driver and client ride points', () => {
  assert.equal(calculateRidePoints({ role: 'driver', isPeak: false }), 10);
  assert.equal(calculateRidePoints({ role: 'driver', isPeak: true }), 15);
  assert.equal(calculateRidePoints({ role: 'client', priceEur: 23 }), 14);
});

test('resets points and ride count automatically when entering a new quarter', () => {
  const next = applyQuarterlyPoints({
    currentState: { quarter: '2026-Q4', points: 420, ridesCount: 55, tier: 'or', tierLabel: 'Or' },
    role: 'client',
    earnedPoints: 15,
    now: new Date('2027-01-02T10:00:00Z'),
  });
  assert.equal(next.quarter, '2027-Q1');
  assert.equal(next.points, 15);
  assert.equal(next.ridesCount, 1);
  assert.equal(next.discountPercent, 0);
  assert.equal(next.previousQuarter, '2026-Q4');
  assert.equal(next.previousQuarterPoints, 420);
  assert.equal(next.previousQuarterRidesCount, 55);
  assert.equal(next.previousQuarterTier, 'Or');
});
