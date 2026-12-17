'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  roundMoney,
  effectiveUnitPriceForQty,
  quoteDeliveryFee,
  computeVoucherDiscount,
} = require('./order_pricing');

test('roundMoney rounds to 2 decimals', () => {
  assert.equal(roundMoney(10.125), 10.13);
  assert.equal(roundMoney(19.999), 20);
});

test('effectiveUnitPriceForQty applies highest matching discount tier', () => {
  const product = {
    mrp: 100,
    price: 95,
    discountTiers: [
      { minQty: 5, discountPercent: 10 },
      { minQty: 10, discountPercent: 20 },
    ],
  };
  assert.equal(effectiveUnitPriceForQty(product, 1), 95);
  assert.equal(effectiveUnitPriceForQty(product, 5), 90);
  assert.equal(effectiveUnitPriceForQty(product, 12), 80);
});

test('quoteDeliveryFee interpolates between slabs and rejects out of range', () => {
  const slabs = [
    { distanceKm: 2, charge: 20 },
    { distanceKm: 6, charge: 60 },
  ];
  assert.deepEqual(quoteDeliveryFee(slabs, 1), { available: true, charge: 20 });
  assert.deepEqual(quoteDeliveryFee(slabs, 4), { available: true, charge: 40 });
  assert.deepEqual(quoteDeliveryFee(slabs, 8), { available: false, charge: 0 });
});

test('computeVoucherDiscount enforces minOrderAmt, scope, and caps discount', () => {
  const voucher = {
    isActive: true,
    discountType: 'percentage',
    discountValue: 20,
    appliesTo: 'specific_product',
    productIds: ['p1'],
    minOrderAmt: 100,
    maxUses: 5,
    usedOrderIds: [],
    perUserLimit: 1,
    usageByUser: {},
  };
  const items = [
    { productId: 'p1', categoryId: 'c1', lineTotal: 120 },
    { productId: 'p2', categoryId: 'c1', lineTotal: 80 },
  ];
  const res = computeVoucherDiscount({
    voucher,
    items,
    subtotal: 200,
    deliveryCharge: 30,
    userId: 'u1',
  });
  assert.equal(res.valid, true);
  assert.equal(res.discount, 24);
  assert.equal(res.deliveryDiscount, 0);
});
