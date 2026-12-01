import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/widgets/app_toast.dart';

/// Copies a voucher code to the clipboard and tells the shopper, once, only
/// when it really was copied. Returns whether the copy worked; nothing is
/// shown when it fails.
Future<bool> copyVoucherCode(BuildContext context, String code) async {
  final messenger = ScaffoldMessenger.of(context);
  final message = AppLocalizations.of(context).voucherCodeCopiedSuccessfully;
  try {
    await Clipboard.setData(ClipboardData(text: code));
  } catch (_) {
    return false;
  }
  // One message at a time: a quick second tap replaces it, never stacks.
  messenger
    ..hideCurrentSnackBar()
    ..showAppToast(
      SnackBar(
        key: const Key('voucher-copied-toast'),
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: AppColors.white,
              size: 18,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(message)),
          ],
        ),
        backgroundColor: AppColors.success,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  return true;
}
