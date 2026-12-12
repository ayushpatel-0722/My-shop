import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../app/l10n/app_localizations.dart';
import '../domain/voucher_target.dart';
import '../models/category.dart';
import '../models/company.dart';
import '../models/product.dart';
import '../models/voucher.dart';
import '../services/service_locator.dart';
import 'replay_stream_builder.dart';

/// How [VoucherTargetLine] lays the information out.
enum VoucherTargetLayout {
  /// One line: "Shop name · what it applies to".
  inline,

  /// Two rows, one under the other: the shop, then "Applies to: …" — each
  /// readable on its own instead of cut short on a shared line.
  column,
}

/// What a voucher is for: the shop, and what it applies to.
///
/// Reads the shop, and — only when the voucher is limited to chosen
/// categories or products — their names, through the shared (cached) queries.
/// Until a name is known it shows what it can, never a gap.
class VoucherTargetLine extends StatelessWidget {
  const VoucherTargetLine({
    super.key,
    required this.voucher,
    this.style,
    this.layout = VoucherTargetLayout.inline,
    this.showShopName = true,
  });

  final Voucher voucher;
  final TextStyle? style;
  final VoucherTargetLayout layout;

  /// Set to `false` inside store-specific views where repeating the shop name
  /// on every voucher card is redundant.
  final bool showShopName;

  @override
  Widget build(BuildContext context) {
    if (!showShopName) {
      return _buildTargetScope(context, shopName: '');
    }
    return ReplayStreamBuilder<List<Company>>(
      stream: repo.companies(includeHidden: true),
      builder: (context, shops) {
        var shopName = '';
        for (final c in shops.data ?? const <Company>[]) {
          if (c.id == voucher.companyId) {
            shopName = c.name;
            break;
          }
        }
        return _buildTargetScope(context, shopName: shopName);
      },
    );
  }

  Widget _buildTargetScope(BuildContext context, {required String shopName}) {
    final l10n = AppLocalizations.of(context);
    final v = voucher;

    Widget buildText(Map<String, String> cats, Map<String, String> prods) {
      final target = VoucherTarget.appliesTo(
        v,
        categoryNames: cats,
        productNames: prods,
        allProducts: l10n.voucherAllProducts,
        selectedCategories: l10n.voucherSelectedCategories,
        selectedProducts: l10n.voucherSelectedProducts,
        more: (n) => l10n.voucherMoreCount(n),
      );
      if (layout == VoucherTargetLayout.column) {
        final iconColor = style?.color ?? AppColors.slate600;
        Widget row(IconData icon, Widget textWidget) => Row(
          children: [
            Icon(icon, size: 13, color: iconColor),
            AppSpacing.h5,
            Expanded(child: textWidget),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showShopName && shopName.trim().isNotEmpty) ...[
              row(
                Icons.storefront_outlined,
                Text(
                  shopName.trim(),
                  key: Key('voucher-shop-${v.id}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
              AppSpacing.v2,
            ],
            row(
              v.appliesTo == VoucherScope.specificProduct
                  ? Icons.shopping_bag_outlined
                  : Icons.category_outlined,
              Text(
                '${l10n.voucherAppliesTo}: $target',
                key: Key('voucher-target-${v.id}'),
                // Room for a long category or product name.
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          ],
        );
      }
      return Text(
        VoucherTarget.label(
          v,
          shopName: showShopName ? shopName : '',
          target: target,
        ),
        key: Key('voucher-target-${v.id}'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }

    if (v.appliesTo == VoucherScope.specificCategory) {
      return ReplayStreamBuilder<List<Category>>(
        stream: repo.categories(companyId: v.companyId, includeHidden: true),
        builder: (context, cats) => buildText({
          for (final c in cats.data ?? const <Category>[]) c.id: c.name,
        }, const {}),
      );
    }
    if (v.appliesTo == VoucherScope.specificProduct) {
      return ReplayStreamBuilder<List<Product>>(
        stream: repo.products(companyId: v.companyId),
        builder: (context, prods) => buildText(const {}, {
          for (final p in prods.data ?? const <Product>[]) p.id: p.name,
        }),
      );
    }
    return buildText(const {}, const {});
  }
}
