import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/addon_lines.dart';
import 'package:myshop/core/widgets/app_toast.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/routes/app_router.dart';
import '../../../core/domain/order_status.dart';
import '../../../core/models/order.dart';
import '../../../core/models/product.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/order_status_badge.dart';
import '../admin_shell.dart';
import 'widgets/order_team_card.dart';
import 'widgets/payment_verification_dialog.dart';

class AdminOrderDetailsScreen extends StatefulWidget {
  final String orderId;

  const AdminOrderDetailsScreen({super.key, required this.orderId});

  @override
  State<AdminOrderDetailsScreen> createState() =>
      _AdminOrderDetailsScreenState();
}

class _AdminOrderDetailsScreenState extends State<AdminOrderDetailsScreen> {
  String get _companyId => AuthSession.currentUser?.companyId ?? '';
  bool _isActionLoading = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AdminShell(
      title: 'Order Details',
      showBack: true,
      backRoute: AppRoutes.adminOrders,
      child: StreamBuilder<Order?>(
        stream: repo.watchOrder(widget.orderId, companyId: _companyId),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      size: 48,
                      color: AppColors.red,
                    ),
                    AppSpacing.v12,
                    Text(
                      'Failed to load order',
                      style: theme.textTheme.titleMedium,
                    ),
                    AppSpacing.v4,
                    Text(
                      '${snapshot.error}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.grey),
                    ),
                    AppSpacing.v16,
                    FilledButton.tonal(
                      onPressed: () => setState(() {}),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            );
          }

