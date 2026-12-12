import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/app_theme.dart';
import '../models/voucher.dart';
import 'app_toast.dart';
import 'voucher_copy.dart';
import 'voucher_target_line.dart';

/// Shared modern voucher / deal card used by both Home Screen ("Store Vouchers
/// & Deals") and Storefront ("Offers from this store").
///
/// Uses full card width across header, code row, and bottom metadata footer,
/// and stretches cleanly inside equal-height rows without leaving blank bottom
/// gaps.
class StoreVoucherCard extends StatelessWidget {
  final Voucher voucher;
  final bool isCopied;
  final bool showShopName;
  final bool showExtendedMeta;
  final bool showToastOnCopy;
  final double? width;
  final String? copyLabel;
  final String? copiedLabel;
  final VoidCallback? onCopied;

  const StoreVoucherCard({
    super.key,
    required this.voucher,
    required this.isCopied,
    this.showShopName = true,
    this.showExtendedMeta = true,
    this.showToastOnCopy = false,
    this.width,
    this.copyLabel,
    this.copiedLabel,
    this.onCopied,
  });

  static String _formatExpiry(DateTime date) =>
      DateFormat('dd MMM yyyy').format(date);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final now = DateTime.now();

    final isExpired = voucher.isExpiredAt(now);
    final isExhausted = voucher.isExhausted;
    final isInactive = !voucher.isActive;
    final isAvailable = !isInactive && !isExpired && !isExhausted;

    final statusLabel = isExpired
        ? 'Expired'
        : isInactive
        ? 'Inactive'
        : isExhausted
        ? 'Limit reached'
        : 'Active';

    final discountStr = voucher.discountLabel;
    final minOrderText = voucher.minOrderAmt > 0
        ? l10n.minOrder3(voucher.minOrderAmt.toStringAsFixed(0))
        : (showShopName ? l10n.onAllOrders : l10n.noMinOrder);

    final copyText = isCopied
        ? (copiedLabel ?? l10n.copied)
        : !isAvailable
        ? statusLabel
        : (copyLabel ?? l10n.copy);

    Future<void> handleCopy() async {
      final tapNow = DateTime.now();
      if (!voucher.isLiveAt(tapNow) || voucher.isExhausted) {
        if (showToastOnCopy && context.mounted) {
          ScaffoldMessenger.of(context).showAppToast(
            SnackBar(
              content: Text(
                voucher.isExpiredAt(tapNow)
                    ? l10n.thisVoucherHasExpired
                    : !voucher.isActive
                    ? l10n.thisVoucherIsCurrentlyDisabled
                    : l10n.thisVoucherHasReachedItsRedemptionLimit,
              ),
            ),
          );
        }
        return;
      }

      final copied = await copyVoucherCode(context, voucher.normalizedCode);
      if (!copied || !context.mounted) return;
      if (showToastOnCopy) {
        ScaffoldMessenger.of(context).showAppToast(
          const SnackBar(
            content: Text('Coupon code copied!'),
            backgroundColor: AppColors.success,
          ),
        );
      }
      onCopied?.call();
    }

