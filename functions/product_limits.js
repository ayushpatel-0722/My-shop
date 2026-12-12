'use strict';

// Plan limits for a shop's products and categories, kept free of Firebase so
// they can be unit tested on their own. Mirrors
// lib/core/domain/product_limits.dart and lib/core/domain/category_limits.dart:
//   - at most `max` products published;
//   - at most `cap` = max + EXTRA_UNPUBLISHED (5) products in total, the
//     extra ones staying unpublished;
//   - at most `maxCategories` categories per shop.

const EXTRA_UNPUBLISHED = 5;

// Same table as lib/core/domain/subscription_plans.dart. A shop with a `plan`
// gets that plan's limits whatever its `max_products` / `max_categories` say.
const PLANS = {
  basic: { maxProducts: 30, maxCategories: 3 },
  golden: { maxProducts: 40, maxCategories: 4 },
  diamond: { maxProducts: 60, maxCategories: 5 },
};

function parsePositiveInt(raw) {
  const n = typeof raw === 'number'
    ? Math.trunc(raw)
    : parseInt(String(raw == null ? '' : raw).trim(), 10);
  return Number.isFinite(n) && n > 0 ? n : null;
}

function planForCompany(company) {
  const data = company || {};
  const id = String(data.plan == null ? '' : data.plan).trim().toLowerCase();
  if (PLANS[id]) return PLANS[id];
  const maxProducts = parsePositiveInt(data.max_products);
  if (maxProducts != null) {
    for (const entry of Object.values(PLANS)) {
      if (entry.maxProducts === maxProducts) return entry;
    }
  }
  return null;
}

/** Limits for a company document: its plan's number, else `max_products`. */
function limitsForCompany(company) {
  const data = company || {};
  const id = String(data.plan == null ? '' : data.plan).trim().toLowerCase();
  const plan = PLANS[id];
  return limitsFor(plan ? plan.maxProducts : data.max_products);
}

/** Category limit for a company document: its plan's limit, else `max_categories`. */
function categoryLimitForCompany(company) {
  const data = company || {};
  const id = String(data.plan == null ? '' : data.plan).trim().toLowerCase();
  const plan = PLANS[id];
  if (plan) return plan.maxCategories;
  const explicit = parsePositiveInt(data.max_categories);
  if (explicit != null) return explicit;
  const inferredPlan = planForCompany(data);
  return inferredPlan ? inferredPlan.maxCategories : null;
}

/** Limits for the plan's `max_products`, or null when none is set. */
function limitsFor(maxProducts) {
  const n = parsePositiveInt(maxProducts);
  if (n == null) return null;
  return { max: n, cap: n + EXTRA_UNPUBLISHED };
}

/**
 * What to do with the product that was just written.
 *
 * @param limits      result of limitsFor
 * @param docs        every product of the shop right now: [{id, published}]
 * @param productId   the product that was written
 * @param createdNow  it did not exist before this write
 * @param wasPublished it was published before this write
 * @returns 'delete' (over the total limit), 'unpublish' (over the published
 *          limit) or 'none'.
 */
function enforce({ limits, docs, productId, createdNow, wasPublished }) {
  if (!limits) return 'none';
  if (createdNow && docs.length > limits.cap) return 'delete';

  const mine = docs.find((d) => d.id === productId);
  if (!mine || !mine.published) return 'none';
  const published = docs.filter((d) => d.published).length;
  const justPublished = createdNow || !wasPublished;
  if (justPublished && published > limits.max) return 'unpublish';
  return 'none';
}

/**
 * What to do with the category that was just written.
 *
 * @param maxCategories result of categoryLimitForCompany (or null)
 * @param docs          every category of the shop right now: [{id}] or string ids
 * @param createdNow    it did not exist before this write
 * @returns 'delete' (over the category limit on create) or 'none'.
 */
function enforceCategory({ maxCategories, docs, createdNow }) {
  if (maxCategories == null || !createdNow) return 'none';
  const uniqueIds = new Set(
    (docs || []).map((d) => (typeof d === 'string' ? d : d && d.id)).filter(Boolean),
  );
  if (uniqueIds.size > maxCategories) return 'delete';
  return 'none';
}

module.exports = {
  limitsFor,
  limitsForCompany,
  categoryLimitForCompany,
  enforce,
  enforceCategory,
  EXTRA_UNPUBLISHED,
  PLANS,
};
