import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/addon_lines.dart';

import '../../../../app/routes/app_router.dart';
import '../../../../core/models/order.dart';
import '../../../../core/utils/formatters.dart';

/// Quick popup dialog displaying the ordered products for a specific order.
class OrderItemsPreviewDialog extends StatelessWidget {
  final Order order;

  const OrderItemsPreviewDialog({super.key, required this.order});

  static Future<void> show(BuildContext context, Order order) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => OrderItemsPreviewDialog(order: order),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = order.items;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500, maxHeight: 600),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.shopping_bag_outlined,
                      color: theme.colorScheme.primary,
                      size: 20,
                    ),
                  ),
                  AppSpacing.h12,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Order Items (${order.itemCount})',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          order.customerName.isNotEmpty
                              ? '${order.customerName} · ${order.reference}'
                              : order.reference,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.grey.shade600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        AppSpacing.v4,
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: order.hasPaymentMethod
                                    ? (order.isUpi
                                          ? AppColors.indigo.withValues(
                                              alpha: 0.1,
                                            )
                                          : AppColors.teal.withValues(
                                              alpha: 0.1,
                                            ))
                                    : AppColors.grey.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    order.isUpi
                                        ? Icons.qr_code_2
                                        : (order.isCash
                                              ? Icons.payments_outlined
                                              : Icons.help_outline),
                                    size: 11,
                                    color: order.hasPaymentMethod
                                        ? (order.isUpi
                                              ? AppColors.indigo.shade800
                                              : AppColors.teal.shade800)
                                        : AppColors.grey.shade700,
                                  ),
                                  AppSpacing.h3,
                                  Text(
                                    order.paymentMethodDisplay,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: order.hasPaymentMethod
                                          ? (order.isUpi
                                                ? AppColors.indigo.shade800
                                                : AppColors.teal.shade800)
                                          : AppColors.grey.shade800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: order.isPaid
                                    ? AppColors.green.withValues(alpha: 0.1)
                                    : (order.isPaymentFailed
                                          ? AppColors.red.withValues(alpha: 0.1)
                                          : AppColors.orange.withValues(
                                              alpha: 0.1,
                                            )),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                order.paymentStatusDisplay.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: order.isPaid
                                      ? AppColors.green.shade800
                                      : (order.isPaymentFailed
                                            ? AppColors.red.shade800
                                            : AppColors.orange.shade900),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Close',
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Item List
            Flexible(
              child: items.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(
                        child: Text(
                          'No items recorded for this order.',
                          style: TextStyle(color: AppColors.grey),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 16),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return _OrderItemRow(item: item);
                      },
                    ),
            ),

            const Divider(height: 1),

            // Footer summary & actions
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Total Items: ${order.itemCount}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        'Total: ${formatCurrency(order.totalAmount)}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  AppSpacing.v14,
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Close'),
                        ),
                      ),
                      AppSpacing.h12,
                      Expanded(
                        child: FilledButton.icon(
                          icon: const Icon(Icons.visibility_outlined, size: 18),
                          label: const Text('Full Details'),
                          onPressed: () {
                            Navigator.of(context).pop();
                            context.push(
                              AppRoutes.adminOrderDetailsPath(order.id),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrderItemRow extends StatelessWidget {
  final OrderItem item;

  const _OrderItemRow({required this.item});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final variantLabel = item.displayVariantLabel;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Thumbnail Image
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 54,
            height: 54,
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.5,
            ),
            child: item.image.isNotEmpty
                ? Image.network(
                    item.image,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.image_not_supported_outlined,
                      size: 24,
                      color: AppColors.grey,
                    ),
                    loadingBuilder: (ctx, child, progress) {
                      if (progress == null) return child;
                      return const Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      );
                    },
                  )
                : const Icon(
                    Icons.inventory_2_outlined,
                    size: 24,
                    color: AppColors.grey,
                  ),
          ),
        ),
        AppSpacing.h12,

        // Product details
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.name.isNotEmpty
                    ? item.name
                    : 'Product (${item.productId})',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (variantLabel.isNotEmpty) ...[
                AppSpacing.v2,
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer.withValues(
                      alpha: 0.5,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    variantLabel,
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.colorScheme.onSecondaryContainer,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
              AppSpacing.v4,
              Text(
                '${formatCurrency(item.unitPrice)} × ${item.qty}',
                style: TextStyle(fontSize: 12, color: AppColors.grey.shade600),
              ),
              AddOnLines(addOns: item.addOns),
            ],
          ),
        ),

        // Line total
        Text(
          formatCurrency(item.itemTotal),
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
      ],
    );
  }
}
