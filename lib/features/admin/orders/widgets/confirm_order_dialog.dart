import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/l10n/app_localizations.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../core/models/order.dart';
import '../../../../core/services/service_locator.dart';

/// Shared Pending -> Confirmed dialog allowing the admin to pick an
/// Expected Delivery Date before confirming [order].
///
/// Closes only after [onConfirm] succeeds; keeps the dialog open with an
/// inline error message if [onConfirm] throws.
Future<bool> showConfirmOrderDialog(
  BuildContext context, {
  required Order order,
  required Future<void> Function(DateTime expectedDeliveryDate) onConfirm,
}) async {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  var selectedDate = today.add(const Duration(days: 1));
  var userEditedDate = false;
  var submitting = false;
  String? errorMsg;

  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        if (!userEditedDate && order.companyId.isNotEmpty) {
          repo.company(order.companyId).then((company) {
            if (company == null || userEditedDate || !ctx.mounted) return;
            final days = company.deliveryMinutes > 0
                ? (company.deliveryMinutes / 1440).round().clamp(1, 365)
                : 1;
            final computed = today.add(Duration(days: days));
            if (computed != selectedDate) {
              setDialogState(() => selectedDate = computed);
            }
          });
        }

        return AlertDialog(
          title: const Text('Confirm Order'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Order ${order.reference}${order.customerName.isNotEmpty ? " · ${order.customerName}" : ""}${order.companyName.isNotEmpty ? " (${order.companyName})" : ""}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
                AppSpacing.v14,
                const Text(
                  'Expected Delivery Date',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                AppSpacing.v6,
                InkWell(
                  key: const Key('confirm-expected-delivery-date-field'),
                  onTap: submitting
                      ? null
                      : () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: selectedDate.isBefore(today)
                                ? today
                                : selectedDate,
                            firstDate: today,
                            lastDate: today.add(const Duration(days: 365)),
                          );
                          if (picked != null && ctx.mounted) {
                            setDialogState(() {
                              userEditedDate = true;
                              selectedDate = DateTime(
                                picked.year,
                                picked.month,
                                picked.day,
                              );
                              errorMsg = null;
                            });
                          }
                        },
                  borderRadius: BorderRadius.circular(8),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                    ),
                    child: Text(
                      DateFormat('EEE, dd MMM yyyy').format(selectedDate),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                ),
                if (errorMsg != null) ...[
                  AppSpacing.v10,
                  Text(
                    errorMsg!,
                    style: const TextStyle(
                      color: AppColors.danger,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.green.shade700,
              ),
              onPressed: submitting
                  ? null
                  : () async {
                      if (selectedDate.isBefore(today)) {
                        setDialogState(() {
                          errorMsg = 'Expected delivery date cannot be earlier than today.';
                        });
                        return;
                      }
                      setDialogState(() {
                        submitting = true;
                        errorMsg = null;
                      });
                      try {
                        await onConfirm(selectedDate);
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        if (ctx.mounted) {
                          setDialogState(() {
                            submitting = false;
                            errorMsg = AppLocalizations.of(ctx)
                                .couldNotUpdateOrder('$e');
                          });
                        }
                      }
                    },
              child: submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.white,
                      ),
                    )
                  : const Text('Confirm'),
            ),
          ],
        );
      },
    ),
  );

  return confirmed == true;
}
