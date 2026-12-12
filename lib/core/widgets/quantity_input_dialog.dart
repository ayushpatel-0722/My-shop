import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../domain/quantity_validator.dart';

/// Modal dialog allowing shoppers to manually enter a product quantity with validation.
class QuantityInputDialog extends StatefulWidget {
  final int initialQuantity;
  final int minQuantity;
  final int? maxStock;
  final String? productName;
  final String? unitLabel;

  const QuantityInputDialog({
    super.key,
    required this.initialQuantity,
    required this.minQuantity,
    this.maxStock,
    this.productName,
    this.unitLabel,
  });

  /// Opens the dialog and returns the updated quantity, or null if cancelled.
  static Future<int?> show({
    required BuildContext context,
    required int initialQuantity,
    required int minQuantity,
    int? maxStock,
    String? productName,
    String? unitLabel,
  }) {
    return showDialog<int>(
      context: context,
      builder: (ctx) => QuantityInputDialog(
        initialQuantity: initialQuantity,
        minQuantity: minQuantity,
        maxStock: maxStock,
        productName: productName,
        unitLabel: unitLabel,
      ),
    );
  }

  @override
  State<QuantityInputDialog> createState() => _QuantityInputDialogState();
}

class _QuantityInputDialogState extends State<QuantityInputDialog> {
  late final TextEditingController _controller;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.initialQuantity}');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _apply() {
    final result = QuantityValidator.parseAndValidate(
      _controller.text,
      minQuantity: widget.minQuantity,
      maxStock: widget.maxStock,
    );

    if (result.error != null) {
      setState(() {
        _errorMessage = result.error;
      });
      return;
    }

    Navigator.of(context).pop(result.quantity);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final effectiveMin = widget.minQuantity > 0 ? widget.minQuantity : 1;
    final trimmedUnit = widget.unitLabel?.trim() ?? '';
    final isDark = theme.brightness == Brightness.dark;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        widget.productName != null && widget.productName!.isNotEmpty
            ? 'Enter Quantity'
            : 'Select Quantity',
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.bold,
          fontSize: 18,
        ),
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.productName != null && widget.productName!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  widget.productName!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: isDark ? AppColors.white70 : AppColors.slate700,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: isDark ? AppColors.slate800 : AppColors.slate100,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark ? AppColors.slate700 : AppColors.slate300,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  AppSpacing.h8,
                  Expanded(
                    child: Text(
                      'Minimum order: $effectiveMin unit${effectiveMin == 1 ? '' : 's'}'
                      '${widget.maxStock != null ? ' • Available: ${widget.maxStock}' : ''}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: isDark
                            ? AppColors.white
                            : const Color(0xFF0F172A),
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            AppSpacing.v16,
            TextField(
              key: const Key('quantity-input-field'),
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                labelText: 'Quantity',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                errorText: _errorMessage,
                errorMaxLines: 4,
                errorStyle: TextStyle(
                  color: theme.colorScheme.error,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  height: 1.25,
                ),
                suffixText: trimmedUnit.isNotEmpty ? trimmedUnit : 'units',
                suffixStyle: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
              onChanged: (_) {
                if (_errorMessage != null) {
                  setState(() {
                    _errorMessage = null;
                  });
                }
              },
              onSubmitted: (_) => _apply(),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      actions: [
        TextButton(
          key: const Key('quantity-dialog-cancel-button'),
          style: TextButton.styleFrom(
            foregroundColor: theme.colorScheme.primary,
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
          ),
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('quantity-dialog-apply-button'),
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.primary,
            foregroundColor: theme.colorScheme.onPrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
          ),
          onPressed: _apply,
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
