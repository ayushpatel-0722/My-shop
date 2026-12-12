import 'package:flutter_test/flutter_test.dart';
import 'package:myshop/core/domain/cart_calculator.dart';
import 'package:myshop/core/domain/order_pricing.dart';
import 'package:myshop/core/domain/product_pricing.dart';
import 'package:myshop/core/domain/quantity_validator.dart';
import 'package:myshop/core/models/cart_item.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/models/product_addon.dart';
import 'package:myshop/features/checkout/cart/cart_cubit.dart';

import '../helpers/test_harness.dart';

void main() {
  const ipadProduct = Product(
    id: 'p_ipad',
    companyId: 'c_elec',
    categoryId: 'cat_elec',
    name: 'Apple iPad (10th generation)',
    type: ProductType.quantityBased,
    unit: 1,
    unitType: 'Pieces',
    amount: 449000,
    discountAmt: 399000,
    isUnlimitedStock: true,
    minimumQuantity: 1,
    addOns: [
      ProductAddOn(
        id: 'ao_warranty',
        title: 'Extended warranty (1 year)',
        amount: 4000,
        discountAmt: 3590,
      ),
    ],
  );

  const legacyCountProduct = Product(
    id: 'p_legacy_count',
    companyId: 'c_elec',
    categoryId: 'cat_elec',
    name: 'Legacy Pack Record',
    type: ProductType.quantityBased,
    unit: 5,
    unitType: 'pieces',
    amount: 449000,
    discountAmt: 399000,
    isUnlimitedStock: true,
    minimumQuantity: 10,
  );

  const legacyMeasuredProduct = Product(
    id: 'p_tomato',
    companyId: 'c_organic',
    categoryId: 'cat_veg',
    name: 'Fresh Tomatoes',
    type: ProductType.weightBased,
    unit: 500,
    unitType: 'grams',
    amount: 60,
    discountAmt: 48,
    stockQty: 20,
  );

  group('ProductPricing & CartUnit', () {
    test('defaults new Product unitType to capitalized Unit', () {
      const p = Product(id: 'p1', companyId: 'c1', name: 'Sample');
      expect(p.unit, 1);
      expect(p.unitType, 'Unit');
      expect(Product.empty().unitType, 'Unit');
      expect(Product.fromMap('p2', const {}).unitType, 'Unit');
    });

    test('capitalizes quantity unit types while preserving SI units', () {
      expect(CartUnit.formatUnitType('unit'), 'Unit');
      expect(CartUnit.formatUnitType('pieces'), 'Pieces');
      expect(CartUnit.formatUnitType('box'), 'Box');
      expect(CartUnit.formatUnitType('pack'), 'Pack');
      expect(CartUnit.formatUnitType('bottle'), 'Bottle');
      expect(CartUnit.singularUnitType('Pieces'), 'Piece');
      expect(CartUnit.singularUnitType('box'), 'Box');
      expect(CartUnit.format(1, 'unit'), '1 Unit');
      expect(CartUnit.formatUnitType('grams'), 'grams');
      expect(CartUnit.format(500, 'grams'), '500 g');
    });

    test('computes per-unit price, discount %, and quantity totals', () {
      expect(ProductPricing.unitPrice(ipadProduct), 399000);
      expect(ProductPricing.unitMrp(ipadProduct), 449000);
      expect(
        ProductPricing.discountPercent(
          originalPrice: 449000,
          sellingPrice: 399000,
        ),
        11,
      );
      expect(
        ProductPricing.totalForQuantity(unitPrice: 399000, qty: 1),
        399000,
      );
      expect(
        ProductPricing.totalForQuantity(unitPrice: 399000, qty: 2),
        798000,
      );
      expect(
        ProductPricing.totalForQuantity(unitPrice: 399000, qty: 5),
        1995000,
      );
      expect(
        ProductPricing.totalForQuantity(unitPrice: 399000, qty: 10),
        3990000,
      );
    });

    test('normalizes legacy unit > 1 count products safely', () {
      expect(legacyCountProduct.effectiveUnit, 1);
      expect(ProductPricing.displayUnitLabel(legacyCountProduct), 'Pieces');
      expect(ProductPricing.unitPrice(legacyCountProduct), 399000);
      expect(
        ProductPricing.totalForQuantity(
          unitPrice: ProductPricing.unitPrice(legacyCountProduct),
          qty: 10,
        ),
        3990000,
      );
      // Legacy SI measured items remain formatted safely.
      expect(legacyMeasuredProduct.isMeasuredProduct, isTrue);
      expect(ProductPricing.displayUnitLabel(legacyMeasuredProduct), '500 g');
    });
  });

  group('Minimum purchase quantity & QuantityValidator', () {
    test('enforces individual-unit minimum purchase quantity', () {
      expect(
        QuantityValidator.validateQuantity(9, minQuantity: 10),
        'Minimum purchase quantity for this product is 10.',
      );
      expect(QuantityValidator.validateQuantity(10, minQuantity: 10), isNull);
      final parsed = QuantityValidator.parseAndValidate('1', minQuantity: 10);
      expect(parsed.quantity, isNull);
      expect(parsed.error, 'Minimum purchase quantity for this product is 10.');
    });

    test('isProductAvailable checks stock against minimumQuantity', () {
      final lowStock = ipadProduct.copyWith(
        isUnlimitedStock: false,
        stockQty: 5,
        minimumQuantity: 10,
      );
      final enoughStock = ipadProduct.copyWith(
        isUnlimitedStock: false,
        stockQty: 10,
        minimumQuantity: 10,
      );
      expect(QuantityValidator.isProductAvailable(lowStock), isFalse);
      expect(QuantityValidator.isProductAvailable(enoughStock), isTrue);
    });
  });

  group('CartItem, CartCalculator, OrderPricer & CartCubit', () {
    setUp(TestHarness.setupPlatformChannels);

    test('calculates per-unit price × qty + add-ons across cart & orders', () {
      final warranty = AddOnSnapshot.from(ipadProduct.addOns.first);
      final item = CartItem.fromSelection(
        companyId: 'c_elec',
        companyName: 'Electronics',
        product: ipadProduct,
        qty: 10,
        addOns: [warranty],
      );

      expect(item.effectivePrice, 399000);
      expect(item.effectiveMrp, 449000);
      expect(item.baseLineTotal, 3990000);
      expect(item.addOnLineTotal, 35900);
      expect(item.unitPriceWithAddOns, 402590);
      expect(item.lineTotal, 4025900);

      final calc = const CartCalculator().line(item);
      expect(calc.itemTotal, 4025900);

      final bill = const OrderPricer().price(
        companyId: 'c_elec',
        companyName: 'Electronics',
        items: [item],
        deliveryRequired: false,
      );
      expect(bill.subtotal, 4025900);
      expect(bill.total, 4025900);
      expect(bill.lines.single.unitType, 'Pieces');

      final orderItem = OrderItem.fromMap(bill.lines.single.toMap());
      expect(orderItem.itemTotal, 4025900);
    });

    test('CartCubit steps by 1 and respects minimumQuantity = 10', () {
      final cubit = CartCubit();
      cubit.add(
        legacyCountProduct,
        companyId: 'c_elec',
        companyName: 'Electronics',
      );

      final first = cubit.state.items.single;
      expect(first.qty, 10);
      expect(first.lineTotal, 3990000);

      cubit.incrementByCartKey(first.cartKey);
      expect(cubit.state.items.single.qty, 11);
      expect(cubit.state.items.single.lineTotal, 4389000);

      cubit.decrementByCartKey(first.cartKey);
      expect(cubit.state.items.single.qty, 10);

      // Decrement at minQty is a no-op.
      cubit.decrementByCartKey(first.cartKey);
      expect(cubit.state.items.single.qty, 10);
    });
  });

  group('Quantity discount tiers validation & tiered pricing', () {
    test('accepts strictly increasing and equal consecutive discount %', () {
      final validAscending = ProductPricing.validateDiscountTiers(
        baseOriginalPrice: 100,
        baseSellingPrice: 95, // 5%
        tiers: const [
          ProductDiscountTier(minQty: 10, discountPercent: 7),
          ProductDiscountTier(minQty: 20, discountPercent: 10),
          ProductDiscountTier(minQty: 50, discountPercent: 15),
          ProductDiscountTier(minQty: 100, discountPercent: 20),
        ],
      );
      expect(validAscending.isValid, isTrue);

      final validEqual = ProductPricing.validateDiscountTiers(
        baseOriginalPrice: 100,
        baseSellingPrice: 95,
        tiers: const [
          ProductDiscountTier(minQty: 10, discountPercent: 7),
          ProductDiscountTier(minQty: 20, discountPercent: 7),
        ],
      );
      expect(validEqual.isValid, isTrue);

      // Valid regardless of insertion order
      final scrambledValid = ProductPricing.validateDiscountTiers(
        baseOriginalPrice: 100,
        baseSellingPrice: 95,
        tiers: const [
          ProductDiscountTier(minQty: 100, discountPercent: 20),
          ProductDiscountTier(minQty: 10, discountPercent: 7),
          ProductDiscountTier(minQty: 50, discountPercent: 15),
          ProductDiscountTier(minQty: 20, discountPercent: 10),
        ],
      );
      expect(scrambledValid.isValid, isTrue);
    });

    test(
      'rejects decreasing discount % in sorted order regardless of row order',
      () {
        final case1 = ProductPricing.validateDiscountTiers(
          baseOriginalPrice: 100,
          baseSellingPrice: 95, // 5%
          tiers: const [
            ProductDiscountTier(minQty: 10, discountPercent: 7),
            ProductDiscountTier(minQty: 20, discountPercent: 5),
          ],
        );
        expect(case1.isValid, isFalse);
        expect(
          case1.errorForIndex(1),
          ProductPricing.ascendingDiscountTierError,
        );

        final case2 = ProductPricing.validateDiscountTiers(
          baseOriginalPrice: 100,
          baseSellingPrice: 95,
          tiers: const [
            ProductDiscountTier(minQty: 10, discountPercent: 10),
            ProductDiscountTier(minQty: 20, discountPercent: 8),
          ],
        );
        expect(case2.isValid, isFalse);
        expect(
          case2.errorForIndex(1),
          ProductPricing.ascendingDiscountTierError,
        );

        // Checks all lower quantities, not only immediately previous row:
        // 10=10%, 20=8% (invalid), 50=9% (also < 10% -> invalid!), scrambled order.
        final nonAdjacentViolation = ProductPricing.validateDiscountTiers(
          baseOriginalPrice: 100,
          baseSellingPrice: 95,
          tiers: const [
            ProductDiscountTier(minQty: 50, discountPercent: 9),
            ProductDiscountTier(minQty: 20, discountPercent: 8),
            ProductDiscountTier(minQty: 10, discountPercent: 10),
          ],
        );
        expect(nonAdjacentViolation.isValid, isFalse);
        expect(
          nonAdjacentViolation.errorForIndex(0),
          ProductPricing.ascendingDiscountTierError,
        );
        expect(
          nonAdjacentViolation.errorForIndex(1),
          ProductPricing.ascendingDiscountTierError,
        );
        expect(nonAdjacentViolation.errorForIndex(2), isNull);

        // Respects base 1-unit discount percentage as minimum reference (and
        // Condition 1: Discount Price <= Actual Discounted Price).
        final lowerThanBase = ProductPricing.validateDiscountTiers(
          baseOriginalPrice: 100,
          baseSellingPrice: 88, // 12% -> Actual Discounted for 10 = 880
          tiers: const [ProductDiscountTier(minQty: 10, discountPercent: 10)],
        );
        expect(lowerThanBase.isValid, isFalse);
        expect(
          lowerThanBase.errorForIndex(0),
          anyOf(
            ProductPricing.ascendingDiscountTierError,
            'Discount price cannot exceed Actual Discounted Price.',
          ),
        );
      },
    );

    test(
      'rejects Discount Price exceeding Actual Discounted Price (Condition 1)',
      () {
        // MRP = 449,000, Selling = 399,000 -> 10 units Actual = 4,490,000,
        // Actual Discounted = 3,990,000. Discount Price 4,000,000 is invalid.
        final exceedsSelling = ProductPricing.validateDiscountTiers(
          baseOriginalPrice: 449000,
          baseSellingPrice: 399000,
          tiers: const [
            ProductDiscountTier(minQty: 10, discountPrice: 4000000),
          ],
        );
        expect(exceedsSelling.isValid, isFalse);
        expect(
          exceedsSelling.errorForIndex(0),
          'Discount price cannot exceed Actual Discounted Price.',
        );

        // Exactly equal to Actual Discounted Price is valid (equal to 11.14%).
        final equalToSelling = ProductPricing.validateDiscountTiers(
          baseOriginalPrice: 449000,
          baseSellingPrice: 399000,
          tiers: const [
            ProductDiscountTier(minQty: 10, discountPrice: 3990000),
          ],
        );
        expect(equalToSelling.isValid, isTrue);
      },
    );

    test('validates monetary amounts rather than spoofed discountPercent labels (Condition 4)', () {
      // Real monetary % for 20 units (8,980,000 -> 7,900,000) is 12.03%,
      // which is lower than 10 units (4,490,000 -> 3,900,000 = 13.14%), even
      // if an inconsistent discountPercent: 25 label was attached.
      final spoofed = ProductPricing.validateDiscountTiers(
        baseOriginalPrice: 449000,
        baseSellingPrice: 399000,
        tiers: const [
          ProductDiscountTier(
            minQty: 10,
            discountPrice: 3900000,
            discountPercent: 13.14,
          ),
          ProductDiscountTier(
            minQty: 20,
            discountPrice: 7900000,
            discountPercent: 25,
          ),
        ],
      );
      expect(spoofed.isValid, isFalse);
      expect(
        spoofed.errorForIndex(1),
        ProductPricing.ascendingDiscountTierError,
      );

      // Prompt valid table: 10->3.9M (13.14%), 20->7.7M (14.25%), 50->19M (15.37%).
      final validIpadTable = ProductPricing.validateDiscountTiers(
        baseOriginalPrice: 449000,
        baseSellingPrice: 399000,
        tiers: const [
          ProductDiscountTier(minQty: 10, discountPrice: 3900000),
          ProductDiscountTier(minQty: 20, discountPrice: 7700000),
          ProductDiscountTier(minQty: 50, discountPrice: 19000000),
        ],
      );
      expect(validIpadTable.isValid, isTrue);
    });

    test(
      'computes centralized two-way Discount Price <-> Discount % accurately',
      () {
        // Actual MRP 4,490,000 + Discount Price 3,900,000 -> ~13.1403%
        final pct = ProductPricing.discountPercentFromPrice(
          actualPrice: 4490000,
          discountPrice: 3900000,
        );
        expect(pct, closeTo(13.1403, 0.0001));

        // Actual MRP 4,490,000 + Discount % 15 -> ₹3,816,500
        final price = ProductPricing.discountPriceFromPercent(
          actualPrice: 4490000,
          discountPercent: 15,
        );
        expect(price, 3816500);

        // Zero IEEE-754 trailing artifacts on exact integer percentages
        expect(
          ProductPricing.discountPercentFromPrice(
            actualPrice: 1000,
            discountPrice: 930,
          ),
          7,
        );
        expect(
          ProductPricing.discountPriceFromPercent(
            actualPrice: 1000,
            discountPercent: 7,
          ),
          930,
        );
      },
    );

    test('computes centralized two-way Discount Price <-> Discount % accurately', () {
      // Actual MRP 4,490,000 + Discount Price 3,900,000 -> ~13.1403%
      final pct = ProductPricing.discountPercentFromPrice(
        actualPrice: 4490000,
        discountPrice: 3900000,
      );
      expect(pct, closeTo(13.1403, 0.0001));

      // Actual MRP 4,490,000 + Discount % 15 -> ₹3,816,500
      final price = ProductPricing.discountPriceFromPercent(
        actualPrice: 4490000,
        discountPercent: 15,
      );
      expect(price, 3816500);

      // Zero IEEE-754 trailing artifacts on exact integer percentages
      expect(
        ProductPricing.discountPercentFromPrice(
          actualPrice: 1000,
          discountPrice: 930,
        ),
        7,
      );
      expect(
        ProductPricing.discountPriceFromPercent(
          actualPrice: 1000,
          discountPercent: 7,
        ),
        930,
      );
    });

    test('applies bulk discountPrice / minQty per-unit rate on User side and CartItem', () {
      const tieredIpad = Product(
        id: 'p_tiered_ipad',
        companyId: 'c1',
        name: 'Apple iPad Pro',
        unit: 1,
        unitType: 'Pieces',
        amount: 449000,
        discountAmt: 399000,
        isUnlimitedStock: true,
        discountTiers: [
          ProductDiscountTier(minQty: 10, discountPrice: 3900000),
          ProductDiscountTier(minQty: 20, discountPrice: 7700000),
          ProductDiscountTier(minQty: 50, discountPrice: 19000000),
        ],
        addOns: [
          ProductAddOn(
            id: 'ao_wrap',
            title: 'AppleCare',
            amount: 1000,
            discountAmt: 500,
          ),
        ],
      );

      // Serialization backward-compatibility + round-trip.
      final roundTrip = Product.fromMap(tieredIpad.id, tieredIpad.toMap());
      expect(roundTrip.discountTiers.length, 3);
      expect(roundTrip.discountTiers[0].discountPrice, 3900000);
      expect(Product.fromMap('old', const {}).discountTiers, isEmpty);

      // Below first tier -> uses normal selling price (₹399,000).
      expect(ProductPricing.effectiveUnitPriceForQty(tieredIpad, 1), 399000);
      expect(ProductPricing.totalForProductQuantity(tieredIpad, 5), 1995000);

      // At 10 Pieces -> ₹3,900,000 / 10 = ₹390,000 per piece.
      expect(ProductPricing.effectiveUnitPriceForQty(tieredIpad, 10), 390000);
      expect(ProductPricing.totalForProductQuantity(tieredIpad, 10), 3900000);

      // At 15 Pieces -> highest eligible tier is 10 Pieces (₹390,000/pc).
      expect(ProductPricing.effectiveUnitPriceForQty(tieredIpad, 15), 390000);
      expect(ProductPricing.totalForProductQuantity(tieredIpad, 15), 5850000);

      // At 20 Pieces -> ₹7,700,000 / 20 = ₹385,000 per piece.
      expect(ProductPricing.effectiveUnitPriceForQty(tieredIpad, 20), 385000);
      expect(ProductPricing.totalForProductQuantity(tieredIpad, 20), 7700000);

      // At 50 Pieces -> ₹19,000,000 / 50 = ₹380,000 per piece.
      expect(ProductPricing.effectiveUnitPriceForQty(tieredIpad, 50), 380000);
      expect(ProductPricing.totalForProductQuantity(tieredIpad, 50), 19000000);

      final addOn = AddOnSnapshot.from(tieredIpad.addOns.first);
      final cartItem10 = CartItem.fromSelection(
        companyId: 'c1',
        companyName: 'Shop',
        product: tieredIpad,
        qty: 10,
        addOns: [addOn],
      );
      expect(cartItem10.effectivePrice, 390000);
      expect(cartItem10.baseLineTotal, 3900000);
      expect(cartItem10.addOnLineTotal, 5000);
      expect(cartItem10.lineTotal, 3905000);

      final cartItem20 = cartItem10.copyWith(qty: 20);
      expect(cartItem20.effectivePrice, 385000);
      expect(cartItem20.baseLineTotal, 7700000);
      expect(cartItem20.lineTotal, 7710000);
    });

    test('preserves backward compatibility for legacy percent-only tiers', () {
      const legacyTiered = Product(
        id: 'p_legacy_pct',
        companyId: 'c1',
        name: 'Bulk Rice Bag',
        unit: 1,
        unitType: 'Pack',
        amount: 100,
        discountAmt: 95,
        isUnlimitedStock: true,
        discountTiers: [
          ProductDiscountTier(minQty: 10, discountPercent: 7),
          ProductDiscountTier(minQty: 20, discountPercent: 10),
        ],
      );
      expect(ProductPricing.effectiveUnitPriceForQty(legacyTiered, 10), 93);
      expect(ProductPricing.totalForProductQuantity(legacyTiered, 10), 930);
      expect(ProductPricing.effectiveUnitPriceForQty(legacyTiered, 20), 90);
      expect(ProductPricing.totalForProductQuantity(legacyTiered, 20), 1800);
    });
  });
}
