import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../core/domain/order_pricing.dart' show roundMoney;
import '../../../../core/domain/product_pricing.dart';
import '../../../../core/models/product.dart';
import '../../../../core/utils/formatters.dart';

enum _TierInputSource { price, percent }

class _TierRowState {
  final TextEditingController qtyCtrl;
  final TextEditingController discountPriceCtrl;
  final TextEditingController discountPercentCtrl;
  int minQty;
  double discountPrice;
  double discountPercent;
  _TierInputSource lastSource;

  _TierRowState({
    required this.minQty,
    required this.discountPrice,
    required this.discountPercent,
    this.lastSource = _TierInputSource.price,
  }) : qtyCtrl = TextEditingController(text: minQty > 0 ? '$minQty' : ''),
       discountPriceCtrl = TextEditingController(
         text: discountPrice > 0 ? _formatNumber(discountPrice) : '',
       ),
       discountPercentCtrl = TextEditingController(
         text: _formatPercentText(discountPercent),
       );

  static String _formatPercentText(double pct) {
    if (pct.isNaN || pct.isInfinite) return '0';
    final clamped = pct < 0 ? 0.0 : pct;
    if ((clamped - clamped.roundToDouble()).abs() < 1e-4) {
      return '${clamped.round()}';
    }
    return clamped.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  static String _formatNumber(double val) {
    if (val.isNaN || val.isInfinite) return '';
    final rounded = roundMoney(val);
    if ((rounded - rounded.roundToDouble()).abs() < 1e-4) {
      return '${rounded.round()}';
    }
    return rounded.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  void dispose() {
    qtyCtrl.dispose();
    discountPriceCtrl.dispose();
    discountPercentCtrl.dispose();
  }
}

/// Interactive two-way editor for quantity-based bulk discount tiers inside
/// the Admin product create/edit form.
///
/// For each tier:
/// - **Unit (Quantity)**: Editable
/// - **Actual Price**: Read-only (`Original Price × Quantity`)
/// - **Actual Discounted Price**: Read-only (`Selling Price × Quantity`), also
///   the maximum allowed Discount Price
/// - **Discount Price**: Editable — updating immediately recalculates Discount %
/// - **Discount %**: Editable — updating immediately recalculates Discount Price
class QuantityDiscountTiersEditor extends StatefulWidget {
  final double baseOriginalPrice;
  final double baseSellingPrice;
  final String unitType;
  final List<ProductDiscountTier> initialTiers;
  final String symbol;
  final void Function(
    List<ProductDiscountTier> tiers,
    DiscountTierValidationResult validation,
  )
  onChanged;

  const QuantityDiscountTiersEditor({
    super.key,
    required this.baseOriginalPrice,
    required this.baseSellingPrice,
    required this.unitType,
    required this.initialTiers,
    required this.onChanged,
    this.symbol = '₹',
  });

  @override
  State<QuantityDiscountTiersEditor> createState() =>
      _QuantityDiscountTiersEditorState();
}

class _QuantityDiscountTiersEditorState
    extends State<QuantityDiscountTiersEditor> {
  final List<_TierRowState> _rows = <_TierRowState>[];
  DiscountTierValidationResult _validation =
      const DiscountTierValidationResult.valid();
  bool _isSyncing = false;

  @override
  void initState() {
    super.initState();
    _hydrateRows(widget.initialTiers);
    _validation = _computeValidation();
  }

  void _hydrateRows(List<ProductDiscountTier> tiers) {
    for (final tier in tiers) {
      final resolvedPrice = tier.discountPrice > 0
          ? tier.discountPrice
          : tier.discountedTotalFor(widget.baseOriginalPrice);
      final actual = _actualPriceFor(tier.minQty);
      final resolvedPct = actual > 0 && resolvedPrice > 0
          ? ProductPricing.discountPercentFromPrice(
              actualPrice: actual,
              discountPrice: resolvedPrice,
            )
          : tier.discountPercent;
      _rows.add(
        _TierRowState(
          minQty: tier.minQty,
          discountPrice: resolvedPrice,
          discountPercent: resolvedPct,
          lastSource: tier.discountPrice > 0
              ? _TierInputSource.price
              : _TierInputSource.percent,
        ),
      );
    }
  }

  @override
  void didUpdateWidget(covariant QuantityDiscountTiersEditor oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.initialTiers != oldWidget.initialTiers &&
        _rows.isEmpty &&
        widget.initialTiers.isNotEmpty) {
      _hydrateRows(widget.initialTiers);
    }

    final originalChanged =
        (oldWidget.baseOriginalPrice - widget.baseOriginalPrice).abs() > 1e-6;
    final sellingChanged =
        (oldWidget.baseSellingPrice - widget.baseSellingPrice).abs() > 1e-6;

    if (originalChanged || sellingChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (originalChanged) {
          for (final row in _rows) {
            _recalculateDependentField(row);
          }
        }
        final updatedValidation = _computeValidation();
        setState(() {
          _validation = updatedValidation;
        });
        widget.onChanged(_buildTiers(), updatedValidation);
      });
    }
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  double get _effectiveBaseSelling {
    if (widget.baseOriginalPrice > 0 &&
        widget.baseSellingPrice > 0 &&
        widget.baseSellingPrice < widget.baseOriginalPrice) {
      return widget.baseSellingPrice;
    }
    return widget.baseOriginalPrice;
  }

