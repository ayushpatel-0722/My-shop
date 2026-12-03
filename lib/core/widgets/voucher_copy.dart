import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Copies a voucher code to the clipboard. Returns whether it was copied, so
/// the caller can show its own inline "COPIED" state only after a copy that
/// worked. It shows no message of its own (no toast, no snackbar).
Future<bool> copyVoucherCode(BuildContext context, String code) async {
  try {
    await Clipboard.setData(ClipboardData(text: code));
    return true;
  } catch (_) {
    return false;
  }
}
