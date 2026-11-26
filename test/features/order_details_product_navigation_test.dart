import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/routes/app_router.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/company.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/features/checkout/cart/cart_cubit.dart';
import 'package:myshop/features/checkout/cart/wishlist_cubit.dart';
import 'package:myshop/features/checkout/tracking/order_tracking_screen.dart';
import 'package:myshop/features/product/details/product_details_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_harness.dart';

void main() {
  late MockAppRepository repo;

  setUp(() {
    TestHarness.setupPlatformChannels();
    SharedPreferences.setMockInitialValues({});
    repo = TestHarness.useMockRepository();
  });

  tearDown(() {
    TestHarness.signOut();
  });

  const testCompany = Company(
    id: 'comp_masala',
    name: 'Masala Mart',
    slug: 'masala-mart',
    currency: '₹',
  );

  group('Order Details – Clickable Products & Buy Again Flow', () {
    testWidgets(
      'Tapping product card, image, or name opens ProductDetailsScreen with live data',
      (tester) async {
        TestHarness.signIn(TestHarness.shopper);
        await repo.createCompany(testCompany);

        // Current live product in Firestore
        const liveProduct = Product(
          id: 'mas_turmeric_1',
          companyId: 'comp_masala',
          name: 'Organic Turmeric Powder',
          amount: 120, // Order was at ₹100, live price is ₹120
          discountAmt: 110,
          stockQty: 50,
          minimumQuantity: 5,
          isPublished: true,
        );
        await repo.saveProduct(liveProduct);

        // Order created in the past with snapshot data
        final order = await repo.placeOrder(
          Order(
            id: '',
            userId: 'user_1',
            companyId: 'comp_masala',
            companyName: 'Masala Mart',
            items: [
              const OrderItem(
                productId: 'mas_turmeric_1',
                qty: 2,
                unitPrice: 100, // old price at purchase time
                name: 'Organic Turmeric Powder',
              ),
            ],
            subtotal: 200,
            totalAmount: 200,
            address: '123 Market St',
            orderStatus: OrderStatus.completed,
          ),
        );

        await pumpTestApp(
          size: const Size(800, 1600),
          tester,
          OrderTrackingScreen(orderId: order.id),
          extraRoutes: [
            GoRoute(
              path: AppRoutes.product,
              builder: (_, state) => ProductDetailsScreen(
                productId: state.pathParameters['id'] ?? '',
              ),
            ),
          ],
          user: TestHarness.shopper,
          cartCubit: CartCubit(),
          wishlistCubit: WishlistCubit(),
        );
        await tester.pumpAndSettle();

        // Verify order items card displays the product and 'Buy Again'
        expect(find.text('Ordered Items (1)'), findsOneWidget);
        expect(find.text('Organic Turmeric Powder'), findsWidgets);
        expect(find.text('Buy Again'), findsOneWidget);

        // Tap on the product card/item
        await tester.tap(find.byKey(const Key('order-item-mas_turmeric_1')));
        await tester.pumpAndSettle();

        // Verify Product Details screen opens with the latest data:
        // 1. Shows latest price (₹110), not old order price (₹100)
        expect(find.text('₹110'), findsWidgets);
        // 2. Shows In Stock
        expect(find.text('In Stock'), findsOneWidget);
        // 3. Initial selected quantity is initialized to minimumQuantity (5)
        expect(
          find.byKey(const Key('product-details-qty-value')),
          findsOneWidget,
        );
        expect(find.text('5'), findsWidgets);
        // 4. Add to Cart button is enabled
        final addToCartFinder = find.widgetWithText(
          OutlinedButton,
          'Add to Cart',
        );
        expect(addToCartFinder, findsOneWidget);
        expect(
          tester.widget<OutlinedButton>(addToCartFinder).onPressed,
          isNotNull,
        );

        // 5. Navigate back to Order Details using BackButton
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // Verify Order Details screen state remains intact
        expect(find.text('Ordered Items (1)'), findsOneWidget);
        expect(find.text('Organic Turmeric Powder'), findsWidgets);
      },
    );

    testWidgets(
      'Tapping image or product name directly navigates to Product Details',
      (tester) async {
        TestHarness.signIn(TestHarness.shopper);
        await repo.createCompany(testCompany);

        const product = Product(
          id: 'prod_chilli',
          companyId: 'comp_masala',
          name: 'Red Chilli Powder',
          amount: 80,
          stockQty: 30,
          minimumQuantity: 2,
          isPublished: true,
        );
        await repo.saveProduct(product);

        final order = await repo.placeOrder(
          Order(
            id: '',
            userId: 'user_1',
            companyId: 'comp_masala',
            companyName: 'Masala Mart',
            items: [
              const OrderItem(
                productId: 'prod_chilli',
                qty: 1,
                unitPrice: 80,
                name: 'Red Chilli Powder',
              ),
            ],
            subtotal: 80,
            totalAmount: 80,
            address: '123 Market St',
            orderStatus: OrderStatus.completed,
          ),
        );

        await pumpTestApp(
          size: const Size(800, 1600),
          tester,
          OrderTrackingScreen(orderId: order.id),
          extraRoutes: [
            GoRoute(
              path: AppRoutes.product,
              builder: (_, state) => ProductDetailsScreen(
                productId: state.pathParameters['id'] ?? '',
              ),
            ),
          ],
          user: TestHarness.shopper,
        );
        await tester.pumpAndSettle();

        // Tap on product name
        await tester.tap(find.byKey(const Key('order-item-name-prod_chilli')));
        await tester.pumpAndSettle();

        // Product details should be displayed
        expect(find.text('Red Chilli Powder'), findsWidgets);
        expect(
          find.byKey(const Key('product-details-qty-value')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Multi-product order navigates to the correct product for each row',
      (tester) async {
        TestHarness.signIn(TestHarness.shopper);
        await repo.createCompany(testCompany);

        const p1 = Product(
          id: 'prod_cardamom',
          companyId: 'comp_masala',
          name: 'Green Cardamom',
          amount: 300,
          stockQty: 40,
          minimumQuantity: 1,
          isPublished: true,
        );
        const p2 = Product(
          id: 'prod_cloves',
          companyId: 'comp_masala',
          name: 'Whole Cloves',
          amount: 150,
          stockQty: 25,
          minimumQuantity: 1,
          isPublished: true,
        );
        await repo.saveProduct(p1);
        await repo.saveProduct(p2);

        final order = await repo.placeOrder(
          Order(
            id: '',
            userId: 'user_1',
            companyId: 'comp_masala',
            companyName: 'Masala Mart',
            items: [
              const OrderItem(
                productId: 'prod_cardamom',
                qty: 1,
                unitPrice: 300,
                name: 'Green Cardamom',
              ),
              const OrderItem(
                productId: 'prod_cloves',
                qty: 2,
                unitPrice: 150,
                name: 'Whole Cloves',
              ),
            ],
            subtotal: 600,
            totalAmount: 600,
            address: '123 Market St',
            orderStatus: OrderStatus.completed,
          ),
        );

        await pumpTestApp(
          size: const Size(800, 1600),
          tester,
          OrderTrackingScreen(orderId: order.id),
          extraRoutes: [
            GoRoute(
              path: AppRoutes.product,
              builder: (_, state) => ProductDetailsScreen(
                productId: state.pathParameters['id'] ?? '',
              ),
            ),
          ],
          user: TestHarness.shopper,
        );
        await tester.pumpAndSettle();

        // Tap cloves "Buy Again"
        await tester.tap(
          find.byKey(const Key('order-item-buy-again-prod_cloves')),
        );
        await tester.pumpAndSettle();

        // Should open Whole Cloves, not Green Cardamom
        expect(find.text('Whole Cloves'), findsWidgets);
        // Checked Whole Cloves

        // Return
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // Tap cardamom
        await tester.tap(find.byKey(const Key('order-item-prod_cardamom')));
        await tester.pumpAndSettle();

        // Should open Green Cardamom
        expect(find.text('Green Cardamom'), findsWidgets);
      },
    );

    testWidgets(
      'Product is out of stock (stock < minimumQuantity) -> displays Out of Stock & disables Add to Cart',
      (tester) async {
        TestHarness.signIn(TestHarness.shopper);
        await repo.createCompany(testCompany);

        // Product stock is 20, but minimumQuantity is 50 -> Out of stock!
        const understockedProduct = Product(
          id: 'prod_saffron',
          companyId: 'comp_masala',
          name: 'Kashmiri Saffron',
          amount: 500,
          stockQty: 70,
          minimumQuantity: 50,
          isPublished: true,
        );
        await repo.saveProduct(understockedProduct);

        final order = await repo.placeOrder(
          Order(
            id: '',
            userId: 'user_1',
            companyId: 'comp_masala',
            companyName: 'Masala Mart',
            items: [
              const OrderItem(
                productId: 'prod_saffron',
                qty: 50,
                unitPrice: 500,
                name: 'Kashmiri Saffron',
              ),
            ],
            subtotal: 25000,
            totalAmount: 25000,
            address: '123 Market St',
            orderStatus: OrderStatus.completed,
          ),
        );

        await pumpTestApp(
          size: const Size(800, 1600),
          tester,
          OrderTrackingScreen(orderId: order.id),
          extraRoutes: [
            GoRoute(
              path: AppRoutes.product,
              builder: (_, state) => ProductDetailsScreen(
                productId: state.pathParameters['id'] ?? '',
              ),
            ),
          ],
          user: TestHarness.shopper,
        );
        await tester.pumpAndSettle();

        // Open product details
        await tester.tap(find.byKey(const Key('order-item-prod_saffron')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('stock-min-qty-unavailable-message')),
        );
        await tester.pumpAndSettle();

        // Verify "Out of Stock" status and clear message
        expect(find.text('Out of Stock'), findsWidgets);
        expect(
          find.text(
            'Currently unavailable. Minimum purchase quantity is 50, but only 20 items are available.',
          ),
          findsOneWidget,
        );

        // Add to Cart button is disabled
        final addToCartFinder = find.widgetWithText(
          OutlinedButton,
          'Out of Stock',
        );
        expect(addToCartFinder, findsOneWidget);
        expect(
          tester.widget<OutlinedButton>(addToCartFinder).onPressed,
          isNull,
        );
      },
    );

    testWidgets('Product was deleted -> displays clear unavailable message', (
      tester,
    ) async {
      TestHarness.signIn(TestHarness.shopper);
      await repo.createCompany(testCompany);

      // Product is NOT in repo (was deleted)
      final order = await repo.placeOrder(
        Order(
          id: '',
          userId: 'user_1',
          companyId: 'comp_masala',
          companyName: 'Masala Mart',
          items: [
            const OrderItem(
              productId: 'deleted_spice_999',
              qty: 1,
              unitPrice: 100,
              name: 'Discontinued Spice Mix',
            ),
          ],
          subtotal: 100,
          totalAmount: 100,
          address: '123 Market St',
          orderStatus: OrderStatus.completed,
        ),
      );

      await pumpTestApp(
        size: const Size(800, 1600),
        tester,
        OrderTrackingScreen(orderId: order.id),
        extraRoutes: [
          GoRoute(
            path: AppRoutes.product,
            builder: (_, state) => ProductDetailsScreen(
              productId: state.pathParameters['id'] ?? '',
            ),
          ),
        ],
        user: TestHarness.shopper,
      );
      await tester.pumpAndSettle();

      // Tap the discontinued item
      await tester.tap(find.byKey(const Key('order-item-deleted_spice_999')));
      await tester.pumpAndSettle();

      // Verify clear unavailable message
      expect(find.text('Product not found'), findsOneWidget);
      expect(find.text('This product is no longer available.'), findsOneWidget);

      // Tapping Go Back returns to Order Details safely
      await tester.tap(find.text('Go Back'));
      await tester.pumpAndSettle();

      expect(find.text('Ordered Items (1)'), findsOneWidget);
      expect(find.text('Discontinued Spice Mix'), findsWidgets);
    });

    testWidgets(
      'Order item with empty productId shows snackbar and avoids navigating',
      (tester) async {
        TestHarness.signIn(TestHarness.shopper);
        await repo.createCompany(testCompany);

        final order = await repo.placeOrder(
          Order(
            id: '',
            userId: 'user_1',
            companyId: 'comp_masala',
            companyName: 'Masala Mart',
            items: [
              const OrderItem(
                productId: '',
                qty: 1,
                unitPrice: 50,
                name: 'Corrupted Item',
              ),
            ],
            subtotal: 50,
            totalAmount: 50,
            address: '123 Market St',
            orderStatus: OrderStatus.completed,
          ),
        );

        await pumpTestApp(
          size: const Size(800, 1600),
          tester,
          OrderTrackingScreen(orderId: order.id),
          user: TestHarness.shopper,
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('order-item-')));
        await tester.pumpAndSettle();

        expect(
          find.text('This product is no longer available.'),
          findsOneWidget,
        );
      },
    );
  });
}
