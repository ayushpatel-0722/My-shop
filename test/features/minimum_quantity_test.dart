import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/domain/quantity_validator.dart';
import 'package:myshop/core/models/cart_item.dart';
import 'package:myshop/core/models/company.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/widgets/quantity_input_dialog.dart';
import 'package:myshop/features/admin/products/admin_add_product_screen.dart';
import 'package:myshop/features/admin/shop/admin_shop_settings_screen.dart';
import 'package:myshop/features/checkout/cart/cart_cubit.dart';
import 'package:myshop/features/checkout/cart/wishlist_cubit.dart';
import 'package:myshop/features/product/details/product_details_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_harness.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  group('Product & Company minimumQuantity modeling', () {
    test('Product defaults minimumQuantity to 1', () {
      const p = Product(id: 'p1', companyId: 'c1', name: 'Test Product');
      expect(p.minimumQuantity, 1);
    });

    test('Product.fromMap parses valid minimumQuantity and falls back to 1 if <= 0 or missing', () {
      final p1 = Product.fromMap('p1', {
        'companyId': 'c1',
        'name': 'Item 1',
        'minimumQuantity': 5,
      });
      expect(p1.minimumQuantity, 5);

      final p2 = Product.fromMap('p2', {
        'companyId': 'c1',
        'name': 'Item 2',
        'minimumQuantity': 0,
      });
      expect(p2.minimumQuantity, 1);

      final p3 = Product.fromMap('p3', {
        'companyId': 'c1',
        'name': 'Item 3',
        // missing minimumQuantity
      });
      expect(p3.minimumQuantity, 1);

      final p4 = Product.fromMap('p4', {
        'companyId': 'c1',
        'name': 'Item 4',
        'minimumQuantity': -3,
      });
      expect(p4.minimumQuantity, 1);
    });

    test(
      'Product.toMap serializes minimumQuantity and copyWith updates it',
      () {
        const p = Product(
          id: 'p1',
          companyId: 'c1',
          name: 'Item',
          minimumQuantity: 4,
        );
        final map = p.toMap();
        expect(map['minimumQuantity'], 4);

        final updated = p.copyWith(minimumQuantity: 10);
        expect(updated.minimumQuantity, 10);
        expect(updated.toMap()['minimumQuantity'], 10);
      },
    );

    test('Company defaults defaultMinimumQuantity to 1', () {
      const c = Company(id: 'c1', name: 'Test Shop', slug: 'test-shop');
      expect(c.defaultMinimumQuantity, 1);
    });

    test(
      'Company.fromMap parses defaultMinimumQuantity and falls back to 1',
      () {
        final c1 = Company.fromMap('c1', {
          'name': 'Shop 1',
          'defaultMinimumQuantity': 6,
        });
        expect(c1.defaultMinimumQuantity, 6);

        final c2 = Company.fromMap('c2', {
          'name': 'Shop 2',
          // missing
        });
        expect(c2.defaultMinimumQuantity, 1);

        final c3 = Company.fromMap('c3', {
          'name': 'Shop 3',
          'defaultMinimumQuantity': 0,
        });
        expect(c3.defaultMinimumQuantity, 1);
      },
    );

    test('Company toMap, toEditableMap, withEditableFieldsFrom handle defaultMinimumQuantity', () {
      const c = Company(
        id: 'c1',
        name: 'Shop',
        slug: 'shop',
        defaultMinimumQuantity: 3,
      );
      expect(c.toMap()['defaultMinimumQuantity'], 3);
      expect(c.toEditableMap()['defaultMinimumQuantity'], 3);

      const edited = Company(
        id: 'c1',
        name: 'Shop',
        slug: 'shop',
        defaultMinimumQuantity: 8,
      );
      final merged = c.withEditableFieldsFrom(edited);
      expect(merged.defaultMinimumQuantity, 8);
    });
  });

  group('QuantityValidator tests', () {
    test('minQuantity resolves effective minimum >= 1', () {
      const p1 = Product(
        id: '1',
        companyId: 'c1',
        name: 'P1',
        minimumQuantity: 4,
      );
      const p2 = Product(
        id: '2',
        companyId: 'c1',
        name: 'P2',
        minimumQuantity: 0,
      );
      expect(QuantityValidator.minQuantity(p1), 4);
      expect(QuantityValidator.minQuantity(p2), 1);
    });

    test('hasSufficientStockForMinimum correctly checks stock', () {
      const pUnlimited = Product(
        id: '1',
        companyId: 'c1',
        name: 'P1',
        isUnlimitedStock: true,
        stockQty: 0,
        minimumQuantity: 10,
      );
      expect(
        QuantityValidator.hasSufficientStockForMinimum(pUnlimited),
        isTrue,
      );

      const pSufficient = Product(
        id: '2',
        companyId: 'c1',
        name: 'P2',
        isUnlimitedStock: false,
        stockQty: 10,
        minimumQuantity: 5,
      );
      expect(
        QuantityValidator.hasSufficientStockForMinimum(pSufficient),
        isTrue,
      );

      const pInsufficient = Product(
        id: '3',
        companyId: 'c1',
        name: 'P3',
        isUnlimitedStock: false,
        stockQty: 3,
        minimumQuantity: 5,
      );
      expect(
        QuantityValidator.hasSufficientStockForMinimum(pInsufficient),
        isFalse,
      );
    });

    test('validateQuantity and parseAndValidate handle boundary cases', () {
      // Valid cases
      expect(
        QuantityValidator.validateQuantity(5, minQuantity: 5, maxStock: 10),
        isNull,
      );
      expect(
        QuantityValidator.validateQuantity(7, minQuantity: 5, maxStock: 10),
        isNull,
      );

      // Null or <= 0
      expect(
        QuantityValidator.validateQuantity(null, minQuantity: 5),
        contains('valid positive'),
      );
      expect(
        QuantityValidator.validateQuantity(0, minQuantity: 5),
        contains('valid positive'),
      );
      expect(
        QuantityValidator.validateQuantity(-2, minQuantity: 5),
        contains('valid positive'),
      );

      // Below minimum
      expect(
        QuantityValidator.validateQuantity(3, minQuantity: 5),
        contains('Minimum purchase quantity for this product is 5.'),
      );

      // Above stock
      expect(
        QuantityValidator.validateQuantity(15, minQuantity: 5, maxStock: 10),
        contains('exceeds available stock (10)'),
      );

      // Parsing strings
      expect(
        QuantityValidator.parseAndValidate('   ', minQuantity: 2).error,
        isNotNull,
      );
      expect(
        QuantityValidator.parseAndValidate('abc', minQuantity: 2).error,
        isNotNull,
      );
      expect(
        QuantityValidator.parseAndValidate('0', minQuantity: 2).error,
        isNotNull,
      );
      expect(
        QuantityValidator.parseAndValidate('1', minQuantity: 5).error,
        contains('Minimum purchase quantity'),
      );
      final valid = QuantityValidator.parseAndValidate(
        '12',
        minQuantity: 5,
        maxStock: 20,
      );
      expect(valid.error, isNull);
      expect(valid.quantity, 12);
    });
  });

  group('QuantityInputDialog Widget tests', () {
    testWidgets('shows dialog, validates input, applies or cancels', (
      tester,
    ) async {
      int? returnedQty;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                key: const Key('open-dialog-btn'),
                onPressed: () async {
                  returnedQty = await QuantityInputDialog.show(
                    context: context,
                    initialQuantity: 5,
                    minQuantity: 5,
                    maxStock: 20,
                    productName: 'Premium Basmati Rice',
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      // 1. Open Dialog
      await tester.tap(find.byKey(const Key('open-dialog-btn')));
      await tester.pumpAndSettle();

      expect(find.text('Enter Quantity'), findsOneWidget);
      expect(find.text('Premium Basmati Rice'), findsOneWidget);
      expect(
        find.text('Minimum order: 5 units • Available: 20'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('quantity-input-field')), findsOneWidget);

      // 2. Try entering invalid quantity: 2 (< min 5)
      await tester.enterText(
        find.byKey(const Key('quantity-input-field')),
        '2',
      );
      await tester.tap(find.byKey(const Key('quantity-dialog-apply-button')));
      await tester.pumpAndSettle();

      expect(
        find.text('Minimum purchase quantity for this product is 5.'),
        findsOneWidget,
      );
      expect(returnedQty, isNull);

      // 3. Try entering quantity exceeding stock: 25 (> max 20)
      await tester.enterText(
        find.byKey(const Key('quantity-input-field')),
        '25',
      );
      await tester.tap(find.byKey(const Key('quantity-dialog-apply-button')));
      await tester.pumpAndSettle();

      expect(
        find.text('Entered quantity exceeds available stock (20).'),
        findsOneWidget,
      );
      expect(returnedQty, isNull);

      // 4. Try entering valid quantity: 10
      await tester.enterText(
        find.byKey(const Key('quantity-input-field')),
        '10',
      );
      await tester.tap(find.byKey(const Key('quantity-dialog-apply-button')));
      await tester.pumpAndSettle();

      // Dialog should be dismissed and return 10
      expect(find.byKey(const Key('quantity-input-field')), findsNothing);
      expect(returnedQty, 10);
    });

    testWidgets('Cancel button dismisses without changes', (tester) async {
      int? returnedQty = 999;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                key: const Key('open-dialog-btn'),
                onPressed: () async {
                  returnedQty = await QuantityInputDialog.show(
                    context: context,
                    initialQuantity: 3,
                    minQuantity: 2,
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open-dialog-btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('quantity-dialog-cancel-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('quantity-input-field')), findsNothing);
      expect(returnedQty, isNull);
    });
  });

  group('CartItem & CartCubit quantity management', () {
    test('CartItem clamps initial quantity to minQty', () {
      const product = Product(
        id: 'p1',
        companyId: 'c1',
        name: 'Item',
        minimumQuantity: 5,
        isUnlimitedStock: true,
      );
      final item = CartItem.fromSelection(
        companyId: 'c1',
        companyName: 'Shop',
        product: product,
        qty: 1, // Attempt to add 1 when min is 5
      );
      expect(item.qty, 5);
      expect(item.minQty, 5);
    });

    test('CartCubit decrementByCartKey does not decrement below minQty', () {
      final cubit = CartCubit();
      const product = Product(
        id: 'p1',
        companyId: 'c1',
        name: 'Item',
        minimumQuantity: 4,
        isUnlimitedStock: true,
      );

      cubit.add(product, qty: 5);
      expect(cubit.state.items.first.qty, 5);

      cubit.decrementByCartKey(cubit.state.items.first.cartKey);
      expect(cubit.state.items.first.qty, 4);

      // Attempting to decrement at 4 (minQty) should keep quantity at 4
      cubit.decrementByCartKey(cubit.state.items.first.cartKey);
      expect(cubit.state.items.first.qty, 4);
    });

    test('CartCubit updateQuantityByCartKey clamps to valid boundaries', () {
      final cubit = CartCubit();
      const product = Product(
        id: 'p1',
        companyId: 'c1',
        name: 'Item',
        minimumQuantity: 3,
        stockQty: 20,
      );

      cubit.add(product, qty: 3);
      final cartKey = cubit.state.items.first.cartKey;

      // Update to 7
      cubit.updateQuantityByCartKey(cartKey, 7);
      expect(cubit.state.items.first.qty, 7);

      // Attempt update to 1 (< minQty 3) clamps to 3
      cubit.updateQuantityByCartKey(cartKey, 1);
      expect(cubit.state.items.first.qty, 3);
    });
  });

  group('Admin & Shopper UI minimumQuantity fields', () {
    late MockAppRepository repo;

    setUp(() async {
      TestHarness.setupPlatformChannels();
      repo = TestHarness.useMockRepository();
      await repo.createCompany(
        const Company(
          id: 'c_test',
          name: 'Green Grocers',
          slug: 'green-grocers',
          defaultMinimumQuantity: 3,
        ),
      );
    });

    tearDown(() => TestHarness.signOut());

    testWidgets('AdminShopSettingsScreen displays shop-default-min-qty-field', (
      tester,
    ) async {
      final adminUser = TestHarness.admin.copyWith(companyId: 'c_test');
      TestHarness.signIn(adminUser);
      await pumpTestApp(
        tester,
        const AdminShopSettingsScreen(),
        user: adminUser,
      );
      await tester.pumpAndSettle();

      final minQtyField = find.byKey(const Key('shop-default-min-qty-field'));
      await tester.ensureVisible(minQtyField);
      await tester.pumpAndSettle();
      expect(minQtyField, findsOneWidget);
    });

    testWidgets('AdminAddProductScreen displays admin-product-min-qty-field', (
      tester,
    ) async {
      final adminUser = TestHarness.admin.copyWith(companyId: 'c_test');
      TestHarness.signIn(adminUser);
      await pumpTestApp(tester, const AdminAddProductScreen(), user: adminUser);
      await tester.pumpAndSettle();

      final productMinQtyField = find.byKey(
        const Key('admin-product-min-qty-field'),
      );
      await tester.ensureVisible(productMinQtyField);
      await tester.pumpAndSettle();
      expect(productMinQtyField, findsOneWidget);
    });

    testWidgets('ProductDetailsScreen displays Sold by and quantity selector', (
      tester,
    ) async {
      TestHarness.signIn(TestHarness.shopper);
      await repo.saveProduct(
        const Product(
          id: 'p_apple',
          companyId: 'c_test',
          name: 'Fresh Red Apples',
          amount: 150,
          discountAmt: 120,
          minimumQuantity: 5,
          stockQty: 50,
          images: ['https://example.com/apple.jpg'],
        ),
      );

      await pumpTestApp(
        tester,
        const ProductDetailsScreen(productId: 'p_apple'),
        user: TestHarness.shopper,
        cartCubit: CartCubit(),
        wishlistCubit: WishlistCubit(),
      );
      await tester.pumpAndSettle();

      // Verify "Sold by: Green Grocers" is displayed
      expect(find.text('Sold by: Green Grocers'), findsAtLeastNWidgets(1));

      // Verify quantity starts at minimumQuantity (5)
      expect(
        find.byKey(const Key('product-details-qty-value')),
        findsAtLeastNWidgets(1),
      );
      expect(find.text('5'), findsAtLeastNWidgets(1));

      // Tap decrement button -> should show snackbar because it's at minimum (5)
      await tester.tap(find.byKey(const Key('quantity-decrement-btn')).first);
      await tester.pumpAndSettle();
      expect(
        find.text('Minimum purchase quantity for this product is 5.'),
        findsOneWidget,
      );

      // Tap increment button -> quantity becomes 6
      await tester.tap(find.byKey(const Key('quantity-increment-btn')).first);
      await tester.pumpAndSettle();
      expect(find.text('6'), findsAtLeastNWidgets(1));

      // Tap displayed number to open dialog
      await tester.tap(find.byKey(const Key('quantity-selector-text')).first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quantity-input-field')), findsOneWidget);

      // Enter 12 and apply
      await tester.enterText(
        find.byKey(const Key('quantity-input-field')),
        '12',
      );
      await tester.tap(find.byKey(const Key('quantity-dialog-apply-button')));
      await tester.pumpAndSettle();
      expect(find.text('12'), findsAtLeastNWidgets(1));
    });
  });
}
