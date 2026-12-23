import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:uuid/uuid.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/routes/app_router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/config/environment.dart';
import '../../../core/domain/addon_rules.dart';
import '../../../core/domain/product_limits.dart';
import '../../../core/domain/product_pricing.dart';
import '../../../core/models/product.dart';
import '../../../core/models/product_addon.dart';
import '../../../core/services/admin_company_name.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/qr_deep_link_service.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/services/supabase_storage_service.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/modern_button.dart';
import '../../../core/widgets/modern_card.dart';
import '../../../core/widgets/product_image_manager.dart';
import '../../../core/widgets/submission_loading_overlay.dart';
import '../../reviews/widgets/product_reviews_list.dart';
import '../qr/widgets/entity_qr_dialog.dart';
import 'widgets/addons_editor.dart';
import 'widgets/plan_limit_dialog.dart';
import 'widgets/quantity_discount_tiers_editor.dart';
import 'widgets/structured_content_editors.dart';

/// Full-screen form for creating and editing a Product with Dynamic Variant Generation.
///
/// Features:
/// - Step 1: Basic Information (Title, Rich Bullet Description)
/// - Step 2: Media Upload (URL gallery, Hero/Main image badge, reordering, deletion)
/// - Step 3: Pricing & Base Inventory (MRP, Selling Price with live % OFF pill, Base SKU, Stock Count / Unlimited / Finished)
/// - Step 4: Dynamic Variants Architecture (Custom Option Types, Cartesian Product Matrix Generator)
/// - Step 5: Specifications & Policies (Key-Value custom specs list, Return & Delivery policy)
class AdminAddProductScreen extends StatefulWidget {
  final Product? product;
  final String? productId;

  const AdminAddProductScreen({super.key, this.product, this.productId});

  @override
  State<AdminAddProductScreen> createState() => _AdminAddProductScreenState();
}

class _AdminAddProductScreenState extends State<AdminAddProductScreen> {
  final _formKey = GlobalKey<FormState>();

  // Step 1: Basic Info Controllers
  final _nameCtrl = TextEditingController();

  // Structured content (Flipkart style): N highlight rows + N detail sections.
  List<HighlightItem> _highlights = <HighlightItem>[];
  List<DetailSection> _allDetails = <DetailSection>[];
  bool _contentShowErrors = false;

  // Step 2: Media Controllers
  final List<String> _images = [];
  final List<String> _originalImages = [];
  List<ProductMediaItem> _mediaItems = [];
  bool _isUploadingImages = false;
  double? _uploadProgress;
  String? _uploadStatusText;

  // Step 3: Pricing & Base Inventory Controllers
  final _priceCtrl = TextEditingController();
  final _discountPriceCtrl = TextEditingController();
  final _baseSkuCtrl = TextEditingController();
  final _colorCtrl = TextEditingController();
  final _unitTypeCtrl = TextEditingController(text: 'Unit');
  final _stockCtrl = TextEditingController(text: '10');
  final _minQtyCtrl = TextEditingController(text: '1');

  // Stock inventory mode: 'specific' | 'unlimited' | 'out_of_stock'
  String _stockMode = 'specific';

  // Step 4: Dynamic Options & Variants State
  final List<ProductOption> _options = [];
  final List<ProductVariant> _variants = [];

  // Add-ons: optional extras sold with the product, and how they are chosen.
  List<ProductAddOn> _addOns = <ProductAddOn>[];
  String _addOnSelection = AddOnSelectionType.checkbox;
  List<ProductDiscountTier> _discountTiers = <ProductDiscountTier>[];
  DiscountTierValidationResult _discountTierValidation =
      const DiscountTierValidationResult.valid();

  // Step 5: Specifications & Policies Controllers
  final List<MapEntry<TextEditingController, TextEditingController>>
  _specControllers = [];
  final _policyCtrl = TextEditingController();

  // Form State
  String _companyId = '';
  String _companyName = '';
  bool _isRecommended = false;
  bool _isPublished = true;
  bool _isSaving = false;
  bool _awaitingLimitPrompt = false;
  bool _isLoadingProduct = false;
  String? _loadedProductId;

  bool get isEditMode => widget.product != null || widget.productId != null;

  static const List<String> _quantityUnitTypes = CartUnit.quantityUnitTypes;

  /// Check whether all prerequisite primary product data is entered to enable variant configuration.
  bool get _isVariantSectionEnabled {
    final hasName = _nameCtrl.text.trim().isNotEmpty;
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0;
    final hasPrice = price > 0;
    final hasSku = _baseSkuCtrl.text.trim().isNotEmpty;

    return hasName && hasPrice && hasSku;
  }

  /// List of missing required fields before variant configuration can be unlocked.
  List<String> get _missingBaseFields {
    final missing = <String>[];
    if (_nameCtrl.text.trim().isEmpty) {
      missing.add(AppLocalizations.of(context).productTitle2);
    }
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0;
    if (price <= 0) missing.add(AppLocalizations.of(context).baseMrpPrice);
    if (_baseSkuCtrl.text.trim().isEmpty) {
      missing.add(AppLocalizations.of(context).baseSku);
    }
    return missing;
  }

