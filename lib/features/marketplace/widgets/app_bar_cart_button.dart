import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';

import '../../../app/routes/app_router.dart';
import '../../../core/services/auth_session.dart';
import '../../auth/widgets/auth_bottom_sheet.dart';
import '../../checkout/cart/cart_cubit.dart';

/// The cart button of the shopper app bars: a cart icon with the number of
/// items in it, opening the cart (a signed-out shopper is asked to log in
/// first). One widget for every white app bar (Categories, Orders, Account),
/// so the button looks and behaves the same on all of them.
class AppBarCartButton extends StatelessWidget {
  const AppBarCartButton({super.key});

  @override
  Widget build(BuildContext context) {
    if (AuthSession.isAdminPreview || AuthSession.isEmployee) {
      return const SizedBox.shrink();
    }
    return BlocBuilder<CartCubit, CartState>(
      builder: (context, state) {
        final count = state.totalItems;
        return IconButton(
          key: const Key('app-bar-cart-button'),
          tooltip: 'Cart',
          icon: Badge(
            isLabelVisible: count > 0,
            label: Text(
              '$count',
              style: const TextStyle(
                color: AppColors.white,
                fontWeight: FontWeight.bold,
                fontSize: 10,
              ),
            ),
            backgroundColor: AppColors.primary,
            child: const Icon(
              Icons.shopping_cart_outlined,
              color: AppColors.textPrimary,
            ),
          ),
          onPressed: () async {
            if (AuthSession.currentUser == null) {
              final ok = await AuthBottomSheet.show(context);
              if (ok && context.mounted) {
                context.push(AppRoutes.cart);
              }
              return;
            }
            context.push(AppRoutes.cart);
          },
        );
      },
    );
  }
}
