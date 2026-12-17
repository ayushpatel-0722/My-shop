'use strict';

/**
 * Pure server-side order pricing, delivery fee, and voucher calculation helpers.
 * Mirrors:
 *   - lib/core/domain/order_pricing.dart
 *   - lib/core/domain/product_pricing.dart
 *   - lib/core/domain/delivery_fee.dart
 *   - lib/core/domain/voucher_evaluator.dart
 */

function toPaise(rupees) {
  const n = Number(rupees);
  if (!Number.isFinite(n)) return 0;
  return Math.round(n * 100);
}

function fromPaise(paise) {
  return Math.round(Number(paise) || 0) / 100;
}

function roundMoney(amount) {
  const n = Number(amount);
  if (!Number.isFinite(n)) return 0;
  return fromPaise(toPaise(n));
}

function effectiveUnitPriceForQty(product, qty) {
  const baseOriginal = Number(product.mrp) > 0 ? Number(product.mrp) : Number(product.price) || 0;
  const baseSelling = Number(product.price) > 0 ? Number(product.price) : baseOriginal;
  const tiers = Array.isArray(product.discountTiers) ? product.discountTiers : [];
  if (qty <= 1 || tiers.length === 0 || baseOriginal <= 0) {
    return roundMoney(baseSelling);
  }

  let bestTier = null;
  for (const t of tiers) {
    const minQty = Number(t && t.minQty) || 0;
    const pct = Number(t && t.discountPercent) || 0;
    if (minQty > 0 && qty >= minQty && pct >= 0 && pct <= 100) {
      if (!bestTier || minQty > Number(bestTier.minQty)) {
        bestTier = t;
      }
    }
  }
  if (!bestTier) return roundMoney(baseSelling);

  const tierPrice = roundMoney(baseOriginal * (1 - Number(bestTier.discountPercent) / 100));
  return tierPrice < baseSelling ? tierPrice : roundMoney(baseSelling);
}

function quoteDeliveryFee(slabs, distanceKm) {
  if (!Array.isArray(slabs) || slabs.length === 0) {
    return { available: false, charge: 0 };
  }
  const dist = Number(distanceKm);
  if (!Number.isFinite(dist) || dist < 0) {
    return { available: false, charge: 0 };
  }
  const sorted = slabs
    .map((s) => ({
      distanceKm: Number(s.distanceKm ?? s.distance_km ?? 0),
      charge: Number(s.charge ?? 0),
    }))
    .filter((s) => Number.isFinite(s.distanceKm) && s.distanceKm >= 0 && Number.isFinite(s.charge) && s.charge >= 0)
    .sort((a, b) => a.distanceKm - b.distanceKm);

  if (sorted.length === 0) return { available: false, charge: 0 };
  const first = sorted[0];
  const last = sorted[sorted.length - 1];
  if (dist <= first.distanceKm) {
    return { available: true, charge: roundMoney(first.charge) };
  }
  if (dist > last.distanceKm) {
    return { available: false, charge: 0 };
  }
  for (let i = 1; i < sorted.length; i++) {
    const lo = sorted[i - 1];
    const hi = sorted[i];
    if (dist <= hi.distanceKm) {
      const span = hi.distanceKm - lo.distanceKm;
      const charge = span <= 0
        ? hi.charge
        : lo.charge + ((hi.charge - lo.charge) / span) * (dist - lo.distanceKm);
      return { available: true, charge: roundMoney(charge) };
    }
  }
  return { available: false, charge: 0 };
}

function computeVoucherDiscount({
  voucher,
  items,
  subtotal,
  deliveryCharge,
  userId,
  previousOrderCount = 0,
  now = new Date(),
}) {
  if (!voucher) {
    return { valid: true, discount: 0, deliveryDiscount: 0 };
  }
  if (voucher.isActive === false) {
    return { valid: false, reason: 'Voucher is currently disabled.' };
  }
  if (voucher.expiryDate) {
    const exp = voucher.expiryDate.toDate ? voucher.expiryDate.toDate() : new Date(voucher.expiryDate);
    if (Number.isFinite(exp.getTime()) && now > exp) {
      return { valid: false, reason: 'Voucher has expired.' };
    }
  }
  const usedOrderIds = Array.isArray(voucher.usedOrderIds) ? voucher.usedOrderIds : [];
  const maxUses = Number(voucher.maxUses) || 0;
  if (maxUses > 0 && usedOrderIds.length >= maxUses) {
    return { valid: false, reason: 'Voucher usage limit reached.' };
  }
  const usageByUser = voucher.usageByUser && typeof voucher.usageByUser === 'object' ? voucher.usageByUser : {};
  const perUserLimit = Number(voucher.perUserLimit) || 0;
  if (userId && perUserLimit > 0 && (Number(usageByUser[userId]) || 0) >= perUserLimit) {
    return { valid: false, reason: 'You have reached the usage limit for this voucher.' };
  }
  if (voucher.firstTimeOnly === true && previousOrderCount > 0) {
    return { valid: false, reason: 'This voucher is for first-time orders only.' };
  }

  const appliesTo = voucher.appliesTo || 'all_categories';
  const productIds = Array.isArray(voucher.productIds) ? voucher.productIds : [];
  const categoryIds = Array.isArray(voucher.categoryIds) ? voucher.categoryIds : [];

  let eligibleSubtotal = 0;
  let matchedCount = 0;
  for (const item of items) {
    let matches = true;
    if (appliesTo === 'specific_product') {
      matches = productIds.includes(item.productId);
    } else if (appliesTo === 'specific_category') {
      matches = categoryIds.includes(item.categoryId);
    }
    if (matches) {
      matchedCount += 1;
      eligibleSubtotal += Number(item.lineTotal) || 0;
    }
  }

  if (matchedCount === 0 || eligibleSubtotal <= 0.005) {
    return { valid: false, reason: 'Voucher does not apply to the items in your cart.' };
  }

  const minOrderAmt = Number(voucher.minOrderAmt) || 0;
  if (minOrderAmt > 0 && subtotal + 0.005 < minOrderAmt) {
    return { valid: false, reason: `Minimum order amount of ₹${minOrderAmt} not met.` };
  }

  const discountType = voucher.discountType || 'fixed_amount';
  const discountValue = Number(voucher.discountValue) || 0;
  let discount = 0;
  let deliveryDiscount = 0;

  if (discountType === 'percentage') {
    const pct = Math.max(0, Math.min(100, discountValue));
    discount = roundMoney((eligibleSubtotal * pct) / 100);
  } else if (discountType === 'fixed_amount') {
    discount = roundMoney(Math.max(0, discountValue));
  } else if (discountType === 'free_shipping') {
    deliveryDiscount = roundMoney(Math.max(0, deliveryCharge));
  }
  if (discount > eligibleSubtotal) {
    discount = roundMoney(eligibleSubtotal);
  }

  return {
    valid: true,
    discount,
    deliveryDiscount,
  };
}

module.exports = {
  toPaise,
  fromPaise,
  roundMoney,
  effectiveUnitPriceForQty,
  quoteDeliveryFee,
  computeVoucherDiscount,
};