  @override
  void initState() {
    super.initState();
    final adminCompanyId = AuthSession.currentUser?.companyId ?? '';
    final adminCompanyName = AuthSession.currentUser?.companyName ?? '';
    _companyId = adminCompanyId;
    _companyName = adminCompanyName;

    if (widget.product != null) {
      _initFromProduct(widget.product!);
    } else if (widget.productId != null && widget.productId!.isNotEmpty) {
      _loadProductById(widget.productId!);
    } else {
      _baseSkuCtrl.text =
          'PROD-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    }

    if (_companyId.isNotEmpty) {
      _loadCompanyDetails(_companyId);
    }
  }

  // --- Structured content: migration + legacy compatibility ---

  /// Old products carry `highlights` / `subDetails` as plain strings; split
  /// them into editable rows so the admin can fill in the titles.
  List<HighlightItem> _migrateHighlights(Product p) {
    if (p.highlights.isNotEmpty) {
      return [
        for (var i = 0; i < p.highlights.length; i++)
          p.highlights[i].copyWith(order: i),
      ];
    }
    final raw = p.subDetails.trim();
    if (raw.isEmpty) return <HighlightItem>[];
    final lines = raw
        .split(RegExp(r'\n|•|\u2022'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return [
      for (var i = 0; i < lines.length; i++)
        HighlightItem(
          id: 'h_mig_${DateTime.now().microsecondsSinceEpoch}_$i',
          title: '',
          value: lines[i],
          order: i,
        ),
    ];
  }

  /// Old products carry `description` / `details` as one string; fold it into
  /// a single "Description" text section when no structured data exists.
  List<DetailSection> _migrateAllDetails(Product p) {
    if (p.allDetails.isNotEmpty) {
      return [
        for (var i = 0; i < p.allDetails.length; i++)
          p.allDetails[i].copyWith(order: i),
      ];
    }
    final raw = p.details.trim();
    if (raw.isEmpty) return <DetailSection>[];
    return [
      DetailSection(
        id: 'd_mig_${DateTime.now().microsecondsSinceEpoch}',
        title: 'Description',
        type: DetailSectionType.text,
        text: raw,
        order: 0,
      ),
    ];
  }

  /// Legacy `description` string kept in sync until migration is confirmed.
  String _legacyDescription(List<DetailSection> sections) {
    for (final s in sections) {
      if (s.isText && s.title.trim().toLowerCase() == 'description') {
        return s.text.trim();
      }
    }
    for (final s in sections) {
      if (s.isText && s.text.trim().isNotEmpty) return s.text.trim();
    }
    return '';
  }

  /// Legacy `subDetails` string kept in sync until migration is confirmed.
  String _legacySubDetails(List<HighlightItem> rows) => rows
      .where((h) => h.value.trim().isNotEmpty)
      .map(
        (h) => h.title.trim().isEmpty
            ? h.value.trim()
            : '${h.title.trim()}: ${h.value.trim()}',
      )
      .join('\n');

  void _initFromProduct(Product p) {
    _loadedProductId = p.id;
    _nameCtrl.text = p.name;
    _highlights = _migrateHighlights(p);
    _allDetails = _migrateAllDetails(p);
    _baseSkuCtrl.text = p.sku.isNotEmpty
        ? p.sku
        : 'PROD-${p.id.isNotEmpty ? p.id : DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    _colorCtrl.text = p.color;
    _priceCtrl.text = p.amount > 0
        ? (p.amount == p.amount.roundToDouble()
              ? p.amount.toInt().toString()
              : p.amount.toString())
        : '';
    _discountPriceCtrl.text = p.discountAmt > 0
        ? (p.discountAmt == p.discountAmt.roundToDouble()
              ? p.discountAmt.toInt().toString()
              : p.discountAmt.toString())
        : '';
    final formattedUnit = CartUnit.formatUnitType(p.unitType);
    _unitTypeCtrl.text = _quantityUnitTypes.contains(formattedUnit)
        ? formattedUnit
        : 'Unit';
    _stockCtrl.text = p.stockQty.toString();
    _minQtyCtrl.text = (p.minimumQuantity > 0 ? p.minimumQuantity : 1)
        .toString();

    if (p.isUnlimitedStock) {
      _stockMode = 'unlimited';
    } else if (p.stockQty <= 0) {
      _stockMode = 'out_of_stock';
    } else {
      _stockMode = 'specific';
    }

    _isRecommended = p.isRecommended;
    _isPublished = p.isPublished;
    _policyCtrl.text = p.policy;
    if (p.companyId.isNotEmpty) {
      _companyId = p.companyId;
    }

    _images.clear();
    _images.addAll(p.images);
    _originalImages.clear();
    _originalImages.addAll(p.images);
    _mediaItems = p.images.map((u) => ProductMediaItem.url(u)).toList();

    _options.clear();
    _options.addAll(p.options);

    _variants.clear();
    _variants.addAll(p.variants);

    _addOns = List<ProductAddOn>.of(p.addOns);
    _addOnSelection = AddOnSelectionType.normalize(p.addOnSelection);
    _discountTiers = List<ProductDiscountTier>.of(p.discountTiers);
    _discountTierValidation = ProductPricing.validateDiscountTiers(
      baseOriginalPrice: p.amount,
      baseSellingPrice: p.discountAmt,
      tiers: _discountTiers,
    );

    for (final entry in _specControllers) {
      entry.key.dispose();
      entry.value.dispose();
    }
    _specControllers.clear();
    for (final spec in p.specifications) {
      _specControllers.add(
        MapEntry(
          TextEditingController(text: spec.key),
          TextEditingController(text: spec.value),
        ),
      );
    }
  }

  Future<void> _loadProductById(String id) async {
    setState(() => _isLoadingProduct = true);
    try {
      final p = await repo.product(id);
      if (p != null && mounted) {
        setState(() {
          _initFromProduct(p);
        });
        if (_companyId.isNotEmpty) {
          _loadCompanyDetails(_companyId);
        }
      }
    } catch (_) {
      // Fallback
    } finally {
      if (mounted) setState(() => _isLoadingProduct = false);
    }
  }

  Future<void> _loadCompanyDetails(String cid) async {
    try {
      final comp = await repo.company(cid);
      if (comp != null && mounted) {
        if (_companyName.isEmpty && comp.name.isNotEmpty) {
          setState(() => _companyName = comp.name);
        }
        if (!isEditMode) {
          final defaultMin = comp.defaultMinimumQuantity > 0
              ? comp.defaultMinimumQuantity
              : 1;
          _minQtyCtrl.text = '$defaultMin';
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _priceCtrl.dispose();
    _discountPriceCtrl.dispose();
    _baseSkuCtrl.dispose();
    _colorCtrl.dispose();
    _unitTypeCtrl.dispose();
    _stockCtrl.dispose();
    _minQtyCtrl.dispose();
    _policyCtrl.dispose();
    for (final entry in _specControllers) {
      entry.key.dispose();
      entry.value.dispose();
    }
    super.dispose();
  }

  // --- Step 2 Helpers: Media Gallery ---

  /// Dynamic synchronization when the base product unit type is changed.
  void _syncUnitTypeToVariantsAndOptions(String newUnitType) {
    final oldUnit = _unitTypeCtrl.text.trim();
    final cleanNewUnit = CartUnit.formatUnitType(newUnitType);
    if (oldUnit == cleanNewUnit &&
        _variants.every((v) => v.unitType == cleanNewUnit)) {
      return;
    }

    setState(() {
      _unitTypeCtrl.text = cleanNewUnit;

      // 1. Synchronize all variants
      for (int i = 0; i < _variants.length; i++) {
        final v = _variants[i];
        final updatedAttrs = Map<String, String>.from(v.attributes);
        updatedAttrs.forEach((k, val) {
          if (oldUnit.isNotEmpty &&
              val.toLowerCase().contains(oldUnit.toLowerCase())) {
            updatedAttrs[k] = val.replaceAll(
              RegExp(oldUnit, caseSensitive: false),
              cleanNewUnit,
            );
          }
        });

        String updatedTitle = v.title;
        if (oldUnit.isNotEmpty &&
            updatedTitle.toLowerCase().contains(oldUnit.toLowerCase())) {
          updatedTitle = updatedTitle.replaceAll(
            RegExp(oldUnit, caseSensitive: false),
            cleanNewUnit,
          );
        } else if (!updatedTitle.toLowerCase().contains(
          cleanNewUnit.toLowerCase(),
        )) {
          updatedTitle = v.color.isNotEmpty
              ? '$cleanNewUnit / ${v.color}'
              : cleanNewUnit;
        }

        _variants[i] = v.copyWith(
          unitType: cleanNewUnit,
          unitValue: 1.0,
          title: updatedTitle,
          attributes: updatedAttrs,
        );
      }

      // 2. Synchronize existing configured options
      for (int i = 0; i < _options.length; i++) {
        final opt = _options[i];
        final updatedValues = opt.values.map((val) {
          if (oldUnit.isNotEmpty &&
              val.toLowerCase().contains(oldUnit.toLowerCase())) {
            return val.replaceAll(
              RegExp(oldUnit, caseSensitive: false),
              cleanNewUnit,
            );
          }
          return val;
        }).toList();

        String updatedName = opt.name;
        if (oldUnit.isNotEmpty &&
            (updatedName.toLowerCase() == oldUnit.toLowerCase() ||
                (updatedName.toLowerCase() == 'box' &&
                    cleanNewUnit.toLowerCase() != 'box') ||
                (updatedName.toLowerCase() == 'pack' &&
                    cleanNewUnit.toLowerCase() != 'pack'))) {
          updatedName = AppLocalizations.of(context).quantity;
        }

        _options[i] = ProductOption(name: updatedName, values: updatedValues);
      }
    });
  }

  List<Widget> _buildQuickOptionTemplateChips(
    TextEditingController nameCtrl,
    TextEditingController valuesCtrl,
    String currentUnit,
  ) {
    final chips = <Widget>[];
    final formattedUnit = CartUnit.formatUnitType(currentUnit);
    final unitKey = formattedUnit.toLowerCase();

    // 1. Unit/Dimension templates tailored to the quantity unit type
    if (unitKey == 'pieces' || unitKey == 'unit') {
      chips.add(
        ActionChip(
          label: Text(
            AppLocalizations.of(context).quantity12510(
              formattedUnit,
              formattedUnit,
              formattedUnit,
              formattedUnit,
            ),
            style: const TextStyle(fontSize: 11),
          ),
          onPressed: () {
            nameCtrl.text = AppLocalizations.of(context).quantity;
            valuesCtrl.text =
                '1 $formattedUnit, 2 $formattedUnit, 5 $formattedUnit, 10 $formattedUnit';
          },
        ),
      );
      chips.add(
        ActionChip(
          label: Text(
            AppLocalizations.of(context)
                .quantity246(formattedUnit, formattedUnit, formattedUnit),
            style: const TextStyle(fontSize: 11),
          ),
          onPressed: () {
            nameCtrl.text = AppLocalizations.of(context).quantity;
            valuesCtrl.text =
                '2 $formattedUnit, 4 $formattedUnit, 6 $formattedUnit';
          },
        ),
      );
      chips.add(
        ActionChip(
          label: Text(
            AppLocalizations.of(context).clothingSizeSMLXlXxl,
            style: const TextStyle(fontSize: 11),
          ),
          onPressed: () {
            nameCtrl.text = AppLocalizations.of(context).size;
            valuesCtrl.text = AppLocalizations.of(context).sMLXlXxl;
          },
        ),
      );
    } else if (unitKey == 'box') {
      chips.add(
        ActionChip(
          label: Text(
            AppLocalizations.of(context).box1Box2Boxes5Boxes10Boxes,
            style: const TextStyle(fontSize: 11),
          ),
          onPressed: () {
            nameCtrl.text = AppLocalizations.of(context).box;
            valuesCtrl.text = AppLocalizations.of(context)
                .msg1Box2Boxes5Boxes10Boxes;
          },
        ),
      );
    } else if (unitKey == 'pack') {
      chips.add(
        ActionChip(
          label: Text(
            AppLocalizations.of(context).pack1Pack2Packs5Packs10Packs,
            style: const TextStyle(fontSize: 11),
          ),
          onPressed: () {
            nameCtrl.text = AppLocalizations.of(context).pack;
            valuesCtrl.text = AppLocalizations.of(context)
                .msg1Pack2Packs5Packs10Packs;
          },
        ),
      );
    } else if (unitKey == 'bottle') {
      chips.add(
        ActionChip(
          label: Text(
            AppLocalizations.of(context).bottle1Bottle2Bottles4Bottles6Bottles,
            style: const TextStyle(fontSize: 11),
          ),
          onPressed: () {
            nameCtrl.text = AppLocalizations.of(context).bottle;
            valuesCtrl.text = AppLocalizations.of(context)
                .msg1Bottle2Bottles4Bottles6Bottles;
          },
        ),
      );
    }

    // 2. Color templates (Always available for every product type)
    chips.add(
      ActionChip(
        label: Text(
          AppLocalizations.of(context).colorRedBlueBlackWhiteGreen,
          style: const TextStyle(fontSize: 11),
        ),
        onPressed: () {
          nameCtrl.text = AppLocalizations.of(context).color;
          valuesCtrl.text = AppLocalizations.of(context).redBlueBlackWhiteGreen;
        },
      ),
    );
    chips.add(
      ActionChip(
        label: Text(
          AppLocalizations.of(context).colorNavyCrimsonOliveGold,
          style: const TextStyle(fontSize: 11),
        ),
        onPressed: () {
          nameCtrl.text = AppLocalizations.of(context).color;
          valuesCtrl.text = AppLocalizations.of(context).navyCrimsonOliveGold;
        },
      ),
    );

    return chips;
  }

  // --- Step 4 Helpers: Dynamic Options & Cartesian Matrix Generator ---
  void _showAddOptionDialog() {
    if (!_isVariantSectionEnabled) {
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(
              context,
            ).pleaseCompleteTheRequiredProductDetailsAboveBeforeConfiguringOptions(
              _missingBaseFields.join(', '),
            ),
          ),
          backgroundColor: AppColors.orange.shade800,
        ),
      );
      return;
    }

    final nameCtrl = TextEditingController();
    final valuesCtrl = TextEditingController();
    final currentUnit = CartUnit.formatUnitType(
      _unitTypeCtrl.text.trim().isNotEmpty ? _unitTypeCtrl.text : 'Unit',
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.of(context).addProductOption),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.primary
                      .withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.lock_outline,
                      size: 14,
                      color: Theme.of(ctx).colorScheme.primary,
                    ),
                    AppSpacing.h6,
                    Expanded(
                      child: Text(
                        AppLocalizations.of(context)
                            .unitOptionsStrictlySynchronizedWith(currentUnit),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(ctx).colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              AppSpacing.v12,
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).optionName,
                  hintText: AppLocalizations.of(context).eGQuantitySizeColor,
                  prefixIcon: const Icon(Icons.tune),
                ),
              ),
              AppSpacing.v12,
              TextField(
                controller: valuesCtrl,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context)
                      .optionValuesCommaSeparated,
                  hintText: AppLocalizations.of(context)
                      .eG125(currentUnit, currentUnit, currentUnit),
                  prefixIcon: const Icon(Icons.list),
                ),
              ),
              AppSpacing.v12,
              Text(
                AppLocalizations.of(context)
                    .quickTemplatesStrictlyFor(currentUnit),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: AppColors.grey.shade700,
                ),
              ),
              AppSpacing.v6,
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: _buildQuickOptionTemplateChips(
                  nameCtrl,
                  valuesCtrl,
                  currentUnit,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(AppLocalizations.of(context).cancel),
          ),
          FilledButton(
            onPressed: () {
              final optName = nameCtrl.text.trim();
              final rawValues = valuesCtrl.text.trim();
              if (optName.isEmpty || rawValues.isEmpty) return;

              final parsedValues = rawValues
                  .split(',')
                  .map((e) => e.trim())
                  .where((e) => e.isNotEmpty)
                  .toSet()
                  .toList();

              if (parsedValues.isEmpty) return;

              // Restrict contradicting unit option names
              const allKnownUnits = [
                'box',
                'pack',
                'bottle',
                'kg',
                'g',
                'pieces',
                'unit',
                'mg',
                'lb',
              ];
              final conflictingUnits = allKnownUnits
                  .where((u) => u != currentUnit)
                  .toList();

              if (conflictingUnits.contains(optName.toLowerCase())) {
                ScaffoldMessenger.of(context).showAppToast(
                  SnackBar(
                    content: Text(
                      AppLocalizations.of(
                        context,
                      ).cannotAddOptionTheProductUnitIsLockedToPleaseUseQuantityOrSizeColor(
                        optName,
                        currentUnit,
                      ),
                    ),
                    backgroundColor: AppColors.orange.shade800,
                  ),
                );
                return;
              }

              setState(() {
                final existingIdx = _options.indexWhere(
                  (o) => o.name.toLowerCase() == optName.toLowerCase(),
                );
                if (existingIdx >= 0) {
                  _options[existingIdx] = ProductOption(
                    name: optName,
                    values: parsedValues,
                  );
                } else {
                  _options.add(
                    ProductOption(name: optName, values: parsedValues),
                  );
                }
              });

              Navigator.pop(ctx);
            },
            child: Text(AppLocalizations.of(context).saveOption),
          ),
        ],
      ),
    );
  }

  void _removeOption(int index) {
    setState(() => _options.removeAt(index));
  }

  /// Default per-unit price used when a variant does not specify a custom override.
  double _defaultVariantPrice() {
    final baseSellingPrice = double.tryParse(_discountPriceCtrl.text) ?? 0.0;
    final baseMrp = double.tryParse(_priceCtrl.text) ?? 0.0;
    return baseSellingPrice > 0 ? baseSellingPrice : baseMrp;
  }

  /// Computes the Cartesian Product matrix of all options with intelligent auto-pricing and locked unit type.
  void _generateVariantMatrix() {
    if (!_isVariantSectionEnabled) {
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(
              context,
            ).pleaseCompleteTheRequiredProductDetailsAboveBeforeGeneratingMatrix(
              _missingBaseFields.join(', '),
            ),
          ),
          backgroundColor: AppColors.orange.shade800,
        ),
      );
      return;
    }

    if (_options.isEmpty) {
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)
                .pleaseAddAtLeastOneOptionFirstToGenerateCombinations,
          ),
        ),
      );
      return;
    }

    // Generate Cartesian product of list of lists
    List<Map<String, String>> combinations = [{}];

    for (final opt in _options) {
      if (opt.values.isEmpty) continue;
      final List<Map<String, String>> newCombos = [];
      for (final existing in combinations) {
        for (final val in opt.values) {
          final updated = Map<String, String>.from(existing);
          updated[opt.name] = val;
          newCombos.add(updated);
        }
      }
      combinations = newCombos;
    }

    final baseSku = _baseSkuCtrl.text.trim().isNotEmpty
        ? _baseSkuCtrl.text.trim()
        : AppLocalizations.of(context).sku;
    final baseStock = _stockMode == 'out_of_stock'
        ? 0
        : (int.tryParse(_stockCtrl.text) ?? 10);
    final isUnlimited = _stockMode == 'unlimited';

    final autoPrice = _defaultVariantPrice();
    final baseUnitType = CartUnit.formatUnitType(
      _unitTypeCtrl.text.trim().isNotEmpty ? _unitTypeCtrl.text : 'Unit',
    );

    final List<ProductVariant> newVariants = combinations.map((combo) {
      final comboTitle = combo.values.join(' / ');
      final skuSuffix = combo.values
          .map((v) => v.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), ''))
          .join('-');
      final sku = '$baseSku-$skuSuffix';

      // Check if we have an existing variant with matching attributes to preserve custom overrides
      final existingIndex = _variants.indexWhere((v) {
        if (v.attributes.length != combo.length) return false;
        for (final entry in combo.entries) {
          if (v.attributes[entry.key] != entry.value) return false;
        }
        return true;
      });

      final existing = existingIndex >= 0 ? _variants[existingIndex] : null;

      final finalPrice = (existing != null && existing.priceOverride > 0)
          ? existing.priceOverride
          : autoPrice;

      return ProductVariant(
        sku: (existing != null && existing.sku.isNotEmpty) ? existing.sku : sku,
        title: comboTitle,
        attributes: combo,
        stockQty: (existing != null && existing.stockQty > 0)
            ? existing.stockQty
            : baseStock,
        isUnlimitedStock:
            (existing != null && existing.isUnlimitedStock) || isUnlimited,
        priceOverride: finalPrice,
        unitValue: 1.0,
        unitType: baseUnitType, // Globally locked to base product unit type
        size:
            combo[AppLocalizations.of(context).size] ??
            combo[AppLocalizations.of(context).weight] ??
            combo[AppLocalizations.of(context).quantity] ??
            combo[AppLocalizations.of(context).pack] ??
            combo[AppLocalizations.of(context).volume] ??
            '',
        color: combo[AppLocalizations.of(context).color] ?? '',
      );
    }).toList();

    setState(() {
      _variants.clear();
      _variants.addAll(newVariants);
    });

    ScaffoldMessenger.of(context).showAppToast(
      SnackBar(
        content: Text(
          AppLocalizations.of(context)
              .generatedVariantCombinationsWithLockedUnitAutoCalculatedPrices(
                '${_variants.length}',
                baseUnitType,
              ),
        ),
        backgroundColor: AppColors.green.shade700,
      ),
    );
  }

  void _showAddManualVariantDialog() {
    if (!_isVariantSectionEnabled) {
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(
              context,
            ).pleaseCompleteTheRequiredProductDetailsAboveBeforeAddingVariants(
              _missingBaseFields.join(', '),
            ),
          ),
          backgroundColor: AppColors.orange.shade800,
        ),
      );
      return;
    }

    final lockedUnitType = CartUnit.formatUnitType(
      _unitTypeCtrl.text.trim().isNotEmpty ? _unitTypeCtrl.text : 'Unit',
    );

    final skuCtrl = TextEditingController(
      text:
          'SKU-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
    );
    final colorCtrl = TextEditingController(text: _colorCtrl.text.trim());
    final labelCtrl = TextEditingController();
    final stockCtrl = TextEditingController(text: '10');
    final priceOverrideCtrl = TextEditingController();
    bool variantUnlimited = _stockMode == 'unlimited';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final calculatedAutoPrice = _defaultVariantPrice();

          return AlertDialog(
            title: Text(AppLocalizations.of(context).addProductVariant),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Locked Unit Type Badge
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary
                          .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.primary
                            .withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.lock_outline,
                          size: 16,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        AppSpacing.h8,
                        Expanded(
                          child: Text(
                            AppLocalizations.of(context)
                                .unitTypeLockedFromBaseProduct(lockedUnitType),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppSpacing.v14,

                  // Color Variant Field
                  TextField(
                    controller: colorCtrl,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).colorOptional,
                      hintText: AppLocalizations.of(context)
                          .eGRedMidnightBlueBlack,
                      prefixIcon: const Icon(Icons.palette_outlined),
                    ),
                  ),
                  AppSpacing.v12,

                  // Optional Variant Title / Label
                  TextField(
                    controller: labelCtrl,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)
                          .variantLabelNameOptional,
                      hintText: AppLocalizations.of(context)
                          .eGLarge500PackOf2(lockedUnitType),
                      prefixIcon: const Icon(Icons.label_outline),
                    ),
                  ),
                  AppSpacing.v12,

                  // SKU
                  TextField(
                    controller: skuCtrl,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).sku2,
                      hintText: AppLocalizations.of(context).eGSku500g01,
                      prefixIcon: const Icon(Icons.qr_code_2),
                    ),
                  ),
                  AppSpacing.v12,

                  // 2. Stock Availability (Required)
                  Text(
                    AppLocalizations.of(context).stockAvailability,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: AppColors.grey.shade700,
                    ),
                  ),
                  AppSpacing.v4,
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      AppLocalizations.of(context).unlimitedInventory,
                      style: const TextStyle(fontSize: 13),
                    ),
                    value: variantUnlimited,
                    onChanged: (val) =>
                        setDialogState(() => variantUnlimited = val),
                  ),
                  if (!variantUnlimited) ...[
                    AppSpacing.v4,
                    TextField(
                      controller: stockCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: AppLocalizations.of(context).stockQuantity,
                        prefixIcon: const Icon(Icons.warehouse_outlined),
                      ),
                    ),
                  ],
                  AppSpacing.v12,

                  // 3. Price & Auto-Calculation
                  TextField(
                    controller: priceOverrideCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).price,
                      hintText: AppLocalizations.of(context)
                          .auto(calculatedAutoPrice.toStringAsFixed(2)),
                      helperText: priceOverrideCtrl.text.trim().isEmpty
                          ? AppLocalizations.of(context)
                                .blankAutoCalculatesToBasedOnBasePrice(
                                  calculatedAutoPrice.toStringAsFixed(2),
                                )
                          : AppLocalizations.of(context)
                                .customPriceOverrideApplied,
                      helperMaxLines: 2,
                      prefixIcon: const Icon(Icons.currency_rupee),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(AppLocalizations.of(context).cancel),
              ),
              FilledButton(
                onPressed: () {
                  final sku = skuCtrl.text.trim();
                  if (sku.isEmpty) return;

                  final enteredPrice = double.tryParse(
                    priceOverrideCtrl.text.trim(),
                  );
                  final finalPrice = (enteredPrice != null && enteredPrice > 0)
                      ? enteredPrice
                      : _defaultVariantPrice();

                  final customLabel = labelCtrl.text.trim();
                  final colorVal = colorCtrl.text.trim();
                  final defaultTitle = colorVal.isNotEmpty
                      ? '$lockedUnitType / $colorVal'
                      : lockedUnitType;
                  final title = customLabel.isNotEmpty
                      ? customLabel
                      : defaultTitle;

                  final attrs = <String, String>{
                    AppLocalizations.of(context).unit: lockedUnitType,
                    if (colorVal.isNotEmpty)
                      AppLocalizations.of(context).color: colorVal,
                    if (customLabel.isNotEmpty)
                      AppLocalizations.of(context).option: customLabel,
                  };

                  final variant = ProductVariant(
                    sku: sku,
                    title: title,
                    attributes: attrs,
                    size: title,
                    color: colorVal,
                    unitValue: 1.0,
                    unitType: lockedUnitType,
                    isUnlimitedStock: variantUnlimited,
                    stockQty: variantUnlimited
                        ? 0
                        : (int.tryParse(stockCtrl.text) ?? 0),
                    priceOverride: finalPrice,
                  );

                  setState(() => _variants.add(variant));
                  Navigator.pop(ctx);
                },
                child: Text(AppLocalizations.of(context).addVariant),
              ),
            ],
          );
        },
      ),
    );
  }

  void _editVariant(int index) {
    final v = _variants[index];
    final lockedUnitType = CartUnit.formatUnitType(
      _unitTypeCtrl.text.trim().isNotEmpty ? _unitTypeCtrl.text : 'Unit',
    );

    final skuCtrl = TextEditingController(text: v.sku);
    final colorCtrl = TextEditingController(text: v.color);
    final stockCtrl = TextEditingController(text: v.stockQty.toString());
    final priceCtrl = TextEditingController(
      text: v.priceOverride > 0
          ? (v.priceOverride == v.priceOverride.roundToDouble()
                ? v.priceOverride.toInt().toString()
                : v.priceOverride.toString())
          : '',
    );
    bool variantUnlimited = v.isUnlimitedStock;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final calculatedAutoPrice = _defaultVariantPrice();

          return AlertDialog(
            title: Text(
              AppLocalizations.of(context)
                  .editVariant(v.title.isNotEmpty ? v.title : v.sku),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Locked Unit Type Badge
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary
                          .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.primary
                            .withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.lock_outline,
                          size: 16,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        AppSpacing.h8,
                        Expanded(
                          child: Text(
                            AppLocalizations.of(context)
                                .unitTypeLockedFromBaseProduct(lockedUnitType),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppSpacing.v14,

                  // Color Variant Field
                  TextField(
                    controller: colorCtrl,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).colorOptional,
                      hintText: AppLocalizations.of(context)
                          .eGRedMidnightBlueBlack,
                      prefixIcon: const Icon(Icons.palette_outlined),
                    ),
                  ),
                  AppSpacing.v12,

                  // SKU
                  TextField(
                    controller: skuCtrl,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).sku,
                      prefixIcon: const Icon(Icons.qr_code_2),
                    ),
                  ),
                  AppSpacing.v12,

                  // 2. Stock Availability (Required)
                  Text(
                    AppLocalizations.of(context).stockAvailability,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: AppColors.grey.shade700,
                    ),
                  ),
                  AppSpacing.v4,
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      AppLocalizations.of(context).unlimitedInventory,
                      style: const TextStyle(fontSize: 13),
                    ),
                    value: variantUnlimited,
                    onChanged: (val) =>
                        setDialogState(() => variantUnlimited = val),
                  ),
                  if (!variantUnlimited) ...[
                    AppSpacing.v4,
                    TextField(
                      controller: stockCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: AppLocalizations.of(context).stockQuantity,
                        prefixIcon: const Icon(Icons.warehouse_outlined),
                      ),
                    ),
                  ],
                  AppSpacing.v12,

                  // 3. Price & Auto-Calculation
                  TextField(
                    controller: priceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context).price,
                      hintText: AppLocalizations.of(context)
                          .auto(calculatedAutoPrice.toStringAsFixed(2)),
                      helperText: priceCtrl.text.trim().isEmpty
                          ? AppLocalizations.of(context)
                                .blankAutoCalculatesToBasedOnBasePrice(
                                  calculatedAutoPrice.toStringAsFixed(2),
                                )
                          : AppLocalizations.of(context)
                                .customPriceOverrideApplied,
                      helperMaxLines: 2,
                      prefixIcon: const Icon(Icons.currency_rupee),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(AppLocalizations.of(context).cancel),
              ),
              FilledButton(
                onPressed: () {
                  final enteredPrice = double.tryParse(priceCtrl.text.trim());
                  final finalPrice = (enteredPrice != null && enteredPrice > 0)
                      ? enteredPrice
                      : _defaultVariantPrice();
                  final colorVal = colorCtrl.text.trim();
                  final updatedAttrs = Map<String, String>.from(v.attributes);
                  if (colorVal.isNotEmpty) {
                    updatedAttrs[AppLocalizations.of(context).color] = colorVal;
                  } else {
                    updatedAttrs.remove(AppLocalizations.of(context).color);
                  }

                  setState(() {
                    _variants[index] = v.copyWith(
                      sku: skuCtrl.text.trim().isNotEmpty
                          ? skuCtrl.text.trim()
                          : v.sku,
                      unitValue: 1.0,
                      unitType: lockedUnitType,
                      color: colorVal,
                      attributes: updatedAttrs,
                      isUnlimitedStock: variantUnlimited,
                      stockQty: variantUnlimited
                          ? 0
                          : (int.tryParse(stockCtrl.text) ?? v.stockQty),
                      priceOverride: finalPrice,
                    );
                  });
                  Navigator.pop(ctx);
                },
                child: Text(AppLocalizations.of(context).save),
              ),
            ],
          );
        },
      ),
    );
  }

  void _removeVariant(int index) {
    setState(() => _variants.removeAt(index));
  }

  // --- Step 5 Helpers: Dynamic Specifications ---
  void _addSpecRow() {
    setState(() {
      _specControllers.add(
        MapEntry(TextEditingController(), TextEditingController()),
      );
    });
  }

  void _removeSpecRow(int index) {
    setState(() {
      final item = _specControllers.removeAt(index);
      item.key.dispose();
      item.value.dispose();
    });
  }

  // --- Form Submission ---
  Future<void> _handleSave() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).pleaseCheckAllRequiredFields,
          ),
        ),
      );
      return;
    }

    if (_discountTierValidation.hasErrors) {
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(
            _discountTierValidation.firstError ??
                ProductPricing.ascendingDiscountTierError,
          ),
          backgroundColor: AppColors.red,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final basePrice = double.tryParse(_priceCtrl.text) ?? 0.0;
      final discountPrice = double.tryParse(_discountPriceCtrl.text) ?? 0.0;
      const unitValue = 1.0;

      final isUnlimited = _stockMode == 'unlimited';
      final stockValue = _stockMode == 'out_of_stock'
          ? 0
          : (isUnlimited ? 0 : (int.tryParse(_stockCtrl.text) ?? 0));

      final resolvedId =
          _loadedProductId ?? widget.product?.id ?? widget.productId ?? '';
      final targetProductId = resolvedId.isNotEmpty
          ? resolvedId
          : const Uuid().v4();

      // Upload pending local picked images to Supabase Storage
      final localItems = _mediaItems
          .where((m) => m.isLocal && m.pickedImage != null)
          .toList();
      if (_mediaItems.length > 5) {
        if (mounted) {
          ScaffoldMessenger.of(context).showAppToast(
            const SnackBar(
              content: Text('Maximum 5 product images are allowed.'),
              backgroundColor: AppColors.orange,
            ),
          );
        }
        return;
      }
      final allImages = <String>[];
      var newlyUploadedUrls = <String>[];

      if (localItems.isNotEmpty) {
        setState(() {
          _isUploadingImages = true;
          _uploadProgress = 0.0;
          _uploadStatusText =
              'Uploading ${localItems.length} images to Supabase Storage...';
        });

        final pickedImages = localItems.map((m) => m.pickedImage!).toList();
        late final List<String> uploadedUrls;
        try {
          uploadedUrls = await SupabaseStorageService.instance.uploadMultipleImages(
            bucket: EnvironmentConfig.productBucket,
            folder: 'products/$_companyId/$targetProductId',
            images: pickedImages,
            onProgress:
                ({
                  required completedCount,
                  required totalCount,
                  required progressRatio,
                  currentFileName,
                }) {
                  if (mounted) {
                    setState(() {
                      _uploadProgress = progressRatio;
                      _uploadStatusText =
                          'Uploading image $completedCount of $totalCount to Supabase...';
                    });
                  }
                },
          );
        } finally {
          if (mounted) {
            setState(() {
              _isUploadingImages = false;
              _uploadProgress = null;
              _uploadStatusText = null;
            });
          }
        }

        final validUploadedUrls = uploadedUrls.map((u) => u.trim()).where((u) {
          final uri = Uri.tryParse(u);
          return uri != null &&
              (uri.scheme == 'http' || uri.scheme == 'https') &&
              uri.host.isNotEmpty;
        }).toList();
        if (validUploadedUrls.length != localItems.length) {
          throw StateError(
            'Image upload did not return valid URLs for all selected images. Please retry.',
          );
        }
        newlyUploadedUrls = validUploadedUrls;

        int localIdx = 0;
        for (final item in _mediaItems) {
          if (item.isLocal) {
            allImages.add(validUploadedUrls[localIdx]);
            localIdx++;
          } else if (item.isRemote &&
              item.url != null &&
              item.url!.isNotEmpty) {
            allImages.add(item.url!);
          }
        }
      } else {
        for (final item in _mediaItems) {
          if (item.isRemote && item.url != null && item.url!.isNotEmpty) {
            allImages.add(item.url!);
          }
        }
      }

      if (allImages.isEmpty && _images.isNotEmpty) {
        allImages.addAll(_images);
      }
      final cleanImages = allImages
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();

      // Collect specs
      final List<ProductSpec> specs = [];
      for (final entry in _specControllers) {
        final k = entry.key.text.trim();
        final v = entry.value.text.trim();
        if (k.isNotEmpty && v.isNotEmpty) {
          specs.add(ProductSpec(key: k, value: v));
        }
      }

      // Structured content: drop untouched rows/sections, then validate.
      final highlights = _highlights.where((h) => !h.isEmpty).toList();
      final allDetails = _allDetails
          .where((s) => s.title.trim().isNotEmpty || !s.isEmptyContent)
          .toList();
      if (highlights.any((h) => h.isHalfWritten) ||
          !HighlightsEditor.isValid(highlights) ||
          !AllDetailsEditor.isValid(allDetails)) {
        if (mounted) {
          setState(() => _contentShowErrors = true);
          ScaffoldMessenger.of(context).showAppToast(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)
                    .pleaseCompleteTheProductHighlightsAndAllDetailsSections,
              ),
              backgroundColor: AppColors.orange,
            ),
          );
        }
        return;
      }

      // Add-ons: a bad one blocks the save, with its reason.
      final addOnIssue = AddOnRules.validateList(_addOns);
      if (addOnIssue != null) {
        if (mounted) {
          final l10n = AppLocalizations.of(context);
          ScaffoldMessenger.of(context).showAppToast(
            SnackBar(
              content: Text(
                '${l10n.addOnsFixBeforeSaving} '
                '${AddOnsEditor.messageFor(l10n, addOnIssue)}',
              ),
              backgroundColor: AppColors.orange,
            ),
          );
        }
        return;
      }

      final sortedDiscountTiers = [
        for (final t in _discountTiers)
          ProductDiscountTier(
            minQty: t.minQty,
            discountPrice: t.discountedTotalFor(basePrice),
            discountPercent:
                ((t.resolvedDiscountPercentFor(basePrice) * 10000)
                    .roundToDouble() /
                10000),
          ),
      ]..sort((a, b) => a.minQty.compareTo(b.minQty));
      final saveTierValidation = ProductPricing.validateDiscountTiers(
        baseOriginalPrice: basePrice,
        baseSellingPrice: discountPrice,
        tiers: sortedDiscountTiers,
      );
      if (saveTierValidation.hasErrors) {
        if (mounted) {
          setState(() {
            _discountTierValidation = saveTierValidation;
          });
          ScaffoldMessenger.of(context).showAppToast(
            SnackBar(
              content: Text(
                saveTierValidation.firstError ??
                    ProductPricing.ascendingDiscountTierError,
              ),
              backgroundColor: AppColors.red,
            ),
          );
        }
        return;
      }

      var product = Product(
        id: targetProductId,
        companyId: _companyId,
        name: _nameCtrl.text.trim(),
        // Legacy fields kept in sync until the data migration is confirmed.
        details: _legacyDescription(allDetails),
        subDetails: _legacySubDetails(highlights),
        color: _colorCtrl.text.trim(),
        type: ProductType.quantityBased,
        unit: unitValue,
        unitType: CartUnit.formatUnitType(_unitTypeCtrl.text),
        amount: basePrice,
        discountAmt: discountPrice,
        sku: _baseSkuCtrl.text.trim(),
        stockQty: stockValue,
        isUnlimitedStock: isUnlimited,
        isRecommended: _isRecommended,
        isPublished: _isPublished,
        images: cleanImages,
        options: _options,
        variants: _variants,
        specifications: specs,
        highlights: [
          for (var i = 0; i < highlights.length; i++)
            highlights[i].copyWith(order: i),
        ],
        allDetails: [
          for (var i = 0; i < allDetails.length; i++)
            allDetails[i].copyWith(order: i),
        ],
        policy: _policyCtrl.text.trim(),
        minimumQuantity: int.tryParse(_minQtyCtrl.text.trim()) ?? 1,
        addOns: _addOns,
        addOnSelection: _addOnSelection,
        discountTiers: sortedDiscountTiers,
      );

      // Upload finished; transition cleanly to database save state.
      if (mounted && _isUploadingImages) {
        setState(() {
          _isUploadingImages = false;
          _uploadProgress = null;
          _uploadStatusText = null;
        });
      }

      // Plan limits (`max_products`): ask before an over-limit publish, stop an
      // over-limit creation. The repository checks again when saving.
      final checked = await _checkPlanLimits(product);
      if (checked == null) {
        return;
      }
      product = checked;
      try {
        await repo.saveProduct(product);
      } catch (e) {
        // Clean up newly uploaded images if database save failed so no orphaned files remain.
        if (newlyUploadedUrls.isNotEmpty) {
          await SupabaseStorageService.instance
              .deleteMultipleImages(
                bucket: EnvironmentConfig.productBucket,
                pathsOrUrls: newlyUploadedUrls,
              )
              .catchError((_) {});
        }
        rethrow;
      }

      if (isEditMode && _originalImages.isNotEmpty) {
        var removedImages = _originalImages
            .where((old) => !cleanImages.contains(old))
            .toList();
        if (removedImages.isNotEmpty) {
          // Prevent accidental deletion of images still referenced by another product.
          try {
            final allCompanyProducts = await repo
                .products(companyId: product.companyId)
                .first;
            final otherUrls = <String>{
              for (final other in allCompanyProducts)
                if (other.id != product.id) ...other.images,
            };
            removedImages = removedImages
                .where((url) => !otherUrls.contains(url))
                .toList();
          } catch (_) {}
        }
        if (removedImages.isNotEmpty) {
          try {
            await SupabaseStorageService.instance.deleteMultipleImages(
              bucket: EnvironmentConfig.productBucket,
              pathsOrUrls: removedImages,
            );
          } catch (e) {
            debugPrint(
              '[AdminAddProductScreen] Failed to delete removed images from Supabase: $e',
            );
          }
        }
      }

      int removedTrendingCount = 0;
      bool trendingCleanupFailed = false;
      Object? trendingCleanupError;

      if (isEditMode) {
        try {
          removedTrendingCount = await repo.removeProductFromTrendingNow(
            shopId: product.companyId,
            productId: product.id,
          );
        } catch (err) {
          trendingCleanupFailed = true;
          trendingCleanupError = err;
        }
      }

      if (!mounted) return;

      if (trendingCleanupFailed) {
        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text(
              '${AppLocalizations.of(context).productUpdatedSuccessfully(product.name)}, but removing from Trending Now failed: $trendingCleanupError',
            ),
            backgroundColor: AppColors.orange.shade800,
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Retry',
              textColor: AppColors.white,
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final errColor = Theme.of(context).colorScheme.error;
                try {
                  final retryCount = await repo.removeProductFromTrendingNow(
                    shopId: product.companyId,
                    productId: product.id,
                  );
                  messenger.showAppToast(
                    SnackBar(
                      content: Text(
                        retryCount > 0
                            ? 'Successfully removed ${product.name} from Trending Now.'
                            : 'No active Trending Now entry found for ${product.name}.',
                      ),
                      backgroundColor: AppColors.green.shade700,
                    ),
                  );
                } catch (retryErr) {
                  messenger.showAppToast(
                    SnackBar(
                      content: Text('Retry failed: $retryErr'),
                      backgroundColor: errColor,
                    ),
                  );
                }
              },
            ),
          ),
        );
      } else {
        final successMsg = (isEditMode && removedTrendingCount > 0)
            ? '${AppLocalizations.of(context).productUpdatedSuccessfully(product.name)} (removed from Trending Now)'
            : (isEditMode
                  ? AppLocalizations.of(context)
                        .productUpdatedSuccessfully(product.name)
                  : AppLocalizations.of(context)
                        .productCreatedSuccessfully(product.name));

        ScaffoldMessenger.of(context).showAppToast(
          SnackBar(
            content: Text(successMsg),
            backgroundColor: AppColors.green.shade700,
          ),
        );
      }

      if (context.canPop()) {
        context.pop();
      } else {
        try {
          context.go(AppRoutes.adminProducts);
        } catch (_) {}
      }
    } on ProductLimitException catch (e) {
      // Another save got in first and the shop is now at its limit.
      if (mounted) {
        setState(() => _awaitingLimitPrompt = true);
        try {
          await _showCreateLimitDialog(e.cap);
        } finally {
          if (mounted) setState(() => _awaitingLimitPrompt = false);
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(AppLocalizations.of(context).failedToSaveProduct('$e')),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _isUploadingImages = false;
          _uploadProgress = null;
          _uploadStatusText = null;
          _awaitingLimitPrompt = false;
        });
      }
    }
  }

  /// Applies the plan's product limits to this save. Returns the product to
  /// save (unpublished if the published limit is reached and the admin agreed),
  /// or null when the save must not go ahead.
  Future<Product?> _checkPlanLimits(Product product) async {
    final company = await repo.company(_companyId);
    final limits = ProductLimits(company?.effectiveMaxProducts);
    if (!limits.hasLimit) return product;

    final counts = await repo.productCounts(_companyId);
    Product? existing;
    if (product.id.isNotEmpty) {
      existing = await repo.product(product.id);
      if (existing?.companyId != _companyId) existing = null;
    }
    // The product being edited is not "another" product: never count it twice.
    final otherTotal = counts.total - (existing == null ? 0 : 1);
    final otherPublished =
        counts.published - (existing != null && existing.isPublished ? 1 : 0);

    switch (limits.decide(
      isNew: existing == null,
      wasPublished: existing?.isPublished ?? false,
      wantsPublished: product.isPublished,
      otherTotal: otherTotal,
      otherPublished: otherPublished,
    )) {
      case ProductLimitDecision.allowed:
        return product;
      case ProductLimitDecision.createBlocked:
        if (mounted) {
          setState(() => _awaitingLimitPrompt = true);
          try {
            await _showCreateLimitDialog(limits.totalCap!);
          } finally {
            if (mounted) setState(() => _awaitingLimitPrompt = false);
          }
        }
        return null;
      case ProductLimitDecision.publishBlocked:
        if (!mounted) return null;
        final l10n = AppLocalizations.of(context);
        setState(() => _awaitingLimitPrompt = true);
        final PlanLimitChoice? choice;
        try {
          choice = await showPlanLimitDialog(
            context,
            dialogKey: const Key('product-publish-limit-dialog'),
            icon: Icons.visibility_off_outlined,
            color: AppColors.orange.shade800,
            title: l10n.productPublishLimitTitle,
            message: l10n.productPublishLimitBody(limits.maxProducts!),
            usageLabel: l10n.subscriptionPublishedUsage,
            used: otherPublished,
            total: limits.maxProducts!,
            confirmLabel: l10n.productLimitSaveUnpublished,
            confirmKey: const Key('product-publish-limit-ok'),
            cancelLabel: l10n.cancel,
            cancelKey: const Key('product-publish-limit-cancel'),
            upgradeKey: const Key('product-publish-limit-upgrade'),
          );
        } finally {
          if (mounted) setState(() => _awaitingLimitPrompt = false);
        }
        if (choice == PlanLimitChoice.upgrade) {
          _goToPlanPage();
          return null;
        }
        if (choice != PlanLimitChoice.confirm) return null;
        if (mounted) setState(() => _isPublished = false);
        return product.copyWith(isPublished: false);
    }
  }

  Future<void> _showCreateLimitDialog(int cap) async {
    final l10n = AppLocalizations.of(context);
    final choice = await showPlanLimitDialog(
      context,
      dialogKey: const Key('product-create-limit-dialog'),
      icon: Icons.inventory_2_outlined,
      color: AppColors.red.shade700,
      title: l10n.productCreateLimitTitle,
      message: l10n.productCreateLimitBody(cap),
      usageLabel: l10n.subscriptionTotalUsage,
      used: cap,
      total: cap,
      cancelLabel: l10n.productLimitClose,
      cancelKey: const Key('product-create-limit-close'),
      upgradeKey: const Key('product-create-limit-upgrade'),
    );
    if (choice == PlanLimitChoice.upgrade) _goToPlanPage();
  }

  void _goToPlanPage() {
    if (!mounted) return;
    try {
      context.go(AppRoutes.adminSubscription);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingProduct) {
      return Scaffold(
        appBar: AppBar(title: Text(AppLocalizations.of(context).editProduct)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    // Calculate discount preview percentage
    final baseAmount = double.tryParse(_priceCtrl.text) ?? 0;
    final discAmount = double.tryParse(_discountPriceCtrl.text) ?? 0;
    final hasDiscount =
        baseAmount > 0 && discAmount > 0 && discAmount < baseAmount;
    final discountPercent = hasDiscount
        ? ProductPricing.discountPercent(
            originalPrice: baseAmount,
            sellingPrice: discAmount,
          )
        : 0;

    bool canPop() {
      try {
        return context.canPop();
      } catch (_) {
        return Navigator.of(context).canPop();
      }
    }

    void handleBack() {
      if (_isSaving) return;
      try {
        if (context.canPop()) {
          context.pop();
          return;
        }
      } catch (_) {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
          return;
        }
      }
      try {
        context.go(AppRoutes.adminProducts);
      } catch (_) {}
    }

    return PopScope(
      canPop: !_isSaving && canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (_isSaving) return;
        if (!didPop) {
          handleBack();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            isEditMode
                ? AppLocalizations.of(context).editProduct
                : AppLocalizations.of(context).addNewProduct,
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: _isSaving ? null : handleBack,
          ),
          actions: [
            if (isEditMode && widget.product != null)
              IconButton(
                icon: const Icon(Icons.qr_code_2_rounded),
                tooltip: 'QR Code & Share Link',
                onPressed: _isSaving
                    ? null
                    : () {
                        final p = widget.product!;
                        final shopId = p.companyId.isNotEmpty
                            ? p.companyId
                            : (_companyId.isNotEmpty
                                  ? _companyId
                                  : 'masala-mart');
                        showEntityQrDialog(
                          context: context,
                          type: QrEntityType.product,
                          title: p.name,
                          shopId: shopId,
                          shopName: AdminCompanyName.instance.displayName(
                            AuthSession.currentUser,
                            fallback: shopId,
                          ),
                          productId: p.id,
                          subtitle: 'Product ID: ${p.id} · Shop: $shopId',
                        );
                      },
              ),
          ],
        ),
        body: SubmissionLoadingOverlay(
          overlayKey: const Key('product-saving-overlay'),
          isLoading: _isSaving && !_awaitingLimitPrompt,
          title: _isUploadingImages
              ? 'Uploading product images...'
              : (isEditMode ? 'Updating product...' : 'Creating product...'),
          subtitle: _isUploadingImages && (_uploadStatusText ?? '').isNotEmpty
              ? _uploadStatusText
              : 'Please wait while we save your product details.',
          progress: _isUploadingImages ? _uploadProgress : null,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              // Full width of the screen; a little more side padding on
              // wide screens so fields don't touch the window edge.
              padding: EdgeInsets.symmetric(
                horizontal: MediaQuery.sizeOf(context).width >= 900 ? 32 : 20,
                vertical: 24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Page Header Title & Company Scope Pill
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLocalizations.of(context).productSpecification,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            AppSpacing.v4,
                            Text(
                              isEditMode
                                  ? AppLocalizations.of(
                                      context,
                                    ).updateCatalogItemDetailsPricingImagesVariantsAndSpecifications
                                  : AppLocalizations.of(
                                      context,
                                    ).createNewCatalogItemsWithDynamicVariantsCustomOptionsGalleryAndInventoryControls,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: isDark
                                    ? AppTheme.textSecondaryDark
                                    : AppTheme.textSecondaryLight,
                              ),
                            ),
                          ],
                        ),
                      ),
                      AppSpacing.h12,
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.1,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: theme.colorScheme.primary.withValues(
                              alpha: 0.3,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.store,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                            AppSpacing.h6,
                            Text(
                              _companyName.isNotEmpty
                                  ? _companyName
                                  : (_companyId.isNotEmpty
                                        ? AppLocalizations.of(context)
                                              .companyScope
                                        : AppLocalizations.of(context)
                                              .globalScope),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  AppSpacing.v24,

                  // ==========================================
                  // Step 1: Basic Information
                  // ==========================================
                  ModernCard(
                    padding: const EdgeInsets.all(20),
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
                            Expanded(
                              child: Text(
                                AppLocalizations.of(context).basicInformation,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        AppSpacing.v16,
                        TextFormField(
                          controller: _nameCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: AppLocalizations.of(context)
                                .productTitle,
                            hintText: AppLocalizations.of(
                              context,
                            ).eGOrganicHassAvocadoChanderiSilkSaree15In1SweetsBox,
                            prefixIcon: const Icon(Icons.title),
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? AppLocalizations.of(context)
                                    .productTitleIsRequired2
                              : null,
                        ),
                        AppSpacing.v16,
                        HighlightsEditor(
                          value: _highlights,
                          showErrors: _contentShowErrors,
                          onChanged: (rows) =>
                              setState(() => _highlights = rows),
                        ),
                        AppSpacing.v20,
                        AllDetailsEditor(
                          value: _allDetails,
                          showErrors: _contentShowErrors,
                          onChanged: (sections) =>
                              setState(() => _allDetails = sections),
                        ),
                      ],
                    ),
                  ),

                  AppSpacing.v20,

                  // ==========================================
                  // Step 2: Media Upload & Gallery
                  // ==========================================
                  ModernCard(
                    padding: const EdgeInsets.all(20),
                    child: ProductImageManager(
                      initialUrls: List<String>.unmodifiable(_images),
                      isUploading: _isUploadingImages,
                      uploadProgress: _uploadProgress,
                      uploadStatusText: _uploadStatusText,
                      onMediaChanged: (items) {
                        setState(() {
                          _mediaItems = List.from(items);
                          _images.clear();
                          for (final it in items) {
                            if (it.isRemote && it.url != null) {
                              _images.add(it.url!);
                            }
                          }
                        });
                      },
                    ),
                  ),

                  AppSpacing.v20,

                  // ==========================================
                  // Step 3: Pricing & Base Inventory
                  // ==========================================
                  ModernCard(
                    padding: const EdgeInsets.all(20),
                    child: LayoutBuilder(
                      builder: (context, cardConstraints) {
                        final isNarrow = cardConstraints.maxWidth < 480;

                        final mrpField = TextFormField(
                          key: const Key('admin-mrp-field'),
                          controller: _priceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: AppLocalizations.of(context)
                                .mrpOriginalPrice,
                            hintText: AppLocalizations.of(context).eG99900,
                            prefixIcon: const Icon(Icons.currency_rupee),
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return AppLocalizations.of(context).enterPrice;
                            }
                            if (double.tryParse(v) == null) {
                              return AppLocalizations.of(context).validNumber;
                            }
                            return null;
                          },
                        );

                        final sellingPriceField = TextFormField(
                          key: const Key('admin-selling-price-field'),
                          controller: _discountPriceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: AppLocalizations.of(context)
                                .sellingDiscountedPrice,
                            hintText: AppLocalizations.of(context).eG79900,
                            prefixIcon: const Icon(Icons.local_offer_outlined),
                            suffix: hasDiscount
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.green.shade600,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      AppLocalizations.of(context)
                                          .off('$discountPercent'),
                                      style: const TextStyle(
                                        color: AppColors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                        );

                        final skuField = TextFormField(
                          controller: _baseSkuCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: AppLocalizations.of(context)
                                .baseSkuProductCode,
                            hintText: AppLocalizations.of(context)
                                .eGProdHoney01,
                            prefixIcon: const Icon(Icons.qr_code_2),
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? AppLocalizations.of(context).msgRequired
                              : null,
                        );

                        final colorField = TextFormField(
                          controller: _colorCtrl,
                          decoration: InputDecoration(
                            labelText: AppLocalizations.of(context)
                                .productBaseColorOptional,
                            hintText: AppLocalizations.of(context)
                                .eGRedMidnightBlueMatteBlack,
                            prefixIcon: const Icon(Icons.palette_outlined),
                          ),
                        );

                        final stockField = TextFormField(
                          controller: _stockCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: AppLocalizations.of(context)
                                .stockQuantity,
                            hintText: AppLocalizations.of(context)
                                .availableInventoryUnits,
                            prefixIcon: const Icon(Icons.warehouse_outlined),
                          ),
                          validator: (v) {
                            if (_stockMode == 'specific') {
                              if (v == null || v.trim().isEmpty) {
                                return AppLocalizations.of(context)
                                    .enterInventoryCount;
                              }
                              if (int.tryParse(v) == null) {
                                return AppLocalizations.of(context)
                                    .validInteger;
                              }
                            }
                            return null;
                          },
                        );

                        final normalizedUnit = CartUnit.formatUnitType(
                          _unitTypeCtrl.text,
                        );
                        final selectedUnitType =
                            _quantityUnitTypes.contains(normalizedUnit)
                            ? normalizedUnit
                            : _quantityUnitTypes.first;

                        final unitTypeField = DropdownButtonFormField<String>(
                          key: ValueKey('unit_type_$selectedUnitType'),
                          initialValue: selectedUnitType,
                          decoration: InputDecoration(
                            labelText: AppLocalizations.of(context).unitType,
                            prefixIcon: const Icon(Icons.straighten),
                          ),
                          items: _quantityUnitTypes.map((u) {
                            return DropdownMenuItem<String>(
                              value: u,
                              child: Text(u),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              _syncUnitTypeToVariantsAndOptions(val);
                            }
                          },
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? AppLocalizations.of(context).msgRequired
                              : null,
                        );

                        final minQtyField = TextFormField(
                          key: const Key('admin-product-min-qty-field'),
                          controller: _minQtyCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: InputDecoration(
                            labelText: 'Minimum Purchase Quantity',
                            hintText: 'e.g. 1, 5, 10',
                            helperText:
                                'Customers cannot purchase below this quantity',
                            prefixIcon: const Icon(
                              Icons.shopping_cart_outlined,
                            ),
                            suffixText: selectedUnitType,
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return 'Please enter minimum purchase quantity';
                            }
                            final n = int.tryParse(v.trim());
                            if (n == null || n < 1) {
                              return 'Minimum quantity must be at least 1';
                            }
                            return null;
                          },
                        );

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.monetization_on_outlined,
                                  color: theme.colorScheme.primary,
                                  size: 20,
                                ),
                                AppSpacing.h8,
                                Expanded(
                                  child: Text(
                                    AppLocalizations.of(context)
                                        .pricingMeasurement,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                            AppSpacing.v16,
                            if (isNarrow) ...[
                              mrpField,
                              AppSpacing.v14,
                              sellingPriceField,
                            ] else
                              Row(
                                children: [
                                  Expanded(child: mrpField),
                                  AppSpacing.h16,
                                  Expanded(child: sellingPriceField),
                                ],
                              ),
                            AppSpacing.v16,
                            if (isNarrow) ...[
                              skuField,
                              AppSpacing.v14,
                              colorField,
                            ] else
                              Row(
                                children: [
                                  Expanded(child: skuField),
                                  AppSpacing.h16,
                                  Expanded(child: colorField),
                                ],
                              ),
                            AppSpacing.v20,

                            // Stock Availability Selection (Specific Count / Unlimited / Finished)
                            Text(
                              AppLocalizations.of(context)
                                  .stockAvailabilityInventoryMode,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            AppSpacing.v8,
                            SizedBox(
                              width: double.infinity,
                              child: SegmentedButton<String>(
                                showSelectedIcon: !isNarrow,
                                segments: [
                                  ButtonSegment<String>(
                                    value: 'specific',
                                    label: Text(
                                      isNarrow
                                          ? AppLocalizations.of(context).count
                                          : AppLocalizations.of(context)
                                                .specificCount,
                                    ),
                                    icon: const Icon(
                                      Icons.format_list_numbered,
                                      size: 18,
                                    ),
                                  ),
                                  ButtonSegment<String>(
                                    value: 'unlimited',
                                    label: Text(
                                      isNarrow
                                          ? AppLocalizations.of(context)
                                                .unlimited
                                          : AppLocalizations.of(context)
                                                .unlimitedStock,
                                    ),
                                    icon: const Icon(
                                      Icons.all_inclusive,
                                      size: 18,
                                    ),
                                  ),
                                  ButtonSegment<String>(
                                    value: 'out_of_stock',
                                    label: Text(
                                      isNarrow
                                          ? AppLocalizations.of(context)
                                                .outOfStock2
                                          : AppLocalizations.of(context)
                                                .finishedOutOfStock,
                                    ),
                                    icon: const Icon(Icons.block, size: 18),
                                  ),
                                ],
                                selected: {_stockMode},
                                onSelectionChanged: (set) => setState(() {
                                  _stockMode = set.first;
                                  if (_stockMode == 'out_of_stock') {
                                    _stockCtrl.text = '0';
                                  } else if (_stockMode == 'specific' &&
                                      (_stockCtrl.text.isEmpty ||
                                          _stockCtrl.text == '0')) {
                                    _stockCtrl.text = '10';
                                  }
                                }),
                              ),
                            ),
                            AppSpacing.v14,

                            if (_stockMode == 'specific') ...[
                              stockField,
                            ] else if (_stockMode == 'unlimited') ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.green.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: AppColors.green.withValues(
                                      alpha: 0.3,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.all_inclusive,
                                      color: AppColors.green,
                                      size: 20,
                                    ),
                                    AppSpacing.h10,
                                    Expanded(
                                      child: Text(
                                        AppLocalizations.of(
                                          context,
                                        ).unlimitedInventoryProductWillAlwaysAppearInStockForCustomersIdealForDigitalGoodsOrMadeToOrderItems,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: AppColors.green.shade800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.red.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: AppColors.red.withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.warning_amber_rounded,
                                      color: AppColors.red,
                                      size: 20,
                                    ),
                                    AppSpacing.h10,
                                    Expanded(
                                      child: Text(
                                        AppLocalizations.of(
                                          context,
                                        ).outOfStockFinishedProductWillShowAsSoldOutOnTheStorefrontUntilRestocked,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: AppColors.red.shade800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            AppSpacing.v20,
                            Wrap(
                              spacing: 10,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  AppLocalizations.of(context)
                                      .baseMeasurementType,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary.withValues(
                                      alpha: 0.1,
                                    ),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: theme.colorScheme.primary
                                          .withValues(alpha: 0.3),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.tag,
                                        size: 14,
                                        color: theme.colorScheme.primary,
                                      ),
                                      AppSpacing.h4,
                                      Text(
                                        AppLocalizations.of(context)
                                            .quantityBased2,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: theme.colorScheme.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            AppSpacing.v14,
                            unitTypeField,
                            AppSpacing.v8,
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: _quantityUnitTypes.map((u) {
                                final isSelected = u == selectedUnitType;
                                return ActionChip(
                                  backgroundColor: isSelected
                                      ? theme.colorScheme.primary.withValues(
                                          alpha: 0.12,
                                        )
                                      : null,
                                  label: Text(
                                    u,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: isSelected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: isSelected
                                          ? theme.colorScheme.primary
                                          : null,
                                    ),
                                  ),
                                  onPressed: () =>
                                      _syncUnitTypeToVariantsAndOptions(u),
                                );
                              }).toList(),
                            ),
                            AppSpacing.v16,
                            minQtyField,
                            AppSpacing.v16,
                            QuantityDiscountTiersEditor(
                              baseOriginalPrice: baseAmount,
                              baseSellingPrice: discAmount,
                              unitType: selectedUnitType,
                              initialTiers: _discountTiers,
                              onChanged: (tiers, validation) {
                                setState(() {
                                  _discountTiers = tiers;
                                  _discountTierValidation = validation;
                                });
                              },
                            ),
                            AppSpacing.v16,
                            Material(
                              color: AppColors.transparent,
                              child: SwitchListTile(
                                key: const Key('product-published-switch'),
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  AppLocalizations.of(context)
                                      .productPublishedLabel,
                                ),
                                subtitle: Text(
                                  AppLocalizations.of(context)
                                      .productPublishedHint,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                value: _isPublished,
                                onChanged: (val) =>
                                    setState(() => _isPublished = val),
                              ),
                            ),
                            Material(
                              color: AppColors.transparent,
                              child: SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  AppLocalizations.of(context)
                                      .featuredRecommendation,
                                ),
                                subtitle: Text(
                                  AppLocalizations.of(
                                    context,
                                  ).flagThisProductToAppearInTheRecommendationsEngineCarousel,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isDark
                                        ? AppTheme.textSecondaryDark
                                        : AppTheme.textSecondaryLight,
                                  ),
                                ),
                                value: _isRecommended,
                                onChanged: (val) =>
                                    setState(() => _isRecommended = val),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),

                  AppSpacing.v20,

                  // ==========================================
                  // Step 4: Dynamic Variants Architecture (Core Feature)
                  // ==========================================
                  ModernCard(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.tune,
                                      color: _isVariantSectionEnabled
                                          ? theme.colorScheme.primary
                                          : AppColors.grey,
                                      size: 20,
                                    ),
                                    AppSpacing.h8,
                                    Text(
                                      AppLocalizations.of(context)
                                          .variantMatrix,
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ],
                                ),
                                if (_isVariantSectionEnabled)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.green.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: AppColors.green.withValues(
                                          alpha: 0.3,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.check_circle_outline,
                                          size: 13,
                                          color: AppColors.green,
                                        ),
                                        AppSpacing.h4,
                                        Text(
                                          AppLocalizations.of(context).ready,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: AppColors.green.shade800,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.amber.withValues(
                                        alpha: 0.15,
                                      ),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: AppColors.amber.withValues(
                                          alpha: 0.4,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.lock_outline,
                                          size: 13,
                                          color: AppColors.amber.shade900,
                                        ),
                                        AppSpacing.h4,
                                        Text(
                                          AppLocalizations.of(context).locked,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: AppColors.amber.shade900,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _isVariantSectionEnabled
                                      ? _showAddOptionDialog
                                      : null,
                                  icon: const Icon(Icons.add, size: 16),
                                  label: Text(
                                    AppLocalizations.of(context).addOption,
                                  ),
                                ),
                                FilledButton.icon(
                                  onPressed: _isVariantSectionEnabled
                                      ? _generateVariantMatrix
                                      : null,
                                  icon: const Icon(
                                    Icons.auto_awesome,
                                    size: 16,
                                  ),
                                  label: Text(
                                    AppLocalizations.of(context).generateMatrix,
                                  ),
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: _isVariantSectionEnabled
                                      ? _showAddManualVariantDialog
                                      : null,
                                  icon: const Icon(Icons.add, size: 16),
                                  label: Text(
                                    AppLocalizations.of(context).addVariant,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        AppSpacing.v8,
                        Text(
                          AppLocalizations.of(
                            context,
                          ).configureCustomizableOptionTypesEGSizeColorWeightStorageAndAutomaticallyGenerateCartesianCombinationsWithDistinctSkuStockAndPriceOverrides,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isDark
                                ? AppTheme.textSecondaryDark
                                : AppTheme.textSecondaryLight,
                          ),
                        ),
                        AppSpacing.v16,

                        if (!_isVariantSectionEnabled) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.amber.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: AppColors.amber.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.lock_outline,
                                      size: 16,
                                      color: AppColors.amber.shade900,
                                    ),
                                    AppSpacing.h8,
                                    Expanded(
                                      child: Text(
                                        AppLocalizations.of(context)
                                            .variantConfigurationLocked,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.amber.shade900,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                AppSpacing.v6,
                                Text(
                                  AppLocalizations.of(
                                    context,
                                  ).pleaseEnterTheRequiredPrimaryProductDetailsAboveToUnlockVariantOptionsAndMatrixGeneration,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.amber.shade900,
                                  ),
                                ),
                                AppSpacing.v8,
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: _missingBaseFields.map((field) {
                                    return Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.amber.shade100,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: AppColors.amber.shade400,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.arrow_upward,
                                            size: 10,
                                            color: AppColors.amber.shade900,
                                          ),
                                          AppSpacing.h4,
                                          Text(
                                            field,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.amber.shade900,
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                          AppSpacing.v16,
                        ],

                        // Option Types List
                        if (_options.isNotEmpty) ...[
                          Text(
                            AppLocalizations.of(context).configuredOptionSets,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          AppSpacing.v8,
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: List.generate(_options.length, (idx) {
                              final opt = _options[idx];
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary.withValues(
                                    alpha: 0.08,
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: theme.colorScheme.primary.withValues(
                                      alpha: 0.25,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '${opt.name}: ',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                    Text(
                                      opt.values.join(', '),
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    AppSpacing.h6,
                                    InkWell(
                                      onTap: () => _removeOption(idx),
                                      child: const Icon(
                                        Icons.close,
                                        size: 14,
                                        color: AppColors.grey,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ),
                          AppSpacing.v16,
                        ],

                        // Variant Combinations Table / Rows
                        if (_variants.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest
                                  .withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isDark
                                    ? AppTheme.borderDark
                                    : AppTheme.borderLight,
                              ),
                            ),
                            child: Center(
                              child: Text(
                                AppLocalizations.of(
                                  context,
                                ).noVariantsConfiguredSingleStandardSkuTapAddOptionToDefineDimensionsThenGenerateMatrix,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? AppTheme.textSecondaryDark
                                      : AppTheme.textSecondaryLight,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
                        else
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppLocalizations.of(context)
                                    .variantCombinations('${_variants.length}'),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              AppSpacing.v8,
                              for (
                                int idx = 0;
                                idx < _variants.length;
                                idx++
                              ) ...[
                                if (idx > 0) AppSpacing.v8,
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? AppTheme.surfaceContainerDark
                                        : AppTheme.surfaceContainerLight,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isDark
                                          ? AppTheme.borderDark
                                          : AppTheme.borderLight,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.qr_code, size: 18),
                                      AppSpacing.h8,
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    _variants[idx]
                                                            .title
                                                            .isNotEmpty
                                                        ? _variants[idx].title
                                                        : _variants[idx].sku,
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 13,
                                                    ),
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                AppSpacing.h8,
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 1,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: AppColors.grey
                                                        .withValues(alpha: 0.2),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          4,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    _variants[idx].sku,
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                      fontFamily: 'monospace',
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            AppSpacing.v4,
                                            Text(
                                              AppLocalizations.of(
                                                context,
                                              ).unitStock(
                                                '${_variants[idx].unitValue > 0 ? (_variants[idx].unitValue == _variants[idx].unitValue.roundToDouble() ? _variants[idx].unitValue.toInt() : _variants[idx].unitValue) : (_variants[idx].size.isNotEmpty ? _variants[idx].size : "1")}',
                                                _variants[idx]
                                                        .unitType
                                                        .isNotEmpty
                                                    ? _variants[idx].unitType
                                                    : _unitTypeCtrl.text.trim(),
                                                '${_variants[idx].isUnlimitedStock ? AppLocalizations.of(context).unlimited : _variants[idx].stockQty}',
                                                _variants[idx].priceOverride > 0
                                                    ? AppLocalizations.of(
                                                        context,
                                                      ).price2(
                                                        '${_variants[idx].priceOverride % 1 == 0 ? _variants[idx].priceOverride.toInt() : _variants[idx].priceOverride.toStringAsFixed(2)}',
                                                      )
                                                    : AppLocalizations.of(
                                                        context,
                                                      ).basePrice,
                                                _variants[idx]
                                                        .attributes
                                                        .isNotEmpty
                                                    ? " • ${_variants[idx].attributes.entries.map((e) => "${e.key}: ${e.value}").join(", ")}"
                                                    : '',
                                              ),
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: isDark
                                                    ? AppTheme.textSecondaryDark
                                                    : AppTheme
                                                          .textSecondaryLight,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 18,
                                        ),
                                        tooltip: AppLocalizations.of(context)
                                            .editStockPriceOverride,
                                        onPressed: () => _editVariant(idx),
                                      ),
                                      IconButton(
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          size: 18,
                                        ),
                                        tooltip: AppLocalizations.of(context)
                                            .remove,
                                        onPressed: () => _removeVariant(idx),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                      ],
                    ),
                  ),

                  AppSpacing.v20,

                  // ==========================================
                  // Add-ons (optional extras sold with the product)
                  // ==========================================
                  AddOnsEditor(
                    addOns: _addOns,
                    selectionType: _addOnSelection,
                    onChanged: (list) => setState(() => _addOns = list),
                    onSelectionChanged: (v) =>
                        setState(() => _addOnSelection = v),
                  ),

                  AppSpacing.v20,

                  // ==========================================
                  // Step 5: Specifications & Policies
                  // ==========================================
                  ModernCard(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.fact_check_outlined,
                              color: theme.colorScheme.primary,
                              size: 20,
                            ),
                            AppSpacing.h8,
                            Expanded(
                              child: Text(
                                AppLocalizations.of(context)
                                    .specificationsPolicies,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _addSpecRow,
                              icon: const Icon(Icons.add, size: 16),
                              label: Text(
                                AppLocalizations.of(context).addSpec,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                        AppSpacing.v8,
                        Text(
                          AppLocalizations.of(
                            context,
                          ).addDynamicKeyValueSpecificationsEGFabricShelfLifeProcessorStorageOriginAndReturnDeliveryPolicies,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isDark
                                ? AppTheme.textSecondaryDark
                                : AppTheme.textSecondaryLight,
                          ),
                        ),
                        AppSpacing.v16,

                        // Specifications List
                        if (_specControllers.isNotEmpty) ...[
                          for (int i = 0; i < _specControllers.length; i++) ...[
                            Row(
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: TextFormField(
                                    controller: _specControllers[i].key,
                                    decoration: InputDecoration(
                                      labelText: AppLocalizations.of(context)
                                          .specKey,
                                      hintText: AppLocalizations.of(context)
                                          .eGFabricShelfLife,
                                    ),
                                  ),
                                ),
                                AppSpacing.h12,
                                Expanded(
                                  flex: 3,
                                  child: TextFormField(
                                    controller: _specControllers[i].value,
                                    decoration: InputDecoration(
                                      labelText: AppLocalizations.of(context)
                                          .specValue,
                                      hintText: AppLocalizations.of(context)
                                          .eGPureSilk30Days,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: () => _removeSpecRow(i),
                                ),
                              ],
                            ),
                            AppSpacing.v10,
                          ],
                          AppSpacing.v8,
                        ],

                        // Return & Delivery Policy
                        TextFormField(
                          controller: _policyCtrl,
                          maxLines: 3,
                          decoration: InputDecoration(
                            labelText: AppLocalizations.of(context)
                                .deliveryReturnPolicy,
                            hintText: AppLocalizations.of(
                              context,
                            ).eGFreeShippingOnOrdersAbove499Easy7DayHassleFreeReplacementForDefectiveProducts,
                            alignLabelWithHint: true,
                            prefixIcon: const Icon(
                              Icons.local_shipping_outlined,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ==========================================
                  // Customer reviews of this product (this shop only)
                  // ==========================================
                  if (isEditMode) ...[
                    AppSpacing.v32,
                    Text(
                      'Customer reviews',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    AppSpacing.v8,
                    ProductReviewsList(
                      key: ValueKey('admin-reviews-$_companyId'),
                      productId:
                          _loadedProductId ??
                          widget.product?.id ??
                          widget.productId ??
                          '',
                      companyId: _companyId,
                      forStaff: true,
                    ),
                  ],

                  AppSpacing.v32,

                  // ==========================================
                  // Save / Publish Action
                  // ==========================================
                  ModernButton(
                    key: const Key('product-save-button'),
                    text: isEditMode
                        ? AppLocalizations.of(context).updateProduct
                        : AppLocalizations.of(context).createProduct,
                    icon: const Icon(Icons.check, size: 20),
                    isLoading: _isSaving && !_awaitingLimitPrompt,
                    loadingText: _isUploadingImages
                        ? 'Uploading images...'
                        : (isEditMode
                              ? 'Updating product...'
                              : 'Creating product...'),
                    height: 52,
                    width: double.infinity,
                    onPressed: _isSaving ? null : _handleSave,
                  ),

                  AppSpacing.v40,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
