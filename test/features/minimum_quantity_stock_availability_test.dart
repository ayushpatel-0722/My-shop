import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/domain/quantity_validator.dart';
import 'package:myshop/core/models/cart_item.dart';
import 'package:myshop/core/models/company.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/widgets/quantity_input_dialog.dart';
import 'package:myshop/features/checkout/cart/cart_cubit.dart';
import 'package:myshop/features/checkout/cart/wishlist_cubit.dart';
import 'package:myshop/features/product/details/product_details_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_harness.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Section 11: Product Stock Availability – Minimum Quantity Integration', () {
    group('Availability Condition Table & Business Rules', () {
      test('Available Stock: 100, Minimum Quantity: 5 -> In Stock', () {
        const p = Product(
          id: 'p1',
          companyId: 'c1',
          name: 'P1',
          stockQty: 100,
          minimumQuantity: 5,
        );
        expect(isProductAvailable(p), isTrue);
        expect(p.isInStock, isTrue);
        expect(QuantityValidator.isProductAvailable(p), isTrue);
        expect(QuantityValidator.hasSufficientStockForMinimum(p), isTrue);
      });

      test('Available Stock: 50, Minimum Quantity: 50 -> In Stock (Inclusive boundary)', () {
        const p = Product(
          id: 'p2',
          companyId: 'c1',
          name: 'P2',
          stockQty: 50,
          minimumQuantity: 50,
        );
        expect(isProductAvailable(p), isTrue);
        expect(p.isInStock, isTrue);
        expect(QuantityValidator.isProductAvailable(p), isTrue);
      });

      test('Available Stock: 20, Minimum Quantity: 50 -> Out of Stock', () {
        const p = Product(
          id: 'p3',
          companyId: 'c1',
          name: 'P3',
          stockQty: 20,
          minimumQuantity: 50,
        );
        expect(isProductAvailable(p), isFalse);
        expect(p.isInStock, isFalse);
        expect(QuantityValidator.isProductAvailable(p), isFalse);
        expect(QuantityValidator.hasSufficientStockForMinimum(p), isFalse);
      });

      test('Available Stock: 4, Minimum Quantity: 5 -> Out of Stock', () {
        const p = Product(
          id: 'p4',
          companyId: 'c1',
          name: 'P4',
          stockQty: 4,
          minimumQuantity: 5,
        );
        expect(isProductAvailable(p), isFalse);
        expect(p.isInStock, isFalse);
      });

      test('Available Stock: 0, Minimum Quantity: 1 -> Out of Stock', () {
        const p = Product(
          id: 'p5',
          companyId: 'c1',
          name: 'P5',
          stockQty: 0,
          minimumQuantity: 1,
        );
        expect(isProductAvailable(p), isFalse);
        expect(p.isInStock, isFalse);
      });

      test('Available Stock: 10, Minimum Quantity: 1 -> In Stock', () {
        const p = Product(
          id: 'p6',
          companyId: 'c1',
          name: 'P6',
          stockQty: 10,
          minimumQuantity: 1,
        );
        expect(isProductAvailable(p), isTrue);
        expect(p.isInStock, isTrue);
      });

      test('Fallback for products without minimumQuantity (defaults to 1)', () {
        final pWithoutMin = Product.fromMap('p7', {
          'companyId': 'c1',
          'name': 'P7',
          'stock': 1,
        });
        expect(pWithoutMin.minimumQuantity, 1);
        expect(pWithoutMin.isInStock, isTrue);

        final pZeroStock = Product.fromMap('p8', {
          'companyId': 'c1',
          'name': 'P8',
          'stock': 0,
        });
        expect(pZeroStock.minimumQuantity, 1);
        expect(pZeroStock.isInStock, isFalse);
      });

      test('Unlimited stock products are always In Stock regardless of minimumQuantity', () {
        const pUnlimited = Product(
          id: 'p9',
          companyId: 'c1',
          name: 'P9',
          isUnlimitedStock: true,
          stockQty: 0,
          minimumQuantity: 100,
        );
        expect(isProductAvailable(pUnlimited), isTrue);
        expect(pUnlimited.isInStock, isTrue);
      });

      test('Variant availability respects minimumQuantity', () {
        const vSufficient = ProductVariant(
          title: '500g',
          stockQty: 60,
          isUnlimitedStock: false,
        );
        expect(vSufficient.isAvailableForMinQty(50), isTrue);

        const vInsufficient = ProductVariant(
          title: '1kg',
          stockQty: 20,
          isUnlimitedStock: false,
        );
        expect(vInsufficient.isAvailableForMinQty(50), isFalse);
      });
    });

    group('Cart & Checkout Stock Availability Integration', () {
      test('CartItem and CartCubit reject adding item when stock < minimumQuantity', () {
        const pUnavailable = Product(
          id: 'p-under-min',
          companyId: 'comp-1',
          name: 'Understocked Product',
          stockQty: 20,
          minimumQuantity: 50,
          amount: 100,
        );

        final cartCubit = CartCubit();
        cartCubit.add(pUnavailable, qty: 50);

        // Should not be added to cart
        expect(cartCubit.state.items, isEmpty);
      });

      test('CartItem and CartCubit allow adding item when stock >= minimumQuantity', () {
        const pAvailable = Product(
          id: 'p-in-stock',
          companyId: 'comp-1',
          name: 'Stocked Product',
          stockQty: 50,
          minimumQuantity: 50,
          amount: 100,
        );

        final cartCubit = CartCubit();
        cartCubit.add(pAvailable, qty: 50);

        expect(cartCubit.state.items.length, 1);
        expect(cartCubit.state.items.first.qty, 50);
        expect(cartCubit.state.items.first.isInStock, isTrue);
      });

      test(
        'CartItem.isInStock is false when trackedStock is less than minQty',
        () {
          const p = Product(
            id: 'p1',
            companyId: 'c1',
            name: 'Item',
            stockQty: 10,
            minimumQuantity: 20,
            amount: 50,
          );
          final item = CartItem.fromSelection(
            companyId: 'c1',
            companyName: 'Company 1',
            product: p,
            qty: 20,
          );
          expect(item.isInStock, isFalse);
          expect(item.maxQty, 0);
        },
      );
    });

    group('Product Details Screen UI Integration', () {
      late MockAppRepository repo;

      setUp(() async {
        TestHarness.setupPlatformChannels();
        repo = TestHarness.useMockRepository();
        await repo.createCompany(
          const Company(
            id: 'comp-test',
            name: 'Test Spice Co',
            slug: 'test-spice-co',
            defaultMinimumQuantity: 50,
          ),
        );
      });

      tearDown(() => TestHarness.signOut());

      testWidgets(
        'Displays Out of Stock and specific unavailable message when stock < minimumQuantity',
        (tester) async {
          TestHarness.signIn(TestHarness.shopper);

          // Product with stock 20, minimumQuantity 50
          await repo.saveProduct(
            const Product(
              id: 'spice-20-50',
              companyId: 'comp-test',
              name: 'Special Saffron',
              stockQty: 20,
              minimumQuantity: 50,
              amount: 150,
              discountAmt: 140,
              isPublished: true,
            ),
          );

          await pumpTestApp(
            tester,
            const ProductDetailsScreen(productId: 'spice-20-50'),
            user: TestHarness.shopper,
            cartCubit: CartCubit(),
            wishlistCubit: WishlistCubit(),
          );
          await tester.pumpAndSettle();

          // 1. Verify "Out of Stock" status is displayed
          expect(find.text('Out of Stock'), findsWidgets);

          // 2. Verify clear unavailable message with min quantity and available stock
          expect(
            find.byKey(const Key('stock-min-qty-unavailable-message')),
            findsOneWidget,
          );
          expect(
            find.text(
              'Currently unavailable. Minimum purchase quantity is 50, but only 20 items are available.',
            ),
            findsOneWidget,
          );

          // 3. Verify Quantity selector interaction is disabled (cannot open dialog)
          await tester.tap(
            find.byKey(const Key('quantity-selector-text')).first,
          );
          await tester.pumpAndSettle();
          expect(find.byType(QuantityInputDialog), findsNothing);

          // 4. Verify Add to Cart button is disabled
          final addToCartFinder = find.widgetWithText(
            OutlinedButton,
            'Out of Stock',
          );
          expect(addToCartFinder, findsOneWidget);
          final addToCartButton = tester.widget<OutlinedButton>(
            addToCartFinder,
          );
          expect(addToCartButton.onPressed, isNull);
        },
      );

      testWidgets(
        'Displays In Stock, initializes to minimumQuantity and allows interactions when stock >= minimumQuantity',
        (tester) async {
          TestHarness.signIn(TestHarness.shopper);

          // Product with stock 50, minimumQuantity 10
          await repo.saveProduct(
            const Product(
              id: 'spice-50-10',
              companyId: 'comp-test',
              name: 'Organic Turmeric',
              stockQty: 50,
              minimumQuantity: 10,
              amount: 80,
              discountAmt: 70,
              isPublished: true,
            ),
          );

          await pumpTestApp(
            tester,
            const ProductDetailsScreen(productId: 'spice-50-10'),
            user: TestHarness.shopper,
            cartCubit: CartCubit(),
            wishlistCubit: WishlistCubit(),
          );
          await tester.pumpAndSettle();

          // 1. Verify "In Stock" is displayed
          expect(find.text('In Stock'), findsAtLeastNWidgets(1));

          // 2. Initial selected quantity is initialized to minimumQuantity (10)
          expect(
            find.byKey(const Key('product-details-qty-value')),
            findsAtLeastNWidgets(1),
          );
          expect(find.text('10'), findsAtLeastNWidgets(1));

          // 3. Decrementing at minimumQuantity does not reduce below minimumQuantity
          await tester.tap(
            find.byKey(const Key('quantity-decrement-btn')).first,
          );
          await tester.pumpAndSettle();
          expect(find.text('10'), findsAtLeastNWidgets(1));
          expect(
            find.text('Minimum purchase quantity for this product is 10.'),
            findsOneWidget,
          );

          // 4. Incrementing increases quantity
          await tester.tap(
            find.byKey(const Key('quantity-increment-btn')).first,
          );
          await tester.pumpAndSettle();
          expect(find.text('11'), findsAtLeastNWidgets(1));

          // 5. Add to Cart button is enabled
          final addToCartFinder = find.widgetWithText(
            OutlinedButton,
            'Add to Cart',
          );
          expect(addToCartFinder, findsOneWidget);
          final addToCartButton = tester.widget<OutlinedButton>(
            addToCartFinder,
          );
          expect(addToCartButton.onPressed, isNotNull);
        },
      );
    });
  });
}
