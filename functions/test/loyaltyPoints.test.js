'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  getQuarterKey,
  tierForPoints,
  calculateRidePoints,
  applyQuarterlyPoints,
} = require('../loyaltyPoints');

test('getQuarterKey maps dates to Europe/Paris quarters', () => {
  assert.equal(getQuarterKey(new Date('2027-01-15T12:00:00Z')), '2027-Q1');
  assert.equal(getQuarterKey(new Date('2027-04-02T12:00:00Z')), '2027-Q2');
  assert.equal(getQuarterKey(new Date('2027-08-20T12:00:00Z')), '2027-Q3');
  assert.equal(getQuarterKey(new Date('2027-12-31T12:00:00Z')), '2027-Q4');
});

test('calculates driver and client ride points', () => {
  assert.equal(calculateRidePoints({ role: 'driver', isPeak: false }), 10);
  assert.equal(calculateRidePoints({ role: 'driver', isPeak: true }), 15);
  assert.equal(calculateRidePoints({ role: 'client', priceEur: 23 }), 14);
});

test('tier thresholds work for driver and client', () => {
  assert.equal(tierForPoints(99, 'driver').label, 'Bronze');
  assert.equal(tierForPoints(100, 'driver').label, 'Argent');
  assert.equal(tierForPoints(300, 'driver').label, 'Or');
  assert.equal(tierForPoints(600, 'driver').label, 'Platine');
  assert.equal(tierForPoints(50, 'client').label, 'Argent');
  assert.equal(tierForPoints(300, 'client').pointsToNextTier, 0);
});

test('resets points automatically when entering a new quarter', () => {
  const next = applyQuarterlyPoints({
    currentState: { quarter: '2026-Q4', points: 420, tier: 'or', tierLabel: 'Or' },
    role: 'driver',
    earnedPoints: 15,
    now: new Date('2027-01-02T10:00:00Z'),
  });
  assert.equal(next.quarter, '2027-Q1');
  assert.equal(next.points, 15);
  assert.equal(next.tierLabel, 'Bronze');
  assert.equal(next.previousQuarter, '2026-Q4');
  assert.equal(next.previousQuarterPoints, 420);
  assert.equal(next.previousQuarterTier, 'Or');
});
