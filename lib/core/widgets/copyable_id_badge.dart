import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/app_toast.dart';

/// Small monospace chip showing a document id; tapping copies it.
///
/// Used by the admin product / category / order lists. The id is the handle
/// support and deep links use, so it has to be copyable on every platform
/// (including web, where long-press selection is unavailable).
class CopyableIdBadge extends StatelessWidget {
  final String id;

  /// Noun used in the tooltip and snack bar, e.g. `Product`.
  ///
  /// Defaults to the localized `ID` label (resolved in [build] because
  /// default parameter values must be compile-time constants).
  final String? label;

  const CopyableIdBadge({super.key, required this.id, this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = this.label ?? AppLocalizations.of(context).id2;
    return Tooltip(
      message: AppLocalizations.of(context).copyId(label),
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () {
          Clipboard.setData(ClipboardData(text: id));
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showAppToast(
            SnackBar(
              content: Text(
                AppLocalizations.of(context).idCopiedToClipboard(label, id),
              ),
              duration: const Duration(seconds: 2),
              behavior: SnackBarBehavior.floating,
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.5,
            ),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  AppLocalizations.of(context).id(id),
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w500,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              AppSpacing.h4,
              Icon(
                Icons.copy_rounded,
                size: 12,
                color: theme.colorScheme.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