  double _actualPriceFor(int qty) {
    if (widget.baseOriginalPrice <= 0 || qty <= 0) return 0;
    return roundMoney(widget.baseOriginalPrice * qty);
  }

  double _actualDiscountedPriceFor(int qty) {
    if (_effectiveBaseSelling <= 0 || qty <= 0) return 0;
    return roundMoney(_effectiveBaseSelling * qty);
  }

  void _setControllerText(TextEditingController ctrl, String text) {
    if (ctrl.text == text) return;
    _isSyncing = true;
    try {
      ctrl.text = text;
    } finally {
      _isSyncing = false;
    }
  }

  void _recalculateDependentField(_TierRowState row) {
    final actual = _actualPriceFor(row.minQty);
    if (actual <= 0) return;

    if (row.lastSource == _TierInputSource.percent) {
      final newPrice = ProductPricing.discountPriceFromPercent(
        actualPrice: actual,
        discountPercent: row.discountPercent,
      );
      row.discountPrice = newPrice;
      _setControllerText(
        row.discountPriceCtrl,
        _TierRowState._formatNumber(newPrice),
      );
    } else if (row.discountPrice > 0) {
      final newPct = ProductPricing.discountPercentFromPrice(
        actualPrice: actual,
        discountPrice: row.discountPrice,
      );
      row.discountPercent = newPct;
      _setControllerText(
        row.discountPercentCtrl,
        _TierRowState._formatPercentText(newPct),
      );
    }
  }

  List<ProductDiscountTier> _buildTiers() => [
    for (final row in _rows)
      ProductDiscountTier(
        minQty: row.minQty,
        discountPrice: roundMoney(row.discountPrice),
        discountPercent: ProductPricing.normalizeTierPercent(
          row.discountPercent,
        ),
      ),
  ];

