import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/routes/app_router.dart';
import '../../../core/domain/catalog.dart';
import '../../../core/models/category.dart';
import '../../../core/models/company.dart';
import '../../../core/models/product.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/responsive_extensions.dart';
import '../../../core/widgets/back_to_admin_button.dart';
import '../../../core/widgets/modern_shimmer.dart';
import '../../marketplace/widgets/product_card.dart';
import '../../marketplace/widgets/web_header.dart';

/// Interactive keyword product search screen.
///
/// When opened from a company storefront it searches **within that store**
/// ([companyId] set); otherwise it searches across the entire marketplace.
class SearchScreen extends StatefulWidget {
  final String companyId;
  final String companyName;
  final String initialQuery;
  final List<String>? initialPopularQueries;

  const SearchScreen({
    super.key,
    this.companyId = '',
    this.companyName = '',
    this.initialQuery = '',
    this.initialPopularQueries,
  });

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final TextEditingController _textCtrl;
  String _query = '';
  ProductSort _sort = ProductSort.relevance;
  bool _onlyInStock = false;

  String _companyId = '';
  String _companyName = '';
  Company? _resolvedCompany;
  List<Category> _categories = [];
  List<Company> _companies = [];

  List<String> _popularQueries = const [];
  bool _loadingPopular = true;
  StreamSubscription<DatabaseEvent>? _popularSearchesSub;

  @override
  void initState() {
    super.initState();
    _query = widget.initialQuery.trim();
    _textCtrl = TextEditingController(text: _query);
    _companyId = widget.companyId.trim();
    _companyName = widget.companyName.trim();
    if (widget.initialPopularQueries != null &&
        widget.initialPopularQueries!.isNotEmpty) {
      _popularQueries = widget.initialPopularQueries!;
      _loadingPopular = false;
    }
    _resolveCompanyData();
    _fetchPopularSearches();
  }

