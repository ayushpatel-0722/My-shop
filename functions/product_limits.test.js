'use strict';
const test = require('node:test');
const assert = require('node:assert');
const {
  limitsFor,
  limitsForCompany,
  categoryLimitForCompany,
  enforce,
  enforceCategory,
} = require('./product_limits');

const docs = (published, unpublished) => [
  ...Array.from({ length: published }, (_, i) => ({ id: `p${i}`, published: true })),
  ...Array.from({ length: unpublished }, (_, i) => ({ id: `u${i}`, published: false })),
];

const catDocs = (count) =>
  Array.from({ length: count }, (_, i) => ({ id: `c${i}` }));

test('limits add fixed 5 unpublished products to max_products', () => {
  assert.deepStrictEqual(limitsFor(30), { max: 30, cap: 35 });
  assert.deepStrictEqual(limitsFor('40'), { max: 40, cap: 45 });
  assert.deepStrictEqual(limitsFor(60), { max: 60, cap: 65 });
  assert.deepStrictEqual(limitsFor(33), { max: 33, cap: 38 });
  assert.strictEqual(limitsFor(undefined), null);
  assert.strictEqual(limitsFor(0), null);
  assert.strictEqual(limitsFor('abc'), null);
});

test('no limit set: nothing to enforce', () => {
  assert.strictEqual(
    enforce({ limits: null, docs: docs(500, 0), productId: 'p1', createdNow: true, wasPublished: false }),
    'none');
});

test('Basic plan: 30th published is fine, 31st published is unpublished', () => {
  const limits = limitsForCompany({ plan: 'basic' });
  assert.strictEqual(
    enforce({ limits, docs: docs(30, 0), productId: 'p29', createdNow: true, wasPublished: false }),
    'none');
  assert.strictEqual(
    enforce({ limits, docs: docs(31, 0), productId: 'p30', createdNow: true, wasPublished: false }),
    'unpublish');
});

test('Basic plan: 30 published + 5 unpublished allowed, 6th unpublished is deleted', () => {
  const limits = limitsForCompany({ plan: 'basic' });
  assert.strictEqual(
    enforce({ limits, docs: docs(30, 5), productId: 'u4', createdNow: true, wasPublished: false }),
    'none');
  assert.strictEqual(
    enforce({ limits, docs: docs(30, 6), productId: 'u5', createdNow: true, wasPublished: false }),
    'delete');
});

test('Golden and Diamond plans enforce 40/45 and 60/65 respectively', () => {
  const golden = limitsForCompany({ plan: 'golden' });
  assert.strictEqual(
    enforce({ limits: golden, docs: docs(40, 5), productId: 'u4', createdNow: true, wasPublished: false }),
    'none');
  assert.strictEqual(
    enforce({ limits: golden, docs: docs(40, 6), productId: 'u5', createdNow: true, wasPublished: false }),
    'delete');

  const diamond = limitsForCompany({ plan: 'diamond' });
  assert.strictEqual(
    enforce({ limits: diamond, docs: docs(60, 5), productId: 'u4', createdNow: true, wasPublished: false }),
    'none');
  assert.strictEqual(
    enforce({ limits: diamond, docs: docs(61, 0), productId: 'p60', createdNow: true, wasPublished: false }),
    'unpublish');
  assert.strictEqual(
    enforce({ limits: diamond, docs: docs(60, 6), productId: 'u5', createdNow: true, wasPublished: false }),
    'delete');
});

test('publishing an existing unpublished product over the limit is undone', () => {
  const all = docs(30, 3).map((d) => (d.id === 'u0' ? { ...d, published: true } : d));
  assert.strictEqual(
    enforce({ limits: limitsFor(30), docs: all, productId: 'u0', createdNow: false, wasPublished: false }),
    'unpublish');
});

test('editing an already published product never unpublishes it', () => {
  assert.strictEqual(
    enforce({ limits: limitsFor(30), docs: docs(35, 0), productId: 'p3', createdNow: false, wasPublished: true }),
    'none');
});

test('unpublishing or editing an unpublished product is always fine', () => {
  assert.strictEqual(
    enforce({ limits: limitsFor(30), docs: docs(30, 5), productId: 'u1', createdNow: false, wasPublished: false }),
    'none');
});

test('a plan decides both product and category limits, whatever overrides say', () => {
  assert.deepStrictEqual(limitsForCompany({ plan: 'basic', max_products: 50 }), { max: 30, cap: 35 });
  assert.deepStrictEqual(limitsForCompany({ plan: 'Golden', max_products: 5 }), { max: 40, cap: 45 });
  assert.deepStrictEqual(limitsForCompany({ plan: 'diamond', max_products: 120 }), { max: 60, cap: 65 });
  assert.strictEqual(categoryLimitForCompany({ plan: 'basic', max_categories: 9 }), 3);
  assert.strictEqual(categoryLimitForCompany({ plan: 'Golden' }), 4);
  assert.strictEqual(categoryLimitForCompany({ plan: 'diamond' }), 5);
});

test('no (or unknown) plan: max_products and max_categories are used, or matched', () => {
  assert.deepStrictEqual(limitsForCompany({ max_products: 30 }), { max: 30, cap: 35 });
  assert.deepStrictEqual(limitsForCompany({ plan: 'platinum', max_products: 70 }), { max: 70, cap: 75 });
  assert.strictEqual(categoryLimitForCompany({ max_products: 30 }), 3);
  assert.strictEqual(categoryLimitForCompany({ max_products: 40 }), 4);
  assert.strictEqual(categoryLimitForCompany({ max_products: 60 }), 5);
  assert.strictEqual(categoryLimitForCompany({ max_categories: 8 }), 8);
  assert.strictEqual(limitsForCompany({}), null);
  assert.strictEqual(categoryLimitForCompany({}), null);
  assert.strictEqual(limitsForCompany(undefined), null);
});

test('category limit enforcement blocks creations over limit, allows edits, deduplicates ids', () => {
  assert.strictEqual(
    enforceCategory({ maxCategories: 3, docs: catDocs(3), createdNow: true }),
    'none');
  assert.strictEqual(
    enforceCategory({ maxCategories: 3, docs: catDocs(4), createdNow: true }),
    'delete');
  // Duplicate IDs do not count twice
  assert.strictEqual(
    enforceCategory({ maxCategories: 3, docs: ['c0', 'c1', 'c2', 'c2'], createdNow: true }),
    'none');
  // Editing an existing category never deletes even if over cap
  assert.strictEqual(
    enforceCategory({ maxCategories: 3, docs: catDocs(5), createdNow: false }),
    'none');
  assert.strictEqual(
    enforceCategory({ maxCategories: null, docs: catDocs(20), createdNow: true }),
    'none');
});
