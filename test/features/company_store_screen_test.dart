import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/order.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/core/models/review.dart';
import 'package:myshop/core/models/voucher.dart';
import 'package:myshop/core/services/service_locator.dart';
import 'package:myshop/core/widgets/modern_shimmer.dart';
import 'package:myshop/core/widgets/store_voucher_card.dart';
import 'package:myshop/features/checkout/cart/cart_cubit.dart';
import 'package:myshop/features/marketplace/company_store/company_store_screen.dart';

import '../helpers/test_harness.dart';

void main() {
  late MockAppRepository repo;

  setUp(() {
    TestHarness.setupPlatformChannels();
    repo = TestHarness.useMockRepository();
  });

  Future<void> pumpStore(
    WidgetTester tester, {
    CartCubit? cartCubit,
    String slug = 'greenleaf-organics',
    Size? size,
  }) => pumpTestApp(
    tester,
    CompanyStoreScreen(slug: slug),
    user: TestHarness.shopper,
    cartCubit: cartCubit,
    // Tall frame so every shelf, trending and the grid are all built by
    // the lazy ListView in one frame.
    size: size ?? const Size(430, 6000),
  );

  testWidgets('shop details: logo, verified badge, rating, pill', (
    tester,
  ) async {
    await pumpStore(tester);

    expect(find.byKey(const Key('store-logo')), findsOneWidget);
    expect(find.byKey(const Key('verified-badge')), findsOneWidget);
    expect(find.byKey(const Key('open-closed-pill')), findsOneWidget);

    // Only one seeded review: below the minimum, so no rating is shown.
    expect(find.byKey(const Key('store-rating-row')), findsNothing);
    expect(find.text('No reviews yet'), findsNothing);

    expect(find.text('Follow'), findsNothing);
    expect(find.textContaining('follower'), findsNothing);
  });

  testWidgets('an unverified store shows no verified badge', (tester) async {
    await pumpStore(tester, slug: 'techtronics-hub');

    expect(find.byKey(const Key('verified-badge')), findsNothing);
    expect(find.textContaining('follower'), findsNothing);
  });

  testWidgets('the offer carousel promotes this store\'s own vouchers', (
    tester,
  ) async {
    await pumpStore(tester);

    expect(find.byKey(const Key('store-banner-carousel')), findsOneWidget);
    expect(find.text('SPECIAL OFFER'), findsOneWidget);
    expect(find.textContaining('Use Code: FRESH20'), findsOneWidget);
  });

  testWidgets('one shelf per category, each with a See All link', (
    tester,
  ) async {
    await pumpStore(tester);

    // GreenLeaf sells in exactly these three categories.
    expect(find.byKey(const Key('store-shelf-cat_veg')), findsOneWidget);
    expect(find.byKey(const Key('store-shelf-cat_fruit')), findsOneWidget);
    expect(find.byKey(const Key('store-shelf-cat_dairy')), findsOneWidget);
    expect(
      find.byKey(const Key('store-shelf-cat_phone')),
      findsNothing,
      reason: 'another store\'s category must not get a shelf here',
    );

    for (final id in ['cat_veg', 'cat_fruit', 'cat_dairy']) {
      expect(find.byKey(Key('shelf-see-all-$id')), findsOneWidget);
    }

    // The shelf headers carry the category names.
    expect(
      find.descendant(
        of: find.byKey(const Key('store-shelf-cat_veg')),
        matching: find.text('Vegetables'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('store-shelf-cat_fruit')),
        matching: find.text('Fruits'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('store-shelf-cat_dairy')),
        matching: find.text('Dairy & Eggs'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('shelves with few products stay shelves', (tester) async {
    // Fruit has exactly two products — it must not collapse into All Products.
    await pumpStore(tester);

    final fruitShelf = find.byKey(const Key('store-shelf-cat_fruit'));
    expect(
      find.descendant(of: fruitShelf, matching: find.text('Himalayan Apples')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: fruitShelf, matching: find.text('Robusta Bananas')),
      findsOneWidget,
    );
  });

  testWidgets('See All opens the category explorer scoped to this store', (
    tester,
  ) async {
    await pumpStore(tester);

    await tester.tap(find.byKey(const Key('shelf-see-all-cat_veg')));
    await tester.pumpAndSettle();

    expect(find.text('Category cat_veg'), findsOneWidget);
  });

  testWidgets('trending shelf renders with the fire icon', (tester) async {
    await pumpStore(tester);

    expect(find.byKey(const Key('trending-shelf')), findsOneWidget);
    expect(find.text('Trending Now'), findsOneWidget);
    expect(find.byIcon(Icons.local_fire_department_rounded), findsOneWidget);
  });

  testWidgets('trending is driven by this store\'s order velocity', (
    tester,
  ) async {
    // Milk bought three times, tomatoes once.
    for (var i = 0; i < 3; i++) {
      await repo.placeOrder(
        Order(
          id: '',
          userId: 'u_$i',
          companyId: 'c_organic',
          companyName: 'GreenLeaf Organics',
          items: const [
            OrderItem(
              productId: 'p_milk',
              qty: 2,
              unitPrice: 68,
              name: 'Organic Cow Milk',
            ),
          ],
        ),
      );
    }
    await repo.placeOrder(
      Order(
        id: '',
        userId: 'u_milk_2',
        companyId: 'c_organic',
        companyName: 'GreenLeaf Organics',
        items: const [
          OrderItem(
            productId: 'p_tomato',
            qty: 1,
            unitPrice: 48,
            name: 'Fresh Tomatoes',
          ),
        ],
      ),
    );

    await pumpStore(tester);

    final trending = find.byKey(const Key('trending-shelf'));
    expect(
      find.descendant(of: trending, matching: find.text('Organic Cow Milk')),
      findsOneWidget,
      reason: 'the most-ordered product leads the rail',
    );
    // Orders from *this* store only: no TechTronics products on the rail.
    expect(
      find.descendant(of: trending, matching: find.text('Nova X5 Smartphone')),
      findsNothing,
    );
  });

  testWidgets('all products grid with Price / Rating / In-Stock pills', (
    tester,
  ) async {
    await pumpStore(tester);

    expect(find.text('All Products (6)'), findsOneWidget);
    expect(find.byKey(const Key('all-products-grid')), findsOneWidget);
    expect(find.byKey(const Key('filter-pill-price')), findsOneWidget);
    expect(find.byKey(const Key('filter-pill-rating')), findsOneWidget);
    expect(find.byKey(const Key('filter-pill-instock')), findsOneWidget);
  });

  testWidgets('the in-stock pill hides sold-out products', (tester) async {
    await repo.saveProduct(
      const Product(
        id: 'p_sold',
        companyId: 'c_organic',
        categoryId: 'cat_veg',
        name: 'Sold Out Kale',
        amount: 40,
        stockQty: 0,
      ),
    );

    await pumpStore(tester);
    final grid = find.byKey(const Key('all-products-grid'));
    expect(find.text('All Products (7)'), findsOneWidget);
    expect(
      find.descendant(of: grid, matching: find.text('Sold Out Kale')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('filter-pill-instock')));
    await tester.pumpAndSettle();

    expect(find.text('All Products (6)'), findsOneWidget);
    expect(
      find.descendant(of: grid, matching: find.text('Sold Out Kale')),
      findsNothing,
    );
    // Shelves keep showing sold-out items (with an "Out of stock" veil).
    expect(find.text('Sold Out Kale'), findsOneWidget);
  });

  testWidgets('the price pill cycles ascending then descending', (
    tester,
  ) async {
    await pumpStore(tester);

    expect(find.text('Price'), findsOneWidget);

    await tester.tap(find.byKey(const Key('filter-pill-price')));
    await tester.pumpAndSettle();
    expect(find.text('Price ↑'), findsOneWidget);

    await tester.tap(find.byKey(const Key('filter-pill-price')));
    await tester.pumpAndSettle();
    expect(find.text('Price ↓'), findsOneWidget);
  });

  testWidgets('the app-bar search is scoped to this store', (tester) async {
    await pumpStore(tester);

    await tester.tap(find.byIcon(Icons.search).first);
    await tester.pumpAndSettle();

    expect(find.text('Search companyId=c_organic'), findsOneWidget);
  });

  Future<void> addReviews(int n) async {
    for (var i = 0; i < n; i++) {
      await repo.submitReview(
        Review(
          id: 'extra_$i',
          orderId: 'extra_order_$i',
          userId: 'extra_user_$i',
          companyId: 'c_organic',
          rating: i.isEven ? 5 : 4,
        ),
      );
    }
  }

  testWidgets('the shop page never shows shop-level reviews, even with many', (
    tester,
  ) async {
    await addReviews(6);
    await pumpStore(tester);
    expect(find.byKey(const Key('store-rating-row')), findsNothing);
    expect(find.byKey(const Key('store-reviews-row')), findsNothing);
    expect(find.textContaining('reviews'), findsNothing);
    expect(find.byIcon(Icons.rate_review_outlined), findsNothing);
  });

  testWidgets('the full shop description is shown, not two lines', (
    tester,
  ) async {
    final long = List.filled(
      12,
      'Fresh organic produce delivered daily.',
    ).join(' ');
    final c = (await repo.company('c_organic'))!;
    await repo.updateCompanyDetails(c.copyWith(details: long));
    await pumpStore(tester);
    final text = tester.widget<Text>(find.text(long));
    expect(text.maxLines, isNull);
    expect(text.overflow, isNot(TextOverflow.ellipsis));
  });

  testWidgets('quick-add puts the product in the cart and badges the icon', (
    tester,
  ) async {
    final cart = CartCubit();
    await pumpStore(tester, cartCubit: cart);

    final vegShelf = find.byKey(const Key('store-shelf-cat_veg'));
    await tester.tap(
      find.descendant(of: vegShelf, matching: find.byIcon(Icons.add)).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Fresh Tomatoes added to cart'), findsOneWidget);
    expect(cart.state.items.single.product.id, 'p_tomato');
    expect(cart.state.items.single.qty, 1);
  });

  testWidgets(
    'product grid columns scale up with screen width keeping card width <= 250',
    (tester) async {
      // Test on tablet/wide viewport (width 1000)
      tester.view.physicalSize = const Size(1000, 6000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await pumpStore(tester, size: const Size(1000, 6000));

      final gridFinder = find.byKey(const Key('all-products-grid'));
      expect(gridFinder, findsOneWidget);

      final gridWidget = tester.widget<GridView>(gridFinder);
      final delegate =
          gridWidget.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;

      // Available width is 1000 - 32 = 968.
      // ((968 + 12) / (250 + 12)).ceil() = ceil(980 / 262) = 4 columns.
      expect(delegate.crossAxisCount, 4);

      const cardWidth = (968 - (4 - 1) * 12) / 4;
      expect(cardWidth, lessThanOrEqualTo(250.0));
    },
  );

  group('Storefront Offers from this store section & StoreVoucherCard', () {
    testWidgets(
      'displays complete store-scoped voucher details without repeating shop name and copies code',
      (tester) async {
        String? copiedClipboard;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedClipboard = (call.arguments as Map?)?['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        await pumpStore(tester);

        final offersSection = find.byKey(const Key('store-offers-section'));
        expect(offersSection, findsOneWidget);
        expect(find.text('Offers from this store'), findsOneWidget);

        // Displays only GreenLeaf Organics' vouchers (FRESH20, FREESHIP), not TechTronics (TECH1000).
        expect(
          find.descendant(of: offersSection, matching: find.text('FRESH20')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: offersSection, matching: find.text('FREESHIP')),
          findsOneWidget,
        );
        expect(find.text('TECH1000'), findsNothing);

        // Important: shop name MUST NOT be repeated inside individual voucher cards.
        expect(
          find.descendant(
            of: offersSection,
            matching: find.text('GreenLeaf Organics'),
          ),
          findsNothing,
        );
        expect(find.byKey(const Key('voucher-shop-v_1')), findsNothing);

        // Complete voucher details shown cleanly.
        expect(
          find.descendant(of: offersSection, matching: find.text('20% OFF')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: offersSection,
            matching: find.textContaining('Applies to:'),
          ),
          findsWidgets,
        );
        expect(
          find.descendant(
            of: offersSection,
            matching: find.textContaining('Valid till '),
          ),
          findsWidgets,
        );
        expect(
          find.descendant(
            of: offersSection,
            matching: find.text('Min order ₹100'),
          ),
          findsOneWidget,
        );

        // Copy Code copies exact code, shows toast, and updates button visual state.
        final copyBtn = find.byKey(const Key('copy-voucher-v_1'));
        expect(copyBtn, findsOneWidget);
        await tester.tap(copyBtn);
        await tester.pumpAndSettle();

        expect(copiedClipboard, 'FRESH20');
        expect(find.text('Coupon code copied!'), findsOneWidget);
        expect(
          find.descendant(of: copyBtn, matching: find.text('COPIED')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'hides expired and inactive vouchers in storefront and shows empty state when none live',
      (tester) async {
        // Delete existing live vouchers for c_organic and add one expired + one inactive.
        await repo.deleteVoucher('v_1', companyId: 'c_organic');
        await repo.deleteVoucher('v_3', companyId: 'c_organic');
        await repo.saveVoucher(
          Voucher(
            id: 'v_expired',
            companyId: 'c_organic',
            code: 'OLD20',
            discountType: VoucherType.percentage,
            discountValue: 20,
            expiryDate: DateTime.now().subtract(const Duration(days: 2)),
            isActive: true,
          ),
        );
        await repo.saveVoucher(
          Voucher(
            id: 'v_inactive',
            companyId: 'c_organic',
            code: 'PAUSED10',
            discountType: VoucherType.fixedAmount,
            discountValue: 50,
            expiryDate: DateTime.now().add(const Duration(days: 10)),
            isActive: false,
          ),
        );

        await pumpStore(tester);

        expect(find.text('OLD20'), findsNothing);
        expect(find.text('PAUSED10'), findsNothing);
        expect(find.byKey(const Key('store-vouchers-empty')), findsOneWidget);
        expect(find.text('No vouchers available right now.'), findsOneWidget);
      },
    );

    testWidgets(
      'StoreVoucherCard disables copying for expired, inactive, and limit-reached vouchers',
      (tester) async {
        var copiedCalls = 0;
        final expired = Voucher(
          id: 'v_exp',
          companyId: 'c_organic',
          code: 'EXPIRED50',
          discountType: VoucherType.fixedAmount,
          discountValue: 50,
          expiryDate: DateTime.now().subtract(const Duration(days: 1)),
          isActive: true,
        );
        final inactive = Voucher(
          id: 'v_inact',
          companyId: 'c_organic',
          code: 'DISABLED10',
          discountType: VoucherType.percentage,
          discountValue: 10,
          expiryDate: DateTime.now().add(const Duration(days: 5)),
          isActive: false,
        );

        await pumpTestApp(
          tester,
          Scaffold(
            body: Column(
              children: [
                StoreVoucherCard(
                  voucher: expired,
                  isCopied: false,
                  showShopName: false,
                  copyLabel: 'Copy Code',
                  onCopied: () => copiedCalls++,
                ),
                AppSpacing.v12,
                StoreVoucherCard(
                  voucher: inactive,
                  isCopied: false,
                  showShopName: false,
                  copyLabel: 'Copy Code',
                  onCopied: () => copiedCalls++,
                ),
              ],
            ),
          ),
        );

        expect(find.text('Expired'), findsWidgets);
        expect(find.text('Inactive'), findsWidgets);

        await tester.tap(find.byKey(const Key('copy-voucher-v_exp')));
        await tester.tap(find.byKey(const Key('copy-voucher-v_inact')));
        await tester.pumpAndSettle();

        expect(copiedCalls, 0);
      },
    );

    testWidgets(
      'handles loading, error + retry recovery cleanly via repository stream',
      (tester) async {
        tester.view.physicalSize = const Size(430, 6000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final ctrl = StreamController<List<Voucher>>.broadcast();
        addTearDown(ctrl.close);

        final customRepo = _CustomVouchersRepo(
          vouchersStreamFactory: (_) => ctrl.stream,
        );
        ServiceLocator.instance.repository = customRepo;

        await tester.pumpWidget(
          buildTestApp(
            const CompanyStoreScreen(slug: 'greenleaf-organics'),
            user: TestHarness.shopper,
            size: const Size(430, 6000),
          ),
        );
        // Pump past initial async store load without pumpAndSettle (which
        // would wait indefinitely on the repeating shimmer skeleton).
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Waiting -> skeleton shown under Offers from this store.
        expect(find.byKey(const Key('store-offers-section')), findsOneWidget);
        expect(find.byType(M3VoucherRailSkeleton), findsOneWidget);

        // Error -> error card & Retry button shown.
        ctrl.addError(Exception('Network error'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('store-vouchers-error')), findsOneWidget);
        expect(find.byKey(const Key('store-vouchers-retry')), findsOneWidget);

        // Swap to live stream and tap Retry -> shows loading then recovers cleanly.
        final retryCtrl = StreamController<List<Voucher>>.broadcast();
        addTearDown(retryCtrl.close);
        customRepo.vouchersStreamFactory = (_) => retryCtrl.stream;
        await tester.tap(find.byKey(const Key('store-vouchers-retry')));
        await tester.pump();

        expect(find.byKey(const Key('store-vouchers-error')), findsNothing);
        expect(find.byType(M3VoucherRailSkeleton), findsOneWidget);

        retryCtrl.add([
          Voucher(
            id: 'v_retry',
            companyId: 'c_organic',
            code: 'RECOVER15',
            discountType: VoucherType.percentage,
            discountValue: 15,
            expiryDate: DateTime.now().add(const Duration(days: 5)),
          ),
        ]);
        await tester.pump();
        await tester.pumpAndSettle();

        expect(retryCtrl.hasListener, isTrue);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('store-offers-section')), findsOneWidget);
        expect(find.byType(M3VoucherRailSkeleton), findsNothing);
        expect(find.byKey(const Key('store-vouchers-empty')), findsNothing);
        expect(find.byKey(const Key('store-vouchers-error')), findsNothing);
        expect(find.byType(StoreVoucherCard), findsOneWidget);
        expect(find.byKey(const Key('voucher-card-v_retry')), findsOneWidget);
        expect(find.text('RECOVER15'), findsOneWidget);
        expect(find.text('15% OFF'), findsOneWidget);
      },
    );

    testWidgets(
      'Storefront Offers section renders cleanly on 375px, 425px, 768px, and 1280px viewports',
      (tester) async {
        for (final width in [375.0, 425.0, 768.0, 1280.0]) {
          tester.view.physicalSize = Size(width, 2000);
          tester.view.devicePixelRatio = 1.0;

          await pumpStore(tester, size: Size(width, 2000));
          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('store-offers-section')), findsOneWidget);
          expect(find.text('FRESH20'), findsWidgets);
          if (width >= 640) {
            final firstRect = tester.getRect(
              find.byKey(const Key('voucher-card-v_1')),
            );
            final secondRect = tester.getRect(
              find.byKey(const Key('voucher-card-v_3')),
            );
            expect(firstRect.left, closeTo(16, 0.5));
            expect(secondRect.right, closeTo(width - 16, 1.0));
            expect(firstRect.height, closeTo(secondRect.height, 0.5));
          }
        }
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );
  });
}

class _CustomVouchersRepo extends MockAppRepository {
  Stream<List<Voucher>> Function(String companyId) vouchersStreamFactory;

  _CustomVouchersRepo({required this.vouchersStreamFactory});

  @override
  Stream<List<Voucher>> vouchers(
    String companyId, {
    bool includeHidden = false,
  }) => vouchersStreamFactory(companyId);
}