  DiscountTierValidationResult _computeValidation() {
    if (_rows.isEmpty) return const DiscountTierValidationResult.valid();

    final rawErrors = <int, String>{};
    final tiers = <ProductDiscountTier>[];
    final enteredPrices = <double?>[];

    for (var i = 0; i < _rows.length; i++) {
      final row = _rows[i];
      final parsedQty = int.tryParse(row.qtyCtrl.text.trim());
      final parsedPrice = double.tryParse(row.discountPriceCtrl.text.trim());
      final parsedPct = double.tryParse(row.discountPercentCtrl.text.trim());

      final qty = parsedQty ?? 0;
      final price = parsedPrice ?? 0;
      final pct = parsedPct ?? row.discountPercent;

      tiers.add(
        ProductDiscountTier(
          minQty: qty,
          discountPrice: price,
          discountPercent: ProductPricing.normalizeTierPercent(pct),
        ),
      );
      enteredPrices.add(parsedPrice);

      if (parsedQty == null) {
        rawErrors[i] = 'Enter a valid purchase quantity greater than 1.';
      } else if (row.lastSource == _TierInputSource.percent &&
          parsedPct == null) {
        rawErrors[i] = 'Enter a valid discount percentage.';
      } else if (row.lastSource == _TierInputSource.percent &&
          parsedPct != null &&
          parsedPct < 0) {
        rawErrors[i] = 'Discount percentage cannot be negative.';
      } else if (row.lastSource == _TierInputSource.percent &&
          parsedPct != null &&
          parsedPct >= 100) {
        rawErrors[i] = 'Discount percentage must be less than 100%.';
      } else if (parsedPrice == null) {
        rawErrors[i] = 'Enter a valid discount price.';
      }
    }

    final domainValidation = ProductPricing.validateDiscountTiers(
      baseOriginalPrice: widget.baseOriginalPrice,
      baseSellingPrice: widget.baseSellingPrice,
      tiers: tiers,
      enteredDiscountPrices: enteredPrices,
    );

    if (rawErrors.isEmpty) return domainValidation;

    final merged = <int, String>{...domainValidation.tierErrors, ...rawErrors};
    return DiscountTierValidationResult(
      tierErrors: merged,
      generalError: domainValidation.generalError ?? rawErrors.values.first,
    );
  }

  void _emitState() {
    setState(() {
      _validation = _computeValidation();
    });
    widget.onChanged(_buildTiers(), _validation);
  }

  void _addTier() {
    final maxExistingQty = _rows.isEmpty
        ? 0
        : _rows.map((r) => r.minQty).fold<int>(0, math.max);
    final nextQty = maxExistingQty >= 10 ? maxExistingQty + 10 : 10;

    final basePct = ProductPricing.exactDiscountPercent(
      originalPrice: widget.baseOriginalPrice,
      sellingPrice: widget.baseSellingPrice,
    );
    var defaultPct = basePct;
    for (final row in _rows) {
      final actual = _actualPriceFor(row.minQty);
      final pct = actual > 0
          ? ProductPricing.discountPercentFromPrice(
              actualPrice: actual,
              discountPrice: row.discountPrice,
            )
          : row.discountPercent;
      if (pct > defaultPct && pct < 100) {
        defaultPct = pct;
      }
    }

    final actualPrice = _actualPriceFor(nextQty);
    final actualDiscounted = _actualDiscountedPriceFor(nextQty);
    var defaultPrice = 0.0;
    if (actualPrice > 0) {
      if ((defaultPct - basePct).abs() < 1e-6 && actualDiscounted > 0) {
        defaultPrice = actualDiscounted;
      } else {
        defaultPrice = ProductPricing.discountPriceFromPercent(
          actualPrice: actualPrice,
          discountPercent: defaultPct,
        );
        if (actualDiscounted > 0 && defaultPrice > actualDiscounted) {
          defaultPrice = actualDiscounted;
        }
      }
    }

    setState(() {
      _rows.add(
        _TierRowState(
          minQty: nextQty,
          discountPrice: defaultPrice,
          discountPercent: actualPrice > 0 && defaultPrice > 0
              ? ProductPricing.discountPercentFromPrice(
                  actualPrice: actualPrice,
                  discountPrice: defaultPrice,
                )
              : ProductPricing.normalizeTierPercent(defaultPct),
        ),
      );
      _validation = _computeValidation();
    });
    widget.onChanged(_buildTiers(), _validation);
  }

  void _removeTier(int index) {
    final removed = _rows.removeAt(index);
    removed.dispose();
    _emitState();
  }

  void _onQtyChanged(int index, String value) {
    if (_isSyncing) return;
    final row = _rows[index];
    row.minQty = int.tryParse(value.trim()) ?? 0;
    _recalculateDependentField(row);
    _emitState();
  }

