import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/models/product_addon.dart';
import 'package:myshop/core/widgets/quantity_input_dialog.dart';
import 'package:myshop/features/admin/products/admin_add_product_screen.dart';
import 'package:myshop/features/checkout/cart/cart_cubit.dart';
import 'package:myshop/features/checkout/cart/cart_screen.dart';
import 'package:myshop/features/checkout/cart/wishlist_cubit.dart';
import 'package:myshop/features/checkout/tracking/orders_screen.dart';
import 'package:myshop/features/product/details/product_details_screen.dart';
import 'package:myshop/features/product/widgets/add_on_sheet.dart';

import '../helpers/test_harness.dart';

void main() {
  late MockAppRepository repo;

  const ipadProduct = Product(
    id: 'p_ipad',
    companyId: 'c_organic',
    categoryId: 'cat_1',
    name: 'Apple iPad (10th generation)',
    sku: 'ELC-CE-006',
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

  const legacyIpadProduct = Product(
    id: 'p_ipad_legacy',
    companyId: 'c_organic',
    categoryId: 'cat_1',
    name: 'Apple iPad Legacy Record',
    sku: 'ELC-CE-007',
    type: ProductType.quantityBased,
    unit: 5,
    unitType: 'pieces',
    amount: 449000,
    discountAmt: 399000,
    isUnlimitedStock: true,
    minimumQuantity: 10,
  );

  setUp(() async {
    TestHarness.setupPlatformChannels();
    repo = TestHarness.bootServiceLocator();
    await repo.saveProduct(ipadProduct);
    await repo.saveProduct(legacyIpadProduct);
    TestHarness.signIn(TestHarness.shopper);
  });

  tearDown(() => TestHarness.signOut());

  group('AdminAddProductScreen Unit Value removal & Unit Type', () {
    testWidgets(
      'removes Unit Value and Weight Based, defaults Unit Type to Unit, capitalizes chips',
      (tester) async {
        TestHarness.signIn(TestHarness.admin);
        tester.view.physicalSize = const Size(1280, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await pumpTestApp(tester, const AdminAddProductScreen());

        expect(find.text('Unit Value *'), findsNothing);
        expect(find.text('Unit Value'), findsNothing);
        expect(find.text('Weight Based'), findsNothing);
        expect(find.text('Weight'), findsNothing);
        expect(find.text('Quantity Based'), findsOneWidget);

        expect(find.text('Unit'), findsWidgets);
        expect(find.text('Pieces'), findsOneWidget);
        expect(find.text('Box'), findsOneWidget);
        expect(find.text('Pack'), findsOneWidget);
        expect(find.text('Bottle'), findsOneWidget);
        expect(find.text('pieces'), findsNothing);
      },
    );

    testWidgets(
      'editing legacy product shows capitalized Pieces with no Unit Value field or pack message',
      (tester) async {
        TestHarness.signIn(TestHarness.admin);
        tester.view.physicalSize = const Size(1280, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await pumpTestApp(
          tester,
          const AdminAddProductScreen(product: legacyIpadProduct),
        );

        expect(find.text('Unit Value *'), findsNothing);
        expect(find.text('11% OFF'), findsOneWidget);
        expect(find.text('Pieces'), findsWidgets);
        expect(find.textContaining('₹79,800'), findsNothing);
      },
    );
  });

  group('ProductDetailsScreen per-unit pricing', () {
    testWidgets('updates total price accurately across 1, 2, 5, 10 Pieces', (
      tester,
    ) async {
      final cart = CartCubit();
      final wishlist = WishlistCubit();
      tester.view.physicalSize = const Size(500, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await pumpTestApp(
        tester,
        const ProductDetailsScreen(productId: 'p_ipad'),
        cartCubit: cart,
        wishlistCubit: wishlist,
      );

      expect(
        find.descendant(
          of: find.byKey(const Key('product-unit-type')),
          matching: find.text('Pieces'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('product-price')),
          matching: find.text('₹399,000'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('product-price')),
          matching: find.text('₹449,000'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('product-price')),
          matching: find.text('11% OFF'),
        ),
        findsOneWidget,
      );
      expect(find.text('₹399,000 / Piece'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('product-details-qty-value')))
            .data,
        '1',
      );

      // Step to 2 Pieces
      await tester.tap(find.byKey(const Key('quantity-increment-btn')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('product-details-qty-value')))
            .data,
        '2',
      );
      expect(find.text('₹798,000'), findsOneWidget);
      expect(find.text('₹898,000'), findsOneWidget);

      // Step to 5 Pieces via QuantityInputDialog
      await tester.tap(find.byKey(const Key('quantity-selector-text')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('quantity-input-field')),
        '5',
      );
      await tester.tap(find.byKey(const Key('quantity-dialog-apply-button')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('product-details-qty-value')))
            .data,
        '5',
      );
      expect(find.text('₹1,995,000'), findsOneWidget);
      expect(find.text('₹2,245,000'), findsOneWidget);

      // Step to 10 Pieces via QuantityInputDialog
      await tester.tap(find.byKey(const Key('quantity-selector-text')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('quantity-input-field')),
        '10',
      );
      await tester.tap(find.byKey(const Key('quantity-dialog-apply-button')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('product-details-qty-value')))
            .data,
        '10',
      );
      expect(find.text('₹3,990,000'), findsOneWidget);
      expect(find.text('₹4,490,000'), findsOneWidget);
    });

    testWidgets(
      'legacy product with stored unit > 1 uses per-unit pricing and minQty',
      (tester) async {
        final cart = CartCubit();
        final wishlist = WishlistCubit();
        tester.view.physicalSize = const Size(500, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await pumpTestApp(
          tester,
          const ProductDetailsScreen(productId: 'p_ipad_legacy'),
          cartCubit: cart,
          wishlistCubit: wishlist,
        );

        expect(
          find.descendant(
            of: find.byKey(const Key('product-unit-type')),
            matching: find.text('Pieces'),
          ),
          findsOneWidget,
        );
        expect(find.text('5 Pieces'), findsNothing);
        expect(find.text('10'), findsOneWidget);
        expect(find.text('₹3,990,000'), findsOneWidget);
        expect(
          find.text('₹399,000 / Piece • Total for 10 Pieces'),
          findsOneWidget,
        );
      },
    );
  });

  group('QuantityInputDialog minimum purchase validation', () {
    testWidgets('enforces individual-unit minimum purchase quantity', (
      tester,
    ) async {
      int? submitted;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                submitted = await QuantityInputDialog.show(
                  context: ctx,
                  initialQuantity: 10,
                  minQuantity: 10,
                  unitLabel: 'Pieces',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('quantity-input-field')),
        '5',
      );
      await tester.tap(find.byKey(const Key('quantity-dialog-apply-button')));
      await tester.pumpAndSettle();

      expect(
        find.text('Minimum purchase quantity for this product is 10.'),
        findsOneWidget,
      );
      expect(submitted, isNull);

      await tester.enterText(
        find.byKey(const Key('quantity-input-field')),
        '12',
      );
      await tester.tap(find.byKey(const Key('quantity-dialog-apply-button')));
      await tester.pumpAndSettle();

      expect(submitted, 12);
    });
  });

  group('AddOnSheet, CartScreen, and OrdersScreen', () {
    testWidgets('AddOnSheet calculates 10 Pieces as ₹3,990,000 plus add-ons', (
      tester,
    ) async {
      AddOnChoice? picked;
      await pumpTestApp(
        tester,
        Builder(
          builder: (ctx) => ElevatedButton(
            onPressed: () async {
              picked = await AddOnSheet.pick(
                ctx,
                product: ipadProduct,
                qty: 10,
              );
            },
            child: const Text('Open Sheet'),
          ),
        ),
      );

      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();

      expect(find.text('₹399,000 / Piece'), findsOneWidget);
      expect(find.text('₹3,990,000'), findsWidgets);

      // Tick Extended warranty (₹3,590 × 10 = ₹35,900) -> Total ₹4,025,900.
      await tester.tap(find.text('Extended warranty (1 year)'));
      await tester.pumpAndSettle();

      expect(find.text('+₹35,900'), findsOneWidget);
      expect(find.text('₹4,025,900'), findsOneWidget);

      await tester.tap(find.byKey(const Key('addon-confirm')));
      await tester.pumpAndSettle();
      expect(picked?.qty, 10);
      expect(picked?.addOns.length, 1);
    });

    testWidgets(
      'CartScreen displays per-unit price, scaled line total, and steps by 1',
      (tester) async {
        final cart = CartCubit()
          ..add(ipadProduct, companyId: 'c_organic', qty: 10);
        final wishlist = WishlistCubit();

        await pumpTestApp(
          tester,
          const CartScreen(),
          user: TestHarness.shopper,
          cartCubit: cart,
          wishlistCubit: wishlist,
        );

        expect(find.text('₹399,000 / Piece'), findsOneWidget);
        expect(find.text('₹3,990,000'), findsWidgets);

        await tester.tap(find.byKey(const Key('stepper-plus-p_ipad')));
        await tester.pumpAndSettle();

        expect(cart.state.items.single.qty, 11);
        expect(find.text('₹4,389,000'), findsWidgets);
      },
    );

    testWidgets('OrdersScreen displays order total and reorders with add-ons', (
      tester,
    ) async {
      final cart = CartCubit();
      final warranty = AddOnSnapshot.from(ipadProduct.addOns.first);
      final order = Order(
        id: 'ord_unit_1',
        userId: TestHarness.shopper.id,
        customerName: TestHarness.shopper.name,
        companyId: 'c_organic',
        companyName: 'Electronics',
        items: [
          OrderItem(
            productId: 'p_ipad',
            qty: 10,
            unitPrice: 402590,
            name: ipadProduct.name,
            unitValue: 1,
            unitType: 'Pieces',
            mrp: 453000,
            addOns: [warranty],
          ),
        ],
        subtotal: 4025900,
        deliveryCharge: 0,
        totalAmount: 4025900,
        orderStatus: 'delivered',
        createdAt: DateTime(2026, 12, 1),
      );
      await repo.placeOrder(order);

      await pumpTestApp(
        tester,
        const OrdersScreen(),
        user: TestHarness.shopper,
        cartCubit: cart,
      );

      expect(find.text('₹4,025,900'), findsWidgets);
      expect(
        find.byKey(const Key('order-expanded-content-ord_unit_1')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('order-expand-toggle-ord_unit_1')));
      await tester.pumpAndSettle();
      expect(find.text('Pieces'), findsOneWidget);

      final reorderBtn = find.byKey(const Key('reorder-ord_unit_1'));
      await tester.ensureVisible(reorderBtn);
      await tester.pumpAndSettle();
      await tester.tap(reorderBtn);
      await tester.pumpAndSettle();

      expect(cart.state.items.length, 1);
      expect(cart.state.items.single.qty, 10);
      expect(cart.state.items.single.addOns.length, 1);
      expect(cart.state.items.single.lineTotal, 4025900);
    });
  });

  group('Admin & User Quantity Discount Tiers E2E flow', () {
    const tieredProduct = Product(
      id: 'p_tiered_ui',
      companyId: 'c_organic',
      categoryId: 'cat_1',
      name: 'Apple iPad Pro Tiered',
      sku: 'IPAD-PRO-01',
      type: ProductType.quantityBased,
      unit: 1,
      unitType: 'Pieces',
      amount: 449000,
      discountAmt: 399000,
      isUnlimitedStock: true,
      minimumQuantity: 1,
      discountTiers: [
        ProductDiscountTier(minQty: 10, discountPrice: 3900000),
        ProductDiscountTier(minQty: 20, discountPrice: 7700000),
      ],
      addOns: [
        ProductAddOn(
          id: 'ao_seal',
          title: 'Extended warranty (1 year)',
          amount: 4000,
          discountAmt: 3590,
        ),
      ],
    );

    testWidgets(
      'Admin editor displays Actual Price & Actual Discounted Price, calculates Discount % from MRP, and validates all rules',
      (tester) async {
        TestHarness.signIn(TestHarness.admin);
        tester.view.physicalSize = const Size(1280, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final editable = tieredProduct.copyWith(discountTiers: const []);
        await repo.saveProduct(editable);

        await pumpTestApp(
          tester,
          AdminAddProductScreen(product: editable),
          user: TestHarness.admin,
        );

        // Add first tier (10 Pieces: Actual MRP = ₹4,490,000, Actual Discounted = ₹3,990,000, 11.14%).
        final addTierBtn = find.byKey(const Key('add-discount-tier-btn'));
        await tester.ensureVisible(addTierBtn);
        await tester.pumpAndSettle();
        await tester.tap(addTierBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('discount-tier-row-0')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('discount-tier-actual-0')),
            matching: find.text('₹4,490,000'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('discount-tier-actual-discounted-0')),
            matching: find.text('₹3,990,000'),
          ),
          findsOneWidget,
        );
        final pctCtrl0 = tester
            .widget<TextFormField>(find.byKey(const Key('discount-tier-pct-0')))
            .controller!;
        final priceCtrl0 = tester
            .widget<TextFormField>(
              find.byKey(const Key('discount-tier-price-0')),
            )
            .controller!;
        expect(pctCtrl0.text, '11.14');

        // Condition 1: Discount Price > Actual Discounted Price (4,000,000 > 3,990,000) is invalid.
        await tester.enterText(
          find.byKey(const Key('discount-tier-price-0')),
          '4000000',
        );
        await tester.pumpAndSettle();
        expect(pctCtrl0.text, '10.91');
        expect(
          find.text('Discount price cannot exceed Actual Discounted Price.'),
          findsWidgets,
        );

        // Two-way Direction 1: Enter Discount Price = 3,900,000 -> Discount % syncs to 13.14.
        await tester.enterText(
          find.byKey(const Key('discount-tier-price-0')),
          '3900000',
        );
        await tester.pumpAndSettle();
        expect(pctCtrl0.text, '13.14');

        // Two-way Direction 2: Enter Discount % = 15 -> Discount Price syncs to 3816500.
        await tester.enterText(
          find.byKey(const Key('discount-tier-pct-0')),
          '15',
        );
        await tester.pumpAndSettle();
        expect(priceCtrl0.text, '3816500');
        expect(
          find.byKey(const Key('discount-tier-summary-error')),
          findsNothing,
        );

        // Invalid Discount % = 10 (< base 11.14%) -> updates Discount Price to 4041000 & flags error!
        await tester.enterText(
          find.byKey(const Key('discount-tier-pct-0')),
          '10',
        );
        await tester.pumpAndSettle();
        expect(priceCtrl0.text, '4041000');
        expect(
          find.text('Discount price cannot exceed Actual Discounted Price.'),
          findsWidgets,
        );

        // Set Tier 1 via Discount Price back to 3,900,000 (13.14%).
        await tester.enterText(
          find.byKey(const Key('discount-tier-price-0')),
          '3900000',
        );
        await tester.pumpAndSettle();
        expect(pctCtrl0.text, '13.14');

        // Add second tier (20 Pieces -> Actual = ₹8,980,000, Actual Discounted = ₹7,980,000).
        await tester.ensureVisible(addTierBtn);
        await tester.pumpAndSettle();
        await tester.tap(addTierBtn);
        await tester.pumpAndSettle();

        final pctCtrl1 = tester
            .widget<TextFormField>(find.byKey(const Key('discount-tier-pct-1')))
            .controller!;
        final priceCtrl1 = tester
            .widget<TextFormField>(
              find.byKey(const Key('discount-tier-price-1')),
            )
            .controller!;

        // Enter Discount Price = 7,900,000 (12.03% < 13.14% on 10 Pieces) -> invalid ascending %!
        await tester.enterText(
          find.byKey(const Key('discount-tier-price-1')),
          '7900000',
        );
        await tester.pumpAndSettle();
        expect(pctCtrl1.text, '12.03');
        expect(
          find.text(
            'Higher purchase quantities must have an equal or greater discount percentage than lower quantities. Please increase the discount percentage.',
          ),
          findsWidgets,
        );

        // Enter lower Discount % directly on Tier 2 (12 < 13.14) -> also stays blocked!
        await tester.enterText(
          find.byKey(const Key('discount-tier-pct-1')),
          '12',
        );
        await tester.pumpAndSettle();
        expect(priceCtrl1.text, '7902400');
        expect(
          find.text(
            'Higher purchase quantities must have an equal or greater discount percentage than lower quantities. Please increase the discount percentage.',
          ),
          findsWidgets,
        );

        // Attempt to Save -> blocked, does not save invalid tiers.
        final saveBtn = find.text('Update Product');
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        expect(
          (await repo.product('p_tiered_ui'))?.discountTiers ?? const [],
          isEmpty,
        );
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Fix tier 2 Discount Price to 7,700,000 -> 14.25% (valid).
        await tester.enterText(
          find.byKey(const Key('discount-tier-price-1')),
          '7700000',
        );
        await tester.pumpAndSettle();
        expect(pctCtrl1.text, '14.25');
        expect(
          find.byKey(const Key('discount-tier-summary-error')),
          findsNothing,
        );

        // Lowering base Selling Price (399,000 -> 385,000) drops 10-unit Actual Discounted
        // to ₹3,850,000, immediately invalidating tier 1 (₹3,900,000 > ₹3,850,000).
        await tester.ensureVisible(
          find.byKey(const Key('admin-selling-price-field')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('admin-selling-price-field')),
          '385000',
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('discount-tier-actual-discounted-0')),
            matching: find.text('₹3,850,000'),
          ),
          findsOneWidget,
        );
        expect(
          find.text('Discount price cannot exceed Actual Discounted Price.'),
          findsWidgets,
        );

        // Restore Selling Price to 399,000 and change Original Price 449,000 -> 500,000:
        // Actual Price for 10 becomes ₹5,000,000 and Discount % recalculates to 22%.
        await tester.enterText(
          find.byKey(const Key('admin-selling-price-field')),
          '399000',
        );
        await tester.enterText(
          find.byKey(const Key('admin-mrp-field')),
          '500000',
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('discount-tier-actual-0')),
            matching: find.text('₹5,000,000'),
          ),
          findsOneWidget,
        );
        expect(pctCtrl0.text, '22');

        // Also test when Discount % was the edited source: enter 15% on Tier 1,
        // verify Price calculates at 500k MRP (750000), then restore 449k MRP
        // and verify Price recalculates dynamically to 3816500!
        await tester.enterText(
          find.byKey(const Key('discount-tier-pct-0')),
          '15',
        );
        await tester.pumpAndSettle();
        expect(priceCtrl0.text, '4250000');

        await tester.enterText(
          find.byKey(const Key('admin-mrp-field')),
          '449000',
        );
        await tester.pumpAndSettle();
        expect(priceCtrl0.text, '3816500');
        // Note: Tier 1 is now 15% and Tier 2 was 14.25%, so Tier 2 is flagged!
        expect(
          find.text(
            'Higher purchase quantities must have an equal or greater discount percentage than lower quantities. Please increase the discount percentage.',
          ),
          findsWidgets,
        );

        // Fix Tier 2 to 18% -> Discount Price syncs to 7363600 (valid!).
        await tester.enterText(
          find.byKey(const Key('discount-tier-pct-1')),
          '18',
        );
        await tester.pumpAndSettle();
        expect(priceCtrl1.text, '7363600');
        expect(
          find.byKey(const Key('discount-tier-summary-error')),
          findsNothing,
        );

        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final saved = await repo.product('p_tiered_ui');
        expect(saved, isNotNull);
        expect(saved!.discountTiers.length, 2);
        expect(saved.discountTiers[0].minQty, 10);
        expect(saved.discountTiers[0].discountPrice, 3816500);
        expect(saved.discountTiers[0].discountPercent, 15);
        expect(saved.discountTiers[1].minQty, 20);
        expect(saved.discountTiers[1].discountPrice, 7363600);
        expect(saved.discountTiers[1].discountPercent, 18);
      },
    );

    testWidgets(
      'ProductDetailsScreen & AddOnSheet apply discountPrice / minQty bulk rate',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await repo.saveProduct(tieredProduct);
        final cart = CartCubit();
        final wishlist = WishlistCubit();

        await pumpTestApp(
          tester,
          ProductDetailsScreen(
            productId: tieredProduct.id,
            shopId: tieredProduct.companyId,
          ),
          user: TestHarness.shopper,
          cartCubit: cart,
          wishlistCubit: wishlist,
        );

        // Base qty = 1 -> ₹399,000 (11% OFF).
        expect(
          find.descendant(
            of: find.byKey(const Key('product-price')),
            matching: find.text('₹399,000'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('product-price')),
            matching: find.text('11% OFF'),
          ),
          findsOneWidget,
        );

        // Tap "10+ Pieces: 13.14% OFF (₹390,000/Piece)" tier pill.
        final tier10Pill = find.textContaining('10+ Pieces: 13.14% OFF');
        expect(tier10Pill, findsOneWidget);
        await tester.tap(tier10Pill);
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('product-price')),
            matching: find.text('₹3,900,000'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('product-price')),
            matching: find.text('13% OFF'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('₹390,000 / Piece'), findsOneWidget);

        // Open Add-on Sheet and verify Product price = ₹3,900,000, plus ₹3,590×10 add-on = ₹3,935,900.
        await tester.tap(find.byKey(const Key('desktop-add-to-cart-btn')));
        await tester.pumpAndSettle();

        expect(find.byType(AddOnSheet), findsOneWidget);
        expect(find.text('₹3,900,000'), findsWidgets);

        await tester.tap(find.text('Extended warranty (1 year)'));
        await tester.pumpAndSettle();
        expect(find.text('+₹35,900'), findsOneWidget);
        expect(find.text('₹3,935,900'), findsOneWidget);

        final confirmBtn = find.descendant(
          of: find.byType(AddOnSheet),
          matching: find.text('Add to Cart'),
        );
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        expect(cart.state.items.single.qty, 10);
        expect(cart.state.items.single.effectivePrice, 390000);
        expect(cart.state.items.single.lineTotal, 3935900);
      },
    );
  });
}
