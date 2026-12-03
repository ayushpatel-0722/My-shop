import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/database/mock_app_repository.dart';
import 'package:myshop/core/models/product.dart';
import 'package:myshop/features/checkout/cart/cart_cubit.dart';
import 'package:myshop/features/checkout/cart/wishlist_cubit.dart';
import 'package:myshop/features/product/details/product_details_screen.dart';

import '../helpers/test_harness.dart';

/// The phone's bottom bar: the quantity box, Add to Cart and Buy Now share
/// one height, stay in one row, and Add to Cart never wraps to two lines.
void main() {
  late MockAppRepository repo;

  setUp(() async {
    TestHarness.setupPlatformChannels();
    repo = TestHarness.useMockRepository();
    await repo.saveProduct(
      const Product(
        id: 'p_bar',
        companyId: 'c_organic',
        categoryId: 'cat_x',
        name: 'Bar Product',
        amount: 100,
        stockQty: 50,
      ),
    );
  });

  Future<void> open(WidgetTester tester, double width) async {
    final size = Size(width, 900);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await pumpTestApp(
      tester,
      const ProductDetailsScreen(productId: 'p_bar'),
      user: TestHarness.shopper,
      cartCubit: CartCubit(),
      wishlistCubit: WishlistCubit(),
      size: size,
    );
    await tester.pumpAndSettle();
  }

  for (final width in const [360.0, 390.0, 411.0, 430.0, 540.0]) {
    testWidgets('bottom bar at ${width.toInt()} px', (tester) async {
      await open(tester, width);

      final qty = tester.getRect(
        find.byKey(const Key('quantity-increment-btn')),
      );
      final qtyBox = tester.getRect(
        find
            .ancestor(
              of: find.byKey(const Key('product-details-qty-value')),
              matching: find.byType(Container),
            )
            .first,
      );
      final add = tester.getRect(
        find.widgetWithText(OutlinedButton, 'Add to Cart'),
      );
      final buy = tester.getRect(find.widgetWithText(FilledButton, 'Buy Now'));

      // Same height, same top: the three line up.
      expect(add.height, closeTo(52, 0.5));
      expect(buy.height, closeTo(52, 0.5));
      expect(qtyBox.height, closeTo(52, 0.5));
      expect(add.top, closeTo(buy.top, 0.5));
      expect(qtyBox.top, closeTo(add.top, 0.5));

      // In one row, in order, not touching, inside the screen.
      expect(qtyBox.right, lessThan(add.left));
      expect(add.right, lessThan(buy.left));
      expect(buy.right, lessThanOrEqualTo(width));
      expect(qtyBox.left, greaterThanOrEqualTo(0));
      expect(qty.right, lessThanOrEqualTo(qtyBox.right + 0.5));

      // The two buttons are the same width, and "Add to Cart" is one line.
      expect(add.width, closeTo(buy.width, 1));
      final label = tester.getRect(find.text('Add to Cart'));
      expect(label.height, lessThan(30), reason: 'one line, not two');

      expect(tester.takeException(), isNull);
    });
  }
}