  void _onDiscountPriceChanged(int index, String value) {
    if (_isSyncing) return;
    final row = _rows[index];
    row.lastSource = _TierInputSource.price;
    final entered = double.tryParse(value.trim());
    row.discountPrice = entered ?? 0;

    final actual = _actualPriceFor(row.minQty);
    if (entered != null && actual > 0) {
      final newPct = ProductPricing.discountPercentFromPrice(
        actualPrice: actual,
        discountPrice: entered,
      );
      row.discountPercent = newPct;
      _setControllerText(
        row.discountPercentCtrl,
        _TierRowState._formatPercentText(newPct),
      );
    }
    _emitState();
  }

  void _onDiscountPercentChanged(int index, String value) {
    if (_isSyncing) return;
    final row = _rows[index];
    row.lastSource = _TierInputSource.percent;
    final parsed = double.tryParse(value.trim());
    if (parsed != null) {
      row.discountPercent = parsed;
      final actual = _actualPriceFor(row.minQty);
      if (actual > 0) {
        final newPrice = ProductPricing.discountPriceFromPercent(
          actualPrice: actual,
          discountPercent: parsed,
        );
        row.discountPrice = newPrice;
        _setControllerText(
          row.discountPriceCtrl,
          _TierRowState._formatNumber(newPrice),
        );
      }
    }
    _emitState();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseOriginal = widget.baseOriginalPrice;
    final baseEffectiveSelling = _effectiveBaseSelling;
    final basePct = ProductPricing.exactDiscountPercent(
      originalPrice: baseOriginal,
      sellingPrice: widget.baseSellingPrice,
    );
    final singularUnit = CartUnit.singularUnitType(widget.unitType);
    final pluralUnit = CartUnit.formatUnitType(widget.unitType);

    return Container(
      key: const Key('quantity-discount-tiers-section'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _validation.hasErrors
              ? AppColors.red.shade400
              : theme.dividerColor.withValues(alpha: 0.4),
        ),
        color: _validation.hasErrors
            ? AppColors.red.withValues(alpha: 0.03)
            : theme.colorScheme.surfaceContainerLowest,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.trending_up,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              AppSpacing.h8,
              Expanded(
                child: Text(
                  'Quantity Discount Tiers',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('add-discount-tier-btn'),
                onPressed: _addTier,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Tier'),
              ),
            ],
          ),
          AppSpacing.v6,
          Text(
            baseOriginal > 0
                ? 'Base (1 $singularUnit): MRP ${formatCurrency(baseOriginal, symbol: widget.symbol)} '
                      '• Selling ${formatCurrency(baseEffectiveSelling, symbol: widget.symbol)} '
                      '(${_TierRowState._formatPercentText(basePct)}% OFF). '
                      'Enter either Discount Price or Discount % — both stay synced. '
                      'Discount Price must not exceed Actual Discounted Price, and Discount % cannot decrease for higher quantities.'
                : 'Enter MRP / Original Price above to auto-calculate Actual Price per tier.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.75),
            ),
          ),
          if (_validation.hasErrors && _validation.generalError != null) ...[
            AppSpacing.v10,
            Container(
              key: const Key('discount-tier-summary-error'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.red.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.red.shade300),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 16,
                    color: AppColors.red.shade700,
                  ),
                  AppSpacing.h8,
                  Expanded(
                    child: Text(
                      _validation.generalError!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.red.shade700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_rows.isEmpty) ...[
            AppSpacing.v10,
            Text(
              'No bulk discount tiers configured. Tap "Add Tier" to set tiered discounts by $pluralUnit.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.grey,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
          for (var i = 0; i < _rows.length; i++) ...[
            AppSpacing.v10,
            _buildRow(context, i, _rows[i], pluralUnit),
          ],
        ],
      ),
    );
  }

