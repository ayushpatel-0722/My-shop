import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../domain/quantity_validator.dart';

/// Modal dialog allowing shoppers to manually enter a product quantity with validation.
class QuantityInputDialog extends StatefulWidget {
  final int initialQuantity;
  final int minQuantity;
  final int? maxStock;
  final String? productName;

  const QuantityInputDialog({
    super.key,
    required this.initialQuantity,
    required this.minQuantity,
    this.maxStock,
    this.productName,
  });

  /// Opens the dialog and returns the updated quantity, or null if cancelled.
  static Future<int?> show({
    required BuildContext context,
    required int initialQuantity,
    required int minQuantity,
    int? maxStock,
    String? productName,
  }) {
    return showDialog<int>(
      context: context,
      builder: (ctx) => QuantityInputDialog(
        initialQuantity: initialQuantity,
        minQuantity: minQuantity,
        maxStock: maxStock,
        productName: productName,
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
                    color: isDark ? Colors.white70 : const Color(0xFF334155),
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
                color: isDark
                    ? const Color(0xFF1E293B)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Minimum order: $effectiveMin unit${effectiveMin == 1 ? '' : 's'}'
                      '${widget.maxStock != null ? ' • Available: ${widget.maxStock}' : ''}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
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
                suffixText: 'units',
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