  List<String>? _parsePopularList(Object? val) {
    if (val == null) return null;
    if (val is List) {
      final list = val
          .where((e) => e != null)
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
      return list.isNotEmpty ? list : null;
    }
    if (val is Map) {
      final keys = val.keys.toList()
        ..sort((a, b) {
          final intA = int.tryParse(a.toString());
          final intB = int.tryParse(b.toString());
          if (intA != null && intB != null) return intA.compareTo(intB);
          return a.toString().compareTo(b.toString());
        });
      final list = keys
          .map((k) => val[k]?.toString().trim() ?? '')
          .where((s) => s.isNotEmpty)
          .toList();
      return list.isNotEmpty ? list : null;
    }
    if (val is String && val.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(val);
        if (decoded is List) {
          final list = decoded
              .map((e) => e.toString().trim())
              .where((s) => s.isNotEmpty)
              .toList();
          return list.isNotEmpty ? list : null;
        }
      } catch (_) {
        final list = val
            .split(',')
            .map((e) => e.trim())
            .where((s) => s.isNotEmpty)
            .toList();
        return list.isNotEmpty ? list : null;
      }
    }
    return null;
  }

  Future<void> _fetchPopularSearches() async {
    if (Firebase.apps.isEmpty) {
      if (mounted) setState(() => _loadingPopular = false);
      return;
    }

    try {
      // 1. Primary: Firebase Realtime Database (/popular_searches)
      try {
        final rtdb = FirebaseDatabase.instance;
        final popularRef = rtdb.ref('popular_searches');

        // Listen for real-time changes
        _popularSearchesSub = popularRef.onValue.listen(
          (event) {
            if (!mounted) return;
            final list = _parsePopularList(event.snapshot.value);
            if (list != null && list.isNotEmpty) {
              setState(() {
                _popularQueries = list;
                _loadingPopular = false;
              });
            }
          },
          onError: (e) {
            debugPrint(
              '[SearchScreen] RTDB popular_searches stream warning: $e',
            );
          },
        );

        // Immediate fetch with timeout
        final snapshot = await popularRef.get().timeout(
          const Duration(seconds: 3),
        );
        if (snapshot.exists && snapshot.value != null) {
          final list = _parsePopularList(snapshot.value);
          if (list != null && list.isNotEmpty && mounted) {
            setState(() {
              _popularQueries = list;
              _loadingPopular = false;
            });
            return;
          }
        }
      } catch (e) {
        debugPrint('[SearchScreen] RTDB popular_searches fetch warning: $e');
      }

      // 2. Secondary fallback: check alternate RTDB keys (popular_key, popularxkex)
      try {
        final rtdb = FirebaseDatabase.instance;
        for (final key in ['popular_key', 'popularxkex']) {
          try {
            final snap = await rtdb
                .ref(key)
                .get()
                .timeout(const Duration(seconds: 2));
            if (snap.exists && snap.value != null) {
              final list = _parsePopularList(snap.value);
              if (list != null && list.isNotEmpty && mounted) {
                setState(() {
                  _popularQueries = list;
                  _loadingPopular = false;
                });
                return;
              }
            }
          } catch (_) {}
        }
      } catch (_) {}

      // 3. Fallback: Firebase Remote Config
      try {
        final rc = FirebaseRemoteConfig.instance;
        final rawRc = rc.getString('popular_key').isNotEmpty
            ? rc.getString('popular_key')
            : rc.getString('popularxkex');
        if (rawRc.isNotEmpty) {
          final list = _parsePopularList(rawRc);
          if (list != null && list.isNotEmpty && mounted) {
            setState(() {
              _popularQueries = list;
              _loadingPopular = false;
            });
            return;
          }
        }
      } catch (_) {}

      // 4. Fallback: Firestore collections/documents
      try {
        final db = FirebaseFirestore.instance;
        final docsToCheck = [
          db.collection('app_config').doc('popular_searches'),
          db.collection('config').doc('popular_searches'),
          db.collection('config').doc('search'),
          db.collection('settings').doc('search'),
        ];

        for (final docRef in docsToCheck) {
          try {
            final snap = await docRef.get();
            if (snap.exists && snap.data() != null) {
              final data = snap.data()!;
              final rawField =
                  data['popular_key'] ??
                  data['popularxkex'] ??
                  data['popular_keys'] ??
                  data['popular_searches'];
              final list = _parsePopularList(rawField);
              if (list != null && list.isNotEmpty && mounted) {
                setState(() {
                  _popularQueries = list;
                  _loadingPopular = false;
                });
                return;
              }
            }
          } catch (_) {}
        }
      } catch (e) {
        debugPrint(
          '[SearchScreen] _fetchPopularSearches Firestore fallback warning: $e',
        );
      }
    } finally {
      if (mounted && _loadingPopular) {
        setState(() => _loadingPopular = false);
      }
    }
  }

  Future<void> _resolveCompanyData() async {
    try {
      final comps = await repo.companies().first;
      if (mounted) setState(() => _companies = comps);

      if (_companyId.isNotEmpty) {
        final c =
            comps.where((c) => c.id == _companyId).firstOrNull ??
            comps.where((c) => c.slug == _companyId).firstOrNull ??
            comps
                .where((c) => c.name.toLowerCase() == _companyId.toLowerCase())
                .firstOrNull;
        if (c != null && mounted) {
          setState(() {
            _resolvedCompany = c;
            _companyId = c.id;
            if (_companyName.isEmpty) _companyName = c.name;
          });
        }
      }
    } catch (_) {}

    try {
      final cats = await repo.categories().first;
      if (mounted) setState(() => _categories = cats);
    } catch (_) {}
  }

  @override
  void didUpdateWidget(SearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialQuery != widget.initialQuery) {
      _query = widget.initialQuery.trim();
      _textCtrl.text = _query;
    }
    if (oldWidget.companyId != widget.companyId) {
      _companyId = widget.companyId.trim();
      _companyName = widget.companyName.trim();
      _resolveCompanyData();
    }
  }

  @override
  void dispose() {
    _popularSearchesSub?.cancel();
    _textCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String val) {
    setState(() => _query = val.trim());
  }

  void _setQuery(String query) {
    _textCtrl.text = query;
    _textCtrl.selection = TextSelection.fromPosition(
      TextPosition(offset: query.length),
    );
    setState(() => _query = query.trim());
  }

  void _clearCompanyScope() {
    setState(() {
      _companyId = '';
      _companyName = '';
      _resolvedCompany = null;
    });
  }

  void _handleBack() {
    if (context.canPop()) {
      context.pop();
    } else if (_companyId.isNotEmpty) {
      context.go(AppRoutes.companyPath(_companyId));
    } else {
      context.go(AppRoutes.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDesktop = context.isDesktop;
    final scoped = _companyId.isNotEmpty;
    final storeName = _companyName.isNotEmpty
        ? _companyName
        : (_resolvedCompany?.name ?? 'Store');

    return PopScope(
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          _handleBack();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.slate50,
        appBar: isDesktop
            ? const PreferredSize(
                preferredSize: Size.fromHeight(64),
                child: WebHeader(),
              )
            : AppBar(
                backgroundColor: AppColors.white,
                elevation: 0,
                scrolledUnderElevation: 1,
                leading: BackButton(onPressed: _handleBack),
                title: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.slate100,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.slate200),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.search,
                        size: 20,
                        color: AppColors.slate400,
                      ),
                      AppSpacing.h6,
                      Expanded(
                        child: TextField(
                          key: const Key('search-input-field'),
                          controller: _textCtrl,
                          autofocus: true,
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 8,
                            ),
                            hintText: scoped
                                ? AppLocalizations.of(context)
                                      .searchIn(storeName)
                                : l10n.searchHint,
                            border: InputBorder.none,
                            hintStyle: const TextStyle(
                              color: AppColors.slate400,
                              fontSize: 14,
                            ),
                          ),
                          onChanged: _onQueryChanged,
                        ),
                      ),
                      if (_query.isNotEmpty)
                        IconButton(
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: AppColors.slate500,
                          ),
                          splashRadius: 18,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          onPressed: () {
                            _textCtrl.clear();
                            _onQueryChanged('');
                          },
                        ),
                    ],
                  ),
                ),
                actions: const [BackToAdminButton()],
              ),
        body: Column(
          children: [
            // ── Desktop Header (Search Input & Breadcrumbs) ───────────────
            if (isDesktop) _buildDesktopSearchHeader(context),

            // ── Mobile Store Scope Banner (if scoped to a store) ─────────
            if (!isDesktop && scoped)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xFFEEF2FF),
                  border: Border(
                    bottom: BorderSide(color: Color(0xFFC7D2FE), width: 1),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.storefront_rounded,
                      size: 16,
                      color: AppColors.secondary,
                    ),
                    AppSpacing.h6,
                    Expanded(
                      child: Text(
                        AppLocalizations.of(context)
                            .searchingInStore(storeName),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.secondary,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: _clearCompanyScope,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        child: Text(
                          AppLocalizations.of(context).searchAllStores,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4F46E5),
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // ── Main Products Content ────────────────────────────────────
            Expanded(
              child: StreamBuilder<List<Product>>(
                stream: repo.products(companyId: _companyId),
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting &&
                      !snap.hasData) {
                    return const SingleChildScrollView(
                      child: Padding(
                        padding: EdgeInsets.only(top: 16),
                        child: M3ProductGridSkeleton(itemCount: 6),
                      ),
                    );
                  }

                  if (snap.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 48,
                              color: Color(0xFFEF4444),
                            ),
                            AppSpacing.v12,
                            Text(
                              AppLocalizations.of(context).couldNotLoadProducts,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            AppSpacing.v12,
                            OutlinedButton(
                              onPressed: () => setState(() {}),
                              child: Text(
                                AppLocalizations.of(context).empRetry,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final allProducts = snap.data ?? const <Product>[];

                  if (_query.isEmpty) {
                    return _buildDiscoveryView(allProducts, scoped);
                  }

                  // Apply full catalog search and filters
                  final filtered = Catalog.apply(
                    allProducts,
                    CatalogQuery(
                      search: _query,
                      companyIds: scoped ? {_companyId} : const <String>{},
                      categories: _categories,
                      companies: _companies,
                      sort: _sort,
                      inStockOnly: _onlyInStock,
                    ),
                  );

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Filter & Sort Pills
                      _buildFilterBar(filtered.length),

                      // Results Grid
                      Expanded(
                        child: filtered.isEmpty
                            ? _buildEmptyResultsView()
                            : LayoutBuilder(
                                builder: (context, constraints) {
                                  final width =
                                      constraints.maxWidth -
                                      (isDesktop ? 48 : 32);
                                  final crossAxisCount =
                                      ResponsiveGrid.calculateCrossAxisCount(
                                        width,
                                        maxCardWidth: 280,
                                        maxCount: isDesktop ? 5 : 4,
                                      );
                                  final childAspectRatio =
                                      ResponsiveGrid.calculateProductAspectRatio(
                                        width,
                                        crossAxisCount,
                                        spacing: 12,
                                        showBrand: true,
                                      );
                                  return GridView.builder(
                                    padding: EdgeInsets.all(
                                      isDesktop ? 24 : 16,
                                    ),
                                    physics: const BouncingScrollPhysics(),
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: crossAxisCount,
                                          childAspectRatio: childAspectRatio,
                                          crossAxisSpacing: 12,
                                          mainAxisSpacing: 14,
                                        ),
                                    itemCount: filtered.length,
                                    itemBuilder: (context, i) => ProductCard(
                                      product: filtered[i],
                                      onTap: () => context.push(
                                        AppRoutes.productPath(filtered[i].id),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopSearchHeader(BuildContext context) {
    final scoped = _companyId.isNotEmpty;
    final storeName = _companyName.isNotEmpty
        ? _companyName
        : (_resolvedCompany?.name ?? 'Store');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(bottom: BorderSide(color: AppColors.slate200, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Desktop Breadcrumbs
          Row(
            children: [
              InkWell(
                onTap: _handleBack,
                borderRadius: BorderRadius.circular(4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.arrow_back_rounded,
                      size: 16,
                      color: AppColors.slate500,
                    ),
                    AppSpacing.h4,
                    Text(
                      AppLocalizations.of(context).back,
                      style: const TextStyle(
                        color: AppColors.slate500,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: Text('•', style: TextStyle(color: AppColors.slate300)),
              ),
              InkWell(
                onTap: () => context.go(AppRoutes.home),
                child: Text(
                  AppLocalizations.of(context).home,
                  style: const TextStyle(
                    color: AppColors.slate500,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (scoped) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(
                    Icons.chevron_right,
                    size: 15,
                    color: AppColors.slate400,
                  ),
                ),
                InkWell(
                  onTap: () => context.go(AppRoutes.companyPath(_companyId)),
                  child: Text(
                    storeName,
                    style: const TextStyle(
                      color: AppColors.slate500,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Icon(
                  Icons.chevron_right,
                  size: 15,
                  color: AppColors.slate400,
                ),
              ),
              Text(
                _query.isNotEmpty ? 'Search: "$_query"' : 'Search Products',
                style: const TextStyle(
                  color: AppColors.slate800,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),

          AppSpacing.v12,

          // Search Input Bar
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppColors.slate50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.slate300, width: 1.2),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.search,
                        color: AppColors.primary,
                        size: 22,
                      ),
                      AppSpacing.h10,
                      Expanded(
                        child: TextField(
                          key: const Key('search-input-field'),
                          controller: _textCtrl,
                          onChanged: _onQueryChanged,
                          onSubmitted: (val) => _onQueryChanged(val),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                          decoration: InputDecoration(
                            hintText: scoped
                                ? 'Search products in $storeName...'
                                : 'Search products, categories, or brands...',
                            hintStyle: const TextStyle(
                              color: AppColors.slate400,
                              fontSize: 14,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                      if (_query.isNotEmpty)
                        IconButton(
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: AppColors.slate500,
                          ),
                          splashRadius: 18,
                          onPressed: () {
                            _textCtrl.clear();
                            _onQueryChanged('');
                          },
                        ),
                    ],
                  ),
                ),
              ),
              AppSpacing.h12,
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  onPressed: () => _onQueryChanged(_textCtrl.text),
                  icon: const Icon(Icons.search, size: 18),
                  label: Text(
                    AppLocalizations.of(context).search,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          ),

          // Scoped store banner (if active)
          if (scoped) ...[
            AppSpacing.v10,
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFEEF2FF),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFC7D2FE)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.storefront_rounded,
                    size: 16,
                    color: AppColors.secondary,
                  ),
                  AppSpacing.h6,
                  Text(
                    AppLocalizations.of(context).searchingInStore(storeName),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.secondary,
                    ),
                  ),
                  AppSpacing.h10,
                  InkWell(
                    onTap: _clearCompanyScope,
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.close,
                            size: 14,
                            color: Color(0xFF6366F1),
                          ),
                          AppSpacing.h3,
                          Text(
                            AppLocalizations.of(context).searchAllStores,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF4F46E5),
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterBar(int resultCount) {
    return Container(
      color: AppColors.white,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Text(
            AppLocalizations.of(context).itemCount(resultCount),
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.slate600,
            ),
          ),
          const Spacer(),
          // In-Stock toggle
          InkWell(
            onTap: () => setState(() => _onlyInStock = !_onlyInStock),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _onlyInStock ? AppColors.primarySoft : AppColors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _onlyInStock
                      ? AppColors.errorDeep
                      : AppColors.slate300,
                ),
              ),
              child: Text(
                AppLocalizations.of(context).inStock,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: _onlyInStock
                      ? AppColors.errorDeep
                      : AppColors.slate600,
                ),
              ),
            ),
          ),
          AppSpacing.h8,
          // Price Sort
          InkWell(
            onTap: () => setState(() {
              if (_sort == ProductSort.priceAsc) {
                _sort = ProductSort.priceDesc;
              } else if (_sort == ProductSort.priceDesc) {
                _sort = ProductSort.relevance;
              } else {
                _sort = ProductSort.priceAsc;
              }
            }),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _sort != ProductSort.relevance
                    ? AppColors.primarySoft
                    : AppColors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _sort != ProductSort.relevance
                      ? AppColors.errorDeep
                      : AppColors.slate300,
                ),
              ),
              child: Row(
                children: [
                  Text(
                    _sort == ProductSort.priceAsc
                        ? AppLocalizations.of(context).price4
                        : _sort == ProductSort.priceDesc
                        ? AppLocalizations.of(context).price3
                        : AppLocalizations.of(context).price5,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _sort != ProductSort.relevance
                          ? AppColors.errorDeep
                          : AppColors.slate600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiscoveryView(List<Product> products, bool scoped) {
    // A lazy sliver grid: a shrink-wrapped GridView built every product card
    // at once (150+), which froze the screen when it opened.
    return CustomScrollView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(800),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverList(
                delegate: SliverChildListDelegate([
                  // Popular Searches (from Firebase Realtime Database)
                  if (_loadingPopular) ...[
                    Row(
                      children: [
                        Text(
                          AppLocalizations.of(context).popularSearches,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        AppSpacing.h8,
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.errorDeep,
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.v12,
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: List.generate(
                        6,
                        (index) => Container(
                          width: (index % 3 == 0)
                              ? 96
                              : (index % 2 == 0 ? 116 : 84),
                          height: 32,
                          decoration: BoxDecoration(
                            color: AppColors.slate100,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.slate200),
                          ),
                          child: Center(
                            child: Container(
                              width: (index % 3 == 0)
                                  ? 56
                                  : (index % 2 == 0 ? 68 : 48),
                              height: 10,
                              decoration: BoxDecoration(
                                color: AppColors.slate300,
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    AppSpacing.v24,
                  ] else if (_popularQueries.isNotEmpty) ...[
                    Text(
                      AppLocalizations.of(context).popularSearches,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    AppSpacing.v10,
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _popularQueries.map((q) {
                        return InkWell(
                          onTap: () => _setQuery(q),
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: AppColors.slate200),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.trending_up_rounded,
                                  size: 15,
                                  color: AppColors.errorDeep,
                                ),
                                AppSpacing.h6,
                                Text(
                                  q,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.slate700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    AppSpacing.v24,
                  ],

                  // Browse All Products
                  if (products.isNotEmpty) ...[
                    Row(
                      children: [
                        Text(
                          scoped
                              ? AppLocalizations.of(context).allStoreProducts
                              : AppLocalizations.of(context).browseAllProducts,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        AppSpacing.h6,
                        Text(
                          '(${products.length})',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.slate500,
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.v12,
                  ],
                ]),
              ),
              if (products.isNotEmpty)
                SliverLayoutBuilder(
                  builder: (context, constraints) {
                    final isDesktop = context.isDesktop;
                    final width = constraints.crossAxisExtent;
                    final crossAxisCount =
                        ResponsiveGrid.calculateCrossAxisCount(
                          width,
                          maxCardWidth: 280,
                          maxCount: isDesktop ? 5 : 4,
                        );
                    final childAspectRatio =
                        ResponsiveGrid.calculateProductAspectRatio(
                          width,
                          crossAxisCount,
                          spacing: 12,
                          showBrand: true,
                        );
                    return SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        childAspectRatio: childAspectRatio,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 14,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, i) => RepaintBoundary(
                          child: ProductCard(
                            product: products[i],
                            onTap: () => context.push(
                              AppRoutes.productPath(products[i].id),
                            ),
                          ),
                        ),
                        childCount: products.length,
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyResultsView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.search_off_rounded,
              size: 56,
              color: AppColors.slate400,
            ),
            AppSpacing.v14,
            Text(
              AppLocalizations.of(context).noProductsFoundFor(_query),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            AppSpacing.v6,
            Text(
              AppLocalizations.of(context)
                  .tryCheckingForTyposOrSearchingForADifferentKeyword,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: AppColors.slate500),
            ),
            AppSpacing.v16,
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: () {
                    _textCtrl.clear();
                    _onQueryChanged('');
                  },
                  child: Text(AppLocalizations.of(context).clearSearch),
                ),
                if (_companyId.isNotEmpty) ...[
                  AppSpacing.h12,
                  FilledButton.tonal(
                    onPressed: _clearCompanyScope,
                    child: Text(AppLocalizations.of(context).searchInAllStores),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