  Widget _buildRow(
    BuildContext context,
    int index,
    _TierRowState row,
    String pluralUnit,
  ) {
    final rowError = _validation.errorForIndex(index);
    final hasError = rowError != null;
    final actualTotal = _actualPriceFor(row.minQty);
    final actualDiscountedTotal = _actualDiscountedPriceFor(row.minQty);

    final actualText = actualTotal > 0
        ? formatCurrency(actualTotal, symbol: widget.symbol)
        : '—';
    final actualDiscountedText = actualDiscountedTotal > 0
        ? formatCurrency(actualDiscountedTotal, symbol: widget.symbol)
        : '—';

    final errorBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: AppColors.red.shade600, width: 1.5),
    );

    final qtyField = TextFormField(
      key: Key('discount-tier-qty-$index'),
      controller: row.qtyCtrl,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (v) => _onQtyChanged(index, v),
      decoration: InputDecoration(
        labelText: 'Unit ($pluralUnit)',
        isDense: true,
        enabledBorder: hasError ? errorBorder : null,
        focusedBorder: hasError ? errorBorder : null,
      ),
    );

    final actualField = InputDecorator(
      key: Key('discount-tier-actual-$index'),
      decoration: const InputDecoration(
        labelText: 'Actual Price',
        isDense: true,
        filled: true,
      ),
      child: Text(
        actualText,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.grey.shade700,
        ),
      ),
    );

    final actualDiscountedField = InputDecorator(
      key: Key('discount-tier-actual-discounted-$index'),
      decoration: const InputDecoration(
        labelText: 'Actual Discounted Price',
        isDense: true,
        filled: true,
      ),
      child: Text(
        actualDiscountedText,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.grey.shade700,
        ),
      ),
    );

    final priceField = TextFormField(
      key: Key('discount-tier-price-$index'),
      controller: row.discountPriceCtrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: (v) => _onDiscountPriceChanged(index, v),
      decoration: InputDecoration(
        labelText: 'Discount Price (${widget.symbol})',
        isDense: true,
        enabledBorder: hasError ? errorBorder : null,
        focusedBorder: hasError ? errorBorder : null,
      ),
    );

    final pctField = TextFormField(
      key: Key('discount-tier-pct-$index'),
      controller: row.discountPercentCtrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: (v) => _onDiscountPercentChanged(index, v),
      decoration: InputDecoration(
        labelText: 'Discount %',
        suffixText: '%',
        isDense: true,
        enabledBorder: hasError ? errorBorder : null,
        focusedBorder: hasError ? errorBorder : null,
      ),
    );

    final removeBtn = IconButton(
      key: Key('remove-discount-tier-$index'),
      tooltip: 'Remove tier',
      onPressed: () => _removeTier(index),
      icon: Icon(Icons.delete_outline, color: AppColors.red.shade600, size: 20),
    );

    return Container(
      key: Key('discount-tier-row-$index'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: hasError
            ? AppColors.red.withValues(alpha: 0.06)
            : Theme.of(context).colorScheme.surface,
        border: Border.all(
          color: hasError
              ? AppColors.red.shade500
              : Theme.of(context).dividerColor.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 720;
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(flex: 2, child: qtyField),
                    AppSpacing.h8,
                    Expanded(flex: 3, child: actualField),
                    AppSpacing.h8,
                    Expanded(flex: 3, child: actualDiscountedField),
                    AppSpacing.h8,
                    Expanded(flex: 3, child: priceField),
                    AppSpacing.h8,
                    Expanded(flex: 2, child: pctField),
                    AppSpacing.h4,
                    removeBtn,
                  ],
                );
              }
              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: qtyField),
                      AppSpacing.h8,
                      Expanded(child: actualField),
                      removeBtn,
                    ],
                  ),
                  AppSpacing.v8,
                  Row(
                    children: [
                      Expanded(flex: 3, child: actualDiscountedField),
                      AppSpacing.h8,
                      Expanded(flex: 3, child: priceField),
                      AppSpacing.h8,
                      Expanded(flex: 2, child: pctField),
                    ],
                  ),
                ],
              );
            },
          ),
          if (hasError) ...[
            AppSpacing.v6,
            Text(
              rowError,
              key: Key('discount-tier-error-$index'),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.red.shade700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