          final order = snapshot.data;
          if (order == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.receipt_long_outlined,
                      size: 48,
                      color: AppColors.grey,
                    ),
                    AppSpacing.v12,
                    Text('Order Not Found', style: theme.textTheme.titleMedium),
                    AppSpacing.v4,
                    Text(
                      'Order ID: ${widget.orderId}',
                      style: const TextStyle(color: AppColors.grey),
                    ),
                    AppSpacing.v16,
                    FilledButton(
                      onPressed: () => context.go(AppRoutes.adminOrders),
                      child: const Text('Back to Orders'),
                    ),
                  ],
                ),
              ),
            );
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_isActionLoading) const LinearProgressIndicator(),
                    _buildOrderHeaderCard(context, order),
                    AppSpacing.v16,
                    if (order.isCancelled) ...[
                      _buildCancellationBanner(context, order),
                      AppSpacing.v16,
                    ],
                    _buildCustomerInfoCard(context, order),
                    AppSpacing.v16,
                    _buildFulfillmentCard(context, order),
                    AppSpacing.v16,
                    if (!order.isCancelled && AuthSession.isAdmin) ...[
                      OrderTeamCard(order: order, companyId: _companyId),
                      AppSpacing.v16,
                    ],
                    _buildOrderedItemsCard(context, order),
                    AppSpacing.v16,
                    _buildAmountSummaryCard(context, order),
                    AppSpacing.v24,
                    _buildActionsBar(context, order),
                    AppSpacing.v32,
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildOrderHeaderCard(BuildContext context, Order order) {
    final theme = Theme.of(context);
    final dateStr = order.createdAt != null
        ? DateFormat('dd MMM yyyy, hh:mm a').format(order.createdAt!)
        : 'N/A';
    final updatedStr = order.updatedAt != null
        ? DateFormat('dd MMM yyyy, hh:mm a').format(order.updatedAt!)
        : null;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            order.reference,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          OrderStatusBadge(status: order.orderStatus),
                        ],
                      ),
                      AppSpacing.v4,
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'ID: ${order.id}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.grey,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          AppSpacing.h4,
                          InkWell(
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: order.id));
                              ScaffoldMessenger.of(context).showAppToast(
                                const SnackBar(
                                  content: Text('Order ID copied to clipboard'),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(2),
                              child: Icon(
                                Icons.copy_rounded,
                                size: 14,
                                color: AppColors.grey,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                AppSpacing.h8,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      formatCurrency(order.totalAmount),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    AppSpacing.v4,
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: order.isPaid
                            ? AppColors.green.withValues(alpha: 0.12)
                            : AppColors.orange.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        order.isPaid ? 'PAID' : 'PAYMENT PENDING',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: order.isPaid
                              ? AppColors.green.shade800
                              : AppColors.orange.shade900,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const Divider(height: 24),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 15,
                      color: AppColors.grey,
                    ),
                    AppSpacing.h6,
                    Text(
                      'Placed on: $dateStr',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.grey,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: order.isSelfPickup
                        ? AppColors.blue.withValues(alpha: 0.1)
                        : AppColors.teal.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        order.isSelfPickup
                            ? Icons.storefront_outlined
                            : Icons.local_shipping_outlined,
                        size: 14,
                        color: order.isSelfPickup
                            ? AppColors.blue.shade800
                            : AppColors.teal.shade800,
                      ),
                      AppSpacing.h6,
                      Text(
                        order.isSelfPickup ? 'Self Pickup' : 'Delivery',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: order.isSelfPickup
                              ? AppColors.blue.shade800
                              : AppColors.teal.shade800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (updatedStr != null) ...[
              AppSpacing.v6,
              Text(
                'Last modified: $updatedStr',
                style: const TextStyle(fontSize: 11, color: AppColors.grey),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCancellationBanner(BuildContext context, Order order) {
    final theme = Theme.of(context);
    final cancelDate = order.cancelledAt != null
        ? DateFormat('dd MMM yyyy, hh:mm a').format(order.cancelledAt!)
        : null;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.error.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.cancel_outlined, color: theme.colorScheme.error, size: 22),
          AppSpacing.h12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Order Cancelled',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: theme.colorScheme.error,
                  ),
                ),
                if (order.cancellationReason != null &&
                    order.cancellationReason!.isNotEmpty) ...[
                  AppSpacing.v4,
                  Text(
                    'Reason: ${order.cancellationReason}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
                if (cancelDate != null) ...[
                  AppSpacing.v2,
                  Text(
                    'Cancelled at: $cancelDate',
                    style: const TextStyle(fontSize: 11, color: AppColors.grey),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerInfoCard(BuildContext context, Order order) {
    final theme = Theme.of(context);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.person_outline,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
                AppSpacing.h8,
                Text(
                  'Customer Information',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: theme.colorScheme.primary.withValues(
                    alpha: 0.1,
                  ),
                  child: Text(
                    order.customerName.isNotEmpty
                        ? order.customerName[0].toUpperCase()
                        : 'C',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                      fontSize: 18,
                    ),
                  ),
                ),
                AppSpacing.h14,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.customerName.isNotEmpty
                            ? order.customerName
                            : 'Guest Customer',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      AppSpacing.v4,
                      if (order.customerPhone.isNotEmpty) ...[
                        Row(
                          children: [
                            const Icon(
                              Icons.phone,
                              size: 14,
                              color: AppColors.grey,
                            ),
                            AppSpacing.h6,
                            SelectableText(
                              order.customerPhone,
                              style: const TextStyle(fontSize: 13),
                            ),
                            AppSpacing.h8,
                            InkWell(
                              onTap: () => _launchCall(order.customerPhone),
                              child: const Icon(
                                Icons.call_outlined,
                                size: 16,
                                color: AppColors.blue,
                              ),
                            ),
                          ],
                        ),
                        AppSpacing.v4,
                      ],
                      if (order.customerEmail.isNotEmpty) ...[
                        Row(
                          children: [
                            const Icon(
                              Icons.email_outlined,
                              size: 14,
                              color: AppColors.grey,
                            ),
                            AppSpacing.h6,
                            Expanded(
                              child: SelectableText(
                                order.customerEmail,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFulfillmentCard(BuildContext context, Order order) {
    final theme = Theme.of(context);

    if (order.isSelfPickup) {
      final shop = order.pickupShop;
      return Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.storefront_outlined,
                    color: AppColors.blue.shade700,
                    size: 20,
                  ),
                  AppSpacing.h8,
                  Expanded(
                    child: Text(
                      'Fulfillment: Self Pickup',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  AppSpacing.h8,
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.blue.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'Store Collection',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: AppColors.blue.shade800,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.4,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shop?.name.isNotEmpty == true
                          ? shop!.name
                          : (order.companyName.isNotEmpty
                                ? order.companyName
                                : 'Pickup Store'),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    if (shop?.address.isNotEmpty == true) ...[
                      AppSpacing.v4,
                      Text(shop!.address, style: const TextStyle(fontSize: 13)),
                    ],
                    if (shop?.phone.isNotEmpty == true) ...[
                      AppSpacing.v4,
                      Text(
                        'Phone: ${shop!.phone}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.grey,
                        ),
                      ),
                    ],
                    if (shop?.timings.isNotEmpty == true) ...[
                      AppSpacing.v4,
                      Text(
                        'Store Hours: ${shop!.timings}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.grey,
                        ),
                      ),
                    ],
                    AppSpacing.v8,
                    const Row(
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 14,
                          color: AppColors.blue,
                        ),
                        AppSpacing.h6,
                        Expanded(
                          child: Text(
                            'Customer will collect order in-store. No delivery address required.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.blue,
                              fontWeight: FontWeight.w500,
                            ),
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

    // Home Delivery Order
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.local_shipping_outlined,
                  color: AppColors.teal.shade700,
                  size: 20,
                ),
                AppSpacing.h8,
                Text(
                  'Fulfillment: Delivery',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.location_on_outlined,
                  size: 18,
                  color: AppColors.red,
                ),
                AppSpacing.h10,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.address.isNotEmpty
                            ? order.address
                            : 'No address provided',
                        style: const TextStyle(fontSize: 14, height: 1.3),
                      ),
                      if (order.pincode.isNotEmpty) ...[
                        AppSpacing.v4,
                        Text(
                          'Pincode: ${order.pincode}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.grey,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrderedItemsCard(BuildContext context, Order order) {
    final theme = Theme.of(context);
    final items = order.items;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.inventory_2_outlined,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
                AppSpacing.h8,
                Text(
                  'Ordered Products (${order.itemCount})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              separatorBuilder: (_, _) => const Divider(height: 16),
              itemBuilder: (context, index) {
                final item = items[index];
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 52,
                        height: 52,
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.4),
                        child: item.image.isNotEmpty
                            ? Image.network(
                                item.image,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const Icon(
                                  Icons.image_not_supported_outlined,
                                  size: 20,
                                  color: AppColors.grey,
                                ),
                              )
                            : const Icon(
                                Icons.inventory_2_outlined,
                                size: 20,
                                color: AppColors.grey,
                              ),
                      ),
                    ),
                    AppSpacing.h12,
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
                          ),
                          if (item.displayVariantLabel.isNotEmpty) ...[
                            AppSpacing.v2,
                            Text(
                              item.displayVariantLabel,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.grey.shade700,
                              ),
                            ),
                          ] else if (item.unitType.isNotEmpty) ...[
                            AppSpacing.v2,
                            Text(
                              CartUnit.isMeasured(item.unitType) &&
                                      item.unitValue > 0
                                  ? CartUnit.format(
                                      item.unitValue,
                                      item.unitType,
                                    )
                                  : CartUnit.formatUnitType(item.unitType),
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.grey.shade700,
                              ),
                            ),
                          ],
                          AppSpacing.v4,
                          Text(
                            '${formatCurrency(item.unitPrice)} × ${item.qty}'
                            '${item.unitType.isNotEmpty && !CartUnit.isMeasured(item.unitType) ? ' ${CartUnit.formatUnitType(item.unitType)}' : ''}',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.grey.shade600,
                            ),
                          ),
                          AddOnLines(addOns: item.addOns),
                        ],
                      ),
                    ),
                    Text(
                      formatCurrency(item.itemTotal),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAmountSummaryCard(BuildContext context, Order order) {
    final theme = Theme.of(context);
    final amountPaid =
        order.amountPaid ?? (order.isPaid ? order.totalAmount : 0.0);
    final balance = (order.totalAmount - amountPaid).clamp(
      0.0,
      double.infinity,
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.receipt_long_outlined,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
                AppSpacing.h8,
                Text(
                  'Financial Summary',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            _billRow('Items Subtotal', formatCurrency(order.subtotal)),
            if (order.discountAmount > 0) ...[
              AppSpacing.v8,
              _billRow(
                order.voucherCode.isNotEmpty
                    ? 'Voucher Discount (${order.voucherCode})'
                    : 'Discount',
                '− ${formatCurrency(order.discountAmount)}',
                valueColor: AppColors.green.shade700,
              ),
            ],
            if (!order.isSelfPickup) ...[
              AppSpacing.v8,
              _billRow(
                'Delivery Fee',
                order.deliveryCharge > 0
                    ? formatCurrency(order.deliveryCharge)
                    : 'Free',
              ),
            ],
            const Divider(height: 20),
            _billRow(
              'Final Total Amount',
              formatCurrency(order.totalAmount),
              isBold: true,
              fontSize: 16,
            ),
            AppSpacing.v8,
            _billRow(
              'Amount Paid',
              formatCurrency(amountPaid),
              valueColor: order.isPaid
                  ? AppColors.green.shade800
                  : AppColors.grey.shade700,
            ),
            if (balance > 0) ...[
              AppSpacing.v8,
              _billRow(
                'Outstanding Balance',
                formatCurrency(balance),
                valueColor: AppColors.orange.shade900,
                isBold: true,
              ),
            ],
            const Divider(height: 20),
            // Payment Method Row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Payment Method:',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.grey.shade700,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: order.hasPaymentMethod
                        ? (order.isUpi
                              ? AppColors.indigo.withValues(alpha: 0.12)
                              : AppColors.teal.withValues(alpha: 0.12))
                        : AppColors.grey.withValues(alpha: 0.12),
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
                        size: 14,
                        color: order.hasPaymentMethod
                            ? (order.isUpi
                                  ? AppColors.indigo.shade800
                                  : AppColors.teal.shade800)
                            : AppColors.grey.shade700,
                      ),
                      AppSpacing.h4,
                      Text(
                        order.paymentMethodDisplay,
                        style: TextStyle(
                          fontSize: 12,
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
              ],
            ),
            AppSpacing.v6,
            // Payment Status Row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Payment Status:',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.grey.shade700,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: order.isPaid
                        ? AppColors.green.withValues(alpha: 0.12)
                        : (order.isPaymentFailed
                              ? AppColors.red.withValues(alpha: 0.12)
                              : AppColors.orange.withValues(alpha: 0.12)),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        order.isPaid
                            ? Icons.check_circle_outline
                            : (order.isPaymentFailed
                                  ? Icons.error_outline
                                  : Icons.schedule),
                        size: 14,
                        color: order.isPaid
                            ? AppColors.green.shade800
                            : (order.isPaymentFailed
                                  ? AppColors.red.shade800
                                  : AppColors.orange.shade900),
                      ),
                      AppSpacing.h4,
                      Text(
                        order.paymentStatusDisplay.toUpperCase(),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: order.isPaid
                              ? AppColors.green.shade800
                              : (order.isPaymentFailed
                                    ? AppColors.red.shade800
                                    : AppColors.orange.shade900),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            // Transaction / UTR ref if UPI
            if (order.transactionRef != null &&
                order.transactionRef!.isNotEmpty) ...[
              AppSpacing.v6,
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'UPI Reference / UTR:',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.grey.shade700,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SelectableText(
                        order.transactionRef!,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          fontFamily: 'monospace',
                        ),
                      ),
                      AppSpacing.h4,
                      IconButton(
                        icon: const Icon(Icons.copy, size: 14),
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Copy Reference',
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: order.transactionRef!),
                          );
                          ScaffoldMessenger.of(context).showAppToast(
                            const SnackBar(
                              content: Text('Reference copied to clipboard!'),
                              duration: Duration(seconds: 1),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
            if (order.paidAt != null) ...[
              AppSpacing.v6,
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Paid At:',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.grey.shade600,
                    ),
                  ),
                  Text(
                    DateFormat('dd MMM yyyy, hh:mm a').format(order.paidAt!),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.black87,
                    ),
                  ),
                ],
              ),
            ],
            if (order.paymentVerifiedBy != null &&
                order.paymentVerifiedBy!.isNotEmpty) ...[
              AppSpacing.v4,
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Verified By:',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.grey.shade600,
                    ),
                  ),
                  Text(
                    order.paymentVerifiedBy!,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _billRow(
    String label,
    String value, {
    bool isBold = false,
    Color? valueColor,
    double fontSize = 13,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              color: isBold ? AppColors.black87 : AppColors.grey.shade700,
            ),
          ),
        ),
        AppSpacing.h8,
        Text(
          value,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            color:
                valueColor ?? (isBold ? AppColors.black87 : AppColors.black87),
          ),
        ),
      ],
    );
  }

  Widget _buildActionsBar(BuildContext context, Order order) {
    final theme = Theme.of(context);
    final perms = AuthSession.orderPermissions;
    final rawNext = OrderStatusRules.nextStage(order.orderStatus);
    final next = rawNext != null && perms.canMove(order.orderStatus, rawNext)
        ? rawNext
        : null;
    final cancellable =
        perms.canCancel && OrderStatusRules.isCancellable(order.orderStatus);
    final canVerifyPayment = perms.canVerifyPayment;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          AuthSession.isAdmin ? 'Admin Actions' : 'Order Actions',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        AppSpacing.v12,
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            // Confirm Order (if pending)
            if (order.orderStatus == OrderStatus.pending) ...[
              if (next != null)
                FilledButton.icon(
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Mark as Confirmed'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.green.shade700,
                  ),
                  onPressed: _isActionLoading
                      ? null
                      : () => _confirmOrder(order),
                ),
            ] else if (next != null) ...[
              // Advance to next forward stage
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _isActionLoading
                    ? null
                    : () => _advanceStatus(order, next),
                child: Text('Advance to ${orderStatusLabel(context, next)}'),
              ),
            ],

            // Payment verification button
            if (!order.isPaid && !order.isCancelled) ...[
              if (canVerifyPayment)
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('Confirm Payment Received'),
                  onPressed: _isActionLoading
                      ? null
                      : () => _confirmPayment(order),
                ),
            ] else if (order.isPaid) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.verified,
                      color: AppColors.green.shade800,
                      size: 16,
                    ),
                    AppSpacing.h6,
                    Text(
                      'Payment Verified (${order.paymentMethodDisplay})',
                      style: TextStyle(
                        color: AppColors.green.shade800,
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Cancel Order button (if cancellable)
            if (cancellable) ...[
              OutlinedButton.icon(
                icon: const Icon(Icons.cancel_outlined),
                label: const Text('Cancel Order'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                  side: BorderSide(color: theme.colorScheme.error),
                ),
                onPressed: _isActionLoading
                    ? null
                    : () => _promptCancelOrder(order),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Future<void> _confirmOrder(Order order) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Order'),
        content: Text(
          'Are you sure you want to mark order ${order.reference} as Confirmed? The order will move to the Confirmed pipeline stage.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.green.shade700,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isActionLoading = true);
    try {
      await repo.updateOrderStatus(
        order.id,
        OrderStatus.confirmed,
        companyId: order.companyId.isNotEmpty ? order.companyId : _companyId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text('Order ${order.reference} marked as Confirmed!'),
            backgroundColor: AppColors.green.shade800,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text('Failed to confirm order: $e'),
            backgroundColor: AppColors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isActionLoading = false);
    }
  }

  Future<void> _advanceStatus(Order order, String next) async {
    final statusLabel = orderStatusLabel(context, next);
    setState(() => _isActionLoading = true);
    try {
      await repo.updateOrderStatus(
        order.id,
        next,
        companyId: order.companyId.isNotEmpty ? order.companyId : _companyId,
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showAppToast(SnackBar(content: Text('Order moved to $statusLabel')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text('Could not update status: $e'),
            backgroundColor: AppColors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isActionLoading = false);
    }
  }

  Future<void> _confirmPayment(Order order) async {
    await PaymentVerificationDialog.show(context, order);
  }

  Future<void> _promptCancelOrder(Order order) async {
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Order'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Are you sure you want to cancel order ${order.reference}? This action cannot be reversed.',
            ),
            AppSpacing.v16,
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Cancellation Reason',
                hintText: 'e.g., Out of stock, customer request',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Keep Order'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () {
              final r = reasonCtrl.text.trim();
              Navigator.pop(ctx, r.isEmpty ? 'Cancelled by store admin' : r);
            },
            child: const Text('Cancel Order'),
          ),
        ],
      ),
    );

    if (reason == null) return;

    setState(() => _isActionLoading = true);
    try {
      await repo.cancelOrder(
        order.id,
        companyId: order.companyId.isNotEmpty ? order.companyId : _companyId,
        reason: reason,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text('Order ${order.reference} cancelled.'),
            backgroundColor: AppColors.orange.shade800,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text('Could not cancel order: $e'),
            backgroundColor: AppColors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isActionLoading = false);
    }
  }

  void _launchCall(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'\s+'), '');
    final uri = Uri.parse('tel:$cleanPhone');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }
}