    final copyButton = Material(
      color: AppColors.transparent,
      child: InkWell(
        key: Key('copy-voucher-${voucher.id}'),
        onTap: isAvailable ? handleCopy : null,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: !isAvailable
                ? (isDark ? const Color(0xFF2E3746) : AppColors.slate100)
                : isCopied
                ? const Color(0xFFEFFAF5)
                : AppColors.primary,
            borderRadius: BorderRadius.circular(20),
            border: !isAvailable
                ? Border.all(
                    color: isDark ? AppColors.white12 : AppColors.slate200,
                  )
                : isCopied
                ? Border.all(color: AppColors.success)
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                !isAvailable
                    ? Icons.block_rounded
                    : isCopied
                    ? Icons.check
                    : Icons.copy_rounded,
                size: 12,
                color: !isAvailable
                    ? AppColors.slate500
                    : isCopied
                    ? AppColors.success
                    : AppColors.white,
              ),
              AppSpacing.h4,
              Text(
                copyText,
                style: TextStyle(
                  color: !isAvailable
                      ? AppColors.slate500
                      : isCopied
                      ? AppColors.success
                      : AppColors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final statusColor = isAvailable
        ? AppColors.success
        : (isExpired ? AppColors.errorDeep : AppColors.slate500);

    final expiryText = voucher.expiryDate == null
        ? null
        : isExpired
        ? 'Expired ${_formatExpiry(voucher.expiryDate!)}'
        : l10n.voucherValidTill(_formatExpiry(voucher.expiryDate!));

    final cardBorderColor = !isAvailable
        ? (isDark ? const Color(0xFF3A4454) : AppColors.slate200)
        : isCopied
        ? AppColors.success.withValues(alpha: 0.5)
        : (isDark ? const Color(0xFF3B4F6C) : const Color(0xFFFFD6D3));

    final metaStyle = TextStyle(
      fontSize: 10.5,
      color: isDark ? AppColors.white70 : AppColors.gray500,
      fontWeight: FontWeight.w500,
    );

    return Container(
      key: Key('voucher-card-${voucher.id}'),
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: !isAvailable
            ? (isDark ? const Color(0xFF1E2430) : const Color(0xFFFAFAFC))
            : (isDark ? AppTheme.surfaceContainerDark : AppColors.white),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cardBorderColor, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? AppColors.black.withValues(alpha: 0.2)
                : const Color.fromRGBO(0, 0, 0, 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Top Header + Full-Width Code Row
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: !isAvailable
                          ? (isDark
                                ? const Color(0xFF2B3240)
                                : AppColors.slate100)
                          : isCopied
                          ? const Color(0xFFEFFAF5)
                          : AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.confirmation_number_outlined,
                      color: !isAvailable
                          ? AppColors.slate400
                          : isCopied
                          ? AppColors.success
                          : AppColors.primary,
                      size: 20,
                    ),
                  ),
                  AppSpacing.h10,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              discountStr,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: !isAvailable
                                    ? AppColors.slate500
                                    : (isDark
                                          ? AppColors.white
                                          : AppColors.textPrimary),
                                height: 1.2,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (showExtendedMeta)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  statusLabel,
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: statusColor,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        AppSpacing.v3,
                        VoucherTargetLine(
                          voucher: voucher,
                          layout: VoucherTargetLayout.column,
                          showShopName: showShopName,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? AppColors.white70
                                : AppColors.slate600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppSpacing.h8,
                  copyButton,
                ],
              ),
              AppSpacing.v8,
              Row(
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: !isAvailable
                            ? (isDark
                                  ? const Color(0xFF28303D)
                                  : AppColors.slate100)
                            : isCopied
                            ? const Color(0xFFEFFAF5)
                            : (isDark
                                  ? const Color(0xFF2E3E55)
                                  : const Color(0xFFF9FAFB)),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: !isAvailable
                              ? AppColors.slate300
                              : isCopied
                              ? AppColors.success.withValues(alpha: 0.3)
                              : (isDark
                                    ? const Color(0xFF3B4F6C)
                                    : AppColors.gray200),
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        voucher.normalizedCode,
                        style: TextStyle(
                          fontSize: 11,
                          color: !isAvailable
                              ? AppColors.slate500
                              : isCopied
                              ? AppColors.success
                              : AppColors.primary,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  AppSpacing.h8,
                  Text(
                    voucher.typeLabel,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: isDark ? AppColors.white60 : AppColors.slate500,
                    ),
                  ),
                ],
              ),
            ],
          ),

          // Full-Width Bottom Footer (Conditions + Expiry)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Divider(
                height: 14,
                thickness: 0.8,
                color: isDark ? AppColors.white12 : AppColors.slate100,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 3,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(minOrderText, style: metaStyle),
                  if (voucher.firstTimeOnly)
                    Text('• ${l10n.firstOrderOnly}', style: metaStyle),
                  if (showExtendedMeta && voucher.perUserLimit > 0)
                    Text(
                      '• ${voucher.perUserLimit} ${voucher.perUserLimit == 1 ? 'use' : 'uses'}/shopper',
                      style: metaStyle,
                    ),
                  if (showExtendedMeta &&
                      voucher.maxUses > 0 &&
                      voucher.usesRemaining >= 0)
                    Text(
                      '• ${voucher.usesRemaining}/${voucher.maxUses} left',
                      style: metaStyle,
                    ),
                  if (expiryText != null)
                    Text.rich(
                      TextSpan(
                        children: [
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 3),
                              child: Icon(
                                Icons.schedule_rounded,
                                size: 11,
                                color: isExpired
                                    ? AppColors.errorDeep
                                    : (isDark
                                          ? AppColors.white60
                                          : AppColors.slate500),
                              ),
                            ),
                          ),
                          TextSpan(
                            text: expiryText,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: isExpired
                                  ? AppColors.errorDeep
                                  : (isDark
                                        ? AppColors.white70
                                        : AppColors.slate500),
                              fontWeight: isExpired
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shared responsive layout for voucher cards across Home Screen and Storefront.
///
/// - On mobile (`< 640px`): a full-width card when 1 voucher exists, or a
///   left-aligned uniform-height horizontal rail showing ~86% card width when
///   multiple exist.
/// - On tablet/desktop (`>= 640px`): equal-height cards spanning 100% of the
///   available width (`1`, `2`, or `3` columns) with no empty right-hand gap.
class ResponsiveVoucherCollection extends StatelessWidget {
  final List<Voucher> vouchers;
  final Set<String> claimedVoucherIds;
  final bool showShopName;
  final bool showToastOnCopy;
  final bool singleRowOnWide;
  final String? copyLabel;
  final String? copiedLabel;
  final ValueChanged<Voucher> onVoucherCopied;

  const ResponsiveVoucherCollection({
    super.key,
    required this.vouchers,
    required this.claimedVoucherIds,
    required this.onVoucherCopied,
    this.showShopName = true,
    this.showToastOnCopy = false,
    this.singleRowOnWide = false,
    this.copyLabel,
    this.copiedLabel,
  });

  @override
  Widget build(BuildContext context) {
    if (vouchers.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final availWidth = math.max(0.0, constraints.maxWidth - 32);

        if (constraints.maxWidth < 640) {
          if (vouchers.length == 1) {
            final v = vouchers.first;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: StoreVoucherCard(
                voucher: v,
                width: availWidth,
                isCopied: claimedVoucherIds.contains(v.id),
                showShopName: showShopName,
                showExtendedMeta: true,
                showToastOnCopy: showToastOnCopy,
                copyLabel: copyLabel,
                copiedLabel: copiedLabel,
                onCopied: () => onVoucherCopied(v),
              ),
            );
          }

          final mobileCardWidth = (availWidth * 0.86).clamp(280.0, 340.0);
          return Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < vouchers.length; i++) ...[
                      if (i > 0) AppSpacing.h12,
                      StoreVoucherCard(
                        voucher: vouchers[i],
                        width: mobileCardWidth,
                        isCopied: claimedVoucherIds.contains(vouchers[i].id),
                        showShopName: showShopName,
                        showExtendedMeta: true,
                        showToastOnCopy: showToastOnCopy,
                        copyLabel: copyLabel,
                        copiedLabel: copiedLabel,
                        onCopied: () => onVoucherCopied(vouchers[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }

        final maxCols = availWidth >= 1020 ? 3 : 2;
        if (singleRowOnWide) {
          final cols = math.min(vouchers.length, maxCols);
          final cardWidth = (availWidth - (cols - 1) * 12) / cols;
          return Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < vouchers.length; i++) ...[
                      if (i > 0) AppSpacing.h12,
                      StoreVoucherCard(
                        voucher: vouchers[i],
                        width: cardWidth,
                        isCopied: claimedVoucherIds.contains(vouchers[i].id),
                        showShopName: showShopName,
                        showExtendedMeta: true,
                        showToastOnCopy: showToastOnCopy,
                        copyLabel: copyLabel,
                        copiedLabel: copiedLabel,
                        onCopied: () => onVoucherCopied(vouchers[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }

        final cols = vouchers.length == 4
            ? 2
            : math.min(vouchers.length, maxCols);
        final rows = <List<Voucher>>[];
        for (var i = 0; i < vouchers.length; i += cols) {
          rows.add(vouchers.sublist(i, math.min(i + cols, vouchers.length)));
        }

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var r = 0; r < rows.length; r++) ...[
                if (r > 0) AppSpacing.v12,
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var c = 0; c < cols; c++) ...[
                        if (c > 0) AppSpacing.h12,
                        Expanded(
                          child: c < rows[r].length
                              ? StoreVoucherCard(
                                  voucher: rows[r][c],
                                  isCopied: claimedVoucherIds.contains(
                                    rows[r][c].id,
                                  ),
                                  showShopName: showShopName,
                                  showExtendedMeta: true,
                                  showToastOnCopy: showToastOnCopy,
                                  copyLabel: copyLabel,
                                  copiedLabel: copiedLabel,
                                  onCopied: () => onVoucherCopied(rows[r][c]),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
